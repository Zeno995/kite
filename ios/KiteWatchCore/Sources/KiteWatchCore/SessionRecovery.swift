import Foundation

/// Esito della sweep su un singolo file di sessione.
public struct SweepOutcome: Equatable {
  public enum Result: Equatable {
    case enqueued(sessionId: String), skippedEmpty, skippedActive, enqueueFailed(String)
  }
  public let file: URL
  public let result: Result
  public init(file: URL, result: Result) { self.file = file; self.result = result }
}

/// Sweep post-crash estratta da AppModel (A29/N5).
///
/// Invariante sui nomi (l'altra metà vive in `AppModel`):
/// - `session-<UUID>.active` = sessione VIVA o interrotta da un crash;
/// - `session-<UUID>.jsonl` = sessione chiusa il cui `enqueue` è fallito,
///   sempre recuperabile perché nessuno la sta più scrivendo.
///
/// Un file `.active` è considerato la sessione viva se modificato negli ultimi
/// `activeGraceS` secondi: in quel caso non viene toccato. La grazia è la
/// seconda rete di sicurezza; la prima è `AppModel`, che non fa partire nessuna
/// sessione finché la sweep non ha finito (`start` attende `recoveryTask`).
public enum SessionRecovery {
  public static let activeExtension = "active"
  public static let pendingExtension = "jsonl"
  public static let activeGraceS: TimeInterval = 10

  public static func sweep(directory: URL, outbox: TransferOutbox, now: Date = Date()) -> [SweepOutcome] {
    // Enumerazione per nome, non per URL: `contentsOfDirectory(at:)`
    // restituisce path risolti (`/private/var/...` dove il chiamante aveva
    // `/var/...`), e gli URL negli esiti devono restare confrontabili con
    // quelli che il chiamante conosce.
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return [] }
    var outcomes: [SweepOutcome] = []
    for url in names.sorted().map({ directory.appendingPathComponent($0) })
    where url.lastPathComponent.hasPrefix("session-")
      && [activeExtension, pendingExtension].contains(url.pathExtension) {
      if url.pathExtension == activeExtension {
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        if now.timeIntervalSince(modified) < activeGraceS {
          outcomes.append(SweepOutcome(file: url, result: .skippedActive)); continue
        }
      }
      let events = CrashSafeStore.recover(fileURL: url)
      let hasStarted = events.contains { if case .started = $0 { return true }; return false }
      let hasSample = events.contains { if case .started = $0 { return false }; return true }
      // Un file con solo `.started` non porta nulla da trasferire: resta sul
      // disco invece di essere cancellato "a caso" (nessuna pulizia di file
      // senza dati qui).
      guard hasStarted, hasSample, let payload = PayloadAssembler.assemble(events: events) else {
        outcomes.append(SweepOutcome(file: url, result: .skippedEmpty)); continue
      }
      do {
        try outbox.enqueue(payload)
        // Solo dopo un enqueue riuscito: l'outbox ha ora la copia durevole.
        try CrashSafeStore(fileURL: url).clear()
        outcomes.append(SweepOutcome(file: url, result: .enqueued(sessionId: payload.summary.id)))
      } catch {
        // Il file resta sul disco: sarà ritentato alla prossima sweep.
        outcomes.append(SweepOutcome(file: url, result: .enqueueFailed(error.localizedDescription)))
      }
    }
    return outcomes
  }
}
