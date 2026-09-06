import Foundation
import WatchConnectivity
import KiteWatchCore
import os.log

private let transferLog = Logger(subsystem: "com.enzocorsiero.kite.watch", category: "Transfer")

/// Wrapper sottile su `WCSession`: nessuna logica di business qui (quella
/// vive in `TransferOutbox`, package, testabile in isolamento). Ack-after-
/// persist: l'iPhone conferma la persistenza lato Dart con un messaggio o un
/// application context contenente la chiave `ackSessionId` (fast path) o
/// `ackSessionIds` (fallback cumulativo, review finale fase1b — vedi
/// `handleAck`); solo allora l'outbox rimuove il file (vincolo di review del
/// piano).
///
/// API verificate su developer.apple.com (JSON statici, stesso approccio dei
/// task precedenti) prima di scrivere questo file: `transferFile(_:metadata:)`,
/// `WCSessionDelegate.session(_:activationDidCompleteWith:error:)` (unico
/// metodo REQUIRED su watchOS — `sessionDidBecomeInactive`/`sessionDidDeactivate`
/// sono required solo lato iOS), `sessionReachabilityDidChange(_:)`,
/// `session(_:didReceiveMessage:)`, `session(_:didReceiveApplicationContext:)`.
/// Aggiunte per la review finale fase1b (verificate sugli header SDK
/// locali, `WCSession.h`, `xcrun --sdk watchsimulator --show-sdk-path`):
/// `outstandingFileTransfers: [WCSessionFileTransfer]` (ognuno con
/// `.file: WCSessionFile`, a sua volta con `.metadata: [String: Any]?`) e
/// `receivedApplicationContext: [String: Any]`.
public final class TransferManager: NSObject, PayloadSending {
  /// Implicitly-unwrapped: `TransferOutbox.init` richiede un `PayloadSending`
  /// (qui `self`), quindi va costruito dopo `super.init()` — a quel punto
  /// tutte le altre stored property sono già assegnate e `self` è un
  /// riferimento valido. Pattern standard per questo genere di dipendenza
  /// circolare self→collaboratore→self.
  public private(set) var outbox: TransferOutbox!

  private let session: WCSession?

  /// N166: stato consegnabile alla UI (pendenti + raggiungibilità iPhone).
  public var onStateChange: ((_ pending: Int, _ reachable: Bool) -> Void)?

  public init(outboxDirectory: URL, session: WCSession? = WCSession.isSupported() ? .default : nil) {
    self.session = session
    super.init()
    self.outbox = TransferOutbox(directory: outboxDirectory, sender: self)
    self.outbox.onPendingChanged = { [weak self] _ in self?.publishState() }
    self.session?.delegate = self
    self.session?.activate()
    publishState()
  }

  private func publishState() {
    onStateChange?(outbox.pendingSessionIds.count, session?.isReachable ?? false)
  }

  // MARK: - PayloadSending

  /// Invio in background, nessun requisito di reachability (a differenza di
  /// `sendMessage`): per questo `transferFile` è la scelta giusta per un
  /// payload di sessione che deve arrivare anche se il telefono non è
  /// raggiungibile in questo momento. Se la sessione non è ancora attivata,
  /// non tentiamo l'invio qui: il retry scatterà da
  /// `activationDidCompleteWith` non appena l'activation completa.
  ///
  /// Dedup: `retryPending()` può essere richiamato più volte a ridosso
  /// (cambio di activation E di reachability quasi simultanei) prima che un
  /// transfer precedente per la stessa sessione sia completato — senza
  /// controllo partirebbero due `transferFile` concorrenti per lo stesso
  /// payload. `session.outstandingFileTransfers` elenca i transfer ancora in
  /// volo (non cancellati/falliti/ricevuti): se uno di questi ha già i
  /// metadata con lo stesso `sessionId`, saltiamo — WatchConnectivity sta
  /// già consegnando quel file.
  public func sendPayloadFile(_ url: URL, sessionId: String) {
    guard let session, session.activationState == .activated else {
      transferLog.info("invio rimandato (WCSession non attivata): \(sessionId, privacy: .public)")
      return
    }
    let alreadyInFlight = session.outstandingFileTransfers.contains {
      ($0.file.metadata?["sessionId"] as? String) == sessionId
    }
    guard !alreadyInFlight else {
      transferLog.info("invio saltato (già in volo): \(sessionId, privacy: .public)")
      return
    }
    transferLog.info("transferFile avviato: \(sessionId, privacy: .public)")
    _ = session.transferFile(url, metadata: ["sessionId": sessionId])
  }

  /// Gestisce entrambe le forme di ack usate dal lato iOS
  /// (`ios/Runner/AppDelegate.swift`): `ackSessionId` (String), il fast path
  /// via `sendMessage` quando l'iPhone è reachable; `ackSessionIds`
  /// ([String]), il fallback cumulativo via `updateApplicationContext`
  /// (l'ultimo valore sostituisce sempre il precedente lato WatchConnectivity,
  /// quindi l'iPhone accumula lì tutti gli ack non ancora confermati
  /// consegnati). Entrambe le chiavi possono comparire in un payload da
  /// `didReceiveMessage` o `didReceiveApplicationContext` indistintamente:
  /// nessun motivo di legare una chiave a un solo canale di ricezione.
  private func handleAck(_ payload: [String: Any]) {
    var ids: [String] = []
    if let sessionId = payload["ackSessionId"] as? String { ids.append(sessionId) }
    if let sessionIds = payload["ackSessionIds"] as? [String] { ids.append(contentsOf: sessionIds) }
    for sessionId in ids {
      do {
        try outbox.acknowledge(sessionId: sessionId)
        transferLog.info("ack ricevuto: \(sessionId, privacy: .public)")
      } catch {
        transferLog.error("ack fallito per \(sessionId, privacy: .public): \(error.localizedDescription, privacy: .public)")
      }
    }
  }
}

// MARK: - WCSessionDelegate

extension TransferManager: WCSessionDelegate {
  public func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                       error: Error?) {
    // `session.receivedApplicationContext` è l'ultimo application context
    // ricevuto dal counterpart, disponibile subito dopo l'activation anche
    // se `didReceiveApplicationContext` non è mai stato chiamato in questa
    // run del processo (es. contesto consegnato mentre l'app watch non era
    // in esecuzione). Processarlo qui PRIMA di `retryPending()` evita di
    // ritentare l'invio di sessioni già ackate ma il cui ack non era ancora
    // stato visto da questo processo.
    if let error {
      transferLog.error("activation fallita: \(error.localizedDescription, privacy: .public)")
    }
    handleAck(session.receivedApplicationContext)
    outbox.retryPending()
    publishState()
  }

  public func sessionReachabilityDidChange(_ session: WCSession) {
    transferLog.info("reachability: \(session.isReachable, privacy: .public)")
    outbox.retryPending()
    publishState()
  }

  public func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    handleAck(message)
    publishState()
  }

  public func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
    handleAck(applicationContext)
    publishState()
  }
}
