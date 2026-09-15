import Flutter
import UIKit
import UserNotifications
import WatchConnectivity
import os.log

// `OSLog`/`os_log` (non `Logger`, che richiede iOS 14+) perché
// `IPHONEOS_DEPLOYMENT_TARGET` del target Runner è 13.0 (project.pbxproj).
private let watchSyncLog = OSLog(subsystem: "com.enzocorsiero.kite", category: "WatchSync")
private let pushLog = OSLog(subsystem: "com.enzocorsiero.kite", category: "Push")

/// Bridge iOS → Dart per la sync dal watch. API verificate sugli header SDK
/// correnti prima di scrivere questo file (stesso approccio dei task
/// precedenti):
/// - `FlutterImplicitEngineDelegate` / `FlutterImplicitEngineBridge`:
///   questo target usa lo storyboard con `FlutterViewController` implicito
///   (`Main.storyboard`, vedi `SceneDelegate`), quindi non esiste un
///   `FlutterViewController` posseduto direttamente da `AppDelegate`. Il
///   binary messenger app-level si ottiene da
///   `engineBridge.applicationRegistrar.messenger()`, disponibile solo
///   quando l'engine implicito è pronto — non prima (`FlutterEngine.h`,
///   commento su `FlutterImplicitEngineBridge`: "used when the engine is
///   created implicitly to allow registering ... application-level method
///   channels").
/// - `WCSession`: `isSupported()`, `activate()`, `delegate`,
///   `activationState`, `isReachable`, `sendMessage(_:replyHandler:
///   errorHandler:)`, `updateApplicationContext(_:) throws`
///   (`WCSession.h`), `session(_:didReceive:)` con
///   `WCSessionFile.fileURL`/`.metadata` (`WCSessionFile.h`).
///
/// Review finale fase1b — inbox spool (vedi `session(_:didReceive:)` sotto):
/// il file puntato da `WCSessionFile.fileURL` è un file TEMPORANEO che il
/// sistema cancella non appena questo metodo di delegate ritorna (comportamento
/// documentato di WatchConnectivity, non specifico a questo file). La vecchia
/// implementazione leggeva quel file dentro un `DispatchQueue.main.async`,
/// cioè DOPO il return del delegate: se l'engine Flutter implicito non era
/// ancora pronto (bootstrap in background, `watchChannel == nil`) o l'app
/// veniva sospesa subito dopo, il file poteva già non esistere più al
/// momento della lettura async — payload perso silenziosamente. Fix: la
/// copia in un inbox app-owned (`Application Support/watch-inbox/`) è
/// SINCRONA, dentro `session(_:didReceive:)`, prima di qualunque `async`;
/// solo la consegna a Dart (che richiede il main thread e un `watchChannel`
/// pronto) resta asincrona, e legge dalla copia nell'inbox, mai dal file
/// temporaneo originale.
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// Canale app-level verso Dart per il payload sessione dal watch. Creato
  /// solo quando l'engine implicito è pronto (vedi sopra): finché è `nil`,
  /// un file eventualmente già arrivato da `WCSession` resta nell'inbox
  /// (mai nel solo temp file di sistema, vedi sopra) e verrà drenato non
  /// appena il canale diventa disponibile.
  private var watchChannel: FlutterMethodChannel?

  /// Canale app-level per le notifiche push. Come `watchChannel`, esiste
  /// solo da quando l'engine implicito e' pronto.
  private var pushChannel: FlutterMethodChannel?

  /// Completion in attesa del device token APNs: `registerForRemoteNotifications`
  /// e' asincrona e risponde su uno dei due delegate di registrazione.
  /// Letto/scritto solo sul main thread, come `inboxDeliveryInFlight`.
  private var pendingTokenReplies: [FlutterResult] = []

  /// C1: canale app-level per lo stato `WCSession`. Creato insieme a
  /// `watchChannel`, sullo stesso binary messenger.
  private var watchStatusChannel: FlutterMethodChannel?

  /// C1, stesso handshake di `dartReady` per `watchChannel` (N155): `true`
  /// solo dopo che Dart ha chiamato `ready` su `kite/watch_status`, cioè
  /// dopo il suo `setMethodCallHandler` E il primo `listen()` sullo stream.
  /// Prima di quel momento un `invokeMethod` finirebbe nel buffer del canale
  /// (capacità 1) e, all'arrivo, in un broadcast controller senza
  /// ascoltatori: perso. In avvio i push sono almeno due — installazione del
  /// canale e `activationDidCompleteWith` — quindi si perdeva anche il primo
  /// stato attendibile. Letto/scritto solo sul main thread.
  private var watchStatusDartReady = false

  /// N155: `true` solo dopo che Dart ha chiamato `ready` sul canale, cioè
  /// dopo `setMethodCallHandler` lato Dart. Prima di quel momento
  /// `invokeMethod` finirebbe nel buffer del canale — capacità 1
  /// (`channel_buffers.dart:319`), che risponde `null` a tutti i messaggi in
  /// overflow: con due file in inbox ne sopravviveva solo l'ultimo.
  private var dartReady = false

  /// `nil` sui dispositivi senza capability di pairing col Watch (es.
  /// iPad): nessuna sessione, nessun crash.
  private let watchSession: WCSession? = WCSession.isSupported() ? .default : nil

  private let inbox = WatchInbox(directory: AppDelegate.inboxDirectoryURL())

  /// Nomi file (`<sessionId>.json`) per cui è già in corso una `invokeMethod`
  /// verso Dart: evita una seconda consegna concorrente dello stesso file se
  /// `drainInbox()` viene richiamato due volte a ridosso (handshake `ready` e
  /// `sceneDidBecomeActive` quasi simultanei al lancio) prima che la prima
  /// reply arrivi. Letto/scritto solo sul main thread.
  private var inboxDeliveryInFlight: Set<String> = []

  /// Build (`CFBundleVersion`) per cui la quarantena è già stata rimessa in
  /// coda: un aggiornamento dell'app è l'unico evento che può rendere
  /// ingeribile un payload `unsupported_schema`.
  private static let quarantineBuildKey = "watchInboxQuarantineBuild"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    watchSession?.delegate = self
    watchSession?.activate()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "kite/watch_sync",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    // N155: il drain NON parte qui. Il canale esiste, ma il `main()` Dart non
    // è ancora arrivato a `MethodChannelWatchSync` (registrato dopo
    // `await Supabase.initialize`, lib/main.dart): si aspetta `ready`.
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "ready" else { result(FlutterMethodNotImplemented); return }
      guard let self else { result(nil); return }
      self.dartReady = true
      self.requeueQuarantineOnNewBuild()
      self.drainInbox()
      result(nil)
    }
    watchChannel = channel
    installWatchStatusChannel(engineBridge)

    let push = FlutterMethodChannel(
      name: "kite/push",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    push.setMethodCallHandler { [weak self] call, result in
      self?.handlePushCall(call, result: result)
    }
    pushChannel = push
    UNUserNotificationCenter.current().delegate = self
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    let token = deviceToken.map { String(format: "%02x", $0) }.joined()
    flushTokenReplies(token: token)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    os_log("push: registrazione APNs fallita: %{public}@",
           log: pushLog, type: .error, error.localizedDescription)
    flushTokenReplies(token: nil)
  }

  /// Un alert vento serve anche con l'app aperta (si sta guardando la
  /// pagina spot proprio mentre il vento sale): banner + suono anche in
  /// foreground.
  ///
  /// `override` e nessun `super`: `FlutterAppDelegate` conforma gia' a
  /// `UNUserNotificationCenterDelegate` (via `FlutterAppLifeCycleProvider`,
  /// FlutterPlugin.h) e la sua implementazione gira sui plugin registrati —
  /// nessuno dei quali, qui, gestisce le notifiche; senza plugin
  /// interessati risponderebbe `[]`, cioe' nessun banner in foreground.
  /// Chiamare `super` in aggiunta invocherebbe il completion handler due
  /// volte. Deve stare nel corpo della classe: un override in extension
  /// non e' ammesso.
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    // `.banner` esiste da iOS 14, il target Runner e' iOS 13 (vedi il
    // commento su `OSLog` in cima al file): sotto, l'equivalente e'
    // `.alert`.
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .sound])
    } else {
      completionHandler([.alert, .sound])
    }
  }

  // N154: nessun override di `applicationDidBecomeActive` — con
  // `UIApplicationSceneManifest` dichiarato (Runner/Info.plist) UIKit
  // non lo chiama mai ("This method is not called if UIScene lifecycle has
  // been adopted", UIApplication.h). Il drain al foreground vive in
  // `SceneDelegate.sceneDidBecomeActive`.
}

// MARK: - Inbox spool

extension AppDelegate {
  static func inboxDirectoryURL() -> URL {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return base.appendingPathComponent("watch-inbox", isDirectory: true)
  }

  /// Copia SINCRONA di `file.fileURL` (temporaneo, cancellato dal sistema al
  /// return del delegate) nell'inbox app-owned. Invariata nella sostanza
  /// rispetto a prima: cambia solo il proprietario della scrittura
  /// (`WatchInbox.spool`).
  func copyToInbox(_ file: WCSessionFile) -> URL? {
    let sessionId = (file.metadata?["sessionId"] as? String) ?? UUID().uuidString
    do {
      return try inbox.spool(Data(contentsOf: file.fileURL), sessionId: sessionId)
    } catch {
      os_log("watch-inbox: spool fallito per sessionId %{public}@: %{public}@",
             log: watchSyncLog, type: .error, sessionId, error.localizedDescription)
      return nil
    }
  }

  /// Drena l'inbox: consegna ogni file pendente a Dart, ack + cancella SOLO
  /// sulla reply String di successo (semantica ack-after-persist, vincolo 1
  /// di `docs/notes/fase1b-vincoli-da-review.md`, invariata). Internal, non
  /// più private: la chiama anche `SceneDelegate` (N154).
  func drainInbox() {
    guard dartReady, let channel = watchChannel else { return }

    let pending: [URL]
    do {
      pending = try inbox.pending()
    } catch {
      // Non è "inbox vuota": è l'inbox illeggibile. Senza questa riga il
      // drain — unico percorso che porta le sessioni del watch all'utente —
      // morirebbe muto.
      os_log("watch-inbox: enumerazione dell'inbox fallita, nessuna consegna in questo drain: %{public}@",
             log: watchSyncLog, type: .error, error.localizedDescription)
      return
    }

    for url in pending {
      let name = url.lastPathComponent
      guard !inboxDeliveryInFlight.contains(name) else { continue }
      guard let data = try? Data(contentsOf: url), let json = String(data: data, encoding: .utf8) else {
        os_log("watch-inbox: file illeggibile, salto senza cancellare: %{public}@",
               log: watchSyncLog, type: .error, name)
        continue
      }

      inboxDeliveryInFlight.insert(name)
      channel.invokeMethod("sessionPayload", arguments: json) { [weak self] result in
        guard let self else { return }
        self.inboxDeliveryInFlight.remove(name)

        // Solo una String (l'id ritornato da `ingestWatchPayload`) è un
        // successo: persistito, ack, file cancellato.
        if let sessionId = result as? String {
          do { try self.inbox.remove(url) } catch {
            os_log("watch-inbox: cancellazione fallita per %{public}@: %{public}@",
                   log: watchSyncLog, type: .error, name, error.localizedDescription)
          }
          self.sendAck(sessionId)
          return
        }

        // A32: errore permanente. Ritentare lo stesso file con lo stesso
        // binario darebbe sempre lo stesso esito: quarantena, così l'inbox
        // non cresce a ogni uscita in acqua.
        if let flutterError = result as? FlutterError,
           WatchInbox.permanentFailureCodes.contains(flutterError.code) {
          os_log("watch-inbox: %{public}@ per %{public}@ → quarantena (%{public}@)",
                 log: watchSyncLog, type: .error, flutterError.code, name,
                 flutterError.message ?? "-")
          do { try self.inbox.quarantine(url) } catch {
            os_log("watch-inbox: quarantena fallita per %{public}@: %{public}@",
                   log: watchSyncLog, type: .error, name, error.localizedDescription)
          }
          // `malformed_payload`: il JSON è rotto, nessuna versione futura
          // dell'app lo leggerà — l'ack libera l'outbox del watch, che
          // altrimenti lo ritrasmetterebbe per sempre. `unsupported_schema`
          // NON viene ackato: quel payload è valido e più nuovo di noi, il
          // watch deve conservarlo finché l'iPhone non si aggiorna.
          if flutterError.code == "malformed_payload" {
            self.sendAck(WatchInbox.sessionId(of: url))
          }
          return
        }

        // FlutterMethodNotImplemented / nil / errore DB: transitorio, il
        // file resta in inbox per il prossimo drain.
        os_log("watch-inbox: consegna non confermata per %{public}@, ritento più tardi",
               log: watchSyncLog, type: .info, name)
      }
    }
  }

  /// A32: una sola volta per build, i payload in quarantena tornano in coda —
  /// è l'aggiornamento dell'app l'evento che può renderli ingeribili.
  private func requeueQuarantineOnNewBuild() {
    let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""
    let defaults = UserDefaults.standard
    guard defaults.string(forKey: Self.quarantineBuildKey) != build else { return }
    defaults.set(build, forKey: Self.quarantineBuildKey)
    do {
      let back = try inbox.requeueQuarantined()
      if !back.isEmpty {
        os_log("watch-inbox: %d payload rimessi in coda dopo l'aggiornamento a build %{public}@",
               log: watchSyncLog, type: .info, back.count, build)
      }
    } catch {
      os_log("watch-inbox: requeue quarantena fallito: %{public}@",
             log: watchSyncLog, type: .error, error.localizedDescription)
    }
  }
}

// MARK: - WCSessionDelegate

extension AppDelegate: WCSessionDelegate {
  func session(
    _ session: WCSession,
    activationDidCompleteWith activationState: WCSessionActivationState,
    error: Error?
  ) {
    if let error {
      os_log("watch-sync: activation fallita: %{public}@",
             log: watchSyncLog, type: .error, error.localizedDescription)
    }
    pushWatchStatus()
  }

  // Required solo lato iOS (non su watchOS): l'utente può cambiare Watch
  // abbinato, quindi va gestita la disattivazione riattivando per il nuovo.
  func sessionDidBecomeInactive(_ session: WCSession) { pushWatchStatus() }

  func sessionDidDeactivate(_ session: WCSession) {
    session.activate()
    pushWatchStatus()
  }

  /// C1: l'utente abbina/disabbina un Watch, o installa la watch app dal
  /// telefono, mentre l'app è aperta.
  func sessionWatchStateDidChange(_ session: WCSession) {
    pushWatchStatus()
  }

  func session(_ session: WCSession, didReceive file: WCSessionFile) {
    // Copia sincrona in inbox PRIMA di ritornare da questo delegate — vedi
    // il commento in cima al file per il perché (temp file cancellato dal
    // sistema al return). Solo la consegna a Dart è async/main-thread.
    guard copyToInbox(file) != nil else { return }
    DispatchQueue.main.async { [weak self] in
      self?.drainInbox()
    }
  }

  /// Ack verso il watch. NB: il lato watch (`TransferManager`, già
  /// completato in un task precedente, `ios/KiteWatch/Transfer/
  /// TransferManager.swift`) consuma l'ack SOLO da
  /// `session(_:didReceiveMessage:)` e
  /// `session(_:didReceiveApplicationContext:)` — non implementa
  /// `session(_:didReceiveUserInfo:)`. Usare `transferUserInfo` qui non
  /// verrebbe quindi mai consumato dal watch e romperebbe l'ack end-to-end;
  /// per questo il fast path è `sendMessage` (richiede reachability, con
  /// fallback automatico se fallisce) e il path affidabile è
  /// `updateApplicationContext` (consegnato anche in background, l'ultimo
  /// valore sostituisce il precedente).
  private func sendAck(_ sessionId: String) {
    guard let watchSession else { return }
    if watchSession.isReachable {
      watchSession.sendMessage(
        ["ackSessionId": sessionId],
        replyHandler: nil,
        errorHandler: { [weak self] error in
          os_log("watch-sync: sendMessage ack fallito per %{public}@: %{public}@",
                 log: watchSyncLog, type: .error, sessionId, error.localizedDescription)
          self?.sendAckViaApplicationContext(sessionId)
        })
    } else {
      sendAckViaApplicationContext(sessionId)
    }
  }

  /// Coda seriale dedicata: `sendAckViaApplicationContext` è un
  /// read-modify-write e veniva chiamato sia dal completion di `invokeMethod`
  /// (main thread) sia dall'`errorHandler` di `sendMessage` (coda di
  /// WatchConnectivity). Due ack ravvicinati potevano leggere lo stesso stato
  /// e l'ultima scrittura vinceva, perdendo un id (A87).
  private static let ackQueue = DispatchQueue(label: "com.enzocorsiero.kite.watchAck")
  /// Stato in volo app-owned: `watchSession.applicationContext` è l'ultimo
  /// context che abbiamo inviato *con successo*, quindi un
  /// `updateApplicationContext` fallito lo lasciava indietro.
  private static let ackPendingKey = "watchAckPending"

  private func sendAckViaApplicationContext(_ sessionId: String) {
    guard let watchSession else { return }
    Self.ackQueue.async {
      let defaults = UserDefaults.standard
      let merged = WatchInbox.mergeAck(
        existing: defaults.stringArray(forKey: Self.ackPendingKey) ?? [],
        adding: sessionId)
      // A87: la persistenza precede l'invio, ed è tutto il punto dello stato
      // app-owned. Scrivendo solo in caso di successo l'id uscirebbe dallo
      // stato esattamente come faceva `applicationContext`: il merge
      // successivo ripartirebbe da una lista stale e quell'ack non verrebbe
      // mai più tentato. Persistito prima, il prossimo ack (o il prossimo
      // avvio) lo rispedisce insieme agli altri. Il costo di scrivere prima è
      // un id ackato in più nella lista se l'invio fallisce, che il watch
      // ignora (dedup lato `TransferManager`).
      defaults.set(merged, forKey: Self.ackPendingKey)
      do {
        try watchSession.updateApplicationContext(["ackSessionIds": merged])
      } catch {
        os_log("watch-sync: updateApplicationContext ack fallito per %{public}@, resta in coda per il prossimo tentativo: %{public}@",
               log: watchSyncLog, type: .error, sessionId, error.localizedDescription)
      }
    }
  }
}

// MARK: - Watch status (C1)

extension AppDelegate {
  /// Canale separato da `kite/watch_sync`: quello ha già un
  /// `setMethodCallHandler` per lato (payload verso Dart, `ready` verso
  /// Swift) e mescolarci lo stato renderebbe entrambi i handler dei
  /// dispatcher su `call.method`.
  func installWatchStatusChannel(_ engineBridge: FlutterImplicitEngineBridge) {
    let channel = FlutterMethodChannel(
      name: "kite/watch_status",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "watchStatus":
        result((self?.watchStatusSnapshot() ?? .unsupported).asDictionary)
      case "ready":
        result(nil)
        self?.markWatchStatusDartReady()
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    watchStatusChannel = channel
    // Nessun push qui: Dart non esiste ancora (`main()` non è partito). Lo
    // stato corrente parte al `ready`, che è anche l'unico momento in cui
    // qualcuno può riceverlo.
  }

  /// Handler del canale: già sul main thread. Il push immediato consegna a
  /// Dart lo stato di ADESSO, quindi anche quello maturato nell'attesa
  /// (attivazione completata prima del `ready`): nessuna finestra scoperta.
  func markWatchStatusDartReady() {
    watchStatusDartReady = true
    pushWatchStatus()
  }

  func watchStatusSnapshot() -> WatchStatusSnapshot {
    guard let watchSession else { return .unsupported }
    // `isPaired`/`isWatchAppInstalled` esistono solo lato iOS di
    // WatchConnectivity (WCSession.h) — qui siamo nel target Runner.
    return WatchStatusSnapshot(
      supported: true,
      isPaired: watchSession.isPaired,
      isWatchAppInstalled: watchSession.isWatchAppInstalled,
      activationState: WatchStatusSnapshot.name(of: watchSession.activationState))
  }

  /// I delegate WatchConnectivity arrivano su una coda di background: il
  /// canale Flutter si tocca solo dal main thread. Prima del `ready` di Dart
  /// il push viene scartato qui invece che nel buffer del canale — il primo
  /// stato non va perso comunque, perché `markWatchStatusDartReady()` pusha
  /// lo snapshot corrente appena l'handshake arriva.
  func pushWatchStatus() {
    let snapshot = watchStatusSnapshot()
    DispatchQueue.main.async { [weak self] in
      guard let self, self.watchStatusDartReady, let channel = self.watchStatusChannel else { return }
      channel.invokeMethod("watchStatusChanged", arguments: snapshot.asDictionary)
    }
  }
}

// MARK: - Push notifications (APNs diretto, nessun SDK)

extension AppDelegate {
  /// `sandbox` sui build firmati con entitlements di sviluppo,
  /// `production` altrimenti: e' il valore che decide a quale host APNs il
  /// server deve parlare, quindi lo dichiara il dispositivo invece di farlo
  /// indovinare alla Edge Function.
  fileprivate var apsEnvironment: String {
    #if DEBUG
    return "sandbox"
    #else
    return "production"
    #endif
  }

  fileprivate func handlePushCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "requestAuthorization":
      UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
        if let error {
          os_log("push: requestAuthorization fallita: %{public}@",
                 log: pushLog, type: .error, error.localizedDescription)
        }
        DispatchQueue.main.async {
          guard granted else {
            result(["permission": "denied", "token": nil, "environment": self.apsEnvironment])
            return
          }
          self.pendingTokenReplies.append(result)
          UIApplication.shared.registerForRemoteNotifications()
        }
      }
    case "currentRegistration":
      UNUserNotificationCenter.current().getNotificationSettings { settings in
        DispatchQueue.main.async {
          guard settings.authorizationStatus == .authorized else {
            result(["permission": "denied", "token": nil, "environment": self.apsEnvironment])
            return
          }
          self.pendingTokenReplies.append(result)
          UIApplication.shared.registerForRemoteNotifications()
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  fileprivate func flushTokenReplies(token: String?) {
    let replies = pendingTokenReplies
    pendingTokenReplies.removeAll()
    let permission = token == nil ? "denied" : "granted"
    for reply in replies {
      reply(["permission": permission, "token": token, "environment": apsEnvironment])
    }
  }
}
