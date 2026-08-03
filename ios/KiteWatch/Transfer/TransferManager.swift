import Foundation
import WatchConnectivity
import KiteWatchCore

/// Wrapper sottile su `WCSession`: nessuna logica di business qui (quella
/// vive in `TransferOutbox`, package, testabile in isolamento). Ack-after-
/// persist: l'iPhone conferma la persistenza lato Dart con un messaggio o un
/// application context contenente la chiave `ackSessionId`; solo allora
/// l'outbox rimuove il file (vincolo di review del piano).
///
/// API verificate su developer.apple.com (JSON statici, stesso approccio dei
/// task precedenti) prima di scrivere questo file: `transferFile(_:metadata:)`,
/// `WCSessionDelegate.session(_:activationDidCompleteWith:error:)` (unico
/// metodo REQUIRED su watchOS — `sessionDidBecomeInactive`/`sessionDidDeactivate`
/// sono required solo lato iOS), `sessionReachabilityDidChange(_:)`,
/// `session(_:didReceiveMessage:)`, `session(_:didReceiveApplicationContext:)`.
public final class TransferManager: NSObject, PayloadSending {
  /// Implicitly-unwrapped: `TransferOutbox.init` richiede un `PayloadSending`
  /// (qui `self`), quindi va costruito dopo `super.init()` — a quel punto
  /// tutte le altre stored property sono già assegnate e `self` è un
  /// riferimento valido. Pattern standard per questo genere di dipendenza
  /// circolare self→collaboratore→self.
  public private(set) var outbox: TransferOutbox!

  private let session: WCSession?

  public init(outboxDirectory: URL, session: WCSession? = WCSession.isSupported() ? .default : nil) {
    self.session = session
    super.init()
    self.outbox = TransferOutbox(directory: outboxDirectory, sender: self)
    self.session?.delegate = self
    self.session?.activate()
  }

  // MARK: - PayloadSending

  /// Invio in background, nessun requisito di reachability (a differenza di
  /// `sendMessage`): per questo `transferFile` è la scelta giusta per un
  /// payload di sessione che deve arrivare anche se il telefono non è
  /// raggiungibile in questo momento. Se la sessione non è ancora attivata,
  /// non tentiamo l'invio qui: il retry scatterà da
  /// `activationDidCompleteWith` non appena l'activation completa.
  public func sendPayloadFile(_ url: URL, sessionId: String) {
    guard let session, session.activationState == .activated else { return }
    _ = session.transferFile(url, metadata: ["sessionId": sessionId])
  }

  private func handleAck(_ payload: [String: Any]) {
    guard let sessionId = payload["ackSessionId"] as? String else { return }
    try? outbox.acknowledge(sessionId: sessionId)
  }
}

// MARK: - WCSessionDelegate

extension TransferManager: WCSessionDelegate {
  public func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                       error: Error?) {
    outbox.retryPending()
  }

  public func sessionReachabilityDidChange(_ session: WCSession) {
    outbox.retryPending()
  }

  public func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    handleAck(message)
  }

  public func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
    handleAck(applicationContext)
  }
}
