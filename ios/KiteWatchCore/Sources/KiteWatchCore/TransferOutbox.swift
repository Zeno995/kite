import Foundation

/// Invia il file payload al counterpart (iPhone). Il completion implicito
/// (nessun callback qui: `transferFile` di WatchConnectivity è
/// fire-and-forget dal punto di vista di questo protocollo) riflette solo la
/// CONSEGNA/tentativo di invio, non l'ack — l'iPhone deve confermare
/// separatamente via `TransferOutbox.acknowledge`.
public protocol PayloadSending: AnyObject {
  func sendPayloadFile(_ url: URL, sessionId: String)
}

/// Outbox persistente su disco per i payload di sessione in attesa di ack
/// dall'iPhone. Logica pura testabile, nessun WatchConnectivity qui: il
/// conformante reale di `PayloadSending` vive nel target app
/// (`ios/KiteWatch/Transfer/TransferManager.swift`, `WCSession.transferFile`).
///
/// Contratto: un file scritto da `enqueue` resta nell'outbox finché non
/// arriva `acknowledge` con lo stesso id sessione — l'ack, per definizione,
/// significa "persistito lato Dart" (vincolo di review del piano), non
/// semplice consegna del file. `retryPending` è pensato per essere
/// richiamato a ogni cambio di activation/reachability della sessione
/// WatchConnectivity lato `TransferManager`.
///
/// Threading: chiamanti concorrenti sono attesi per costruzione — la
/// recovery post-crash gira sul thread di `init` di `AppModel`, mentre
/// `acknowledge`/`retryPending` arrivano dai delegate `WCSessionDelegate`
/// (coda di background dedicata di WatchConnectivity, documentata da Apple
/// come seriale ma comunque distinta dal chiamante di `enqueue`). Tutte le
/// operazioni su file di questa classe sono quindi serializzate su una coda
/// seriale privata (`queue.sync`): l'API pubblica resta sincrona, ma il
/// corpo di ogni metodo è mutuamente esclusivo rispetto agli altri.
public final class TransferOutbox {
  private let directory: URL
  private let sender: PayloadSending
  private let queue = DispatchQueue(label: "com.enzocorsiero.kite.TransferOutbox")

  /// Notificato con il numero di payload ancora in outbox dopo ogni
  /// enqueue/acknowledge (N166: il polso deve poter mostrare "N in attesa").
  /// Invocato FUORI da `queue.sync` — la coda seriale non è rientrante e il
  /// consumatore legge `pendingSessionIds`.
  public var onPendingChanged: ((Int) -> Void)?

  public init(directory: URL, sender: PayloadSending) {
    self.directory = directory
    self.sender = sender
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  /// Scrive `<directory>/<sessionId>.json` e tenta subito l'invio. Il file
  /// resta sul disco finché non arriva `acknowledge` per lo stesso id, anche
  /// se questo tentativo di invio fallisce o non arriva mai a destinazione
  /// (ci pensa `retryPending`, richiamato a ogni activation/reachability).
  public func enqueue(_ payload: WatchPayload) throws {
    try queue.sync {
      let url = fileURL(for: payload.summary.id)
      try payload.jsonData().write(to: url, options: .atomic)
      sender.sendPayloadFile(url, sessionId: payload.summary.id)
    }
    notifyPending()
  }

  /// Ack dall'iPhone (id sessione persistita lato Dart): elimina il file.
  /// Un id sconosciuto (già rimosso da un ack precedente, o mai esistito) è
  /// un no-op silenzioso, non un errore — l'iPhone può ri-notificare un ack
  /// già processato (es. dopo un retry di `updateApplicationContext`).
  public func acknowledge(sessionId: String) throws {
    try queue.sync {
      let url = fileURL(for: sessionId)
      guard FileManager.default.fileExists(atPath: url.path) else { return }
      try FileManager.default.removeItem(at: url)
    }
    notifyPending()
  }

  /// Richiamato a ogni activation/reachability: ritenta l'invio di ogni file
  /// ancora presente nell'outbox (cioè non ancora acknowledged).
  public func retryPending() {
    queue.sync {
      for sessionId in pendingSessionIdsLocked() {
        sender.sendPayloadFile(fileURL(for: sessionId), sessionId: sessionId)
      }
    }
  }

  public var pendingSessionIds: [String] {
    queue.sync { pendingSessionIdsLocked() }
  }

  /// Solo per uso interno da dentro `queue.sync` — niente locking proprio,
  /// per evitare il deadlock di un `queue.sync` annidato dentro `retryPending`
  /// (`DispatchQueue` seriali non sono rientranti).
  private func pendingSessionIdsLocked() -> [String] {
    let files = (try? FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: nil)) ?? []
    return files
      .filter { $0.pathExtension == "json" }
      .map { $0.deletingPathExtension().lastPathComponent }
  }

  private func fileURL(for sessionId: String) -> URL {
    directory.appendingPathComponent("\(sessionId).json")
  }

  private func notifyPending() {
    guard let onPendingChanged else { return }
    onPendingChanged(pendingSessionIds.count)
  }
}
