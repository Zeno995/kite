import Flutter
import UIKit
import WatchConnectivity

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
///   `session(_:didReceive:)` con `WCSessionFile.fileURL`/`.metadata`
///   (`WCSession.h`, `WCSessionFile.h`).
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// Canale app-level verso Dart per il payload sessione dal watch. Creato
  /// solo quando l'engine implicito è pronto (vedi sopra): finché è `nil`,
  /// un file eventualmente già arrivato da `WCSession` non viene ackato e
  /// resta in coda sul watch, che lo ritrasmetterà (nessuna perdita).
  private var watchChannel: FlutterMethodChannel?

  /// `nil` sui dispositivi senza capability di pairing col Watch (es.
  /// iPad): nessuna sessione, nessun crash.
  private let watchSession: WCSession? = WCSession.isSupported() ? .default : nil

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
    // File non leggibile (o non UTF-8): nessun crash, nessun ack — il file
    // resta sul watch e verrà ritrasmesso. Non è recuperabile riprovando
    // qui, ma non è nemmeno un errore fatale per l'app.
    guard let data = try? Data(contentsOf: file.fileURL),
      let json = String(data: data, encoding: .utf8)
    else { return }

    DispatchQueue.main.async { [weak self] in
      guard let self, let channel = self.watchChannel else { return }
      channel.invokeMethod("sessionPayload", arguments: json) { [weak self] result in
        // La reply del canale vale "persistito" (vincolo 1, docs/notes/
        // fase1b-vincoli-da-review.md): solo una String (l'id sessione
        // ritornato da SessionRepository.ingestWatchPayload) è un successo.
        // FlutterError / FlutterMethodNotImplemented / nil → non persistito,
        // nessun ack, il watch ritenterà il transferFile.
        guard let sessionId = result as? String else { return }
        self?.sendAck(sessionId)
      }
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
        errorHandler: { [weak self] _ in
          self?.sendAckViaApplicationContext(sessionId)
        })
    } else {
      sendAckViaApplicationContext(sessionId)
    }
  }

  private func sendAckViaApplicationContext(_ sessionId: String) {
    try? watchSession?.updateApplicationContext(["ackSessionId": sessionId])
  }
}
