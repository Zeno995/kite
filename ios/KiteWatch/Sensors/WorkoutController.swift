import HealthKit
import KiteWatchCore

/// Wrapper sottile su HKWorkoutSession + HKLiveWorkoutBuilder (contratto Task 6).
///
/// activityType: `.surfingSports`, non `.sailing` — la doc HealthKit la
/// definisce esplicitamente come "a variety of surf sports, including
/// surfing, kite surfing, and wind surfing", il che copre entrambi gli Sport
/// dell'app (.kite, .wing) meglio di `.sailing` (barca a vela, non pertinente).
/// locationType: `.outdoor` (sessioni sempre all'aperto, mare/lago).
///
/// Chiusura guidata dal delegate (pattern canonico Apple): `end()` si limita
/// a chiamare `session.end()`. È `workoutSession(_:didChangeTo:from:date:)`
/// che, al raggiungimento dello stato terminale `.ended`, avvia
/// `builder.endCollection(withEnd:)` e — nel suo completion —
/// `builder.finishWorkout(completion:)`. Chiamare `endCollection`/
/// `finishWorkout` subito dopo `session.end()` senza attendere `.ended`
/// rischia una persistenza silenziosamente fallita su Salute, perché la
/// sessione non ha ancora finalizzato la propria transizione di stato.
final class WorkoutController: NSObject, WorkoutControlling, HKWorkoutSessionDelegate {
  private let healthStore = HKHealthStore()
  private var session: HKWorkoutSession?
  private var builder: HKLiveWorkoutBuilder?

  /// Share types richiesti per salvare la sessione: il workout stesso più le
  /// quantity type che la raccolta automatica di `HKLiveWorkoutDataSource`
  /// tenta di scrivere sul builder per un'attività `.surfingSports`
  /// (frequenza cardiaca, energia attiva). Nessun read type: l'app non
  /// consuma ancora dati Salute (requisito vincolante differito dal Task 6:
  /// richiesta autorizzazioni prima di avviare una sessione).
  private static let shareTypes: Set<HKSampleType> = [
    HKObjectType.workoutType(),
    HKQuantityType(.heartRate),
    HKQuantityType(.activeEnergyBurned),
  ]

  /// Da chiamare (da `AppModel`) prima di `begin(sport:)`. `WorkoutControlling`
  /// (protocollo del package `KiteWatchCore`) resta invariato: questo è un
  /// metodo aggiuntivo sul tipo concreto, non nel protocollo.
  func requestAuthorization() async throws {
    try await healthStore.requestAuthorization(toShare: Self.shareTypes, read: [])
  }

  func begin(sport: Sport) throws {
    let config = HKWorkoutConfiguration()
    config.activityType = .surfingSports
    config.locationType = .outdoor

    let session = try HKWorkoutSession(healthStore: healthStore, configuration: config)
    let builder = session.associatedWorkoutBuilder()
    builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: config)
    session.delegate = self

    self.session = session
    self.builder = builder

    let startDate = Date()
    session.startActivity(with: startDate)
    builder.beginCollection(withStart: startDate) { _, _ in }
  }

  func end() {
    session?.end()
  }

  // MARK: - HKWorkoutSessionDelegate

  func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                       from fromState: HKWorkoutSessionState, date: Date) {
    guard toState == .ended else { return }
    builder?.endCollection(withEnd: date) { [weak self] _, _ in
      self?.builder?.finishWorkout { _, _ in }
    }
  }

  func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
    // Thin wrapper: errore ignorato deliberatamente per ora (nessun canale
    // per superficiarlo — minor già ledgerato nel report del Task 6).
  }
}
