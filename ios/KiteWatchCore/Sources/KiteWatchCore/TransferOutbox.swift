import Foundation
import os.log

/// Log strutturato dell'outbox (convenzione epic: ogni catch logga con
/// `Logger`/os.log, mai `NSLog`, mai un errore inghiottito in silenzio).
private let outboxLog = Logger(subsystem: "com.enzocorsiero.kite.watch", category: "TransferOutbox")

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

  /// Esito dell'ultimo tentativo di consegna per sessione (N160/N161).
  /// Accesso solo da dentro `queue.sync`, come i file.
  private var states: [String: TransferState] = [:]

  private var stateURL: URL { directory.appendingPathComponent("transfer-state.state") }

  /// Notificato con il numero di payload ancora in outbox dopo ogni
  /// enqueue/acknowledge (N166: il polso deve poter mostrare "N in attesa").
  /// Invocato FUORI da `queue.sync` — la coda seriale non è rientrante e il
  /// consumatore legge `pendingSessionIds`.
  public var onPendingChanged: ((Int) -> Void)?

  public init(directory: URL, sender: PayloadSending) {
    self.directory = directory
    self.sender = sender
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    states = Self.loadStates(from: directory.appendingPathComponent("transfer-state.state"))
  }

  /// Scrive `<directory>/<sessionId>.json` e tenta subito l'invio. Il file
  /// resta sul disco finché non arriva `acknowledge` per lo stesso id, anche
  /// se questo tentativo di invio fallisce o non arriva mai a destinazione
  /// (ci pensa `retryPending`, richiamato a ogni activation/reachability).
  public func enqueue(_ payload: WatchPayload) throws {
    try queue.sync {
      let id = payload.summary.id
      let url = fileURL(for: id)
      try payload.jsonData().write(to: url, options: .atomic)
      // Questo invio È un tentativo: registrarlo evita che il primo cambio di
      // reachability, un secondo dopo, faccia ripartire lo stesso payload.
      states[id] = TransferState(deliveredAt: nil, failures: 0, lastAttemptAt: Date())
      saveStatesLocked()
      sender.sendPayloadFile(url, sessionId: id)
    }
    notifyPending()
  }

  /// Ack dall'iPhone (id sessione persistita lato Dart): elimina il file.
  /// Un id sconosciuto (già rimosso da un ack precedente, o mai esistito) è
  /// un no-op silenzioso, non un errore — l'iPhone può ri-notificare un ack
  /// già processato (es. dopo un retry di `updateApplicationContext`).
  public func acknowledge(sessionId: String) throws {
    try queue.sync {
      states.removeValue(forKey: sessionId)
      saveStatesLocked()
      let url = fileURL(for: sessionId)
      guard FileManager.default.fileExists(atPath: url.path) else { return }
      try FileManager.default.removeItem(at: url)
    }
    notifyPending()
  }

  /// Richiamato a ogni activation/reachability: ritenta l'invio dei file
  /// ancora presenti nell'outbox (cioè non ancora acknowledged) per i quali
  /// la policy considera dovuto un nuovo tentativo (N160/N161) — un payload
  /// appena consegnato o appena tentato non riparte.
  public func retryPending(now: Date = Date()) {
    queue.sync {
      for sessionId in pendingSessionIdsLocked() {
        guard TransferRetryPolicy.shouldSend(states[sessionId], now: now) else { continue }
        var state = states[sessionId] ?? TransferState()
        state.lastAttemptAt = now
        states[sessionId] = state
        saveStatesLocked()
        sender.sendPayloadFile(fileURL(for: sessionId), sessionId: sessionId)
      }
    }
  }

  /// WatchConnectivity ha consegnato il file all'iPhone: manca solo l'ack
  /// Dart, che può arrivare ore dopo (all'apertura dell'app).
  public func markDelivered(sessionId: String, now: Date = Date()) {
    queue.sync {
      var state = states[sessionId] ?? TransferState()
      state.deliveredAt = now
      state.failures = 0
      state.lastAttemptAt = now
      states[sessionId] = state
      saveStatesLocked()
    }
  }

  /// Il transfer è fallito (telefono fuori range, file rimosso, ...): il
  /// prossimo tentativo aspetta il backoff corrispondente ai fallimenti.
  public func markFailed(sessionId: String, now: Date = Date()) {
    queue.sync {
      var state = states[sessionId] ?? TransferState()
      state.deliveredAt = nil
      state.failures += 1
      state.lastAttemptAt = now
      states[sessionId] = state
      saveStatesLocked()
    }
  }

  public func state(for sessionId: String) -> TransferState? {
    queue.sync { states[sessionId] }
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

  /// Solo per uso interno da dentro `queue.sync`.
  private func saveStatesLocked() {
    do {
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      try encoder.encode(states).write(to: stateURL, options: .atomic)
    } catch {
      // Stato di sola ottimizzazione: perderlo significa al più una
      // ritrasmissione in più, mai una sessione persa. Nessun throw, ma la
      // perdita resta diagnosticabile.
      outboxLog.error(
        "salvataggio stato transfer fallito (\(self.states.count, privacy: .public) sessioni): \(String(describing: error), privacy: .public)")
    }
  }

  /// Ricarica lo stato di consegna dal disco. Ripartire da stato vuoto è
  /// sempre sicuro (al più una ritrasmissione in più), ma NON è silenzioso:
  /// perdere failures/deliveredAt/lastAttemptAt di ogni sessione in coda per
  /// un file troncato o corrotto deve lasciare traccia diagnostica.
  private static func loadStates(from url: URL) -> [String: TransferState] {
    let data: Data
    do {
      data = try Data(contentsOf: url)
    } catch {
      // File assente = prima esecuzione o outbox appena svuotata: condizione
      // normale, non un errore. Qualunque altro fallimento di lettura sì.
      if FileManager.default.fileExists(atPath: url.path) {
        outboxLog.error(
          "lettura stato transfer fallita, riparto da stato vuoto: \(String(describing: error), privacy: .public)")
      } else {
        outboxLog.debug("nessuno stato transfer da caricare (prima esecuzione)")
      }
      return [:]
    }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    do {
      return try decoder.decode([String: TransferState].self, from: data)
    } catch {
      outboxLog.error(
        "stato transfer corrotto (\(data.count, privacy: .public) byte), riparto da stato vuoto: \(String(describing: error), privacy: .public)")
      return [:]
    }
  }

  private func notifyPending() {
    guard let onPendingChanged else { return }
    onPendingChanged(pendingSessionIds.count)
  }
}
