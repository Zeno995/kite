import Flutter
import UIKit
import WatchConnectivity
import os.log

// `OSLog`/`os_log` (non `Logger`, che richiede iOS 14+) perché
// `IPHONEOS_DEPLOYMENT_TARGET` del target Runner è 13.0 (project.pbxproj).
private let watchSyncLog = OSLog(subsystem: "com.enzocorsiero.kite", category: "WatchSync")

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
///   errorHandler:)`, `updateApplicationContext(_:) throws`,
///   `applicationContext` (ultimo context CHE ABBIAMO inviato, letto per il
///   merge cumulativo — vedi `sendAckViaApplicationContext`),
///   `session(_:didReceive:)` con `WCSessionFile.fileURL`/`.metadata`
///   (`WCSession.h`, `WCSessionFile.h`).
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

  /// `nil` sui dispositivi senza capability di pairing col Watch (es.
  /// iPad): nessuna sessione, nessun crash.
  private let watchSession: WCSession? = WCSession.isSupported() ? .default : nil

  /// Nomi file (`<sessionId>.json`) dell'inbox per cui è già in corso una
  /// `invokeMethod` verso Dart: evita una seconda consegna concorrente dello
  /// stesso file se `drainInbox()` viene richiamato due volte a ridosso
  /// (es. `didInitializeImplicitFlutterEngine` e `applicationDidBecomeActive`
  /// quasi simultanei al lancio) prima che la prima reply arrivi. Letto/
  /// scritto solo sul main thread (tutti i chiamanti di `drainInbox` sono
  /// già su main, vedi sotto).
  private var inboxDeliveryInFlight: Set<String> = []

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
    watchChannel = FlutterMethodChannel(
      name: "kite/watch_sync",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    // Primo punto in cui il canale esiste: eventuali file già spoolati
    // nell'inbox (arrivati prima che l'engine fosse pronto) vanno drenati
    // subito, non solo al prossimo `applicationDidBecomeActive`.
    drainInbox()
  }

  override func applicationDidBecomeActive(_ application: UIApplication) {
    super.applicationDidBecomeActive(application)
    // Secondo punto di drain: copre sia il caso "app rilanciata in
    // background per consegnare il file, mai realmente foreground" (dove
    // `didInitializeImplicitFlutterEngine` potrebbe non bastare da solo se
    // il canale non era ancora pronto al momento del receive) sia il caso
    // "utente riapre l'app" con file rimasti in coda da una sessione
    // precedente del processo.
    drainInbox()
  }
}

// MARK: - Inbox spool

extension AppDelegate {
  private static func inboxDirectoryURL() -> URL {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return base.appendingPathComponent("watch-inbox", isDirectory: true)
  }

  /// Copia SINCRONA di `file.fileURL` (temporaneo, cancellato dal sistema al
  /// return del delegate) in `Application Support/watch-inbox/<sessionId>.json`.
  /// `sessionId` viene dai metadata del transfer (`TransferManager.
  /// sendPayloadFile`, lato watch, li imposta sempre) con un fallback a un
  /// UUID nel caso — non atteso in pratica, ma non deve crashare — in cui
  /// manchino. Un file con lo stesso `sessionId` già presente (retry del
  /// watch prima del nostro ack, o consegna duplicata) viene sovrascritto:
  /// è comunque lo stesso payload, la copia più recente va bene.
  private static func copyToInbox(_ file: WCSessionFile) -> URL? {
    let sessionId = (file.metadata?["sessionId"] as? String) ?? UUID().uuidString
    let dir = inboxDirectoryURL()
    do {
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    } catch {
      os_log("watch-inbox: creazione directory fallita: %{public}@",
             log: watchSyncLog, type: .error, error.localizedDescription)
      return nil
    }
    let destURL = dir.appendingPathComponent("\(sessionId).json")
    do {
      if FileManager.default.fileExists(atPath: destURL.path) {
        try FileManager.default.removeItem(at: destURL)
      }
      try FileManager.default.copyItem(at: file.fileURL, to: destURL)
      return destURL
    } catch {
      os_log("watch-inbox: copia fallita per sessionId %{public}@: %{public}@",
             log: watchSyncLog, type: .error, sessionId, error.localizedDescription)
      return nil
    }
  }

  /// Drena l'inbox: consegna ogni file pendente a Dart, ack + cancella SOLO
  /// sulla reply String di successo (stessa semantica ack-after-persist di
  /// prima, invariata — vincolo 1, `docs/notes/fase1b-vincoli-da-review.md`).
  /// File non leggibili (o non UTF-8) vengono saltati senza essere
  /// cancellati: non è un crash né un errore fatale, ma non c'è nulla da
  /// recuperare riprovando qui nello stesso passaggio — restano per il
  /// prossimo drain, loggati per diagnosi.
  private func drainInbox() {
    guard let channel = watchChannel else { return }
    let dir = Self.inboxDirectoryURL()
    guard let files = try? FileManager.default.contentsOfDirectory(
      at: dir, includingPropertiesForKeys: nil) else { return }

    for url in files where url.pathExtension == "json" {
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
        // La reply del canale vale "persistito" (vincolo 1, docs/notes/
        // fase1b-vincoli-da-review.md): solo una String (l'id sessione
        // ritornato da SessionRepository.ingestWatchPayload) è un successo.
        // FlutterError / FlutterMethodNotImplemented / nil → non persistito,
        // nessun ack, nessuna cancellazione: il file resta in inbox e verrà
        // ritentato al prossimo drain (il watch, dal canto suo, ritenta
        // comunque il transferFile finché non riceve l'ack).
        guard let sessionId = result as? String else { return }
        try? FileManager.default.removeItem(at: url)
        self.sendAck(sessionId)
      }
    }
  }
}

// MARK: - WCSessionDelegate

extension AppDelegate: WCSessionDelegate {
  func session(
    _ session: WCSession,
    activationDidCompleteWith activationState: WCSessionActivationState,
    error: Error?
  ) {}

  // Required solo lato iOS (non su watchOS): l'utente può cambiare Watch
  // abbinato, quindi va gestita la disattivazione riattivando per il nuovo.
  func sessionDidBecomeInactive(_ session: WCSession) {}

  func sessionDidDeactivate(_ session: WCSession) {
    session.activate()
  }

  func session(_ session: WCSession, didReceive file: WCSessionFile) {
    // Copia sincrona in inbox PRIMA di ritornare da questo delegate — vedi
    // il commento in cima al file per il perché (temp file cancellato dal
    // sistema al return). Solo la consegna a Dart è async/main-thread.
    guard Self.copyToInbox(file) != nil else { return }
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

  /// Fallback cumulativo (review finale fase1b). `updateApplicationContext`
  /// sostituisce SEMPRE l'intero context precedente — non lo unisce
  /// (`WCSession.h`: "the most recent context replaces the outdated one").
  /// Scrivere solo `["ackSessionId": sessionId]` a ogni chiamata significava
  /// che un secondo ack, arrivato prima che il watch leggesse il primo,
  /// sovrascriveva quest'ultimo — quel sessionId non veniva più ackato fino
  /// a un'improbabile ri-consegna del watch. Per questo manteniamo un set
  /// cumulativo sotto `ackSessionIds`, unendo il nuovo id con quelli già
  /// presenti in `watchSession.applicationContext` — l'ultimo context che
  /// ABBIAMO inviato noi (non `receivedApplicationContext`, che è quello
  /// ricevuto dal watch): quello è il nostro "stato in volo" da cui
  /// ripartire per il merge.
  private func sendAckViaApplicationContext(_ sessionId: String) {
    guard let watchSession else { return }
    var pending = Set((watchSession.applicationContext["ackSessionIds"] as? [String]) ?? [])
    pending.insert(sessionId)
    do {
      try watchSession.updateApplicationContext(["ackSessionIds": Array(pending)])
    } catch {
      os_log("watch-sync: updateApplicationContext ack fallito per %{public}@: %{public}@",
             log: watchSyncLog, type: .error, sessionId, error.localizedDescription)
    }
  }
}
