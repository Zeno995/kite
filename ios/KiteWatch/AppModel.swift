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
/// Nessuna logica di trasferimento (WatchConnectivity) qui: fuori contratto,
/// arriva col Task 8.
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

  /// Guardia sincrona anti doppio-tap: `state` passa a `.recording` solo
  /// *dopo* l'`await` dell'autorizzazione HealthKit dentro `start`, quindi
  /// un secondo tap rapido su "Start" vedrebbe ancora `state == .idle` e
  /// supererebbe la guard su `state`. Questo flag si alza sincronamente,
  /// prima del `Task`, e si abbassa non appena la sessione raggiunge
  /// `.recording` (o torna a `.idle` per un fallimento di avvio).
  private var isStarting = false

  public init() {}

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
}
