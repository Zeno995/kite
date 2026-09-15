import Foundation

/// Esito della sweep su un singolo file di sessione.
public struct SweepOutcome: Equatable {
  public enum Result: Equatable {
    /// Payload consegnato all'outbox e file di sessione rimosso.
    case enqueued(sessionId: String)
    /// Nessun campione oltre a `.started`: niente da trasferire, file lasciato.
    case skippedEmpty
    /// `.active` non di competenza della sweep: la recovery HealthKit non ha
    /// ancora deciso, oppure il file è quello adottato dalla sessione ripresa.
    case skippedActive
    /// `outbox.enqueue` fallito: il payload NON è nell'outbox, il file resta
    /// integro sul disco e la prossima sweep ritenta.
    case enqueueFailed(String)
    /// Enqueue riuscito (payload al sicuro nell'outbox) ma il file di sessione
    /// non si è potuto rimuovere. Esito distinto da `.enqueueFailed`: la
    /// diagnosi è opposta e la sessione è già stata consegnata.
    case clearFailed(sessionId: String, String)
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
/// A29 — chi possiede i `.active` non è deciso dall'orologio ma dalla recovery
/// HealthKit (N151). Finché quella non ha risposto la sweep non tocca NESSUN
/// `.active` (`ActiveOwnership.undecided`); quando ha risposto
/// (`.decided(resumed:)`) è intoccabile solo il file che la sessione ripresa ha
/// adottato, e tutti gli altri `.active` sono orfani di un crash, da recuperare
/// subito. Una finestra temporale sull'mtime non basterebbe in nessuna delle
/// due direzioni: cancellerebbe il file sotto un recorder appena montato se il
/// crash è vecchio, e rinuncerebbe a recuperare un orfano se è recente.
public enum SessionRecovery {
  public static let activeExtension = "active"
  public static let pendingExtension = "jsonl"

  /// Stato della decisione di recovery HealthKit al momento della sweep.
  public enum ActiveOwnership: Equatable {
    /// Nessuna risposta ancora: ogni `.active` può essere quello che la
    /// ripresa sta per adottare → non si tocca.
    case undecided
    /// Risposta arrivata: `resumed` è il file montato su un recorder vivo
    /// (`nil` se non c'era nulla da riprendere); ogni altro `.active` è un
    /// orfano recuperabile.
    case decided(resumed: URL?)
  }

  public static func sweep(directory: URL, outbox: TransferOutbox,
                           activeOwnership: ActiveOwnership = .undecided) -> [SweepOutcome] {
    // Enumerazione per nome, non per URL: `contentsOfDirectory(at:)`
    // restituisce path risolti (`/private/var/...` dove il chiamante aveva
    // `/var/...`), e gli URL negli esiti devono restare confrontabili con
    // quelli che il chiamante conosce.
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return [] }
    var outcomes: [SweepOutcome] = []
    for url in names.sorted().map({ directory.appendingPathComponent($0) })
    where url.lastPathComponent.hasPrefix("session-")
      && [activeExtension, pendingExtension].contains(url.pathExtension) {
      if url.pathExtension == activeExtension, isOwnedByRecovery(url, activeOwnership) {
        outcomes.append(SweepOutcome(file: url, result: .skippedActive)); continue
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
      } catch {
        // Il payload non è nell'outbox: il file resta integro, si ritenta.
        outcomes.append(SweepOutcome(file: url, result: .enqueueFailed(error.localizedDescription)))
        continue
      }
      // Da qui in poi la sessione È consegnata: qualunque errore di pulizia è
      // un problema diverso dall'enqueue e non deve mai far ri-accodare la
      // stessa sessione alla prossima sweep.
      do {
        try CrashSafeStore(fileURL: url).clear()
        outcomes.append(SweepOutcome(file: url, result: .enqueued(sessionId: payload.summary.id)))
      } catch {
        // Ripiego: azzerare il contenuto. Un file vuoto viene classificato
        // `.skippedEmpty` dalla sweep successiva, quindi la sessione — che
        // l'iPhone può aver già acknowledged — non viene ri-trasferita
        // all'infinito. L'esito resta `.clearFailed` anche quando il ripiego
        // riesce: il file non si è potuto rimuovere e il log deve dirlo.
        truncate(url)
        outcomes.append(SweepOutcome(
          file: url, result: .clearFailed(sessionId: payload.summary.id, error.localizedDescription)))
      }
    }
    return outcomes
  }

  /// Un `.active` è della recovery finché questa non ha deciso, e poi solo se
  /// è il file che ha adottato. Confronto per nome: gli URL possono differire
  /// nella forma del path (`/var` vs `/private/var`) pur essendo lo stesso
  /// file, e i nomi in questa directory sono UUID univoci.
  private static func isOwnedByRecovery(_ url: URL, _ ownership: ActiveOwnership) -> Bool {
    switch ownership {
    case .undecided: return true
    case .decided(let resumed): return resumed?.lastPathComponent == url.lastPathComponent
    }
  }

  /// Azzeramento best-effort del file già consegnato quando `removeItem` non
  /// riesce: dipende dai permessi sul FILE, non sulla directory, quindi copre
  /// il caso opposto. Se fallisce anche questo non c'è altro da fare qui —
  /// l'esito `.clearFailed` è comunque riportato al chiamante, che lo logga.
  private static func truncate(_ url: URL) {
    guard let handle = try? FileHandle(forWritingTo: url) else { return }
    defer { try? handle.close() }
    try? handle.truncate(atOffset: 0)
  }
}

/// Cancello fra la decisione della recovery HealthKit (N151) e la sweep (A29):
/// un solo punto di sincronizzazione, senza finestre temporali.
///
/// `AppModel` chiama `decide(resumed:)` quando `recoverActiveWorkoutSession` ha
/// risposto e l'eventuale ripresa ha montato il suo store; la sweep attende
/// `ownership(timeoutS:)` prima di guardare i `.active`.
public actor RecoveryGate {
  private var decision: SessionRecovery.ActiveOwnership?

  public init() {}

  /// Idempotente: vince la prima decisione (la recovery è una sola per
  /// processo, ma i chiamanti sono due — `init` e `WKApplicationDelegate`).
  public func decide(resumed: URL?) {
    guard decision == nil else { return }
    decision = .decided(resumed: resumed)
  }

  /// Attende la decisione al massimo `timeoutS`. Scaduto il tempo si procede
  /// con `.undecided` invece di restare appesi: HealthKit potrebbe non
  /// richiamare mai, e a valle di questa attesa c'è anche `start()`, che non
  /// deve poter bloccarsi per sempre. Nessun `.active` viene toccato in quel
  /// caso: si riproverà al prossimo avvio.
  public func ownership(timeoutS: TimeInterval, pollS: TimeInterval = 0.05) async -> SessionRecovery.ActiveOwnership {
    let deadline = Date().addingTimeInterval(timeoutS)
    while decision == nil, Date() < deadline {
      // `Task.sleep` sospende l'actor: `decide` può entrare durante l'attesa.
      try? await Task.sleep(nanoseconds: UInt64(max(pollS, 0.001) * 1_000_000_000))
    }
    return decision ?? .undecided
  }
}
