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
  /// Ultimo workout salvato su Salute da `finishWorkout` (letto/scritto solo
  /// sul main, N167): permette a `discardLastWorkout()` di eliminarlo se
  /// l'utente scarta la sessione appena vista in summary. `nil` se
  /// `finishWorkout` non ha ancora completato o non ha prodotto un
  /// `HKWorkout` (device locked al salvataggio, vedi sotto).
  private var lastFinishedWorkout: HKWorkout?
  /// N169: `begin` rifiutato finché il `finishWorkout` precedente non ha
  /// completato. Alzato dalla coda (arbitraria) del delegate HealthKit e letto
  /// da `begin` sul main: ogni accesso passa da `finishLock`, altrimenti la
  /// guardia potrebbe leggere un valore stantio proprio nella finestra di
  /// restart rapido che deve coprire.
  private let finishLock = NSLock()
  private var finishing = false
  /// Identifica il ciclo di chiusura in corso: il watchdog di un ciclo già
  /// concluso non deve abbassare il latch di quello successivo.
  private var finishGeneration = 0

  /// Oltre questo tempo una delle due completion HealthKit
  /// (`endCollection`/`finishWorkout`) è considerata persa e il latch viene
  /// liberato. Senza, una completion che non arriva mai lascerebbe `begin` a
  /// lanciare `BusyError` per tutta la vita del processo: l'utente non
  /// potrebbe più registrare fino al riavvio dell'app.
  private static let finishTimeout: TimeInterval = 30

  struct BusyError: LocalizedError {
    var errorDescription: String? { "Salvataggio della sessione precedente in corso" }
  }

  private var isFinishing: Bool {
    finishLock.lock(); defer { finishLock.unlock() }
    return finishing
  }

  /// Alza il latch e restituisce la generazione di questo ciclo di chiusura,
  /// armando il watchdog che lo libera se le completion non arrivano.
  private func beginFinishing() -> Int {
    finishLock.lock()
    finishing = true
    finishGeneration &+= 1
    let generation = finishGeneration
    finishLock.unlock()

    DispatchQueue.main.asyncAfter(deadline: .now() + Self.finishTimeout) { [weak self] in
      guard let self, self.endFinishing(generation: generation) else { return }
      workoutLog.error("chiusura HealthKit senza completion entro \(Int(Self.finishTimeout))s: latch rilasciato")
    }
    return generation
  }

  /// Abbassa il latch se questo è ancora il ciclo corrente. `true` se è stata
  /// questa chiamata ad abbassarlo (il watchdog lo usa per loggare solo quando
  /// è davvero intervenuto).
  @discardableResult
  private func endFinishing(generation: Int) -> Bool {
    finishLock.lock(); defer { finishLock.unlock() }
    guard finishing, generation == finishGeneration else { return false }
    finishing = false
    return true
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
  func requestAuthorization() async -> PermissionState {
    do {
      try await healthStore.requestAuthorization(toShare: Self.shareTypes, read: [])
    } catch {
      workoutLog.error("requestAuthorization fallita: \(error.localizedDescription, privacy: .public)")
      return .denied
    }
    // Share status del workout type: `.sharingDenied` = utente ha negato.
    switch healthStore.authorizationStatus(for: HKObjectType.workoutType()) {
    case .sharingAuthorized: return .authorized
    case .sharingDenied: return .denied
    case .notDetermined: return .notDetermined
    @unknown default: return .denied
    }
  }

  func begin(sport: Sport) throws {
    guard !isFinishing else { throw BusyError() }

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

  /// Elimina da Salute il workout appena salvato (N167, bottone "Scarta" in
  /// summary): no-op se `finishWorkout` non ha ancora completato o non ha
  /// prodotto un `HKWorkout`. Da chiamare sul main.
  func discardLastWorkout() {
    guard let w = lastFinishedWorkout else { return }
    lastFinishedWorkout = nil
    healthStore.delete(w) { ok, error in
      if let error {
        workoutLog.error("delete workout fallita: \(error.localizedDescription, privacy: .public)")
      }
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
    let generation = beginFinishing()
    builder.endCollection(withEnd: date) { [weak self] success, error in
      if let error {
        workoutLog.error("endCollection fallita: \(error.localizedDescription, privacy: .public)")
      } else if !success {
        workoutLog.error("endCollection non riuscita (success=false, nessun error)")
      }
      builder.finishWorkout { [weak self] workout, error in
        if let error {
          workoutLog.error("finishWorkout fallita: \(error.localizedDescription, privacy: .public)")
        } else if workout == nil {
          // Non un errore: per doc HealthKit succede quando il device è
          // locked al momento del salvataggio (HKWorkoutBuilder.h,
          // finishWorkoutWithCompletion:).
          workoutLog.info("finishWorkout completata senza HKWorkout (device locked al salvataggio)")
        }
        // Sul main (N167): `lastFinishedWorkout` è letto da `discardLastWorkout()`,
        // chiamata da `AppModel` sul main. Sovrascrive sempre, anche a `nil`,
        // così un workout senza `HKWorkout` non lascia appeso quello di una
        // sessione precedente già chiusa.
        DispatchQueue.main.async { self?.lastFinishedWorkout = workout }
        self?.endFinishing(generation: generation)
      }
    }
  }

  func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
    workoutLog.error("HKWorkoutSession fallita: \(error.localizedDescription, privacy: .public)")
    onFailure?(error)
  }
}
