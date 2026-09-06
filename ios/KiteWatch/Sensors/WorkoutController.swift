import HealthKit
import KiteWatchCore
import os.log

private let workoutLog = Logger(subsystem: "com.enzocorsiero.kite.watch", category: "WorkoutController")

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
  /// A6: canale verso `SessionRecorder` per una sessione che muore da sola
  /// (`didFailWithError`), prima ignorata in silenzio.
  var onFailure: ((Error) -> Void)?
  private let healthStore = HKHealthStore()
  private var session: HKWorkoutSession?
  private var builder: HKLiveWorkoutBuilder?
  /// N169: `begin` rifiutato finché il `finishWorkout` precedente non ha completato.
  private var finishing = false

  struct BusyError: LocalizedError {
    var errorDescription: String? { "Salvataggio della sessione precedente in corso" }
  }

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
    guard !finishing else { throw BusyError() }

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
    // Logging non-behavior-change (review finale fase1b, Fix 7): prima gli
    // errori HealthKit venivano scartati in silenzio (`_, _ in`), ora sono
    // solo loggati con os_log/Logger — nessuna gestione UI aggiunta (fuori
    // scope, cfr. nota già ledgerata nel report del Task 6).
    builder.beginCollection(withStart: startDate) { success, error in
      if let error {
        workoutLog.error("beginCollection fallita: \(error.localizedDescription, privacy: .public)")
      } else if !success {
        workoutLog.error("beginCollection non riuscita (success=false, nessun error)")
      }
    }
  }

  func end() {
    session?.end()
  }

  /// N151: riaggancia la sessione consegnata da `recoverActiveSession`.
  func resume(recovered: Any) {
    guard let session = recovered as? HKWorkoutSession else {
      workoutLog.error("resume ignorata: l'oggetto recuperato non è una HKWorkoutSession")
      return
    }
    session.delegate = self
    let builder = session.associatedWorkoutBuilder()
    if builder.dataSource == nil {
      builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore,
                                                   workoutConfiguration: session.workoutConfiguration)
    }
    self.session = session
    self.builder = builder
  }

  /// Chiede al sistema una HKWorkoutSession rimasta attiva dopo un crash.
  /// `nil` se non ce n'è (caso normale ad ogni avvio pulito).
  func recoverActiveSession(completion: @escaping (HKWorkoutSession?) -> Void) {
    healthStore.recoverActiveWorkoutSession { session, error in
      if let error {
        workoutLog.error("recoverActiveWorkoutSession fallita: \(error.localizedDescription, privacy: .public)")
      }
      completion(session)
    }
  }

  /// Chiude in modo pulito una sessione recuperata che non possiamo riprendere.
  func discardRecovered(_ session: HKWorkoutSession) {
    session.delegate = self
    self.session = session
    self.builder = session.associatedWorkoutBuilder()
    session.end()
  }

  // MARK: - HKWorkoutSessionDelegate

  func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                       from fromState: HKWorkoutSessionState, date: Date) {
    guard toState == .ended else { return }
    // N169: catturare il builder di QUESTA sessione, non `self.builder`
    // dentro il completion (che una `begin` rapida può aver già sostituito).
    guard let builder = self.builder, workoutSession === self.session else { return }
    finishing = true
    builder.endCollection(withEnd: date) { [weak self] success, error in
      if let error {
        workoutLog.error("endCollection fallita: \(error.localizedDescription, privacy: .public)")
      } else if !success {
        workoutLog.error("endCollection non riuscita (success=false, nessun error)")
      }
      builder.finishWorkout { workout, error in
        if let error {
          workoutLog.error("finishWorkout fallita: \(error.localizedDescription, privacy: .public)")
        } else if workout == nil {
          // Non un errore: per doc HealthKit succede quando il device è
          // locked al momento del salvataggio (HKWorkoutBuilder.h,
          // finishWorkoutWithCompletion:).
          workoutLog.info("finishWorkout completata senza HKWorkout (device locked al salvataggio)")
        }
        DispatchQueue.main.async { self?.finishing = false }
      }
    }
  }

  func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
    workoutLog.error("HKWorkoutSession fallita: \(error.localizedDescription, privacy: .public)")
    onFailure?(error)
  }
}
