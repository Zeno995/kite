import Foundation
import Observation
import KiteWatchCore

/// Stato UI dell'app watch (contratto Task 7).
public enum SessionState: Equatable {
  case idle
  case recording
  case summary(WatchPayload)
}

/// Orchestratore UI: costruisce `SessionRecorder` con i provider reali
/// (`LocationProvider`/`MotionProvider`/`WorkoutController`, target
/// `ios/KiteWatch/Sensors`) e guida le tre viste (`StartView`/
/// `InSessionView`/`SummaryView`) tramite `state`.
///
/// Trasferimento verso l'iPhone (`TransferManager`, WatchConnectivity, target
/// `ios/KiteWatch/Transfer`) e recovery post-crash: Task 8.
@Observable
public final class AppModel {
  public private(set) var state: SessionState = .idle

  /// Ultimo tick live dal recorder (`onTick`): valori SI grezzi (m/s, metri,
  /// secondi). La conversione a nodi/km/mm:ss è responsabilità delle view
  /// (concern di presentazione, non di stato applicativo).
  public private(set) var speedMs: Double = 0
  public private(set) var distanceM: Double = 0
  public private(set) var elapsedS: Int = 0
  public private(set) var lastJump: Jump?

  private let locationProvider = LocationProvider()
  private let motionProvider = MotionProvider()
  private let workoutController = WorkoutController()
  private var recorder: SessionRecorder?
  private let transferManager: TransferManager

  /// Guardia sincrona anti doppio-tap: `state` passa a `.recording` solo
  /// *dopo* l'`await` dell'autorizzazione HealthKit dentro `start`, quindi
  /// un secondo tap rapido su "Start" vedrebbe ancora `state == .idle` e
  /// supererebbe la guard su `state`. Questo flag si alza sincronamente,
  /// prima del `Task`, e si abbassa non appena la sessione raggiunge
  /// `.recording` (o torna a `.idle` per un fallimento di avvio).
  private var isStarting = false

  /// Recovery post-crash (spec §4.1 "mai una sessione persa") gira qui,
  /// *prima* che qualunque sessione possa partire: alla creazione di
  /// `AppModel` scansiona `Documents` per file `session-*.jsonl` residui
  /// (il file della sessione corrente non esiste ancora a questo punto, cfr.
  /// nota Task 7 — store per-sessione creato solo in `beginSession`), quindi
  /// non c'è rischio di spazzare via una sessione in corso.
  public init() {
    transferManager = TransferManager(outboxDirectory: Self.outboxDirectoryURL())
    Self.recoverCrashedSessions(outbox: transferManager.outbox)
  }

  /// Avvia una sessione: richiede prima le autorizzazioni runtime necessarie
  /// (HealthKit workout + CoreLocation "when in use" — requisito vincolante
  /// differito dal Task 6), poi costruisce e avvia il `SessionRecorder`.
  ///
  /// Le richieste di autorizzazione sono no-op se già concesse/negate in
  /// precedenza (comportamento standard di sistema), quindi vengono ripetute
  /// a ogni `start` invece di tenere un flag "già richiesto": più semplice e
  /// innocuo.
  public func start(sport: Sport) {
    guard state == .idle, !isStarting else { return }
    isStarting = true
    Task { @MainActor in
      self.locationProvider.requestAuthorization()
      // Best-effort: se l'autorizzazione HealthKit fallisce o viene negata,
      // proviamo comunque ad avviare — `workout.begin(sport:)` propagherà
      // l'errore HealthKit standard, gestito sotto in `beginSession`.
      try? await self.workoutController.requestAuthorization()
      self.beginSession(sport: sport)
    }
  }

  private func beginSession(sport: Sport) {
    speedMs = 0
    distanceM = 0
    elapsedS = 0
    lastJump = nil

    // File per-sessione (UUID indipendente dall'id generato internamente da
    // `recorder.start`, non serve che combacino): niente path fisso, così
    // niente `clear()` distruttivo. Il file della sessione precedente resta
    // su disco — è la rete di sicurezza crash-safe e, dal Task 8 in poi, la
    // fonte per le sessioni non ancora trasferite (scansione delle
    // `session-*.jsonl` residue in Documents). Nessuna cancellazione qui.
    let store = CrashSafeStore(fileURL: Self.newStoreFileURL())

    let recorder = SessionRecorder(location: locationProvider, motion: motionProvider,
                                    workout: workoutController, store: store)
    recorder.onTick = { [weak self] speedMs, distanceM, elapsedS in
      DispatchQueue.main.async {
        self?.speedMs = speedMs
        self?.distanceM = distanceM
        self?.elapsedS = elapsedS
      }
    }
    recorder.onJump = { [weak self] jump in
      DispatchQueue.main.async {
        self?.lastJump = jump
      }
    }

    do {
      try recorder.start(sport: sport)
      self.recorder = recorder
      state = .recording
    } catch {
      // Placeholder pre-design: nessun canale di errore verso l'utente in
      // questo task. La sessione semplicemente non parte, si resta idle.
      self.recorder = nil
      state = .idle
    }
    isStarting = false
  }

  public func stop() {
    guard let recorder else { return }
    self.recorder = nil
    do {
      let payload = try recorder.stop()
      // Best-effort, come il resto della gestione errori di questo task
      // placeholder (nessun canale UI): un enqueue fallito qui non deve
      // impedire di mostrare comunque il summary all'utente. Il file di
      // store per-sessione resta comunque su disco come rete di sicurezza
      // (cfr. recovery in `init`), quindi non è una perdita silenziosa.
      try? transferManager.outbox.enqueue(payload)
      state = .summary(payload)
    } catch {
      // Flush finale fallito: nessun canale di errore in questo task
      // placeholder, torniamo a idle piuttosto che restare bloccati su
      // "recording" con un recorder ormai terminato.
      state = .idle
    }
  }

  /// Bottone "Fine" in SummaryView: torna a idle.
  public func finish() {
    state = .idle
  }

  /// Nome file univoco per sessione (`session-<UUID>.jsonl`): evita che due
  /// sessioni consecutive condividano — e quindi concatenino o si contendano
  /// — lo stesso file di backing di `CrashSafeStore`.
  private static func newStoreFileURL() -> URL {
    let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return dir.appendingPathComponent("session-\(UUID().uuidString).jsonl")
  }

  private static func outboxDirectoryURL() -> URL {
    let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return dir.appendingPathComponent("outbox", isDirectory: true)
  }

  /// Scansiona `Documents` per store `session-*.jsonl` residui da sessioni
  /// interrotte da crash (nessuna `stop()` mai arrivata, quindi mai messe in
  /// outbox). Solo i file con almeno un `.started` *e* almeno un campione
  /// (track/imu/jump) vengono ricostruiti ed enqueued: un file con solo
  /// `.started` non porta nulla di utile da trasferire, e viene lasciato sul
  /// disco invece di essere cancellato "a caso" (fuori scope per questo
  /// task — nessuna pulizia di file senza dati).
  private static func recoverCrashedSessions(outbox: TransferOutbox) {
    let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    guard let files = try? FileManager.default.contentsOfDirectory(
      at: dir, includingPropertiesForKeys: nil) else { return }

    for url in files where url.lastPathComponent.hasPrefix("session-") && url.pathExtension == "jsonl" {
      let events = CrashSafeStore.recover(fileURL: url)
      let hasStarted = events.contains {
        if case .started = $0 { return true }
        return false
      }
      let hasSample = events.contains {
        switch $0 {
        case .track, .imu, .jump: return true
        case .started: return false
        }
      }
      guard hasStarted, hasSample, let payload = PayloadAssembler.assemble(events: events) else { continue }

      // Best-effort come il resto della gestione errori di AppModel in
      // questo task: un enqueue/clear fallito qui non deve bloccare l'avvio
      // dell'app. Se `enqueue` fallisce, il file di store resta sul disco e
      // verrà ritentato al prossimo avvio (nessuna cancellazione senza
      // conferma dell'enqueue).
      guard (try? outbox.enqueue(payload)) != nil else { continue }
      try? CrashSafeStore(fileURL: url).clear()
    }
  }
}
