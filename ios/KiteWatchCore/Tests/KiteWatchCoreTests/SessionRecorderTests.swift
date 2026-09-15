import XCTest
@testable import KiteWatchCore

// MARK: - Fake providers (in-file, niente CoreLocation/CoreMotion/HealthKit)

final class FakeLocationProvider: LocationProviding {
  var onSample: ((LocationSample) -> Void)?
  private(set) var startCount = 0
  private(set) var stopCount = 0
  private(set) var modes: [SamplingMode] = []
  func start() { startCount += 1 }
  func stop() { stopCount += 1 }
  func setSamplingMode(_ mode: SamplingMode) { modes.append(mode) }
  func resetModes() { modes.removeAll() }
  func emit(_ s: LocationSample) { onSample?(s) }
}

final class FakeMotionProvider: MotionProviding {
  var onSample: ((MotionSample) -> Void)?
  private(set) var startCount = 0
  private(set) var stopCount = 0
  private(set) var modes: [SamplingMode] = []
  func start() { startCount += 1 }
  func stop() { stopCount += 1 }
  func setSamplingMode(_ mode: SamplingMode) { modes.append(mode) }
  func resetModes() { modes.removeAll() }
  func emit(_ s: MotionSample) { onSample?(s) }
}

final class FakeWorkoutController: WorkoutControlling {
  var onFailure: ((Error) -> Void)?
  private(set) var beganSport: Sport?
  private(set) var ended = false
  private(set) var resumedWith: Any?
  var beginError: Error?
  func begin(sport: Sport) throws {
    if let e = beginError { throw e }
    beganSport = sport
  }
  func end() { ended = true }
  func resume(recovered: Any) { resumedWith = recovered }
  func fail(_ e: Error) { onFailure?(e) }
}

struct FakeHKError: Error, Equatable { let code: Int }

final class SessionRecorderTests: XCTestCase {
  /// Clock fisso iniettato: stessa epoca usata in PayloadTests.testIso8601MillisFormat.
  let fixedDate = Date(timeIntervalSince1970: 1_785_580_200) // 2026-08-01T10:30:00.000Z

  func tempFile() -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString).appendingPathExtension("jsonl")
  }

  func makeRecorder(_ location: FakeLocationProvider, _ motion: FakeMotionProvider,
                     _ workout: FakeWorkoutController, storeURL: URL,
                     now: (() -> Date)? = nil) -> SessionRecorder {
    SessionRecorder(location: location, motion: motion, workout: workout,
                     store: CrashSafeStore(fileURL: storeURL),
                     now: now ?? { self.fixedDate })
  }

  /// `startedAt` della sessione interrotta usata dai test di ripresa: la stessa
  /// epoca di `fixedDate`, così "N secondi dopo l'avvio" si scrive
  /// `fixedDate.addingTimeInterval(N)`.
  let crashedStartedAt = "2026-08-01T10:30:00.000Z"

  /// Riusa esattamente la forma dello stream sintetico di JumpDetectorTests.feed:
  /// crociera → spike stacco → freefall con bump baro → atterraggio → crociera.
  @discardableResult
  func feedJumpStream(_ motion: FakeMotionProvider, startT: Int, airtimeMs: Int,
                       peakLanding: Double, baroBump: Double = 3.0) -> Int {
    var t = startT
    func step(_ v: Double, _ alt: Double) {
      motion.emit(MotionSample(tMs: t, vertG: v, altM: alt))
      t += 20
    }
    for _ in 0..<100 { step(1.0, 0) }             // crociera 2s
    step(4.5, 0)                                   // stacco
    let airborneSamples = airtimeMs / 20
    for i in 0..<airborneSamples {                 // freefall con parabola baro
      let frac = Double(i) / Double(max(1, airborneSamples - 1))
      let alt = baroBump * (1 - (2 * frac - 1) * (2 * frac - 1))
      step(0.1, alt)
    }
    step(peakLanding, 0)                           // atterraggio
    for _ in 0..<50 { step(1.0, 0) }               // crociera dopo
    return t
  }

  // MARK: (1) summary corretto

  func testPayloadSummaryMatchesSportIdAndInjectedClock() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile())

    try recorder.start(sport: .wing)
    motion.emit(MotionSample(tMs: 0, vertG: 1.0, altM: 0.0))
    let payload = try recorder.stop()

    XCTAssertEqual(payload.summary.sport, .wing)
    XCTAssertFalse(payload.summary.id.isEmpty)
    XCTAssertEqual(payload.summary.startedAt, "2026-08-01T10:30:00.000Z")
    XCTAssertEqual(workout.beganSport, .wing)
    XCTAssertEqual(location.startCount, 1)
    XCTAssertEqual(motion.startCount, 1)
    XCTAssertEqual(location.stopCount, 1)
    XCTAssertEqual(motion.stopCount, 1)
    XCTAssertTrue(workout.ended)
  }

  // MARK: (2) track points = campioni location con baro riempito + live snapshot

  func testTrackPointsCarryLastKnownBaroAltitudeAndFeedOnLive() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile())
    var lives: [LiveSnapshot] = []
    recorder.onLive = { lives.append($0) }

    try recorder.start(sport: .kite)
    motion.emit(MotionSample(tMs: 0, vertG: 1.0, altM: 1.5))       // stabilisce baro prima del 1° fix
    location.emit(LocationSample(tMs: 100, lat: 43.0, lon: 10.0, speedMs: 5.0, accuracyM: 4.0))
    motion.emit(MotionSample(tMs: 200, vertG: 1.0, altM: 2.5))     // baro aggiornato
    location.emit(LocationSample(tMs: 1100, lat: 43.0005, lon: 10.0006, speedMs: 6.0, accuracyM: 4.0))
    let payload = try recorder.stop()

    XCTAssertEqual(payload.track.count, 2)
    XCTAssertEqual(payload.track[0].tMs, 100)
    XCTAssertEqual(payload.track[0].lat, 43.0)
    XCTAssertEqual(payload.track[0].baroAltM, 1.5)
    XCTAssertEqual(payload.track[1].tMs, 1100)
    XCTAssertEqual(payload.track[1].speedMs, 6.0)
    XCTAssertEqual(payload.track[1].baroAltM, 2.5, "deve riflettere l'ultima quota nota, non la prima")

    // Cadenza 1 Hz (ui-spec §1.7 "Watch redraws at 1 Hz"): un solo snapshot
    // per secondo di sessione, non uno per campione.
    XCTAssertEqual(lives.count, 2)
    XCTAssertEqual(lives[1].elapsedS, 1)
    XCTAssertEqual(lives[1].speedMs, 6.0)
    XCTAssertEqual(lives[1].gps, .good)
    // distanza = arco haversine fra i due fix (43.0,10.0 → 43.0005,10.0006),
    // la stessa che ricalcola lib/metrics/track_distance.dart. NON speedMs*dt.
    XCTAssertEqual(lives[1].distanceM, 73.972, accuracy: 0.02)
  }

  // MARK: (3) salto sintetico → onJump + jumpsOnDevice

  func testJumpEmitsCallbackUpdatesLastJumpAndEndsUpInPayload() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile())
    var emitted: [Jump] = []
    recorder.onJump = { emitted.append($0) }

    try recorder.start(sport: .kite)
    XCTAssertNil(recorder.lastJump)
    feedJumpStream(motion, startT: 0, airtimeMs: 800, peakLanding: 3.5)

    XCTAssertEqual(emitted.count, 1)
    XCTAssertEqual(recorder.lastJump, emitted.first)
    XCTAssertEqual(emitted[0].landingPeakG, 3.5, accuracy: 0.001)

    let payload = try recorder.stop()
    XCTAssertEqual(payload.jumpsOnDevice, emitted)
  }

  func testJumpLandedJustBeforeStopIsFlushedIntoPayloadAndStore() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let storeURL = tempFile()
    let recorder = makeRecorder(location, motion, workout, storeURL: storeURL)
    var emitted: [Jump] = []
    recorder.onJump = { emitted.append($0) }

    try recorder.start(sport: .kite)
    var t = 0
    func step(_ v: Double, _ alt: Double) {
      motion.emit(MotionSample(tMs: t, vertG: v, altM: alt))
      t += 20
    }
    for _ in 0..<50 { step(1.0, 0) }   // crociera
    step(4.5, 0)                        // stacco a t = 1000
    for _ in 0..<40 { step(0.1, 3.0) }  // freefall t = 1020…1800
    step(3.0, 0)                        // atterraggio a t = 1820
    // Il rider ferma il workout subito: la finestra di picco (200 ms) non è
    // scaduta, quindi il detector non ha ancora emesso nulla.
    XCTAssertTrue(emitted.isEmpty)

    let payload = try recorder.stop()

    XCTAssertEqual(payload.jumpsOnDevice.count, 1,
                   "l'ultimo salto non si perde perché stop() svuota il detector")
    XCTAssertEqual(payload.jumpsOnDevice[0].airtimeMs, 800)
    XCTAssertEqual(payload.jumpsOnDevice[0].landingPeakG, 3.0, accuracy: 0.001)
    XCTAssertEqual(emitted, payload.jumpsOnDevice)
    XCTAssertEqual(recorder.lastJump, payload.jumpsOnDevice.first)

    // Anche il recovery da crash lo ritrova: il salto è un evento persistito,
    // non solo una collezione in memoria.
    let recoveredJumps: [Jump] = CrashSafeStore.recover(fileURL: storeURL).compactMap {
      if case .jump(let j) = $0 { return j }
      return nil
    }
    XCTAssertEqual(recoveredJumps, payload.jumpsOnDevice)
  }

  // MARK: (4) finestre imu coprono i secondi della sessione

  func testImuWindowsCoverSessionSecondsIncludingFinalPartialFlush() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile())

    try recorder.start(sport: .kite)
    for i in 0...150 { // t = 0, 20 ... 3000ms
      motion.emit(MotionSample(tMs: i * 20, vertG: 1.0, altM: 0.0))
    }
    let payload = try recorder.stop() // flush finale dell'ultima finestra parziale (secondo 3)

    XCTAssertEqual(payload.imu.map { $0.tMs }, [0, 1000, 2000, 3000])
  }

  // MARK: (5) crash-safety: flush intermedio (automatico, ogni 5s di campioni) persiste su disco

  func testAutomaticFiveSecondFlushPersistsEventsBeforeStop() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let storeURL = tempFile()
    let recorder = makeRecorder(location, motion, workout, storeURL: storeURL)

    try recorder.start(sport: .kite)
    for i in 0...250 { // t = 0 ... 5000ms: l'ultimo campione attraversa la soglia dei 5s
      motion.emit(MotionSample(tMs: i * 20, vertG: 1.0, altM: 0.0))
    }
    // Nessuna chiamata a stop(): il flush deve essere scattato da solo confrontando i tMs dei campioni.

    let recovered = CrashSafeStore.recover(fileURL: storeURL)
    XCTAssertFalse(recovered.isEmpty, "il flush automatico a 5s deve aver scritto sul file prima dello stop()")

    guard case .started(let draft)? = recovered.first else {
      return XCTFail(".started deve essere il primo evento persistito")
    }
    XCTAssertEqual(draft.sport, .kite)
    XCTAssertFalse(draft.id.isEmpty)

    let imuEvents: [ImuWindow] = recovered.compactMap {
      if case .imu(let w) = $0 { return w }
      return nil
    }
    XCTAssertEqual(imuEvents.count, 5) // finestre dei secondi 0..4, chiuse prima del sample che scatta il flush
    XCTAssertEqual(imuEvents.last?.tMs, 4000)
  }

  // MARK: (6) durationS coerente con l'ultimo campione (su entrambi gli stream)

  func testDurationSMatchesLatestSampleAcrossBothStreams() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile())

    try recorder.start(sport: .kite)
    motion.emit(MotionSample(tMs: 0, vertG: 1.0, altM: 0.0))
    location.emit(LocationSample(tMs: 500, lat: 43, lon: 10, speedMs: 5, accuracyM: nil))
    motion.emit(MotionSample(tMs: 4200, vertG: 1.0, altM: 0.0)) // ultimo in assoluto, oltre il fix location
    let payload = try recorder.stop()

    XCTAssertEqual(payload.summary.durationS, 4)
  }

  // MARK: (7) A6 — errore HealthKit → onWorkoutFailure con i sensori fermati

  func testWorkoutFailureStopsSensorsAndForwardsError() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile())
    var received: Error?
    recorder.onWorkoutFailure = { received = $0 }

    try recorder.start(sport: .kite)
    workout.fail(FakeHKError(code: 7))

    XCTAssertEqual(received as? FakeHKError, FakeHKError(code: 7))
    XCTAssertEqual(location.stopCount, 1)
    XCTAssertEqual(motion.stopCount, 1)
    // stop() resta possibile e produce il payload con quanto raccolto
    let payload = try recorder.stop()
    XCTAssertEqual(payload.summary.sport, .kite)
  }

  // MARK: (8) N151 — resume: stesso id/startedAt, eventi già flushati mantenuti, append sullo stesso store

  func testResumeKeepsRecoveredEventsAndAppendsNewOnes() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let storeURL = tempFile()
    let draft = SessionSummaryDraft(id: "crash-1", sport: .wing, startedAt: crashedStartedAt)
    let events: [StoreEvent] = [
      .started(draft),
      .track(TrackPoint(tMs: 1000, lat: 43, lon: 10, speedMs: 5)),
    ]
    // Ripresa 900s dopo l'avvio della sessione interrotta.
    let resumedAt = fixedDate.addingTimeInterval(900)
    let recorder = makeRecorder(location, motion, workout, storeURL: storeURL, now: { resumedAt })

    try recorder.resume(draft: draft, events: events, recovered: "hk-session")
    // Il provider reale rifonda la propria origine su `start()`: 7s dopo la
    // ripresa il campione arriva con tMs = 7000, non 907_000.
    location.emit(LocationSample(tMs: 7000, lat: 43.001, lon: 10.001, speedMs: 6, accuracyM: 4))
    let payload = try recorder.stop()

    XCTAssertEqual(payload.summary.id, "crash-1")
    XCTAssertEqual(payload.summary.startedAt, draft.startedAt)
    XCTAssertEqual(payload.track.map { $0.tMs }, [1000, 907_000])
    XCTAssertEqual(payload.summary.durationS, 907)
    XCTAssertEqual(workout.resumedWith as? String, "hk-session")
    XCTAssertNil(workout.beganSport, "resume non deve aprire una nuova HKWorkoutSession")
    XCTAssertEqual(location.startCount, 1)
    // lo store contiene solo il nuovo evento: i vecchi restano nel file originale, non ri-appesi
    let recovered = CrashSafeStore.recover(fileURL: storeURL)
    XCTAssertEqual(recovered.count, 1)
  }

  // MARK: (9) N151 — i provider ripartono da tMs 0: traccia monotona, durata e cronometro coerenti

  func testResumeRebasesProviderTimestampsOntoSessionTimeline() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let draft = SessionSummaryDraft(id: "crash-2", sport: .kite, startedAt: crashedStartedAt)
    let events: [StoreEvent] = [
      .started(draft),
      .track(TrackPoint(tMs: 0, lat: 43, lon: 10, speedMs: 5)),
      .track(TrackPoint(tMs: 900_000, lat: 43.05, lon: 10.05, speedMs: 5)),
    ]
    // Crash a 900s, app rilanciata a 905s.
    let resumedAt = fixedDate.addingTimeInterval(905)
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile(), now: { resumedAt })
    var lives: [LiveSnapshot] = []
    recorder.onLive = { lives.append($0) }

    try recorder.resume(draft: draft, events: events, recovered: "hk")
    // Origine rifondata dai provider reali: entrambi gli stream ripartono da 0.
    location.emit(LocationSample(tMs: 0, lat: 43.05, lon: 10.05, speedMs: 5, accuracyM: 4))
    motion.emit(MotionSample(tMs: 500, vertG: 1.0, altM: 0.0))
    location.emit(LocationSample(tMs: 1000, lat: 43.051, lon: 10.051, speedMs: 5, accuracyM: 4))
    let payload = try recorder.stop()

    XCTAssertEqual(payload.track.map { $0.tMs }, [0, 900_000, 905_000, 906_000],
                   "i nuovi campioni vanno traslati sulla timeline della sessione, non appesi a tMs 0")
    XCTAssertTrue(zip(payload.track, payload.track.dropFirst()).allSatisfy { $0.tMs < $1.tMs },
                  "la traccia deve restare strettamente monotona dopo una ripresa")
    XCTAssertEqual(payload.summary.durationS, 906,
                   "durationS non deve restare congelata al valore pre-crash")
    XCTAssertEqual(lives.first?.elapsedS, 905,
                   "il cronometro riprende da dov'era, non da 00:00")
    XCTAssertEqual(lives.last?.elapsedS, 906)
    // Le finestre imu passano dallo stesso offset.
    XCTAssertEqual(payload.imu.map { $0.tMs }, [905_000])
  }

  // MARK: (10) N151 — distanza ricostruita dai fix recuperati (data honesty)

  func testResumeRebuildsDistanceFromRecoveredTrack() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let draft = SessionSummaryDraft(id: "crash-3", sport: .kite, startedAt: crashedStartedAt)
    let events: [StoreEvent] = [
      .started(draft),
      .track(TrackPoint(tMs: 0, lat: 43, lon: 10, speedMs: 5, accuracyM: 4)),
      .track(TrackPoint(tMs: 5_000, lat: 43.0005, lon: 10.0005, speedMs: 6, accuracyM: 4)),
      .track(TrackPoint(tMs: 10_000, lat: 43.001, lon: 10.001, speedMs: 6, accuracyM: 4)),
    ]
    // 68,88 m + 68,88 m = 137,76 m già percorsi prima del crash: gli archi
    // haversine fra i tre fix recuperati, la stessa regola del percorso live
    // (N165). I fix persistiti distano `maxSampleGapMs`: sopra quel buco
    // nemmeno il replay conta il segmento (fix round 1, rilievo 2), ed è la
    // stessa regola dei due percorsi — qui c'era un solo salto da 10 s, che
    // era comodità del fixture, non la cadenza reale della traccia.
    let resumedAt = fixedDate.addingTimeInterval(20)
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile(), now: { resumedAt })
    var lives: [LiveSnapshot] = []
    recorder.onLive = { lives.append($0) }

    try recorder.resume(draft: draft, events: events, recovered: "hk")
    // Primo fix dopo la ripresa: 15 s dopo l'ultimo fix pre-crash (tMs 25_000
    // sulla timeline della sessione). Il tratto percorso mentre l'app era morta
    // non è misurabile e la corda che lo scavalca non lo stima: il segmento non
    // conta, la distanza resta quella ricostruita.
    location.emit(LocationSample(tMs: 5000, lat: 43.002, lon: 10.002, speedMs: 4, accuracyM: 4))

    XCTAssertEqual(lives.count, 1)
    XCTAssertEqual(lives[0].distanceM, 137.759, accuracy: 0.02,
                   "la distanza deve ripartire dai 137,76 m già percorsi, non da zero")

    // Il fix della ripresa è però l'ancora dei successivi: la misura riprende.
    location.emit(LocationSample(tMs: 6000, lat: 43.003, lon: 10.003, speedMs: 4, accuracyM: 4))
    XCTAssertEqual(lives.last?.distanceM ?? -1, 137.759 + 137.758, accuracy: 0.04)
    _ = try recorder.stop()
  }

  // MARK: (10-bis) N165 — il buco del crash non è protetto dall'orologio
  //
  // `tMsOffset = max(lastTMs, elapsedMs)` collassa su `lastTMs` in due casi
  // raggiungibili, e in entrambi il primo fix dopo la ripresa cade a ~1 s
  // dall'ultimo fix pre-crash: sotto `maxSampleGapMs`. Se la protezione
  // dipendesse dal confronto dei `tMs`, la corda che scavalca tutto l'outage
  // (qui ~1,1 km) entrerebbe nella distanza. `resume` spezza la catena
  // esplicitamente (fix round 2, rilievo 1).

  /// Gli eventi di una sessione interrotta dopo 137,76 m misurati, riusati dai
  /// due test qui sotto.
  private func crashedTrackEvents(_ draft: SessionSummaryDraft) -> [StoreEvent] {
    [
      .started(draft),
      .track(TrackPoint(tMs: 0, lat: 43, lon: 10, speedMs: 5, accuracyM: 4)),
      .track(TrackPoint(tMs: 5_000, lat: 43.0005, lon: 10.0005, speedMs: 6, accuracyM: 4)),
      .track(TrackPoint(tMs: 10_000, lat: 43.001, lon: 10.001, speedMs: 6, accuracyM: 4)),
    ]
  }

  func testResumeWithUnparsableStartedAtStillDropsTheCrashGap() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    // `startedAt` illeggibile ⇒ `Iso8601Millis.parse` restituisce nil ⇒
    // `elapsedMs` ripiega su `lastTMs` ⇒ `tMsOffset == lastTMs == 10_000`.
    let draft = SessionSummaryDraft(id: "crash-6", sport: .kite, startedAt: "non-una-data")
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile(),
                                now: { self.fixedDate.addingTimeInterval(900) })
    var lives: [LiveSnapshot] = []
    recorder.onLive = { lives.append($0) }

    try recorder.resume(draft: draft, events: crashedTrackEvents(draft), recovered: "hk")
    // Un secondo dopo la ripresa il rider ricompare 1,1 km più in là.
    location.emit(LocationSample(tMs: 1000, lat: 43.011, lon: 10.001, speedMs: 6, accuracyM: 4))

    XCTAssertEqual(lives.last?.distanceM ?? -1, 137.759, accuracy: 0.02,
                   "con startedAt non parsabile il dt post-ripresa vale ~1 s: "
                   + "la corda dell'outage non deve entrare comunque")
    // La misura riprende dal fix della ripresa, che resta l'ancora.
    location.emit(LocationSample(tMs: 2000, lat: 43.0115, lon: 10.001, speedMs: 6, accuracyM: 4))
    XCTAssertEqual(lives.last?.distanceM ?? -1, 137.759 + 55.597, accuracy: 0.05)
    _ = try recorder.stop()
  }

  func testResumeWithBackwardSystemClockStillDropsTheCrashGap() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let draft = SessionSummaryDraft(id: "crash-7", sport: .kite, startedAt: crashedStartedAt)
    // Orologio spostato indietro rispetto a `startedAt`: `elapsedMs` è
    // negativo, il `max` lo scarta e `tMsOffset` collassa su `lastTMs`.
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile(),
                                now: { self.fixedDate.addingTimeInterval(-3600) })
    var lives: [LiveSnapshot] = []
    recorder.onLive = { lives.append($0) }

    try recorder.resume(draft: draft, events: crashedTrackEvents(draft), recovered: "hk")
    location.emit(LocationSample(tMs: 1000, lat: 43.011, lon: 10.001, speedMs: 6, accuracyM: 4))

    XCTAssertEqual(lives.last?.distanceM ?? -1, 137.759, accuracy: 0.02,
                   "con l'orologio all'indietro il dt post-ripresa vale ~1 s: "
                   + "la corda dell'outage non deve entrare comunque")
    location.emit(LocationSample(tMs: 2000, lat: 43.0115, lon: 10.001, speedMs: 6, accuracyM: 4))
    XCTAssertEqual(lives.last?.distanceM ?? -1, 137.759 + 55.597, accuracy: 0.05)
    _ = try recorder.stop()
  }

  // MARK: (11) N151 — il flush periodico resta vivo dopo una ripresa

  func testResumeKeepsPeriodicFlushAlive() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let storeURL = tempFile()
    let draft = SessionSummaryDraft(id: "crash-4", sport: .kite, startedAt: crashedStartedAt)
    let events: [StoreEvent] = [
      .started(draft),
      .track(TrackPoint(tMs: 900_000, lat: 43, lon: 10, speedMs: 5)),
    ]
    let resumedAt = fixedDate.addingTimeInterval(900)
    let recorder = makeRecorder(location, motion, workout, storeURL: storeURL, now: { resumedAt })

    try recorder.resume(draft: draft, events: events, recovered: "hk")
    for i in 0...300 { // 6 s di campioni dopo la ripresa: la soglia dei 5 s va superata
      motion.emit(MotionSample(tMs: i * 20, vertG: 1.0, altM: 0.0))
    }
    // Nessuna stop(): se il flush automatico non scatta, il file resta vuoto.

    let recovered = CrashSafeStore.recover(fileURL: storeURL)
    XCTAssertFalse(recovered.isEmpty,
                   "dopo una ripresa il flush periodico deve continuare a scattare")
    let imuEvents: [ImuWindow] = recovered.compactMap {
      if case .imu(let w) = $0 { return w }
      return nil
    }
    XCTAssertEqual(imuEvents.first?.tMs, 900_000)
    XCTAssertEqual(imuEvents.count, 5) // secondi 900..904, chiusi prima del sample che scatta il flush
  }

  // MARK: (12) N151 — resume azzera lo stato come start (reset condiviso)

  func testResumeDoesNotInheritStateFromAPreviousSession() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile())

    try recorder.start(sport: .kite)
    location.emit(LocationSample(tMs: 0, lat: 43, lon: 10, speedMs: 5, accuracyM: 4))
    location.emit(LocationSample(tMs: 4000, lat: 43.01, lon: 10.01, speedMs: 5, accuracyM: 4))
    feedJumpStream(motion, startT: 0, airtimeMs: 800, peakLanding: 3.5)
    let first = try recorder.stop()
    XCTAssertFalse(first.track.isEmpty)
    XCTAssertEqual(first.jumpsOnDevice.count, 1)

    // Stessa istanza riusata per riprendere un'altra sessione: nulla della
    // precedente deve sopravvivere.
    let draft = SessionSummaryDraft(id: "crash-5", sport: .wing, startedAt: crashedStartedAt)
    try recorder.resume(draft: draft, events: [.started(draft)], recovered: "hk")
    let second = try recorder.stop()

    XCTAssertEqual(second.summary.id, "crash-5")
    XCTAssertEqual(second.summary.sport, .wing)
    XCTAssertTrue(second.track.isEmpty)
    XCTAssertTrue(second.jumpsOnDevice.isEmpty)
    XCTAssertTrue(second.imu.isEmpty)
    XCTAssertNil(recorder.lastJump)
    XCTAssertEqual(second.summary.durationS, 0)
  }

  // MARK: (13) N36 — onIdle dal recorder

  func testRecorderEmitsOnIdleWhenStationary() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile())
    var reasons: [IdleReason] = []
    recorder.onIdle = { reasons.append($0) }
    try recorder.start(sport: .kite)
    for t in stride(from: 0, through: WatchThresholds.idleAfterMs + 1000, by: 1000) {
      location.emit(LocationSample(tMs: t, lat: 43, lon: 10, speedMs: 0.2, accuracyM: 5))
    }
    XCTAssertEqual(reasons, [.stationary])
  }

  // MARK: (14) N157 — il tempo scorre anche senza un solo fix GPS

  func testElapsedAdvancesFromMotionAndTickWithoutAnyGpsFix() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile())
    var lives: [LiveSnapshot] = []
    recorder.onLive = { lives.append($0) }

    try recorder.start(sport: .kite)
    // Solo IMU (cold fix GPS in corso): il timer deve comunque avanzare.
    for i in 0...150 { motion.emit(MotionSample(tMs: i * 20, vertG: 1.0, altM: 0)) }
    XCTAssertEqual(lives.map { $0.elapsedS }, [0, 1, 2, 3])
    XCTAssertTrue(lives.allSatisfy { $0.speedMs == nil }, "senza fix la velocità è '—', mai 0.0")
    XCTAssertTrue(lives.allSatisfy { $0.gps == .searching })

    // Clock esterno 1 Hz (AppModel): avanza anche a sensori muti.
    recorder.tick(nowTMs: 10_000)
    XCTAssertEqual(lives.last?.elapsedS, 10)
  }

  // MARK: (15) N157 — dropout GPS: la velocità torna nil, la durata non torna indietro

  func testStaleFixDropsSpeedToNilAndKeepsElapsedMonotonic() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile())
    var lives: [LiveSnapshot] = []
    recorder.onLive = { lives.append($0) }

    try recorder.start(sport: .kite)
    location.emit(LocationSample(tMs: 0, lat: 43, lon: 10, speedMs: 7.0, accuracyM: 5.0))
    XCTAssertEqual(lives.last?.speedMs, 7.0)

    recorder.tick(nowTMs: WatchThresholds.gpsFixStaleAfterMs + 1000)
    XCTAssertNil(lives.last?.speedMs, "fix vecchio: mai riproporre l'ultima velocità come attuale")
    XCTAssertEqual(lives.last?.gps, .weak)

    recorder.tick(nowTMs: WatchThresholds.gpsLostAfterMs + 1000)
    XCTAssertEqual(lives.last?.gps, .lost)
    XCTAssertEqual(lives.last?.elapsedS, (WatchThresholds.gpsLostAfterMs + 1000) / 1000)
  }

  // MARK: (16) N157 — sessione ripresa: il clock esterno vive sulla timeline dei provider

  /// Il buco lasciato aperto dal primo giro di E3.7: dopo un `resume` il clock
  /// 1 Hz non era armato, quindi con GPS e IMU entrambi muti il cronometro si
  /// congelava esattamente come prima del fix. `tick(nowTMs:)` prende ora i ms
  /// dall'ultimo avvio dei provider — la stessa origine dei campioni — e il
  /// recorder li trasla di `tMsOffset`: `AppModel` può armare il timer sui due
  /// percorsi con la stessa regola, senza ricalcolare l'origine della sessione.
  func testTickAfterResumeAdvancesSessionClockWithSilentSensors() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let draft = SessionSummaryDraft(id: "crash-4", sport: .kite, startedAt: crashedStartedAt)
    let events: [StoreEvent] = [
      .started(draft),
      .track(TrackPoint(tMs: 0, lat: 43, lon: 10, speedMs: 5)),
      .track(TrackPoint(tMs: 900_000, lat: 43.05, lon: 10.05, speedMs: 5, accuracyM: 4)),
    ]
    // Crash a 900s, app rilanciata a 905s.
    let resumedAt = fixedDate.addingTimeInterval(905)
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile(), now: { resumedAt })
    var lives: [LiveSnapshot] = []
    var idles: [IdleReason] = []
    recorder.onLive = { lives.append($0) }
    recorder.onIdle = { idles.append($0) }

    try recorder.resume(draft: draft, events: events, recovered: "hk")
    // Nessun campione dopo la ripresa (GPS non riagganciato, IMU muta): resta
    // solo il clock di AppModel, che conta dall'istante in cui i provider sono
    // ripartiti — cioè adesso — non dall'inizio della sessione.
    for s in 1...3 { recorder.tick(nowTMs: s * 1000) }

    XCTAssertEqual(lives.map { $0.elapsedS }, [906, 907, 908],
                   "il cronometro di una sessione ripresa non può congelarsi né tornare a 00:00")
    XCTAssertTrue(lives.allSatisfy { $0.speedMs == nil },
                  "il fix pre-crash ha 6+ secondi: '—', mai riproporlo come velocità attuale")
    XCTAssertTrue(lives.allSatisfy { $0.gps == .weak })
    XCTAssertTrue(idles.isEmpty, "3 s di silenzio non sono un auto-stop")

    // Le due sorgenti di tempo dell'IdleDetector restano confrontabili: un fix
    // dai provider e un tick dal clock parlano della stessa timeline, quindi il
    // silenzio si misura dal fix vero e non dalla ripresa.
    location.emit(LocationSample(tMs: 3500, lat: 43.05, lon: 10.05, speedMs: 5, accuracyM: 4))
    recorder.tick(nowTMs: 3500 + WatchThresholds.gpsSilenceAfterMs - 1000)
    XCTAssertTrue(idles.isEmpty, "il silenzio si misura dall'ultimo fix, non dalla ripresa")
    recorder.tick(nowTMs: 3500 + WatchThresholds.gpsSilenceAfterMs)
    XCTAssertEqual(idles, [.noGps])
  }

  // MARK: (17) N152 — la cadenza dei provider segue la velocità

  func testProvidersSwitchToEcoWhenStoppedAndBackToFullWhenMoving() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile())
    var announced: [SamplingMode] = []
    recorder.onSamplingMode = { announced.append($0) }

    try recorder.start(sport: .kite)
    // `start` arma il pieno regime su entrambi i provider: da qui in poi
    // conta solo quello che decide la policy.
    XCTAssertEqual(location.modes, [.full])
    XCTAssertEqual(motion.modes, [.full])
    location.resetModes(); motion.resetModes()

    location.emit(LocationSample(tMs: 0, lat: 43, lon: 10, speedMs: 0.2, accuracyM: 5))
    XCTAssertEqual(motion.modes, [], "un solo fix da fermo non basta: si aspetta il minuto pieno")
    location.emit(LocationSample(tMs: WatchThresholds.ecoAfterIdleMs, lat: 43, lon: 10,
                                 speedMs: 0.2, accuracyM: 5))
    XCTAssertEqual(motion.modes, [.eco])
    XCTAssertEqual(location.modes, [.eco])

    location.emit(LocationSample(tMs: WatchThresholds.ecoAfterIdleMs + 1000, lat: 43, lon: 10,
                                 speedMs: 9.0, accuracyM: 5))
    XCTAssertEqual(motion.modes, [.eco, .full])
    XCTAssertEqual(location.modes, [.eco, .full])
    XCTAssertEqual(announced, [.eco, .full], "chi osserva vede solo i cambi, non ogni fix")
  }

  // MARK: (18) N317 — senza altimetro nessuna altezza, e il payload lo dichiara

  func testMissingBarometerMarksSummaryAndNeverInventsHeights() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile())
    var baroStates: [Bool] = []
    recorder.onBaroState = { baroStates.append($0) }

    try recorder.start(sport: .kite)
    // stesso stream di feedJumpStream ma senza quota (altM nil = baro negato)
    var t = 0
    func step(_ v: Double) { motion.emit(MotionSample(tMs: t, vertG: v, altM: nil)); t += 20 }
    for _ in 0..<100 { step(1.0) }
    step(4.5)
    for _ in 0..<40 { step(0.1) }
    step(3.5)
    for _ in 0..<50 { step(1.0) }
    // Il verdetto negativo non è istantaneo: il barometro consegna a ~1 Hz e
    // i primi campioni motion di ogni sessione sono legittimamente senza
    // quota. Qui il clock 1 Hz di AppModel porta la sessione oltre la soglia.
    recorder.tick(nowTMs: 6000)

    let payload = try recorder.stop()
    XCTAssertEqual(payload.jumpsOnDevice.count, 1, "il salto si rileva lo stesso: vertG basta")
    XCTAssertEqual(payload.jumpsOnDevice.first?.heightM, 0)
    XCTAssertFalse(payload.summary.baroAvailable)
    XCTAssertNil(payload.imu.first?.baroAltM)
    XCTAssertEqual(baroStates, [false],
                   "la UI al polso lo sa entro pochi secondi, una volta sola")

    // Con il baro presente il flag torna true (controprova sullo stesso stream).
    let motion2 = FakeMotionProvider()
    let recorder2 = makeRecorder(FakeLocationProvider(), motion2,
                                 FakeWorkoutController(), storeURL: tempFile())
    var baroStates2: [Bool] = []
    recorder2.onBaroState = { baroStates2.append($0) }
    try recorder2.start(sport: .kite)
    motion2.emit(MotionSample(tMs: 0, vertG: 1.0, altM: 3.0))
    XCTAssertTrue(try recorder2.stop().summary.baroAvailable)
    XCTAssertEqual(baroStates2, [true])

    // Nessun campione motion: nessuna prova di barometro, flag false.
    let recorder3 = makeRecorder(FakeLocationProvider(), FakeMotionProvider(),
                                 FakeWorkoutController(), storeURL: tempFile())
    try recorder3.start(sport: .kite)
    XCTAssertFalse(try recorder3.stop().summary.baroAvailable)
  }

  /// N317 dopo un crash: le quote sono negli eventi già persistiti. Senza
  /// questa lettura una sessione ripresa e fermata prima della prima quota
  /// post-ripresa dichiarerebbe `baroAvailable = false` e farebbe scartare a
  /// valle altezze che erano state misurate davvero.
  func testResumedSessionInheritsTheBarometerEvidenceFromTheRecoveredEvents() throws {
    let draft = SessionSummaryDraft(id: "crash-baro", sport: .kite, startedAt: crashedStartedAt)
    let withBaro: [StoreEvent] = [
      .started(draft),
      .track(TrackPoint(tMs: 0, lat: 43, lon: 10, speedMs: 8)),
      .imu(ImuWindow(tMs: 0, vertPeakG: 1.1, vertRmsG: 0.2, baroAltM: 4.0)),
    ]
    let resumedAt = fixedDate.addingTimeInterval(30)
    let recorder = makeRecorder(FakeLocationProvider(), FakeMotionProvider(),
                                FakeWorkoutController(), storeURL: tempFile(),
                                now: { resumedAt })
    var baroStates: [Bool] = []
    recorder.onBaroState = { baroStates.append($0) }
    try recorder.resume(draft: draft, events: withBaro, recovered: "hk")
    XCTAssertTrue(try recorder.stop().summary.baroAvailable)
    XCTAssertEqual(baroStates, [true])

    // Stessi eventi senza nessuna quota: il verdetto resta negativo.
    let withoutBaro: [StoreEvent] = [
      .started(draft),
      .track(TrackPoint(tMs: 0, lat: 43, lon: 10, speedMs: 8)),
      .imu(ImuWindow(tMs: 0, vertPeakG: 1.1, vertRmsG: 0.2, baroAltM: nil)),
    ]
    let motion2 = FakeMotionProvider()
    let recorder2 = makeRecorder(FakeLocationProvider(), motion2,
                                 FakeWorkoutController(), storeURL: tempFile(),
                                 now: { resumedAt })
    var baroStates2: [Bool] = []
    recorder2.onBaroState = { baroStates2.append($0) }
    try recorder2.resume(draft: draft, events: withoutBaro, recovered: "hk")
    // Il verdetto negativo si conta dall'avvio dei provider, non dall'inizio
    // della sessione: qui la sessione è già a 30 s ma l'altimetro è appena
    // ripartito, e la sua prima lettura arriva un secondo dopo.
    motion2.emit(MotionSample(tMs: 0, vertG: 1.0, altM: nil))
    motion2.emit(MotionSample(tMs: 1000, vertG: 1.0, altM: 7.5))
    XCTAssertEqual(baroStates2, [true], "nessun verdetto affrettato dopo una ripresa")
    XCTAssertTrue(try recorder2.stop().summary.baroAvailable)

    // Senza mai una lettura, invece, il verdetto arriva — cinque secondi dopo
    // la ripresa, non subito.
    let motion3 = FakeMotionProvider()
    let recorder3 = makeRecorder(FakeLocationProvider(), motion3,
                                 FakeWorkoutController(), storeURL: tempFile(),
                                 now: { resumedAt })
    var baroStates3: [Bool] = []
    recorder3.onBaroState = { baroStates3.append($0) }
    try recorder3.resume(draft: draft, events: withoutBaro, recovered: "hk")
    recorder3.tick(nowTMs: SessionRecorder.baroVerdictAfterMs - 1000)
    XCTAssertEqual(baroStates3, [])
    recorder3.tick(nowTMs: SessionRecorder.baroVerdictAfterMs)
    XCTAssertEqual(baroStates3, [false])
    XCTAssertFalse(try recorder3.stop().summary.baroAvailable)
  }

  // MARK: (19) N165 — la distanza live salta il segmento del dropout GPS

  func testLiveDistanceSkipsTheDropoutSegment() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile())
    var lives: [LiveSnapshot] = []
    recorder.onLive = { lives.append($0) }

    try recorder.start(sport: .kite)
    location.emit(LocationSample(tMs: 0, lat: 43.0, lon: 10.0, speedMs: 8.0, accuracyM: 4.0))
    location.emit(LocationSample(tMs: 1000, lat: 43.00007193, lon: 10.0, speedMs: 8.0, accuracyM: 4.0))
    XCTAssertEqual(lives.last?.distanceM ?? -1, 7.998, accuracy: 0.01)

    // 90 s senza un fix (pausa a riva col GPS agganciato, dropout in acqua,
    // provider che non consegna), poi il rider ricompare 700 m più in là.
    location.emit(LocationSample(tMs: 91_000, lat: 43.00636, lon: 10.0, speedMs: 8.0, accuracyM: 4.0))
    XCTAssertEqual(lives.last?.distanceM ?? -1, 7.998, accuracy: 0.01,
                   "il buco non vale né 700 m di corda né 720 m di speed*dt")

    location.emit(LocationSample(tMs: 92_000, lat: 43.00643193, lon: 10.0, speedMs: 8.0, accuracyM: 4.0))
    XCTAssertEqual(lives.last?.distanceM ?? -1, 15.996, accuracy: 0.02,
                   "dopo il buco la misura riprende dal primo fix buono")

    // Un buco entro il tetto (qui esattamente `maxSampleGapMs`) è normale
    // jitter di consegna e vale come misura.
    location.emit(LocationSample(tMs: 92_000 + WatchThresholds.maxSampleGapMs,
                                 lat: 43.00650386, lon: 10.0, speedMs: 8.0, accuracyM: 4.0))
    XCTAssertEqual(lives.last?.distanceM ?? -1, 23.995, accuracy: 0.03)
    _ = try recorder.stop()
  }

  // MARK: (20) review finale, finding 5 — stop in due tempi: i sensori si staccano sul thread che li consegna

  /// `AppModel.stop()` esegue `recorder.stop()` su un `Task.detached` mentre i
  /// provider reali consegnano i campioni sul main: quelli già in coda lì
  /// entrerebbero in `handle(_:)` mentre lo stop muta gli stessi array e flusha
  /// lo stesso file dallo sfondo. `detachSensors()` chiude quella finestra —
  /// si chiama sul main PRIMA di dispatchare, e da quel momento nessun campione
  /// raggiunge più il recorder.
  func testDetachSensorsDropsSamplesDeliveredWhileStopRuns() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let storeURL = tempFile()
    let recorder = makeRecorder(location, motion, workout, storeURL: storeURL)
    var jumpsSeen: [Jump] = []
    recorder.onJump = { jumpsSeen.append($0) }

    try recorder.start(sport: .kite)
    location.emit(LocationSample(tMs: 0, lat: 43.0, lon: 10.0, speedMs: 8.0, accuracyM: 4.0))
    motion.emit(MotionSample(tMs: 0, vertG: 1.0, altM: 1.0))

    // Il distacco avviene sul thread dei sensori, prima del dispatch.
    recorder.detachSensors()
    XCTAssertNil(location.onSample)
    XCTAssertNil(motion.onSample)
    XCTAssertEqual(location.stopCount, 1)
    XCTAssertEqual(motion.stopCount, 1)

    // Campioni già accodati sul main quando lo stop è partito: un salto intero
    // sull'IMU a 50 Hz più un fix GPS. Nessuno di questi deve entrare nelle
    // collezioni, nello store o nelle callback.
    feedJumpStream(motion, startT: 2000, airtimeMs: 600, peakLanding: 3.0)
    location.emit(LocationSample(tMs: 5000, lat: 43.01, lon: 10.01, speedMs: 9.0, accuracyM: 4.0))

    let payload = try recorder.stop()

    XCTAssertEqual(payload.track.map { $0.tMs }, [0])
    XCTAssertEqual(payload.imu.map { $0.tMs }, [0])
    XCTAssertTrue(payload.jumpsOnDevice.isEmpty)
    XCTAssertEqual(jumpsSeen.count, 0)
    XCTAssertEqual(payload.summary.durationS, 0)
    // `stop()` dopo il distacco non rispegne i provider né li riaggancia.
    XCTAssertEqual(location.stopCount, 1)
    XCTAssertEqual(motion.stopCount, 1)
    XCTAssertTrue(workout.ended)

    let recovered = CrashSafeStore.recover(fileURL: storeURL)
    let trackTs: [Int] = recovered.compactMap {
      if case .track(let p) = $0 { return p.tMs } else { return nil }
    }
    let imuTs: [Int] = recovered.compactMap {
      if case .imu(let w) = $0 { return w.tMs } else { return nil }
    }
    XCTAssertEqual(trackTs, [0])
    XCTAssertEqual(imuTs, [0])
    XCTAssertFalse(recovered.contains { if case .jump = $0 { return true } else { return false } })
  }

  /// Il distacco è idempotente e `stop()` senza distacco preventivo continua a
  /// spegnere i provider da solo (percorso usato da recovery e test).
  func testDetachSensorsIsIdempotentAndStopStillStopsProvidersWhenNotDetached() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile())

    try recorder.start(sport: .kite)
    recorder.detachSensors()
    recorder.detachSensors()
    XCTAssertEqual(location.stopCount, 1)
    XCTAssertEqual(motion.stopCount, 1)
    _ = try recorder.stop()
    XCTAssertEqual(location.stopCount, 1)

    let location2 = FakeLocationProvider(); let motion2 = FakeMotionProvider()
    let recorder2 = makeRecorder(location2, motion2, FakeWorkoutController(),
                                 storeURL: tempFile())
    try recorder2.start(sport: .kite)
    _ = try recorder2.stop()
    XCTAssertEqual(location2.stopCount, 1)
    XCTAssertEqual(motion2.stopCount, 1)
    XCTAssertNil(location2.onSample)
    XCTAssertNil(motion2.onSample)
  }
}
