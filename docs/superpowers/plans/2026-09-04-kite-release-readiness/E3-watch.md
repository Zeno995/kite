## E3 — Watch app: affidabilità della registrazione

Obiettivo: la watch app non perde, non inventa e non duplica una sessione — fix GPS filtrati alla sorgente, HealthKit che fallisce o si recupera con stato coerente, sweep di recovery che non tocca la sessione viva, auto-stop con conferma, campionamento adattivo, inbox iPhone con quarantena e handshake, UI live che non si congela — con la logica estratta in `KiteWatchCore` e coperta da `swift test`.

**Ordine e dipendenze:** dopo E0.1 (commit del working tree: `ios/KiteWatch/Info.plist` e pbxproj sono già modificati lì). Interni in sequenza E3.1 → E3.2 → E3.3 → E3.4 → E3.5 → E3.6 → E3.7 → E3.8 → E3.9 → E3.10 → E3.11 → E3.12 → E3.13; E3.12 dipende da E3.10 (stesso canale `kite/watch_sync`). Il lato Dart di A5/N232 (plausibilità geometrica in `cleanTrack`) resta in E2; E5 (A103) consuma `watchStatusProvider` prodotto da E3.12. Verifica finale on-device in E13.

**Difetti coperti (39; 2 non assegnati, vedi note):**

- E3.1 — A5 fix in cache anteriore allo start; A30 batch GPS scartato tranne l'ultimo; N232 speed −1 mappata a 0.
- E3.2 — A6 `didFailWithError` vuoto; N151 nessuna recovery HKWorkoutSession; N169 restart rapido usa il builder nuovo.
- E3.3 — N55 avvio fallito senza feedback; N156 permessi non attesi, Water Lock prematuro; N307 stato autorizzazione posizione mai letto.
- E3.4 — A29 sweep di recovery contro la sessione viva; N230 flush parziale ri-appende il buffer.
- E3.5 — N36 auto-stop assente; N168 Stop immediato senza conferma.
- E3.6 — N167 nessun "Scarta"; N231 sessione vuota enqueued; N268 encode JSON sincrono sul main thread.
- E3.7 — N157 UI live agganciata al GPS; N158 nessun haptic al salto; N59 haptic/GPS lock/stile placeholder; N164 durata senza ore.
- E3.8 — N163 tap target 44 pt; N172 sport non persistito; N236 altezza senza "≈"; N166 stato transfer invisibile.
- E3.9 — N152 campionamento adattivo assente; N317 altimetro negato → altezza 0.
- E3.10 — A32 nessuna quarantena inbox; A87 ack read-modify-write; N4 bridge iOS senza test; N154 `applicationDidBecomeActive` morto con UIScene; N155 drain prima del handler Dart.
- E3.11 — N160 `didFinish` non implementato; N161 ritrasmissione integrale a ogni reachability; N5 logica watch senza test target.
- E3.12 — C1 stato Watch mai rilevato (canale `watchStatus`, Home a tre rami, Profilo reale).
- E3.13 — N118 `location` in `WKBackgroundModes`.
- Non assegnati: N57 (Action Button), N62 (riassunto subito + raw in background) — motivazione nelle note finali.

Convenzioni comuni a tutti i task: i file nuovi del target `KiteWatch`/`Runner` vanno registrati nel pbxproj con `tool/add_source_file.rb` (creato in E3.1); i file nuovi in `ios/KiteWatchCore/Sources/KiteWatchCore` e `Tests/KiteWatchCoreTests` sono raccolti automaticamente da SwiftPM. Comando test package: `cd ios/KiteWatchCore && swift test`. Ogni `catch` nuovo logga con `Logger` (`os.log`) — mai vuoto.

---

### Task E3.1: LocationSampleMapper — fix GPS scartati, batch completo, speed invalida derivata

**Chiude:** A5, A30, N232
**Files:**
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/LocationSampleMapper.swift`
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/Geo.swift`
- Create: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/LocationSampleMapperTests.swift`
- Create: `tool/add_source_file.rb`
- Modify: `ios/KiteWatch/Sensors/LocationProvider.swift:8-50` (delegate riscritto sul mapper)
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/LocationSampleMapperTests.swift`
**Interfaces:**
- Consumes: `LocationSample` (`SessionRecorder.swift:3-14`), `LocationProviding` (`SessionRecorder.swift:26-30`).
- Produces: `public struct GpsFix { timestamp: Date; lat: Double; lon: Double; speedMs: Double; horizontalAccuracyM: Double }`; `public enum LocationSampleMapper { static let maxFixAgeS = 5.0; static func map(fixes: [GpsFix], startDate: Date, now: Date, previous: LocationSample?) -> [LocationSample] }`; `public enum Geo { static func haversineM(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double }`. `tool/add_source_file.rb <target> <gruppo> <path>` usato da E3.2, E3.10, E3.12.

- [ ] **Step 1: Scrivi il test che fallisce**

```swift
// ios/KiteWatchCore/Tests/KiteWatchCoreTests/LocationSampleMapperTests.swift
import XCTest
@testable import KiteWatchCore

final class LocationSampleMapperTests: XCTestCase {
  let start = Date(timeIntervalSince1970: 1_785_580_200) // 2026-08-01T10:30:00Z

  func fix(_ dtS: Double, lat: Double = 43.0, lon: Double = 10.0,
           speed: Double = 5.0, acc: Double = 4.0) -> GpsFix {
    GpsFix(timestamp: start.addingTimeInterval(dtS), lat: lat, lon: lon,
           speedMs: speed, horizontalAccuracyM: acc)
  }

  // A5: fix in cache anteriore allo start → scartato, non clampato a tMs 0
  func testFixBeforeStartIsDropped() {
    let out = LocationSampleMapper.map(fixes: [fix(-120, lat: 43.2, lon: 10.2)],
                                       startDate: start, now: start, previous: nil)
    XCTAssertTrue(out.isEmpty)
  }

  // A5: fix più vecchio di maxFixAgeS rispetto a `now` → scartato
  func testStaleFixIsDropped() {
    let now = start.addingTimeInterval(30)
    let out = LocationSampleMapper.map(fixes: [fix(20)], startDate: start, now: now, previous: nil)
    XCTAssertTrue(out.isEmpty, "fix di 10 s fa: oltre maxFixAgeS=\(LocationSampleMapper.maxFixAgeS)")
    let fresh = LocationSampleMapper.map(fixes: [fix(28)], startDate: start, now: now, previous: nil)
    XCTAssertEqual(fresh.map { $0.tMs }, [28_000])
  }

  // A30: ogni fix del batch produce un sample, in ordine
  func testEveryFixInBatchIsEmitted() {
    let out = LocationSampleMapper.map(fixes: [fix(1), fix(2), fix(3)],
                                       startDate: start, now: start.addingTimeInterval(3), previous: nil)
    XCTAssertEqual(out.map { $0.tMs }, [1000, 2000, 3000])
  }

  // N232: speed < 0 → derivata da haversine/dt rispetto al sample precedente
  func testInvalidSpeedIsDerivedFromPreviousSample() {
    let prev = LocationSample(tMs: 1000, lat: 43.0, lon: 10.0, speedMs: 5, accuracyM: 4)
    // 0.0001° lat ≈ 11.1 m in 1 s → ~11.1 m/s
    let out = LocationSampleMapper.map(fixes: [fix(2, lat: 43.0001, speed: -1)],
                                       startDate: start, now: start.addingTimeInterval(2), previous: prev)
    XCTAssertEqual(out.count, 1)
    XCTAssertEqual(out[0].speedMs, 11.1, accuracy: 0.2)
  }

  // N232: speed < 0 senza precedente → fix scartato (mai uno 0 inventato)
  func testInvalidSpeedWithoutPreviousIsDropped() {
    let out = LocationSampleMapper.map(fixes: [fix(2, speed: -1)],
                                       startDate: start, now: start.addingTimeInterval(2), previous: nil)
    XCTAssertTrue(out.isEmpty)
  }

  // accuracy < 0 → nil (contratto invariato)
  func testNegativeAccuracyBecomesNil() {
    let out = LocationSampleMapper.map(fixes: [fix(1, acc: -1)],
                                       startDate: start, now: start.addingTimeInterval(1), previous: nil)
    XCTAssertNil(out[0].accuracyM)
  }

  func testHaversineKnownDistance() {
    // 1° di latitudine ≈ 111.19 km
    XCTAssertEqual(Geo.haversineM(43, 10, 44, 10), 111_195, accuracy: 100)
  }
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`cd ios/KiteWatchCore && swift test --filter LocationSampleMapperTests` → `error: cannot find 'GpsFix' in scope` / `cannot find 'LocationSampleMapper' in scope`.

- [ ] **Step 3: Implementazione minima**

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/Geo.swift
import Foundation

public enum Geo {
  /// Speculare a lib/metrics/geo.dart `haversineM`.
  public static func haversineM(_ lat1: Double, _ lon1: Double,
                                _ lat2: Double, _ lon2: Double) -> Double {
    let r = 6_371_000.0
    let dLat = (lat2 - lat1) * .pi / 180
    let dLon = (lon2 - lon1) * .pi / 180
    let a = sin(dLat / 2) * sin(dLat / 2)
      + cos(lat1 * .pi / 180) * cos(lat2 * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
    return 2 * r * atan2(a.squareRoot(), (1 - a).squareRoot())
  }
}
```

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/LocationSampleMapper.swift
import Foundation

/// Fix GPS grezzo, indipendente da CoreLocation (testabile su macOS).
public struct GpsFix: Equatable {
  public let timestamp: Date
  public let lat: Double
  public let lon: Double
  /// < 0 = non disponibile (contratto CLLocation.speed).
  public let speedMs: Double
  /// < 0 = non valida (contratto CLLocation.horizontalAccuracy).
  public let horizontalAccuracyM: Double

  public init(timestamp: Date, lat: Double, lon: Double, speedMs: Double, horizontalAccuracyM: Double) {
    self.timestamp = timestamp; self.lat = lat; self.lon = lon
    self.speedMs = speedMs; self.horizontalAccuracyM = horizontalAccuracyM
  }
}

/// Mappa un batch CLLocation → LocationSample (audit A5/A30/N232):
/// - scarta i fix antecedenti a `startDate` (fix in cache di casa) e quelli
///   più vecchi di `maxFixAgeS` rispetto a `now`;
/// - emette UN sample per fix, nell'ordine di consegna;
/// - speed < 0: derivata da haversine/dt sul sample precedente; senza
///   precedente il fix viene scartato (mai uno 0 inventato).
public enum LocationSampleMapper {
  public static let maxFixAgeS = 5.0
  /// Velocità derivata oltre questa soglia = fix implausibile (speculare a
  /// kMaxPlausibleSpeedMs Dart).
  public static let maxPlausibleSpeedMs = 40.0

  public static func map(fixes: [GpsFix], startDate: Date, now: Date,
                         previous: LocationSample?) -> [LocationSample] {
    var out: [LocationSample] = []
    var prev = previous
    for fix in fixes {
      let dt = fix.timestamp.timeIntervalSince(startDate)
      guard dt >= 0 else { continue }
      guard now.timeIntervalSince(fix.timestamp) <= maxFixAgeS else { continue }
      let tMs = Int(dt * 1000)
      let accuracyM: Double? = fix.horizontalAccuracyM < 0 ? nil : fix.horizontalAccuracyM

      var speedMs = fix.speedMs
      if speedMs < 0 {
        guard let p = prev, tMs > p.tMs else { continue }
        let dist = Geo.haversineM(p.lat, p.lon, fix.lat, fix.lon)
        speedMs = dist / (Double(tMs - p.tMs) / 1000)
        guard speedMs <= maxPlausibleSpeedMs else { continue }
      }
      let sample = LocationSample(tMs: tMs, lat: fix.lat, lon: fix.lon,
                                  speedMs: speedMs, accuracyM: accuracyM)
      out.append(sample)
      prev = sample
    }
    return out
  }
}
```

```swift
// ios/KiteWatch/Sensors/LocationProvider.swift — sostituire le righe 43-50
  private var lastSample: LocationSample?

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let startDate else { return }
    let fixes = locations.map {
      GpsFix(timestamp: $0.timestamp, lat: $0.coordinate.latitude, lon: $0.coordinate.longitude,
             speedMs: $0.speed, horizontalAccuracyM: $0.horizontalAccuracy)
    }
    let samples = LocationSampleMapper.map(fixes: fixes, startDate: startDate,
                                           now: Date(), previous: lastSample)
    for s in samples {
      lastSample = s
      onSample?(s)
    }
  }
```

In `start()` (riga 28) aggiungere `lastSample = nil` dopo `startDate = Date()`.

```ruby
# tool/add_source_file.rb
#!/usr/bin/env ruby
# Registra un file sorgente in un target del Runner.xcodeproj (i file .swift
# fuori dal package KiteWatchCore non sono raccolti automaticamente).
# Uso: ruby tool/add_source_file.rb <target> <gruppo/sotto/gruppo> <path relativo a ios/>
#   es. ruby tool/add_source_file.rb KiteWatch KiteWatch/Sensors KiteWatch/Sensors/Foo.swift
#       ruby tool/add_source_file.rb Runner Runner Runner/WatchInbox.swift
# Idempotente: se il file è già nel target non fa nulla.
require 'xcodeproj'

target_name, group_path, file_path = ARGV
abort('uso: add_source_file.rb <target> <gruppo> <path>') unless file_path

proj = Xcodeproj::Project.open('ios/Runner.xcodeproj')
target = proj.targets.find { |t| t.name == target_name } or abort("target #{target_name} non trovato")
group = proj.main_group.find_subpath(group_path, true)
group.set_source_tree('<group>')
basename = File.basename(file_path)
if target.source_build_phase.files_references.any? { |r| r.display_name == basename }
  puts "già presente: #{basename}"
  exit 0
end
ref = group.files.find { |f| f.display_name == basename } || group.new_file(basename)
target.add_file_references([ref])
proj.save
puts "OK: #{file_path} → #{target_name}"
```

- [ ] **Step 4: Esegui e verifica che passi**

`cd ios/KiteWatchCore && swift test` → tutte le suite verdi incluse le 7 nuove di `LocationSampleMapperTests`. Poi `xcodebuild -project ios/Runner.xcodeproj -scheme KiteWatch -destination 'generic/platform=watchOS Simulator' build CODE_SIGNING_ALLOWED=NO` → `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**

```
git add ios/KiteWatchCore/Sources/KiteWatchCore/LocationSampleMapper.swift ios/KiteWatchCore/Sources/KiteWatchCore/Geo.swift ios/KiteWatchCore/Tests/KiteWatchCoreTests/LocationSampleMapperTests.swift ios/KiteWatch/Sensors/LocationProvider.swift tool/add_source_file.rb
git commit -m "fix(watch): scarta fix GPS anteriori/vecchi, emetti tutto il batch, deriva speed invalida (A5, A30, N232)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E3.2: WorkoutController — errore HealthKit propagato, recovery post-crash, builder catturato

**Chiude:** A6, N151, N169
**Files:**
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift:38-41` (protocollo `WorkoutControlling`), `:95-117` (`start`), nuovo `resume(draft:events:)`, `:79-83` (`onWorkoutFailure`)
- Modify: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecorderTests.swift:24-33` (fake) + 2 test nuovi
- Modify: `ios/KiteWatch/Sensors/WorkoutController.swift:23-106`
- Modify: `ios/KiteWatch/AppModel.swift:7-11` (stato), `:100-155` (`beginSession`), nuovo `resumeAfterCrash()`, `:156-186` (`stop`)
- Modify: `ios/KiteWatch/KiteWatchApp.swift:4-7` (`WKApplicationDelegateAdaptor`)
- Create: `ios/KiteWatch/WatchAppDelegate.swift` (registrato con `ruby tool/add_source_file.rb KiteWatch KiteWatch KiteWatch/WatchAppDelegate.swift`)
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecorderTests.swift`
**Interfaces:**
- Consumes: `CrashSafeStore.recover(fileURL:)`, `PayloadAssembler`, `SessionSummaryDraft`.
- Produces: `WorkoutControlling { var onFailure: ((Error) -> Void)? { get set }; func begin(sport:) throws; func end(); func resume(recovered: Any) }` (il parametro è `Any` per non importare HealthKit nel package: il tipo reale è `HKWorkoutSession`); `SessionRecorder.onWorkoutFailure: ((Error) -> Void)?`; `SessionRecorder.resume(draft: SessionSummaryDraft, events: [StoreEvent], recovered: Any) throws`; `AppModel.lastError: WatchError?` con `public enum WatchError: Equatable { case workoutFailed(String); case startFailed(String) }`; `AppModel.notice: String?` ("Sessione ripresa"). Usati da E3.3 (`WatchError` esteso), E3.7/E3.8 (banner in view).

- [ ] **Step 1: Scrivi il test che fallisce**

```swift
// ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecorderTests.swift — sostituire FakeWorkoutController (righe 24-33)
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

// aggiungere in fondo alla classe SessionRecorderTests:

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
    let draft = SessionSummaryDraft(id: "crash-1", sport: .wing, startedAt: "2026-08-01T10:30:00.000Z")
    let events: [StoreEvent] = [
      .started(draft),
      .track(TrackPoint(tMs: 1000, lat: 43, lon: 10, speedMs: 5)),
    ]
    let recorder = makeRecorder(location, motion, workout, storeURL: storeURL)

    try recorder.resume(draft: draft, events: events, recovered: "hk-session")
    location.emit(LocationSample(tMs: 7000, lat: 43.001, lon: 10.001, speedMs: 6, accuracyM: 4))
    let payload = try recorder.stop()

    XCTAssertEqual(payload.summary.id, "crash-1")
    XCTAssertEqual(payload.summary.startedAt, draft.startedAt)
    XCTAssertEqual(payload.track.map { $0.tMs }, [1000, 7000])
    XCTAssertEqual(payload.summary.durationS, 7)
    XCTAssertEqual(workout.resumedWith as? String, "hk-session")
    XCTAssertNil(workout.beganSport, "resume non deve aprire una nuova HKWorkoutSession")
    XCTAssertEqual(location.startCount, 1)
    // lo store contiene solo il nuovo evento: i vecchi restano nel file originale, non ri-appesi
    let recovered = CrashSafeStore.recover(fileURL: storeURL)
    XCTAssertEqual(recovered.count, 1)
  }
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`cd ios/KiteWatchCore && swift test --filter SessionRecorderTests` → `error: type 'FakeWorkoutController' does not conform to protocol 'WorkoutControlling'` è assente; l'errore atteso è `value of type 'SessionRecorder' has no member 'onWorkoutFailure'` e `has no member 'resume'`.

- [ ] **Step 3: Implementazione minima**

```swift
// SessionRecorder.swift — protocollo (righe 38-41)
public protocol WorkoutControlling: AnyObject {
  /// Invocato dal wrapper HealthKit quando la HKWorkoutSession termina per
  /// errore (audit A6): il recorder ferma i sensori e propaga a chi lo osserva.
  var onFailure: ((Error) -> Void)? { get set }
  func begin(sport: Sport) throws
  func end()
  /// Riaggancia una HKWorkoutSession recuperata dal sistema (N151). `Any`
  /// perché il package non importa HealthKit: il tipo reale è HKWorkoutSession.
  func resume(recovered: Any)
}

// SessionRecorder.swift — nuove proprietà accanto a onTick (riga 83)
  public var onWorkoutFailure: ((Error) -> Void)?
  private var sensorsRunning = false

// SessionRecorder.swift — start(sport:) riga 110-116 diventa:
    try workout.begin(sport: sport)
    store.append(.started(SessionSummaryDraft(id: id, sport: sport, startedAt: startedAt)))
    attachSensors()

// nuovo metodo pubblico dopo start:
  /// Recovery post-crash (N151): riprende la sessione `draft` dagli eventi
  /// già persistiti (letti dallo stesso file, che continua a essere lo store:
  /// il chiamante passa un `CrashSafeStore` sullo STESSO URL, così i nuovi
  /// eventi vengono appesi e non c'è né perdita né duplicazione).
  public func resume(draft: SessionSummaryDraft, events: [StoreEvent], recovered: Any) throws {
    id = draft.id
    sport = draft.sport
    startedAt = draft.startedAt
    trackPoints = []; imuWindows = []; jumps = []
    lastJump = nil; lastAltM = nil; lastTMs = 0; lastFlushTMs = 0
    distanceM = 0; lastLocationTMs = nil
    jumpDetector = JumpDetector(); imuAggregator = ImuAggregator()
    for e in events {
      switch e {
      case .started: break
      case .track(let p):
        trackPoints.append(p); updateLastTMs(p.tMs); lastLocationTMs = p.tMs
      case .imu(let w):
        imuWindows.append(w); updateLastTMs(w.tMs)
      case .jump(let j):
        jumps.append(j); lastJump = j
      }
    }
    lastFlushTMs = lastTMs
    workout.resume(recovered: recovered)
    attachSensors()
  }

  private func attachSensors() {
    workout.onFailure = { [weak self] error in
      guard let self, self.sensorsRunning else { return }
      self.location.stop()
      self.motion.stop()
      self.sensorsRunning = false
      self.onWorkoutFailure?(error)
    }
    location.onSample = { [weak self] sample in self?.handle(sample) }
    motion.onSample = { [weak self] sample in self?.handle(sample) }
    location.start()
    motion.start()
    sensorsRunning = true
  }

// stop() righe 120-122 diventano:
    if sensorsRunning {
      location.stop()
      motion.stop()
      sensorsRunning = false
    }
    workout.end()
```

```swift
// ios/KiteWatch/Sensors/WorkoutController.swift — modifiche
final class WorkoutController: NSObject, WorkoutControlling, HKWorkoutSessionDelegate {
  var onFailure: ((Error) -> Void)?
  private let healthStore = HKHealthStore()
  private var session: HKWorkoutSession?
  private var builder: HKLiveWorkoutBuilder?
  /// N169: `begin` rifiutato finché il `finishWorkout` precedente non ha completato.
  private var finishing = false

  struct BusyError: LocalizedError {
    var errorDescription: String? { "Salvataggio della sessione precedente in corso" }
  }

  func begin(sport: Sport) throws {
    guard !finishing else { throw BusyError() }
    // … corpo invariato (righe 47-72) …
  }

  /// N151: riaggancia la sessione consegnata da `recoverActiveWorkoutSession`.
  func resume(recovered: Any) {
    guard let session = recovered as? HKWorkoutSession else { return }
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
```

```swift
// ios/KiteWatch/AppModel.swift — aggiunte
public enum WatchError: Equatable {
  case workoutFailed(String)
  case startFailed(String)
}

  public private(set) var lastError: WatchError?
  public private(set) var notice: String?

  public func clearError() { lastError = nil; notice = nil }

// in beginSession, dopo recorder.onJump (riga 130):
    recorder.onWorkoutFailure = { [weak self] error in
      DispatchQueue.main.async {
        guard let self else { return }
        self.lastError = .workoutFailed(error.localizedDescription)
        self.stop()   // chiude il payload con quanto raccolto e va a .summary
      }
    }
// nel catch di beginSession (riga 143-152) sostituire il commento con:
      workoutLog.error("beginSession fallita: \(error.localizedDescription, privacy: .public)")
      lastError = .startFailed(error.localizedDescription)
// (aggiungere `import os.log` e `private let workoutLog = Logger(subsystem: "com.enzocorsiero.kite.watch", category: "AppModel")` in testa al file)

  /// N151: chiamato da WatchAppDelegate.handleActiveWorkoutRecovery e in init.
  public func resumeAfterCrash() {
    workoutController.recoverActiveSession { [weak self] hkSession in
      guard let hkSession else { return }
      DispatchQueue.main.async { self?.resume(recovered: hkSession) }
    }
  }

  private func resume(recovered hkSession: HKWorkoutSession) {
    guard state == .idle, !isStarting else { return }
    // il file .active più recente è la sessione interrotta (E3.4 introduce l'estensione)
    guard let url = Self.activeStoreFiles().max(by: { Self.modified($0) < Self.modified($1) }),
          case let events = CrashSafeStore.recover(fileURL: url),
          case .started(let draft)? = events.first else {
      workoutController.discardRecovered(hkSession)
      return
    }
    let store = CrashSafeStore(fileURL: url)
    currentStore = store
    let recorder = SessionRecorder(location: locationProvider, motion: motionProvider,
                                    workout: workoutController, store: store)
    wire(recorder)   // estrarre in un helper le assegnazioni onTick/onJump/onWorkoutFailure di beginSession
    do {
      try recorder.resume(draft: draft, events: events, recovered: hkSession)
      self.recorder = recorder
      state = .recording
      notice = "Sessione ripresa"
    } catch {
      workoutLog.error("resume fallita: \(error.localizedDescription, privacy: .public)")
      workoutController.discardRecovered(hkSession)
      lastError = .startFailed(error.localizedDescription)
    }
  }
```

```swift
// ios/KiteWatch/WatchAppDelegate.swift
import WatchKit

/// watchOS rilancia l'app dopo un crash con workout attivo e chiama questo
/// hook (N151): l'AppModel è un singleton di processo esposto da KiteWatchApp.
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
  func handleActiveWorkoutRecovery() {
    KiteWatchApp.sharedModel?.resumeAfterCrash()
  }
}

// ios/KiteWatch/KiteWatchApp.swift — righe 4-7
@main
struct KiteWatchApp: App {
  @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var delegate
  @State private var model: AppModel
  static private(set) weak var sharedModel: AppModel?

  init() {
    let m = AppModel()
    _model = State(initialValue: m)
    Self.sharedModel = m
  }
```

`AppModel.init` chiama `resumeAfterCrash()` in coda (dopo la sweep, vedi E3.4 per l'ordine).

- [ ] **Step 4: Esegui e verifica che passi**

`cd ios/KiteWatchCore && swift test` → verdi (8 test in `SessionRecorderTests`). `xcodebuild -project ios/Runner.xcodeproj -scheme KiteWatch -destination 'generic/platform=watchOS Simulator' build CODE_SIGNING_ALLOWED=NO` → `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**

```
git add ios/KiteWatchCore ios/KiteWatch ios/Runner.xcodeproj/project.pbxproj
git commit -m "fix(watch): errore HKWorkoutSession propagato, recovery workout dopo crash, builder catturato (A6, N151, N169)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E3.3: Permessi Posizione/HealthKit prima di registrare, errori di avvio visibili

**Chiude:** N55, N156, N307
**Files:**
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/StartGate.swift`
- Create: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/StartGateTests.swift`
- Modify: `ios/KiteWatch/Sensors/LocationProvider.swift:20-37` (`requestAuthorization` async, `authorizationStatus`, delegate `locationManagerDidChangeAuthorization`/`didFailWithError`)
- Modify: `ios/KiteWatch/Sensors/WorkoutController.swift:43-45` (`requestAuthorization` ritorna lo stato)
- Modify: `ios/KiteWatch/AppModel.swift:7-11` (stato `.requestingPermissions`), `:87-98` (`start`), `:133-143` (Water Lock dopo i prompt)
- Modify: `ios/KiteWatch/Views/StartView.swift:13-36` (alert errore)
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/StartGateTests.swift`
**Interfaces:**
- Consumes: `WatchError` (E3.2).
- Produces: `public enum PermissionState { case notDetermined, denied, authorized }`; `public enum StartGate { static func check(location: PermissionState, health: PermissionState) -> StartBlocker? }`; `public enum StartBlocker: Equatable { case locationDenied, healthDenied, locationPending }`; `SessionState.requestingPermissions`; `WatchError.permissionDenied(StartBlocker)`; `LocationProvider.authorizationState: PermissionState`, `func requestAuthorization() async -> PermissionState`; `WorkoutController.requestAuthorization() async -> PermissionState`.

- [ ] **Step 1: Scrivi il test che fallisce**

```swift
// ios/KiteWatchCore/Tests/KiteWatchCoreTests/StartGateTests.swift
import XCTest
@testable import KiteWatchCore

final class StartGateTests: XCTestCase {
  func testBothAuthorizedCanStart() {
    XCTAssertNil(StartGate.check(location: .authorized, health: .authorized))
  }
  func testLocationDeniedBlocks() {
    XCTAssertEqual(StartGate.check(location: .denied, health: .authorized), .locationDenied)
  }
  func testHealthDeniedBlocks() {
    XCTAssertEqual(StartGate.check(location: .authorized, health: .denied), .healthDenied)
  }
  func testLocationStillPendingBlocksBeforeHealth() {
    // senza posizione non esiste sessione: la posizione ha precedenza sul messaggio
    XCTAssertEqual(StartGate.check(location: .notDetermined, health: .denied), .locationPending)
  }
  func testBlockerMessagesAreUserFacing() {
    XCTAssertEqual(StartBlocker.locationDenied.message, "Posizione disattivata: abilitala in Impostazioni › Privacy › Posizione › Kite")
    XCTAssertEqual(StartBlocker.healthDenied.message, "Salute non autorizzata: abilita Kite in Impostazioni › Salute")
    XCTAssertEqual(StartBlocker.locationPending.message, "In attesa del permesso Posizione…")
  }
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`cd ios/KiteWatchCore && swift test --filter StartGateTests` → `cannot find 'StartGate' in scope`.

- [ ] **Step 3: Implementazione minima**

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/StartGate.swift
/// Stato permesso, indipendente da CoreLocation/HealthKit (mappato dai wrapper).
public enum PermissionState: Equatable { case notDetermined, denied, authorized }

public enum StartBlocker: Equatable {
  case locationDenied, healthDenied, locationPending

  public var message: String {
    switch self {
    case .locationDenied: return "Posizione disattivata: abilitala in Impostazioni › Privacy › Posizione › Kite"
    case .healthDenied: return "Salute non autorizzata: abilita Kite in Impostazioni › Salute"
    case .locationPending: return "In attesa del permesso Posizione…"
    }
  }
}

/// N156/N307: una sessione parte SOLO con posizione e HealthKit concessi.
public enum StartGate {
  public static func check(location: PermissionState, health: PermissionState) -> StartBlocker? {
    switch location {
    case .denied: return .locationDenied
    case .notDetermined: return .locationPending
    case .authorized: break
    }
    return health == .denied ? .healthDenied : nil
  }
}
```

```swift
// ios/KiteWatch/Sensors/LocationProvider.swift — sostituire righe 20-26 e aggiungere delegate
  private var authContinuation: CheckedContinuation<PermissionState, Never>?
  private let locationLog = Logger(subsystem: "com.enzocorsiero.kite.watch", category: "LocationProvider")

  var authorizationState: PermissionState { Self.map(manager.authorizationStatus) }

  /// Mostra il prompt "when in use" e attende la risposta (N156: prima era
  /// fire-and-forget e la sessione partiva con il prompt ancora aperto).
  func requestAuthorization() async -> PermissionState {
    let current = authorizationState
    guard current == .notDetermined else { return current }
    return await withCheckedContinuation { cont in
      authContinuation = cont
      manager.requestWhenInUseAuthorization()
    }
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    let state = Self.map(manager.authorizationStatus)
    guard state != .notDetermined, let cont = authContinuation else { return }
    authContinuation = nil
    cont.resume(returning: state)
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    locationLog.error("CLLocationManager error: \(error.localizedDescription, privacy: .public)")
  }

  private static func map(_ s: CLAuthorizationStatus) -> PermissionState {
    switch s {
    case .notDetermined: return .notDetermined
    case .denied, .restricted: return .denied
    case .authorizedAlways, .authorizedWhenInUse: return .authorized
    @unknown default: return .denied
    }
  }
// in start() rimuovere la riga 30 `manager.requestWhenInUseAuthorization()` (già gestita sopra); aggiungere `import os.log`.
```

```swift
// ios/KiteWatch/Sensors/WorkoutController.swift — sostituire righe 43-45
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
```

```swift
// ios/KiteWatch/AppModel.swift
public enum SessionState: Equatable {
  case idle
  case requestingPermissions
  case recording
  case summary(WatchPayload)
}
public enum WatchError: Equatable {
  case workoutFailed(String)
  case startFailed(String)
  case permissionDenied(StartBlocker)
}

  public func start(sport: Sport) {
    guard state == .idle, !isStarting else { return }
    isStarting = true
    lastError = nil
    state = .requestingPermissions
    Task { @MainActor in
      let loc = await self.locationProvider.requestAuthorization()
      let health = await self.workoutController.requestAuthorization()
      if let blocker = StartGate.check(location: loc, health: health) {
        self.lastError = .permissionDenied(blocker)
        self.state = .idle
        self.isStarting = false
        return
      }
      self.beginSession(sport: sport)
    }
  }
// in beginSession: `WKInterfaceDevice.current().enableWaterLock()` resta dopo `state = .recording` — ora i prompt sono già chiusi perché `start` li ha attesi (N156).
// nel catch di beginSession: `state = .idle` invariato.
```

```swift
// ios/KiteWatch/Views/StartView.swift — body: avvolgere il VStack con
    .alert("Impossibile avviare", isPresented: Binding(
      get: { model.lastError != nil }, set: { if !$0 { model.clearError() } })) {
      Button("OK", role: .cancel) { model.clearError() }
    } message: {
      Text(errorText)
    }
// e in KiteWatchApp aggiungere il ramo `.requestingPermissions`: `ProgressView("Permessi…")`.

  private var errorText: String {
    switch model.lastError {
    case .permissionDenied(let b): return b.message
    case .startFailed(let m): return "Avvio fallito: \(m)"
    case .workoutFailed(let m): return "Sessione interrotta da Salute: \(m)"
    case nil: return ""
    }
  }
```

- [ ] **Step 4: Esegui e verifica che passi**

`cd ios/KiteWatchCore && swift test` → verdi (5 nuovi). `xcodebuild -project ios/Runner.xcodeproj -scheme KiteWatch -destination 'generic/platform=watchOS Simulator' build CODE_SIGNING_ALLOWED=NO` → `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**

```
git add ios/KiteWatchCore ios/KiteWatch
git commit -m "fix(watch): attende i permessi prima di registrare e mostra gli errori di avvio (N55, N156, N307)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E3.4: SessionRecovery nel package — sweep esclusiva dalla sessione viva, flush con rollback

**Chiude:** A29, N230
**Files:**
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecovery.swift`
- Create: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecoveryTests.swift`
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/CrashSafeStore.swift:21-56` (offset pre-flush + truncate su errore, `fileURL` pubblico, writer iniettabile)
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/PayloadAssembler.swift:38-51` (dedup per tMs/tTakeoffMs)
- Modify: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/CrashSafeStoreTests.swift` (+1 test), `PayloadAssemblerTests.swift` (+1 test)
- Modify: `ios/KiteWatch/AppModel.swift:57-77` (init: `recoveryTask`), `:88-98` (`start` attende la sweep), `:156-186` (`stop`: rename `.active`→`.jsonl` se enqueue fallisce), `:196-248` (`newStoreFileURL` con estensione `.active`, `recoverCrashedSessions` rimossa)
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecoveryTests.swift`, `CrashSafeStoreTests.swift`
**Interfaces:**
- Consumes: `TransferOutbox.enqueue`, `CrashSafeStore.recover`, `PayloadAssembler.assemble`.
- Produces: `public enum SessionRecovery { static let activeExtension = "active"; static let pendingExtension = "jsonl"; static func sweep(directory: URL, outbox: TransferOutbox, now: Date = Date()) -> [SweepOutcome] }`; `public struct SweepOutcome: Equatable { let file: URL; let result: Result }` con `enum Result: Equatable { case enqueued(sessionId: String), skippedEmpty, skippedActive, enqueueFailed(String) }`; `CrashSafeStore.fileURL` pubblico; `CrashSafeStore.init(fileURL:appendWriter:)`; `AppModel.recoveryTask: Task<Void, Never>`; `AppModel.activeStoreFiles() -> [URL]` (usata da E3.2 `resume`).

Invariante (sostituisce la nota di `AppModel:209-219`): `session-<UUID>.active` = sessione viva o interrotta da crash (mai toccata dalla sweep se ha un `.started` più recente di 10 s, e mai mentre un recorder è vivo perché `start()` attende `recoveryTask`); `session-<UUID>.jsonl` = sessione chiusa il cui enqueue è fallito, sempre recuperabile.

- [ ] **Step 1: Scrivi il test che fallisce**

```swift
// ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecoveryTests.swift
import XCTest
@testable import KiteWatchCore

final class SessionRecoveryTests: XCTestCase {
  func tempDir() -> URL {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try! FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
  }

  func write(_ events: [StoreEvent], to url: URL) throws {
    let s = CrashSafeStore(fileURL: url)
    events.forEach { s.append($0) }
    try s.flush()
  }

  let draft = SessionSummaryDraft(id: "c1", sport: .kite, startedAt: "2026-08-01T10:30:00.000Z")

  // A29: file .jsonl (enqueue fallito) → enqueued e cancellato
  func testPendingJsonlIsEnqueuedAndRemoved() throws {
    let dir = tempDir(); let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: dir.appendingPathComponent("outbox"), sender: sender)
    let file = dir.appendingPathComponent("session-A.jsonl")
    try write([.started(draft), .track(TrackPoint(tMs: 500, lat: 43, lon: 10, speedMs: 5))], to: file)

    let out = SessionRecovery.sweep(directory: dir, outbox: outbox)

    XCTAssertEqual(out, [SweepOutcome(file: file, result: .enqueued(sessionId: "c1"))])
    XCTAssertEqual(sender.sentSessionIds, ["c1"])
    XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
  }

  // A29: file .active modificato da poco = sessione viva → intoccato
  func testFreshActiveFileIsLeftAlone() throws {
    let dir = tempDir(); let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: dir.appendingPathComponent("outbox"), sender: sender)
    let file = dir.appendingPathComponent("session-B.active")
    try write([.started(draft), .track(TrackPoint(tMs: 500, lat: 43, lon: 10, speedMs: 5))], to: file)

    let out = SessionRecovery.sweep(directory: dir, outbox: outbox, now: Date())

    XCTAssertEqual(out, [SweepOutcome(file: file, result: .skippedActive)])
    XCTAssertTrue(sender.sentSessionIds.isEmpty)
    XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
  }

  // A29: file .active vecchio (crash) → recuperato come una .jsonl
  func testStaleActiveFileIsRecovered() throws {
    let dir = tempDir(); let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: dir.appendingPathComponent("outbox"), sender: sender)
    let file = dir.appendingPathComponent("session-C.active")
    try write([.started(draft), .imu(ImuWindow(tMs: 0, vertPeakG: 1, vertRmsG: 0, baroAltM: 0))], to: file)

    let out = SessionRecovery.sweep(directory: dir, outbox: outbox, now: Date().addingTimeInterval(120))

    XCTAssertEqual(out.first?.result, .enqueued(sessionId: "c1"))
    XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
  }

  // solo .started, nessun campione → lasciato, non enqueued
  func testStartedOnlyIsSkipped() throws {
    let dir = tempDir(); let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: dir.appendingPathComponent("outbox"), sender: sender)
    let file = dir.appendingPathComponent("session-D.jsonl")
    try write([.started(draft)], to: file)

    XCTAssertEqual(SessionRecovery.sweep(directory: dir, outbox: outbox).first?.result, .skippedEmpty)
    XCTAssertTrue(sender.sentSessionIds.isEmpty)
  }
}
```

```swift
// CrashSafeStoreTests.swift — aggiungere (N230)
  struct DiskFull: Error {}

  func testFailedFlushRollsBackAndDoesNotDuplicateOnRetry() throws {
    let url = tempFile()
    var failNext = false
    // writer iniettato: scrive metà dei byte poi lancia, come un write parziale reale
    let store = CrashSafeStore(fileURL: url) { fileURL, data in
      let h = try FileHandle(forWritingTo: fileURL)
      defer { try? h.close() }
      h.seekToEndOfFile()
      if failNext {
        failNext = false
        try h.write(contentsOf: data.prefix(data.count / 2))
        throw DiskFull()
      }
      try h.write(contentsOf: data)
    }
    store.append(.track(TrackPoint(tMs: 0, lat: 43, lon: 10, speedMs: 5)))
    try store.flush()
    store.append(.track(TrackPoint(tMs: 1000, lat: 43, lon: 10, speedMs: 6)))
    store.append(.jump(Jump(tTakeoffMs: 900, airtimeMs: 700, heightM: 2.1, landingPeakG: 3)))
    failNext = true
    XCTAssertThrowsError(try store.flush())
    try store.flush() // retry con lo stesso buffer

    let recovered = CrashSafeStore.recover(fileURL: url)
    XCTAssertEqual(recovered.count, 3, "nessun evento duplicato dopo il retry")
    XCTAssertEqual(recovered.filter { if case .jump = $0 { return true }; return false }.count, 1)
  }
```

```swift
// PayloadAssemblerTests.swift — aggiungere
  func testAssembleDeduplicatesEventsByTimestamp() {
    let draft = SessionSummaryDraft(id: "d", sport: .kite, startedAt: "2026-08-03T09:00:00.000Z")
    let p = TrackPoint(tMs: 100, lat: 43, lon: 10, speedMs: 4)
    let j = Jump(tTakeoffMs: 500, airtimeMs: 700, heightM: 1.5, landingPeakG: 3)
    let w = ImuWindow(tMs: 0, vertPeakG: 1, vertRmsG: 0, baroAltM: 0)
    let payload = PayloadAssembler.assemble(events: [.started(draft), .track(p), .track(p), .jump(j), .jump(j), .imu(w), .imu(w)])
    XCTAssertEqual(payload?.track.count, 1)
    XCTAssertEqual(payload?.jumpsOnDevice.count, 1)
    XCTAssertEqual(payload?.imu.count, 1)
  }
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`cd ios/KiteWatchCore && swift test` → `cannot find 'SessionRecovery' in scope`; `extra trailing closure passed in call` su `CrashSafeStore(fileURL:) { … }`; `testAssembleDeduplicatesEventsByTimestamp` → `XCTAssertEqual failed: ("2") is not equal to ("1")`.

- [ ] **Step 3: Implementazione minima**

```swift
// CrashSafeStore.swift — classe riscritta (righe 21-56)
public final class CrashSafeStore {
  public typealias AppendWriter = (URL, Data) throws -> Void

  public let fileURL: URL
  private var buffer: [StoreEvent] = []
  private let encoder = JSONEncoder()
  private let appendWriter: AppendWriter

  /// `appendWriter` iniettabile solo per i test (simulazione di write
  /// parziale); di default appende con FileHandle.
  public init(fileURL: URL, appendWriter: AppendWriter? = nil) {
    self.fileURL = fileURL
    self.appendWriter = appendWriter ?? Self.defaultAppend
  }

  public func append(_ e: StoreEvent) { buffer.append(e) }

  /// N230: su errore di scrittura il file viene troncato all'offset
  /// pre-flush, così il retry con lo stesso buffer non duplica mai eventi.
  public func flush() throws {
    guard !buffer.isEmpty else { return }
    var data = Data()
    for e in buffer {
      data.append(try encoder.encode(e))
      data.append(0x0A)
    }
    if FileManager.default.fileExists(atPath: fileURL.path) {
      let sizeBefore = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? UInt64) ?? 0
      do {
        try appendWriter(fileURL, data)
      } catch {
        if let h = try? FileHandle(forWritingTo: fileURL) {
          try? h.truncate(atOffset: sizeBefore)
          try? h.close()
        }
        throw error
      }
    } else {
      try data.write(to: fileURL, options: .atomic)
    }
    buffer.removeAll()
  }

  private static func defaultAppend(_ url: URL, _ data: Data) throws {
    let h = try FileHandle(forWritingTo: url)
    defer { try? h.close() }
    h.seekToEndOfFile()
    try h.write(contentsOf: data)
  }

  public static func recover(fileURL: URL) -> [StoreEvent] { /* invariato */ }
  public func clear() throws { /* invariato */ }
}
```

```swift
// PayloadAssembler.swift — nel loop (righe 38-51) dedup:
    var seenTrack = Set<Int>(), seenImu = Set<Int>(), seenJump = Set<Int>()
    for event in events {
      switch event {
      case .started(let d): draft = d
      case .track(let point):
        guard seenTrack.insert(point.tMs).inserted else { continue }
        track.append(point); if point.tMs > lastTMs { lastTMs = point.tMs }
      case .imu(let window):
        guard seenImu.insert(window.tMs).inserted else { continue }
        imu.append(window); if window.tMs > lastTMs { lastTMs = window.tMs }
      case .jump(let jump):
        guard seenJump.insert(jump.tTakeoffMs).inserted else { continue }
        jumps.append(jump)
      }
    }
```

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecovery.swift
import Foundation

public struct SweepOutcome: Equatable {
  public enum Result: Equatable {
    case enqueued(sessionId: String), skippedEmpty, skippedActive, enqueueFailed(String)
  }
  public let file: URL
  public let result: Result
  public init(file: URL, result: Result) { self.file = file; self.result = result }
}

/// Sweep post-crash estratta da AppModel (A29/N5). Un file `.active` è la
/// sessione viva se modificato negli ultimi `activeGraceS` secondi: in quel
/// caso non viene toccato. AppModel garantisce inoltre che nessuna sessione
/// parta finché la sweep non ha finito (`start` attende `recoveryTask`).
public enum SessionRecovery {
  public static let activeExtension = "active"
  public static let pendingExtension = "jsonl"
  public static let activeGraceS: TimeInterval = 10

  public static func sweep(directory: URL, outbox: TransferOutbox, now: Date = Date()) -> [SweepOutcome] {
    guard let files = try? FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
    var outcomes: [SweepOutcome] = []
    for url in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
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
      guard hasStarted, hasSample, let payload = PayloadAssembler.assemble(events: events) else {
        outcomes.append(SweepOutcome(file: url, result: .skippedEmpty)); continue
      }
      do {
        try outbox.enqueue(payload)
        try CrashSafeStore(fileURL: url).clear()
        outcomes.append(SweepOutcome(file: url, result: .enqueued(sessionId: payload.summary.id)))
      } catch {
        outcomes.append(SweepOutcome(file: url, result: .enqueueFailed(error.localizedDescription)))
      }
    }
    return outcomes
  }
}
```

```swift
// ios/KiteWatch/AppModel.swift
  private let recoveryTask: Task<Void, Never>

  public init() {
    transferManager = TransferManager(outboxDirectory: Self.outboxDirectoryURL())
    let outbox = transferManager.outbox!
    let dir = Self.documentsURL()
    recoveryTask = Task.detached(priority: .utility) {
      for o in SessionRecovery.sweep(directory: dir, outbox: outbox) {
        workoutLog.info("recovery \(o.file.lastPathComponent, privacy: .public): \(String(describing: o.result), privacy: .public)")
      }
    }
    Task { @MainActor [weak self] in
      await self?.recoveryTask.value
      self?.resumeAfterCrash()   // E3.2: dopo la sweep, mai in concorrenza
    }
  }

  public func start(sport: Sport) {
    guard state == .idle, !isStarting else { return }
    isStarting = true
    lastError = nil
    state = .requestingPermissions
    Task { @MainActor in
      await self.recoveryTask.value          // A29: sweep e sessione viva mai concorrenti
      let loc = await self.locationProvider.requestAuthorization()
      // … resto invariato da E3.3 …
    }
  }

  // stop(): righe 174-176 diventano
      do {
        try transferManager.outbox.enqueue(payload)
        try? store?.clear()
      } catch {
        workoutLog.error("enqueue fallito: \(error.localizedDescription, privacy: .public)")
        // resta la rete di sicurezza: da .active a .jsonl, raccolto dalla prossima sweep
        if let url = store?.fileURL {
          let pending = url.deletingPathExtension().appendingPathExtension(SessionRecovery.pendingExtension)
          try? FileManager.default.moveItem(at: url, to: pending)
        }
      }

  private static func documentsURL() -> URL {
    FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
  }

  private static func newStoreFileURL() -> URL {
    documentsURL().appendingPathComponent("session-\(UUID().uuidString).\(SessionRecovery.activeExtension)")
  }

  static func activeStoreFiles() -> [URL] {
    ((try? FileManager.default.contentsOfDirectory(at: documentsURL(), includingPropertiesForKeys: nil)) ?? [])
      .filter { $0.lastPathComponent.hasPrefix("session-") && $0.pathExtension == SessionRecovery.activeExtension }
  }
  static func modified(_ url: URL) -> Date {
    (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
  }
// rimuovere `recoverCrashedSessions` (righe 208-248) e `outboxDirectoryURL` usa documentsURL().
```

- [ ] **Step 4: Esegui e verifica che passi**

`cd ios/KiteWatchCore && swift test` → verdi (4 `SessionRecoveryTests`, +1 `CrashSafeStoreTests`, +1 `PayloadAssemblerTests`). `xcodebuild -project ios/Runner.xcodeproj -scheme KiteWatch -destination 'generic/platform=watchOS Simulator' build CODE_SIGNING_ALLOWED=NO` → `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**

```
git add ios/KiteWatchCore ios/KiteWatch/AppModel.swift
git commit -m "fix(watch): sweep di recovery nel package, esclusiva dalla sessione viva; flush con rollback (A29, N230)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E3.5: IdleDetector — auto-stop con conferma al polso, Stop manuale a due passi

**Chiude:** N36, N168
**Files:**
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/IdleDetector.swift`
- Create: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/IdleDetectorTests.swift`
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift:3-16` (+3 soglie)
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift:61-62` (detector), `:163-184` (`handle` location), nuovo `onIdle`
- Modify: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecorderTests.swift` (+1 test)
- Modify: `ios/KiteWatch/AppModel.swift` (`stopPrompt: StopPrompt?`, `requestStop()`, `confirmStop()`, `dismissStopPrompt()`, countdown)
- Modify: `ios/KiteWatch/Views/InSessionView.swift:35-44` (Stop → `requestStop`, `confirmationDialog`)
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/IdleDetectorTests.swift`
**Interfaces:**
- Consumes: `LocationSample`, `WatchThresholds`.
- Produces: `WatchThresholds.idleSpeedMs = 1.5`, `idleAfterMs = 300_000` (5 min fermo), `gpsSilenceAfterMs = 600_000` (10 min senza fix); `public struct IdleDetector { mutating func observe(sample: LocationSample) -> IdleReason?; mutating func tick(nowTMs: Int) -> IdleReason?; mutating func reset() }`; `public enum IdleReason: Equatable { case stationary, noGps }`; `SessionRecorder.onIdle: ((IdleReason) -> Void)?` e `SessionRecorder.tick(nowTMs:)`; `AppModel.stopPrompt: StopPrompt?` con `public enum StopPrompt: Equatable { case manual; case idle(IdleReason, secondsLeft: Int) }`; `AppModel.requestStop()/confirmStop()/dismissStopPrompt()`. E3.7 usa `tick`.

- [ ] **Step 1: Scrivi il test che fallisce**

```swift
// ios/KiteWatchCore/Tests/KiteWatchCoreTests/IdleDetectorTests.swift
import XCTest
@testable import KiteWatchCore

final class IdleDetectorTests: XCTestCase {
  func sample(_ tMs: Int, speed: Double) -> LocationSample {
    LocationSample(tMs: tMs, lat: 43, lon: 10, speedMs: speed, accuracyM: 5)
  }

  func testStationaryForIdleAfterMsEmitsOnce() {
    var d = IdleDetector()
    var fired: [IdleReason] = []
    for t in stride(from: 0, through: WatchThresholds.idleAfterMs + 2000, by: 1000) {
      if let r = d.observe(sample: sample(t, speed: 0.3)) { fired.append(r) }
    }
    XCTAssertEqual(fired, [.stationary], "una sola emissione, non a ogni fix successivo")
  }

  func testMovementResetsStationaryTimer() {
    var d = IdleDetector()
    for t in stride(from: 0, to: WatchThresholds.idleAfterMs - 1000, by: 1000) {
      XCTAssertNil(d.observe(sample: sample(t, speed: 0.3)))
    }
    XCTAssertNil(d.observe(sample: sample(WatchThresholds.idleAfterMs, speed: 6)))   // riparte
    XCTAssertNil(d.observe(sample: sample(WatchThresholds.idleAfterMs + 1000, speed: 0.3)))
    XCTAssertNil(d.observe(sample: sample(2 * WatchThresholds.idleAfterMs - 1000, speed: 0.3)))
  }

  func testNoGpsForGpsSilenceAfterMsEmitsViaTick() {
    var d = IdleDetector()
    XCTAssertNil(d.observe(sample: sample(0, speed: 6)))
    XCTAssertNil(d.tick(nowTMs: WatchThresholds.gpsSilenceAfterMs - 1000))
    XCTAssertEqual(d.tick(nowTMs: WatchThresholds.gpsSilenceAfterMs + 1000), .noGps)
    XCTAssertNil(d.tick(nowTMs: WatchThresholds.gpsSilenceAfterMs + 2000), "una sola volta")
  }

  func testResetAfterUserDismissRearmsDetector() {
    var d = IdleDetector()
    for t in stride(from: 0, through: WatchThresholds.idleAfterMs, by: 1000) {
      _ = d.observe(sample: sample(t, speed: 0.3))
    }
    d.reset()
    XCTAssertNil(d.observe(sample: sample(WatchThresholds.idleAfterMs + 1000, speed: 0.3)))
    XCTAssertEqual(d.observe(sample: sample(2 * WatchThresholds.idleAfterMs + 1000, speed: 0.3)), .stationary)
  }
}
```

```swift
// SessionRecorderTests.swift — aggiungere
  // MARK: (9) N36 — onIdle dal recorder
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
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`cd ios/KiteWatchCore && swift test` → `cannot find 'IdleDetector' in scope`, `has no member 'idleAfterMs'`, `has no member 'onIdle'`.

- [ ] **Step 3: Implementazione minima**

```swift
// WatchThresholds.swift — aggiungere
  /// Sotto questa velocità il rider è fermo (speculare a kMovingSpeedMs Dart).
  public static let idleSpeedMs = 1.5
  /// Fermo continuo oltre cui proporre lo stop (ms).
  public static let idleAfterMs = 300_000
  /// Nessun fix GPS oltre cui proporre lo stop (ms; watch in tasca/spento).
  public static let gpsSilenceAfterMs = 600_000
```

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/IdleDetector.swift
public enum IdleReason: Equatable { case stationary, noGps }

/// N36: rileva "sessione finita e dimenticata". Emette una sola volta per
/// condizione; `reset()` (utente ha risposto "continua") riarma.
public struct IdleDetector {
  private var stationarySinceTMs: Int?
  private var lastFixTMs: Int?
  private var stationaryFired = false
  private var noGpsFired = false

  public init() {}

  public mutating func observe(sample: LocationSample) -> IdleReason? {
    lastFixTMs = sample.tMs
    noGpsFired = false
    if sample.speedMs >= WatchThresholds.idleSpeedMs {
      stationarySinceTMs = nil
      stationaryFired = false
      return nil
    }
    let since = stationarySinceTMs ?? sample.tMs
    stationarySinceTMs = since
    if !stationaryFired, sample.tMs - since >= WatchThresholds.idleAfterMs {
      stationaryFired = true
      return .stationary
    }
    return nil
  }

  public mutating func tick(nowTMs: Int) -> IdleReason? {
    guard let last = lastFixTMs, !noGpsFired,
          nowTMs - last >= WatchThresholds.gpsSilenceAfterMs else { return nil }
    noGpsFired = true
    return .noGps
  }

  public mutating func reset() {
    stationarySinceTMs = nil
    stationaryFired = false
    noGpsFired = false
  }
}
```

```swift
// SessionRecorder.swift
  private var idleDetector = IdleDetector()
  public var onIdle: ((IdleReason) -> Void)?

  // in start()/resume(): idleDetector = IdleDetector()
  // in handle(_ sample: LocationSample), dopo onTick:
    if let reason = idleDetector.observe(sample: sample) { onIdle?(reason) }

  /// Clock esterno 1 Hz (E3.7 lo alimenta da un Timer): serve per la
  /// condizione "nessun fix" che per definizione non arriva dai campioni.
  public func tick(nowTMs: Int) {
    if let reason = idleDetector.tick(nowTMs: nowTMs) { onIdle?(reason) }
  }
  public func rearmIdle() { idleDetector.reset() }
```

```swift
// ios/KiteWatch/AppModel.swift
public enum StopPrompt: Equatable {
  case manual
  case idle(IdleReason, secondsLeft: Int)
}
  public private(set) var stopPrompt: StopPrompt?
  private var idleCountdown: Task<Void, Never>?
  static let idleCountdownS = 30

  // in wire(recorder):
    recorder.onIdle = { [weak self] reason in
      DispatchQueue.main.async { self?.startIdleCountdown(reason) }
    }

  private func startIdleCountdown(_ reason: IdleReason) {
    guard state == .recording, stopPrompt == nil else { return }
    WKInterfaceDevice.current().play(.notification)
    stopPrompt = .idle(reason, secondsLeft: Self.idleCountdownS)
    idleCountdown = Task { @MainActor [weak self] in
      var left = Self.idleCountdownS
      while left > 0 {
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        guard let self, case .idle = self.stopPrompt else { return }
        left -= 1
        self.stopPrompt = .idle(reason, secondsLeft: left)
        if left % 10 == 0 { WKInterfaceDevice.current().play(.click) }
      }
      self?.confirmStop()   // nessuna risposta: sessione finita
    }
  }

  /// Bottone Stop (N168): apre la conferma, non ferma.
  public func requestStop() {
    guard state == .recording, stopPrompt == nil else { return }
    stopPrompt = .manual
  }

  public func confirmStop() {
    idleCountdown?.cancel(); idleCountdown = nil
    stopPrompt = nil
    stop()
  }

  public func dismissStopPrompt() {
    idleCountdown?.cancel(); idleCountdown = nil
    stopPrompt = nil
    recorder?.rearmIdle()
  }
```

```swift
// ios/KiteWatch/Views/InSessionView.swift — bottone (righe 35-44) e dialog
      Button { model.requestStop() } label: {
        Text("Stop").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
      }
      .buttonStyle(.borderedProminent).tint(.red).padding(.top, 4)
    }
    .padding().background(Color.black)
    .confirmationDialog(promptTitle, isPresented: Binding(
      get: { model.stopPrompt != nil }, set: { if !$0 { model.dismissStopPrompt() } }),
      titleVisibility: .visible) {
      Button("Termina sessione", role: .destructive) { model.confirmStop() }
      Button("Continua", role: .cancel) { model.dismissStopPrompt() }
    }

  private var promptTitle: String {
    switch model.stopPrompt {
    case .manual: return "Terminare la sessione?"
    case .idle(.stationary, let s): return "Fermo da 5 min. Sessione finita? Stop fra \(s) s"
    case .idle(.noGps, let s): return "Nessun GPS da 10 min. Sessione finita? Stop fra \(s) s"
    case nil: return ""
    }
  }
```

- [ ] **Step 4: Esegui e verifica che passi**

`cd ios/KiteWatchCore && swift test` → verdi (4 `IdleDetectorTests` + test (9)). Build watch simulator `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**

```
git add ios/KiteWatchCore ios/KiteWatch
git commit -m "feat(watch): auto-stop intelligente con conferma al polso e Stop a due passi (N36, N168)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E3.6: Scarta sessioni vuote/brevi, stop asincrono con stato "salvataggio"

**Chiude:** N167, N231, N268
**Files:**
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/DiscardPolicy.swift`
- Create: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/DiscardPolicyTests.swift`
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift` (+`minSessionDurationS = 60`)
- Modify: `ios/KiteWatch/AppModel.swift:156-186` (`stop` → `.saving`, `Task.detached`, `discard()`), `SessionState` (+`.saving`)
- Modify: `ios/KiteWatch/Sensors/WorkoutController.swift` (`discardLastWorkout()`)
- Modify: `ios/KiteWatch/Views/SummaryView.swift:17-42` (bottone Scarta, avviso sessione breve), `ios/KiteWatch/KiteWatchApp.swift` (ramo `.saving`)
- Modify: `lib/data/session_repository.dart:12-21` (rifiuto payload senza campioni: ack senza insert) + `test/data/session_repository_test.dart`
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/DiscardPolicyTests.swift`, `test/data/session_repository_test.dart`
**Interfaces:**
- Consumes: `WatchPayload`, `TransferOutbox.acknowledge`, `CrashSafeStore.clear`.
- Produces: `public enum DiscardPolicy { static func verdict(for payload: WatchPayload) -> DiscardVerdict }`; `public enum DiscardVerdict: Equatable { case keep, suggestDiscard(reason: String), empty }`; `SessionState.saving`; `AppModel.discard()`; `AppModel.discardHint: String?`; `WorkoutController.discardLastWorkout()`; Dart `SessionRepository.ingestWatchPayload` ritorna l'id anche per payload vuoti senza scrivere (ack idempotente).

- [ ] **Step 1: Scrivi il test che fallisce**

```swift
// ios/KiteWatchCore/Tests/KiteWatchCoreTests/DiscardPolicyTests.swift
import XCTest
@testable import KiteWatchCore

final class DiscardPolicyTests: XCTestCase {
  func payload(durationS: Int, trackCount: Int, jumps: Int = 0) -> WatchPayload {
    WatchPayload(
      summary: SessionSummary(id: "p", sport: .kite, startedAt: "2026-08-01T10:30:00.000Z", durationS: durationS),
      track: (0..<trackCount).map { TrackPoint(tMs: $0 * 1000, lat: 43, lon: 10, speedMs: 5) },
      imu: [],
      jumpsOnDevice: (0..<jumps).map { Jump(tTakeoffMs: $0 * 5000, airtimeMs: 600, heightM: 1, landingPeakG: 3) })
  }

  func testEmptyTrackAndNoJumpsIsEmpty() {
    XCTAssertEqual(DiscardPolicy.verdict(for: payload(durationS: 30, trackCount: 0)), .empty)
  }
  func testShortSessionSuggestsDiscard() {
    XCTAssertEqual(DiscardPolicy.verdict(for: payload(durationS: 20, trackCount: 20)),
                   .suggestDiscard(reason: "Sessione di 20 s"))
  }
  func testNormalSessionIsKept() {
    XCTAssertEqual(DiscardPolicy.verdict(for: payload(durationS: 1800, trackCount: 1800, jumps: 3)), .keep)
  }
  func testJumpsWithoutTrackAreNotEmpty() {
    // salti IMU senza GPS (permesso negato a metà): dati reali, si tiene
    XCTAssertEqual(DiscardPolicy.verdict(for: payload(durationS: 900, trackCount: 0, jumps: 2)), .keep)
  }
}
```

```dart
// test/data/session_repository_test.dart — aggiungere
  test('payload senza campioni: ack (id) ma nessuna riga scritta', () async {
    final db = KiteDb(NativeDatabase.memory());
    final repo = SessionRepository(db);
    final json = buildKiteSession().payload.toJson()
      ..['track'] = <Map<String, dynamic>>[]
      ..['imu'] = <Map<String, dynamic>>[]
      ..['jumpsOnDevice'] = <Map<String, dynamic>>[];

    expect(await repo.ingestWatchPayload(json), 'synth-kite-1');
    expect(await db.sessionDao.allSessions(), isEmpty);
    await db.close();
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`cd ios/KiteWatchCore && swift test --filter DiscardPolicyTests` → `cannot find 'DiscardPolicy' in scope`. `flutter test test/data/session_repository_test.dart` → `Expected: empty  Actual: [SessionRow(...)]`.

- [ ] **Step 3: Implementazione minima**

```swift
// WatchThresholds.swift
  /// Sotto questa durata (s) lo stop propone lo scarto (N167/N231).
  public static let minSessionDurationS = 60

// ios/KiteWatchCore/Sources/KiteWatchCore/DiscardPolicy.swift
public enum DiscardVerdict: Equatable { case keep, suggestDiscard(reason: String), empty }

public enum DiscardPolicy {
  public static func verdict(for payload: WatchPayload) -> DiscardVerdict {
    if payload.track.isEmpty && payload.jumpsOnDevice.isEmpty { return .empty }
    if payload.summary.durationS < WatchThresholds.minSessionDurationS {
      return .suggestDiscard(reason: "Sessione di \(payload.summary.durationS) s")
    }
    return .keep
  }
}
```

```swift
// ios/KiteWatch/AppModel.swift
public enum SessionState: Equatable { case idle, requestingPermissions, recording, saving, summary(WatchPayload) }
  public private(set) var discardHint: String?

  public func stop() {
    guard let recorder, state == .recording else { return }
    self.recorder = nil
    let store = currentStore
    currentStore = nil
    state = .saving
    let outbox = transferManager.outbox!
    // N268: flush finale + encode JSON (~MB) fuori dal main thread
    Task.detached(priority: .userInitiated) { [weak self] in
      let outcome: Result<(WatchPayload, DiscardVerdict), Error> = Result {
        let payload = try recorder.stop()
        let verdict = DiscardPolicy.verdict(for: payload)
        switch verdict {
        case .keep, .suggestDiscard:
          do {
            try outbox.enqueue(payload)
            try? store?.clear()
          } catch {
            workoutLog.error("enqueue fallito: \(error.localizedDescription, privacy: .public)")
            if let url = store?.fileURL {
              let pending = url.deletingPathExtension().appendingPathExtension(SessionRecovery.pendingExtension)
              try? FileManager.default.moveItem(at: url, to: pending)
            }
          }
        case .empty:
          try? store?.clear()   // N231: niente da consegnare
        }
        return (payload, verdict)
      }
      await MainActor.run {
        guard let self else { return }
        switch outcome {
        case .success(let (payload, verdict)):
          switch verdict {
          case .keep: self.discardHint = nil
          case .suggestDiscard(let reason): self.discardHint = reason
          case .empty:
            self.discardHint = nil
            self.lastError = .startFailed("Nessun dato GPS registrato")
            self.workoutController.discardLastWorkout()
            self.state = .idle
            return
          }
          self.state = .summary(payload)
        case .failure(let error):
          workoutLog.error("stop fallito: \(error.localizedDescription, privacy: .public)")
          self.lastError = .startFailed("Salvataggio fallito: \(error.localizedDescription)")
          self.state = .idle
        }
      }
    }
  }

  /// Bottone "Scarta" in SummaryView (N167): rimuove il file outbox e il workout.
  public func discard() {
    guard case .summary(let payload) = state else { return }
    try? transferManager.outbox.acknowledge(sessionId: payload.summary.id)
    workoutController.discardLastWorkout()
    discardHint = nil
    state = .idle
  }
```

```swift
// WorkoutController.swift — aggiungere
  private var lastFinishedWorkout: HKWorkout?
  // in finishWorkout completion: `self?.lastFinishedWorkout = workout` (sul main)
  func discardLastWorkout() {
    guard let w = lastFinishedWorkout else { return }
    lastFinishedWorkout = nil
    healthStore.delete(w) { ok, error in
      if let error { workoutLog.error("delete workout fallita: \(error.localizedDescription, privacy: .public)") }
    }
  }
```

```swift
// SummaryView.swift — sotto le statRow (riga 27)
      if let hint = model.discardHint {
        Text("\(hint): scartare?").font(.caption).foregroundStyle(.yellow)
      }
      HStack(spacing: 8) {
        Button(role: .destructive) { model.discard() } label: {
          Text("Scarta").frame(maxWidth: .infinity, minHeight: 56)
        }.buttonStyle(.bordered)
        Button { model.finish() } label: {
          Text("Fine").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 56)
        }.buttonStyle(.borderedProminent).tint(.blue)
      }
// KiteWatchApp.swift: `case .saving: ProgressView("Salvataggio…")`
```

```dart
// lib/data/session_repository.dart
  Future<String> ingestWatchPayload(Map<String, dynamic> json) async {
    final payload = WatchPayload.fromJson(json);
    if (payload.track.isEmpty && payload.jumpsOnDevice.isEmpty) {
      // N231: sessione senza campioni — ack (il watch rilascia l'outbox) ma
      // nessuna riga: una sessione 0:00/0 km sarebbe un dato inventato.
      return payload.summary.id;
    }
    final result = analyzeSession(payload);
    await db.sessionDao.insertFullSession(
      summary: payload.summary, metrics: result.metrics, cleanedTrack: result.cleanedTrack);
    return payload.summary.id;
  }
```

- [ ] **Step 4: Esegui e verifica che passi**

`cd ios/KiteWatchCore && swift test` → verdi. `flutter test test/data/session_repository_test.dart` → `All tests passed!`. `flutter analyze` → `No issues found!`. Build watch simulator `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**

```
git add ios/KiteWatchCore ios/KiteWatch lib/data/session_repository.dart test/data/session_repository_test.dart
git commit -m "fix(watch): scarta sessioni vuote/brevi, stop asincrono con stato salvataggio (N167, N231, N268)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

---

### Task E3.7: LiveSnapshot — timer indipendente dal GPS, stato GPS/water lock, haptic al salto, durata con ore

**Chiude:** N157, N158, N59, N164
**Files:**
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/LiveStats.swift`
- Create: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/LiveStatsTests.swift`
- Create: `ios/KiteWatch/WatchTheme.swift` (token colore/tipografia da `docs/design/ui-spec.md` §1.1/§1.4 — chiude la parte "styling placeholder" di N59)
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift` (+4 soglie in coda, dopo `jumpLandingMinPeakG` a riga 15)
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift:79-83` (`onTick` → `onLive`), `:95-117` (reset stato live in `start`), `:163-184` (`handle(_ sample: LocationSample)`), `:186-203` (`handle(_ sample: MotionSample)`), `tick(nowTMs:)` (introdotta da E3.5) che ora emette anche il live
- Modify: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecorderTests.swift:97-124` (test (2) riscritto su `onLive`)
- Modify: `ios/KiteWatch/AppModel.swift:27-30` (`speedMs`/`distanceM`/`elapsedS` → `live: LiveSnapshot`), `:100-154` (`beginSession`: timer 1 Hz + haptic), `:156-186` (`stop`: ferma il timer)
- Modify: `ios/KiteWatch/Views/InSessionView.swift:13-83` (badge GPS/water lock, velocità `—`, durata h:mm:ss, token)
- Modify: `ios/KiteWatch/Views/SummaryView.swift:56-63` (durata h:mm:ss, distanza da `model.live.distanceM`)
- Modify: `ios/KiteWatch/Views/StartView.swift:4-17` (commento "styling placeholder" rimosso, token WatchTheme)
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/LiveStatsTests.swift`, `ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecorderTests.swift`
**Interfaces:**
- Consumes: `SessionRecorder.tick(nowTMs:)` e `rearmIdle()` (E3.5); `AppModel.stopPrompt`/`requestStop()`/`confirmStop()`/`dismissStopPrompt()` (E3.5); `WatchError`, `AppModel.lastError`, `clearError()` (E3.2/E3.3); `PermissionState` e `LocationProvider.authorizationState` (E3.3); `tool/add_source_file.rb <target> <gruppo> <path>` (E3.1).
- Produces: `public enum GpsQuality: Equatable { case searching, lost, weak, good; static func evaluate(lastFixAgeMs: Int?, accuracyM: Double?) -> GpsQuality }`; `public struct LiveSnapshot: Equatable { let elapsedS: Int; let speedMs: Double?; let distanceM: Double; let gps: GpsQuality }`; `public enum DurationFormat { static func hms(_ seconds: Int) -> String }`; `public struct HapticThrottle { mutating func allow(tMs: Int) -> Bool }`; `SessionRecorder.onLive: ((LiveSnapshot) -> Void)?` (sostituisce `onTick`); `AppModel.live: LiveSnapshot`, `AppModel.waterLockActive: Bool`; `WatchTheme` (`.ink`, `.surface`, `.textPrimary`, `.textSecondary`, `.signal`, `.measure`, `.ok`, `.alert`, `.metric(_:)`, `.label`). E3.8 consuma `WatchTheme` e `DurationFormat`; E3.9 consuma `SessionRecorder.onLive` e `WatchTheme`.

- [ ] **Step 1: Scrivi il test che fallisce**

```swift
// ios/KiteWatchCore/Tests/KiteWatchCoreTests/LiveStatsTests.swift
import XCTest
@testable import KiteWatchCore

final class LiveStatsTests: XCTestCase {

  // MARK: N164 — durata con le ore

  func testDurationUnderOneHourStaysMinutesSeconds() {
    XCTAssertEqual(DurationFormat.hms(0), "00:00")
    XCTAssertEqual(DurationFormat.hms(59), "00:59")
    XCTAssertEqual(DurationFormat.hms(3599), "59:59")
  }

  func testDurationOverOneHourGetsHours() {
    XCTAssertEqual(DurationFormat.hms(4532), "1:15:32", "1h15 non deve leggersi 75:32")
    XCTAssertEqual(DurationFormat.hms(18_000), "5:00:00")
    XCTAssertEqual(DurationFormat.hms(3600), "1:00:00")
  }

  func testNegativeDurationIsClampedToZero() {
    XCTAssertEqual(DurationFormat.hms(-5), "00:00")
  }

  // MARK: N157 — qualità GPS

  func testGpsQualityWithoutAnyFixIsSearching() {
    XCTAssertEqual(GpsQuality.evaluate(lastFixAgeMs: nil, accuracyM: nil), .searching)
  }

  func testGpsQualityIsGoodOnlyWithAccurateRecentFix() {
    XCTAssertEqual(GpsQuality.evaluate(lastFixAgeMs: 1000, accuracyM: 4.0), .good)
    XCTAssertEqual(GpsQuality.evaluate(lastFixAgeMs: 1000, accuracyM: 35.0), .weak)
    XCTAssertEqual(GpsQuality.evaluate(lastFixAgeMs: 1000, accuracyM: nil), .weak,
                   "accuratezza sconosciuta non è 'buona'")
    XCTAssertEqual(GpsQuality.evaluate(lastFixAgeMs: WatchThresholds.gpsLostAfterMs + 1,
                                       accuracyM: 4.0), .lost)
  }

  // MARK: N158 — throttle degli haptic

  func testHapticThrottleFiresOncePerInterval() {
    var t = HapticThrottle()
    XCTAssertTrue(t.allow(tMs: 0))
    XCTAssertFalse(t.allow(tMs: 400))
    XCTAssertFalse(t.allow(tMs: WatchThresholds.jumpHapticMinIntervalMs - 1))
    XCTAssertTrue(t.allow(tMs: WatchThresholds.jumpHapticMinIntervalMs))
    XCTAssertFalse(t.allow(tMs: WatchThresholds.jumpHapticMinIntervalMs + 10))
  }
}
```

```swift
// ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecorderTests.swift
// Sostituisce integralmente il test (2) alle righe 97-124: `onTick` non esiste più.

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
    // distanza accumulata come speedMs * dt tra fix successivi (scelta documentata in SessionRecorder)
    XCTAssertEqual(lives[1].distanceM, 6.0 * 1.0, accuracy: 0.001)
  }

  // MARK: (10) N157 — il tempo scorre anche senza un solo fix GPS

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

  // MARK: (11) N157 — dropout GPS: la velocità torna nil, la durata non torna indietro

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
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`cd ios/KiteWatchCore && swift test` →
`error: cannot find 'DurationFormat' in scope`, `cannot find 'GpsQuality' in scope`, `cannot find 'HapticThrottle' in scope`, `value of type 'SessionRecorder' has no member 'onLive'`, `type 'WatchThresholds' has no member 'gpsLostAfterMs'`.

- [ ] **Step 3: Implementazione minima**

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift — aggiungere in coda (dopo riga 15)
  /// Accuratezza orizzontale entro cui il fix è considerato agganciato (m,
  /// ui-spec §04 icona "gps lock").
  public static let gpsGoodAccuracyM = 20.0
  /// Oltre questa età l'ultimo fix non alimenta più la velocità live: la UI
  /// mostra "—" invece di ripetere un valore vecchio (ms).
  public static let gpsFixStaleAfterMs = 5_000
  /// Oltre questa età il GPS è dichiarato perso in UI (ms).
  public static let gpsLostAfterMs = 30_000
  /// Intervallo minimo fra due feedback aptici di salto (ms).
  public static let jumpHapticMinIntervalMs = 1_000
```

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/LiveStats.swift
import Foundation

/// Stato dell'aggancio GPS mostrato al polso (N157/N59): un rider allo spot
/// deve poter distinguere "sto cercando il fix" da "app bloccata".
public enum GpsQuality: Equatable {
  /// Nessun fix da inizio sessione (cold fix, tipicamente 30-60 s).
  case searching
  /// Fix ricevuto ma più vecchio di `gpsLostAfterMs` (dropout in acqua).
  case lost
  /// Fix recente ma impreciso (o accuratezza sconosciuta).
  case weak
  /// Fix recente entro `gpsGoodAccuracyM`.
  case good

  public static func evaluate(lastFixAgeMs: Int?, accuracyM: Double?) -> GpsQuality {
    guard let age = lastFixAgeMs else { return .searching }
    if age > WatchThresholds.gpsLostAfterMs { return .lost }
    guard let accuracy = accuracyM, accuracy <= WatchThresholds.gpsGoodAccuracyM else { return .weak }
    return .good
  }
}

/// Istantanea live per la UI, emessa a 1 Hz (ui-spec §1.7: "Watch redraws at
/// 1 Hz — never faster"). `speedMs` è opzionale per contratto: senza un fix
/// recente la velocità è ignota e la view mostra "—", mai uno 0 inventato
/// (regola data honesty).
public struct LiveSnapshot: Equatable {
  public let elapsedS: Int
  public let speedMs: Double?
  public let distanceM: Double
  public let gps: GpsQuality

  public init(elapsedS: Int, speedMs: Double?, distanceM: Double, gps: GpsQuality) {
    self.elapsedS = elapsedS; self.speedMs = speedMs
    self.distanceM = distanceM; self.gps = gps
  }
}

/// Formattazione durata (N164): mm:ss sotto l'ora, h:mm:ss da un'ora in su —
/// una sessione di 5h non può leggersi "300:00".
public enum DurationFormat {
  public static func hms(_ seconds: Int) -> String {
    let total = max(0, seconds)
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s)
                 : String(format: "%02d:%02d", m, s)
  }
}

/// N158: throttle degli haptic di salto. Due salti ravvicinati (o un doppio
/// rilevamento) non devono produrre una raffica di vibrazioni.
public struct HapticThrottle {
  private let minIntervalMs: Int
  private var lastFiredTMs: Int?

  public init(minIntervalMs: Int = WatchThresholds.jumpHapticMinIntervalMs) {
    self.minIntervalMs = minIntervalMs
  }

  public mutating func allow(tMs: Int) -> Bool {
    if let last = lastFiredTMs, tMs - last < minIntervalMs { return false }
    lastFiredTMs = tMs
    return true
  }
}
```

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift

// righe 79-83: sostituire onTick con onLive
  public private(set) var lastJump: Jump?
  /// Feedback UI: deve arrivare entro <1s dal salto (spec), qui è sincrono
  /// alla chiamata del detector quindi immediato.
  public var onJump: ((Jump) -> Void)?
  /// Istantanea live a 1 Hz. Sostituisce `onTick`: quella era invocata SOLO
  /// dal ramo location, quindi senza fix GPS durata e velocità restavano a
  /// 00:00/0.0 (N157). Ora la emette qualunque sorgente di tempo — campioni
  /// location, campioni motion o il clock esterno di `tick(nowTMs:)`.
  public var onLive: ((LiveSnapshot) -> Void)?

// nuove stored property accanto a lastLocationTMs (riga 77)
  private var lastFixTMs: Int?
  private var lastFixSpeedMs: Double?
  private var lastFixAccuracyM: Double?
  private var liveNowTMs = 0
  private var lastLiveSecond = -1

// in start() (blocco di reset, righe 100-106) aggiungere:
    lastFixTMs = nil
    lastFixSpeedMs = nil
    lastFixAccuracyM = nil
    liveNowTMs = 0
    lastLiveSecond = -1

// handle(_ sample: LocationSample), righe 179-183: sostituire updateLastTMs/onTick/maybeFlush
    lastLocationTMs = sample.tMs
    lastFixTMs = sample.tMs
    lastFixSpeedMs = sample.speedMs
    lastFixAccuracyM = sample.accuracyM

    updateLastTMs(sample.tMs)
    emitLive(nowTMs: sample.tMs)
    maybeFlush(sample.tMs)

// handle(_ sample: MotionSample), righe 201-202:
    updateLastTMs(sample.tMs)
    emitLive(nowTMs: sample.tMs)
    maybeFlush(sample.tMs)

// tick(nowTMs:) (introdotta da E3.5) diventa:
  /// Clock esterno 1 Hz (`AppModel`): alimenta la condizione "nessun fix"
  /// dell'IdleDetector (E3.5) e tiene vivo il live anche quando entrambi gli
  /// stream sensore tacciono (GPS non ancora agganciato, IMU non disponibile).
  public func tick(nowTMs: Int) {
    if let reason = idleDetector.tick(nowTMs: nowTMs) { onIdle?(reason) }
    emitLive(nowTMs: nowTMs)
  }

// nuovo metodo privato, accanto a maybeFlush
  /// Emette al massimo uno snapshot per secondo di sessione: 50 Hz di IMU non
  /// devono ridisegnare la UI 50 volte (ui-spec §1.7). `liveNowTMs` è
  /// monotono: un campione arretrato non fa tornare indietro il cronometro.
  private func emitLive(nowTMs: Int) {
    liveNowTMs = max(liveNowTMs, nowTMs)
    let second = liveNowTMs / 1000
    guard second != lastLiveSecond else { return }
    lastLiveSecond = second

    let ageMs = lastFixTMs.map { liveNowTMs - $0 }
    let fresh = (ageMs ?? Int.max) <= WatchThresholds.gpsFixStaleAfterMs
    onLive?(LiveSnapshot(
      elapsedS: second,
      speedMs: fresh ? lastFixSpeedMs : nil,
      distanceM: distanceM,
      gps: GpsQuality.evaluate(lastFixAgeMs: ageMs, accuracyM: lastFixAccuracyM)))
  }
```

`resume(draft:events:recovered:)` (E3.2) ripristina lo stesso stato: dopo il ciclo sugli eventi aggiungere
`lastFixTMs = trackPoints.last?.tMs; lastFixSpeedMs = trackPoints.last?.speedMs; lastFixAccuracyM = trackPoints.last?.accuracyM; liveNowTMs = lastTMs; lastLiveSecond = -1`.

```swift
// ios/KiteWatch/WatchTheme.swift
import SwiftUI

/// Token di colore e tipografia del watch, presi 1:1 da `docs/design/ui-spec.md`
/// §1.1 (palette dark) e §1.4 (Plex Mono per i numeri misurati). Chiude la
/// nota "styling placeholder" di `StartView` (N59): niente più `.white`/
/// `.gray`/`.blue` di sistema sparsi nelle view.
///
/// Il watch è sempre in dark: la palette light di §1.2 non serve (schermo
/// OLED nero, leggibilità al sole = massimo contrasto).
enum WatchTheme {
  static let ink = Color(red: 0x0B / 255, green: 0x0F / 255, blue: 0x12 / 255)
  static let surface = Color(red: 0x12 / 255, green: 0x1A / 255, blue: 0x1F / 255)
  static let textPrimary = Color(red: 0xE8 / 255, green: 0xEE / 255, blue: 0xF1 / 255)
  static let textSecondary = Color(red: 0xA6 / 255, green: 0xB6 / 255, blue: 0xBC / 255)
  /// Amber: salti, PB e UNICA azione primaria per schermata (ui-spec §1.3).
  static let signal = Color(red: 0xFF / 255, green: 0xC2 / 255, blue: 0x4B / 255)
  /// Cyan: dati wing/foil, water lock.
  static let measure = Color(red: 0x4C / 255, green: 0xD6 / 255, blue: 0xE3 / 255)
  /// Verde: GPS lock, stati positivi.
  static let ok = Color(red: 0x46 / 255, green: 0xD9 / 255, blue: 0x8A / 255)
  /// Rosso: offline, errori, azione distruttiva.
  static let alert = Color(red: 0xFF / 255, green: 0x5C / 255, blue: 0x5C / 255)

  /// Numeri misurati: mono a cifre tabulari (ui-spec §1.4 `metric.*`), così i
  /// digit non ballano a ogni ridisegno.
  static func metric(_ size: CGFloat) -> Font {
    .system(size: size, weight: .semibold, design: .monospaced)
  }
  /// Etichette mono minuscole sotto i numeri.
  static let label = Font.system(size: 12, weight: .medium, design: .monospaced)
}
```

Registrazione nel target (il package non lo raccoglie): `ruby tool/add_source_file.rb KiteWatch KiteWatch KiteWatch/WatchTheme.swift`.

```swift
// ios/KiteWatch/AppModel.swift

// righe 24-30: un solo stato live, opzionale dove il dato può mancare
  /// Ultima istantanea live dal recorder (`onLive`, 1 Hz): valori SI grezzi.
  /// `speedMs == nil` = nessun fix recente → la view mostra "—" (data honesty).
  public private(set) var live = LiveSnapshot(elapsedS: 0, speedMs: nil, distanceM: 0, gps: .searching)
  public private(set) var lastJump: Jump?
  /// N59: Water Lock attivo (schermo bloccato, corona per uscire).
  public private(set) var waterLockActive = false

  private var liveTimer: Task<Void, Never>?
  private var sessionStartDate: Date?
  private var jumpHaptics = HapticThrottle()

// in beginSession, righe 101-104 (reset):
    live = LiveSnapshot(elapsedS: 0, speedMs: nil, distanceM: 0, gps: .searching)
    lastJump = nil
    jumpHaptics = HapticThrottle()

// wire(recorder) (helper introdotto da E3.2): onTick → onLive + haptic sul salto
    recorder.onLive = { [weak self] snapshot in
      DispatchQueue.main.async { self?.live = snapshot }
    }
    recorder.onJump = { [weak self] jump in
      DispatchQueue.main.async {
        guard let self else { return }
        self.lastJump = jump
        // N158: parità con Hoolan (spec §4.1 "feedback al polso entro 1s"):
        // il rider atterra col polso abbassato e lo schermo spento, il testo
        // giallo non lo vede nessuno. `.notification` è l'unico pattern che
        // si sente attraverso una muta da 4 mm.
        if self.jumpHaptics.allow(tMs: jump.tTakeoffMs + jump.airtimeMs) {
          WKInterfaceDevice.current().play(.notification)
        }
      }
    }

// in beginSession, dopo `state = .recording` e `enableWaterLock()`:
      WKInterfaceDevice.current().enableWaterLock()
      waterLockActive = true
      startLiveTimer()

// nel catch di beginSession e in stop(): `stopLiveTimer()` + `waterLockActive = false`

  /// Clock 1 Hz che tiene vivo il cronometro anche senza campioni (N157) e
  /// alimenta la condizione "nessun fix" dell'IdleDetector (E3.5). Non usa
  /// `Timer`: un `Task` è cancellabile e non richiede un RunLoop attivo.
  private func startLiveTimer() {
    let start = Date()
    sessionStartDate = start
    liveTimer?.cancel()
    liveTimer = Task { @MainActor [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        guard let self, self.state == .recording, let recorder = self.recorder else { return }
        recorder.tick(nowTMs: Int(Date().timeIntervalSince(start) * 1000))
      }
    }
  }

  private func stopLiveTimer() {
    liveTimer?.cancel()
    liveTimer = nil
    sessionStartDate = nil
    waterLockActive = false
  }
```

```swift
// ios/KiteWatch/Views/InSessionView.swift — corpo completo aggiornato
import SwiftUI
import KiteWatchCore

/// Schermata durante la sessione attiva: velocità/durata/distanza live +
/// stato GPS/Water Lock + ultimo salto rilevato, bottone Stop grande.
///
/// Conversioni di presentazione (nodi, h:mm:ss, km) fatte qui: `AppModel`
/// espone i valori SI grezzi di `LiveSnapshot`, la formattazione è competenza
/// della view. Velocità sconosciuta = "—", mai 0.0 (data honesty).
struct InSessionView: View {
  let model: AppModel

  var body: some View {
    VStack(spacing: 6) {
      gpsBadge

      Text(speedText)
        .font(WatchTheme.metric(40))
        .monospacedDigit()
        .foregroundStyle(WatchTheme.textPrimary)
      Text("nodi")
        .font(WatchTheme.label)
        .foregroundStyle(WatchTheme.textSecondary)

      HStack(spacing: 16) {
        statColumn(value: DurationFormat.hms(model.live.elapsedS), label: "durata")
        statColumn(value: distanceText, label: "km")
      }
      .padding(.top, 2)

      if let jump = model.lastJump {
        Text(jumpText(jump))
          .font(.callout.bold())
          .monospacedDigit()
          .foregroundStyle(WatchTheme.signal)
          .padding(.top, 2)
      }

      Button {
        model.requestStop()   // E3.5: conferma a due passi
      } label: {
        Text("Stop")
          .font(.title3.bold())
          .frame(maxWidth: .infinity, minHeight: 56)
      }
      .buttonStyle(.borderedProminent)
      .tint(WatchTheme.alert)
      .padding(.top, 4)
    }
    .padding()
    .background(WatchTheme.ink)
  }

  /// N59/N157: stato dell'aggancio GPS sempre a schermo (icona 20 pt come da
  /// ui-spec §04) + indicatore Water Lock.
  private var gpsBadge: some View {
    HStack(spacing: 6) {
      Image(systemName: gpsIcon)
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(gpsColor)
      Text(gpsLabel)
        .font(WatchTheme.label)
        .foregroundStyle(WatchTheme.textSecondary)
      if model.waterLockActive {
        Image(systemName: "drop.fill")
          .font(.system(size: 11))
          .foregroundStyle(WatchTheme.measure)
          .accessibilityLabel("Water Lock attivo")
      }
    }
    .accessibilityElement(children: .combine)
  }

  private var gpsIcon: String {
    switch model.live.gps {
    case .good: return "location.fill"
    case .weak: return "location"
    case .searching: return "location.magnifyingglass"
    case .lost: return "location.slash"
    }
  }

  private var gpsColor: Color {
    switch model.live.gps {
    case .good: return WatchTheme.ok
    case .weak: return WatchTheme.textSecondary
    case .searching: return WatchTheme.textSecondary
    case .lost: return WatchTheme.alert
    }
  }

  private var gpsLabel: String {
    switch model.live.gps {
    case .good: return "GPS"
    case .weak: return "GPS debole"
    case .searching: return "GPS in ricerca"
    case .lost: return "GPS perso"
    }
  }

  private func statColumn(value: String, label: String) -> some View {
    VStack(spacing: 1) {
      Text(value)
        .font(.body.bold())
        .monospacedDigit()
        .foregroundStyle(WatchTheme.textPrimary)
      Text(label)
        .font(WatchTheme.label)
        .foregroundStyle(WatchTheme.textSecondary)
    }
  }

  /// Nodi = m/s * 1.94384, 1 decimale. Senza fix recente: "—".
  private var speedText: String {
    guard let speedMs = model.live.speedMs else { return "—" }
    return String(format: "%.1f", speedMs * 1.94384)
  }

  private var distanceText: String {
    String(format: "%.2f", model.live.distanceM / 1000)
  }

  private func jumpText(_ jump: Jump) -> String {
    let airtimeS = Double(jump.airtimeMs) / 1000
    return String(format: "H %.1fm · %.1fs", jump.heightM, airtimeS)
  }
}
```

```swift
// ios/KiteWatch/Views/SummaryView.swift — righe 56-63
  private var durationText: String {
    DurationFormat.hms(payload.summary.durationS)
  }

  private var distanceText: String {
    String(format: "%.2f km", model.live.distanceM / 1000)
  }
```

```swift
// ios/KiteWatch/Views/StartView.swift — righe 4-17: via il commento "placeholder", token WatchTheme
/// Schermata iniziale: scelta sport + avvio sessione. Alto contrasto e tap
/// target grandi per uso con mani bagnate/guanti al sole (spec §4.1 "UX
/// polso"); colori e tipografia dai token di `WatchTheme` (ui-spec §1.1/§1.4).
struct StartView: View {
  let model: AppModel

  @State private var selectedSport: Sport = .kite

  var body: some View {
    VStack(spacing: 10) {
      Text("Kite")
        .font(.headline)
        .foregroundStyle(WatchTheme.textPrimary)
```
(nel resto del file `.background(Color.black)` → `.background(WatchTheme.ink)`, `.tint(.green)` → `.tint(WatchTheme.signal)` — unica azione primaria della schermata, ui-spec §1.3 "one signal"; `.tint(selectedSport == sport ? .blue : .gray)` → `.tint(selectedSport == sport ? WatchTheme.measure : WatchTheme.surface)`; `.foregroundStyle(.white)` → `WatchTheme.textPrimary`.)

- [ ] **Step 4: Esegui e verifica che passi**

`cd ios/KiteWatchCore && swift test` → verdi: 7 nuovi in `LiveStatsTests`, test (2) riscritto e (10)/(11) nuovi in `SessionRecorderTests`.
`xcodebuild -project ios/Runner.xcodeproj -scheme KiteWatch -destination 'generic/platform=watchOS Simulator' build CODE_SIGNING_ALLOWED=NO` → `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**

```
git add ios/KiteWatchCore/Sources/KiteWatchCore/LiveStats.swift ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift ios/KiteWatchCore/Tests/KiteWatchCoreTests/LiveStatsTests.swift ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecorderTests.swift ios/KiteWatch/WatchTheme.swift ios/KiteWatch/AppModel.swift ios/KiteWatch/Views ios/Runner.xcodeproj/project.pbxproj
git commit -m "feat(watch): live 1 Hz indipendente dal GPS, stato fix, haptic al salto e durata con ore (N157, N158, N59, N164)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E3.8: Tap target 56 pt, sport ricordato, altezze etichettate come stima, stato di sync visibile

**Chiude:** N163, N172, N236, N166
**Files:**
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/SyncBadge.swift`
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/SportPreference.swift`
- Create: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/WatchUiStateTests.swift`
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/TransferOutbox.swift:32-41` (nuova `onPendingChanged`), `:47-53` (`enqueue`), `:59-65` (`acknowledge`)
- Modify: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/TransferOutboxTests.swift` (+1 test in coda)
- Modify: `ios/KiteWatch/Transfer/TransferManager.swift:24-40` (log + `onStateChange`), `:59-66` (log invio), `:77-86` (log ack), `:91-116` (publish su ogni delegate)
- Modify: `ios/KiteWatch/AppModel.swift` (`pendingTransfers`, `phoneReachable`, `WatchError.transferFailed`, enqueue fallito visibile)
- Modify: `ios/KiteWatch/Views/StartView.swift:11` (sport persistito), `:19-49` (tap target 56, due righe, riga sync)
- Modify: `ios/KiteWatch/Views/SummaryView.swift:17-42` (riga sync + nota stima), `:68-74` (`≈` sul salto max)
- Modify: `ios/KiteWatch/Views/InSessionView.swift` (`jumpText` con `≈`)
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/WatchUiStateTests.swift`, `ios/KiteWatchCore/Tests/KiteWatchCoreTests/TransferOutboxTests.swift`
**Interfaces:**
- Consumes: `TransferOutbox.pendingSessionIds` (`TransferOutbox.swift:77-79`), `TransferOutbox.acknowledge/enqueue`; `WatchTheme`, `DurationFormat` (E3.7); `WatchError`, `AppModel.lastError`, `StartView.errorText` (E3.2/E3.3); `AppModel.discard()`/`discardHint` e `SummaryView` a due bottoni (E3.6).
- Produces: `public enum SyncBadge { static func text(pending: Int, reachable: Bool) -> String? }`; `public enum SportPreference { static let storageKey = "kite.lastSport"; static func decode(_ raw: String?) -> Sport; static func encode(_ sport: Sport) -> String }`; `TransferOutbox.onPendingChanged: ((Int) -> Void)?`; `TransferManager.onStateChange: ((_ pending: Int, _ reachable: Bool) -> Void)?`; `AppModel.pendingTransfers: Int`, `AppModel.phoneReachable: Bool`, `WatchError.transferFailed(String)`. E3.11 (retry/`didFinish`) e E3.12 (canale `watchStatus`) consumano `onStateChange`.

- [ ] **Step 1: Scrivi il test che fallisce**

```swift
// ios/KiteWatchCore/Tests/KiteWatchCoreTests/WatchUiStateTests.swift
import XCTest
@testable import KiteWatchCore

final class WatchUiStateTests: XCTestCase {

  // MARK: N166 — riga "in attesa di sync"

  func testNoBadgeWhenOutboxIsEmpty() {
    XCTAssertNil(SyncBadge.text(pending: 0, reachable: true))
    XCTAssertNil(SyncBadge.text(pending: 0, reachable: false))
  }

  func testBadgeDistinguishesReachableFromWaiting() {
    XCTAssertEqual(SyncBadge.text(pending: 1, reachable: true), "Invio di 1 sessione…")
    XCTAssertEqual(SyncBadge.text(pending: 3, reachable: false), "3 sessioni in attesa di iPhone")
    XCTAssertEqual(SyncBadge.text(pending: 1, reachable: false), "1 sessione in attesa di iPhone")
  }

  // MARK: N172 — sport ricordato fra i lanci

  func testSportPreferenceDefaultsToKiteWhenNothingStored() {
    XCTAssertEqual(SportPreference.decode(nil), .kite)
    XCTAssertEqual(SportPreference.decode(""), .kite)
    XCTAssertEqual(SportPreference.decode("windsurf"), .kite, "valore ignoto: nessun crash, default kite")
  }

  func testSportPreferenceRoundTrip() {
    for sport in [Sport.kite, Sport.wing] {
      XCTAssertEqual(SportPreference.decode(SportPreference.encode(sport)), sport)
    }
    XCTAssertEqual(SportPreference.decode("wing"), .wing)
  }
}
```

```swift
// ios/KiteWatchCore/Tests/KiteWatchCoreTests/TransferOutboxTests.swift — aggiungere in coda

  // MARK: (N166) enqueue/acknowledge notificano il numero di pendenti

  func testPendingChangedFiresOnEnqueueAndAcknowledge() throws {
    let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: tempDir(), sender: sender)
    var observed: [Int] = []
    outbox.onPendingChanged = { observed.append($0) }

    try outbox.enqueue(samplePayload(id: "s1"))
    try outbox.enqueue(samplePayload(id: "s2"))
    try outbox.acknowledge(sessionId: "s1")
    try outbox.acknowledge(sessionId: "sconosciuta")   // no-op: nessun cambio

    XCTAssertEqual(observed, [1, 2, 1, 1])
  }
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`cd ios/KiteWatchCore && swift test` →
`error: cannot find 'SyncBadge' in scope`, `cannot find 'SportPreference' in scope`, `value of type 'TransferOutbox' has no member 'onPendingChanged'`.

- [ ] **Step 3: Implementazione minima**

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/SyncBadge.swift
/// N166: testo della riga "stato di consegna" mostrata su StartView e
/// SummaryView. `nil` quando non c'è nulla da consegnare — nessuna riga
/// vuota o "0 sessioni" da leggere al polso.
///
/// Distingue i due casi che al rider interessano davvero: iPhone raggiungibile
/// (il file sta partendo) vs iPhone lontano/spento (la sessione è al sicuro
/// nell'outbox e partirà da sola).
public enum SyncBadge {
  public static func text(pending: Int, reachable: Bool) -> String? {
    guard pending > 0 else { return nil }
    let noun = pending == 1 ? "sessione" : "sessioni"
    return reachable ? "Invio di \(pending) \(noun)…"
                     : "\(pending) \(noun) in attesa di iPhone"
  }
}
```

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/SportPreference.swift
/// N172: l'ultimo sport usato va ricordato fra i lanci — un wingfoiler che
/// apre l'app di fretta e preme Start non deve registrare "kite" (metriche
/// foil non calcolate, classifica wing che non conta la sessione).
///
/// La persistenza vera vive in `@AppStorage(SportPreference.storageKey)` nella
/// view; qui c'è solo la mappatura stringa↔Sport, testabile senza UserDefaults.
///
/// Scelta deliberata: NON riceviamo lo sport preferito dall'iPhone via
/// `updateApplicationContext`. Il profilo iPhone ammette "both" (spec §3) e
/// non saprebbe decidere; l'ultimo sport realmente registrato al polso è il
/// default più accurato e non richiede né un canale WC in più né una
/// sincronizzazione da mantenere.
public enum SportPreference {
  public static let storageKey = "kite.lastSport"

  public static func decode(_ raw: String?) -> Sport {
    guard let raw, let sport = Sport(rawValue: raw) else { return .kite }
    return sport
  }

  public static func encode(_ sport: Sport) -> String { sport.rawValue }
}
```

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/TransferOutbox.swift

// dopo `private let queue` (riga 35)
  /// Notificato con il numero di payload ancora in outbox dopo ogni
  /// enqueue/acknowledge (N166: il polso deve poter mostrare "N in attesa").
  /// Invocato FUORI da `queue.sync` — la coda seriale non è rientrante e il
  /// consumatore legge `pendingSessionIds`.
  public var onPendingChanged: ((Int) -> Void)?

// enqueue (righe 47-53): dopo il queue.sync
  public func enqueue(_ payload: WatchPayload) throws {
    try queue.sync {
      let url = fileURL(for: payload.summary.id)
      try payload.jsonData().write(to: url, options: .atomic)
      sender.sendPayloadFile(url, sessionId: payload.summary.id)
    }
    notifyPending()
  }

// acknowledge (righe 59-65): idem
  public func acknowledge(sessionId: String) throws {
    try queue.sync {
      let url = fileURL(for: sessionId)
      guard FileManager.default.fileExists(atPath: url.path) else { return }
      try FileManager.default.removeItem(at: url)
    }
    notifyPending()
  }

  private func notifyPending() {
    guard let onPendingChanged else { return }
    onPendingChanged(pendingSessionIds.count)
  }
```

```swift
// ios/KiteWatch/Transfer/TransferManager.swift
import os.log

private let transferLog = Logger(subsystem: "com.enzocorsiero.kite.watch", category: "Transfer")

// nella classe, accanto a `outbox` (riga 30)
  /// N166: stato consegnabile alla UI (pendenti + raggiungibilità iPhone).
  public var onStateChange: ((_ pending: Int, _ reachable: Bool) -> Void)?

// init (righe 34-40): agganciare l'outbox e pubblicare lo stato iniziale
  public init(outboxDirectory: URL, session: WCSession? = WCSession.isSupported() ? .default : nil) {
    self.session = session
    super.init()
    self.outbox = TransferOutbox(directory: outboxDirectory, sender: self)
    self.outbox.onPendingChanged = { [weak self] _ in self?.publishState() }
    self.session?.delegate = self
    self.session?.activate()
    publishState()
  }

  private func publishState() {
    onStateChange?(outbox.pendingSessionIds.count, session?.isReachable ?? false)
  }

// sendPayloadFile (righe 59-66): log su ogni ramo (N166: "un transfer bloccato
// non è diagnosticabile dal polso")
  public func sendPayloadFile(_ url: URL, sessionId: String) {
    guard let session, session.activationState == .activated else {
      transferLog.info("invio rimandato (WCSession non attivata): \(sessionId, privacy: .public)")
      return
    }
    let alreadyInFlight = session.outstandingFileTransfers.contains {
      ($0.file.metadata?["sessionId"] as? String) == sessionId
    }
    guard !alreadyInFlight else {
      transferLog.info("invio saltato (già in volo): \(sessionId, privacy: .public)")
      return
    }
    transferLog.info("transferFile avviato: \(sessionId, privacy: .public)")
    _ = session.transferFile(url, metadata: ["sessionId": sessionId])
  }

// handleAck (righe 77-86): niente più `try?` muto (vincolo globale sui catch)
  private func handleAck(_ payload: [String: Any]) {
    var ids: [String] = []
    if let sessionId = payload["ackSessionId"] as? String { ids.append(sessionId) }
    if let sessionIds = payload["ackSessionIds"] as? [String] { ids.append(contentsOf: sessionIds) }
    for sessionId in ids {
      do {
        try outbox.acknowledge(sessionId: sessionId)
        transferLog.info("ack ricevuto: \(sessionId, privacy: .public)")
      } catch {
        transferLog.error("ack fallito per \(sessionId, privacy: .public): \(error.localizedDescription, privacy: .public)")
      }
    }
  }

// delegate (righe 91-116): pubblicare lo stato a ogni evento
  public func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                       error: Error?) {
    if let error {
      transferLog.error("activation fallita: \(error.localizedDescription, privacy: .public)")
    }
    handleAck(session.receivedApplicationContext)
    outbox.retryPending()
    publishState()
  }

  public func sessionReachabilityDidChange(_ session: WCSession) {
    transferLog.info("reachability: \(session.isReachable, privacy: .public)")
    outbox.retryPending()
    publishState()
  }

  public func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    handleAck(message)
    publishState()
  }

  public func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
    handleAck(applicationContext)
    publishState()
  }
```

```swift
// ios/KiteWatch/AppModel.swift

public enum WatchError: Equatable {
  case workoutFailed(String)
  case startFailed(String)
  case permissionDenied(StartBlocker)
  /// N166: enqueue/flush verso l'outbox fallito — la sessione NON è persa
  /// (resta il file di store), ma l'utente deve saperlo.
  case transferFailed(String)
}

  public private(set) var pendingTransfers = 0
  public private(set) var phoneReachable = false

// in init(), dopo la costruzione di transferManager (riga 58)
    transferManager.onStateChange = { [weak self] pending, reachable in
      DispatchQueue.main.async {
        self?.pendingTransfers = pending
        self?.phoneReachable = reachable
      }
    }

// in stop() (E3.6), nel ramo `catch` dell'enqueue: oltre al log e allo spostamento
// del file in `.jsonl`, l'errore arriva ora anche a schermo
            self.lastError = .transferFailed(error.localizedDescription)
```

```swift
// ios/KiteWatch/Views/StartView.swift — corpo aggiornato (N163 + N172 + N166)
struct StartView: View {
  let model: AppModel

  /// N172: l'ultimo sport scelto sopravvive alla chiusura dell'app.
  @AppStorage(SportPreference.storageKey) private var storedSport: String = SportPreference.encode(.kite)

  private var selectedSport: Sport { SportPreference.decode(storedSport) }

  var body: some View {
    VStack(spacing: 8) {
      Text("Kite")
        .font(.headline)
        .foregroundStyle(WatchTheme.textPrimary)

      // N163: due righe a piena larghezza — 56×56 per bersaglio (ui-spec §1.5
      // "min tap target 48×48, Watch 56×56"), niente più due bottoni da 44 pt
      // affiancati a 8 pt di distanza con i guanti in neoprene.
      sportButton(.kite, label: "Kite")
      sportButton(.wing, label: "Wing")

      Button {
        model.start(sport: selectedSport)
      } label: {
        Text("Start")
          .font(.title3.bold())
          .frame(maxWidth: .infinity, minHeight: 56)
      }
      .buttonStyle(.borderedProminent)
      .tint(WatchTheme.signal)

      if let badge = SyncBadge.text(pending: model.pendingTransfers, reachable: model.phoneReachable) {
        Text(badge)
          .font(WatchTheme.label)
          .foregroundStyle(WatchTheme.textSecondary)
          .multilineTextAlignment(.center)
      }
    }
    .padding()
    .background(WatchTheme.ink)
    // alert su lastError: introdotto da E3.3, `errorText` estesa qui sotto
  }

  private func sportButton(_ sport: Sport, label: String) -> some View {
    Button {
      storedSport = SportPreference.encode(sport)
    } label: {
      Text(label)
        .font(.body.bold())
        .frame(maxWidth: .infinity, minHeight: 56)
    }
    .buttonStyle(.bordered)
    .tint(selectedSport == sport ? WatchTheme.measure : WatchTheme.surface)
    .foregroundStyle(WatchTheme.textPrimary)
    .accessibilityAddTraits(selectedSport == sport ? [.isSelected] : [])
  }

  // errorText (E3.3): nuovo ramo
  private var errorText: String {
    switch model.lastError {
    case .permissionDenied(let b): return b.message
    case .startFailed(let m): return "Avvio fallito: \(m)"
    case .workoutFailed(let m): return "Sessione interrotta da Salute: \(m)"
    case .transferFailed(let m): return "Consegna all'iPhone fallita: \(m). La sessione è salvata sul watch e riparte da sola."
    case nil: return ""
    }
  }
}
```

```swift
// ios/KiteWatch/Views/SummaryView.swift

// nel VStack, sotto le statRow e sopra i bottoni (dopo riga 27):
      // N236: i valori del polso vengono dal solo barometro on-device;
      // l'iPhone li raffina con la fusione baro/IMU (jump_refiner.dart) e può
      // mostrare cifre diverse. Etichettarli come stima è l'unico modo onesto
      // di presentarli senza far sembrare inaffidabile la misura.
      Text("≈ stima live · valori definitivi sull'iPhone")
        .font(WatchTheme.label)
        .foregroundStyle(WatchTheme.textSecondary)
        .multilineTextAlignment(.center)

      if let badge = SyncBadge.text(pending: model.pendingTransfers, reachable: model.phoneReachable) {
        Text(badge)
          .font(WatchTheme.label)
          .foregroundStyle(model.phoneReachable ? WatchTheme.textSecondary : WatchTheme.signal)
      }

// maxJumpText (righe 68-74)
  private var maxJumpText: String {
    guard let maxJump = payload.jumpsOnDevice.max(by: { $0.heightM < $1.heightM }) else {
      return "—"
    }
    let airtimeS = Double(maxJump.airtimeMs) / 1000
    return String(format: "≈ H %.1fm · %.1fs", maxJump.heightM, airtimeS)
  }
```

```swift
// ios/KiteWatch/Views/InSessionView.swift — jumpText (N236)
  /// "≈ H 2.4m · 0.8s": la tilde dice che è la stima on-device (solo baro),
  /// non il valore raffinato che l'iPhone mostrerà dopo l'ack.
  private func jumpText(_ jump: Jump) -> String {
    let airtimeS = Double(jump.airtimeMs) / 1000
    return String(format: "≈ H %.1fm · %.1fs", jump.heightM, airtimeS)
  }
```

- [ ] **Step 4: Esegui e verifica che passi**

`cd ios/KiteWatchCore && swift test` → verdi: 4 nuovi in `WatchUiStateTests`, 1 nuovo in `TransferOutboxTests`, nessuna regressione sulle suite esistenti.
`xcodebuild -project ios/Runner.xcodeproj -scheme KiteWatch -destination 'generic/platform=watchOS Simulator' build CODE_SIGNING_ALLOWED=NO` → `** BUILD SUCCEEDED **`.
Verifica manuale dei tap target sul simulatore 41 mm (il più stretto): i tre bottoni di `StartView` restano ≥56 pt e non si sovrappongono.

- [ ] **Step 5: Commit**

```
git add ios/KiteWatchCore/Sources/KiteWatchCore/SyncBadge.swift ios/KiteWatchCore/Sources/KiteWatchCore/SportPreference.swift ios/KiteWatchCore/Sources/KiteWatchCore/TransferOutbox.swift ios/KiteWatchCore/Tests/KiteWatchCoreTests/WatchUiStateTests.swift ios/KiteWatchCore/Tests/KiteWatchCoreTests/TransferOutboxTests.swift ios/KiteWatch/Transfer/TransferManager.swift ios/KiteWatch/AppModel.swift ios/KiteWatch/Views ios/Runner.xcodeproj/project.pbxproj
git commit -m "fix(watch): tap target 56 pt, sport ricordato, altezze come stima, stato di sync a schermo (N163, N172, N236, N166)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E3.9: Campionamento adattivo sotto soglia di velocità e altimetro assente senza altezze inventate

**Chiude:** N152, N317
**Files:**
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/SamplingPolicy.swift`
- Create: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/SamplingPolicyTests.swift`
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift` (+`ecoAfterIdleMs`)
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift:16-24` (`MotionSample.altM` opzionale), `:26-41` (protocolli +`setSamplingMode`), `:61-77` (policy + `sawBaro`), `:95-117` (reset), `:119-161` (`stop`: `baroAvailable` nel summary), `:163-184` e `:186-203` (`handle`)
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/Payload.swift:46-58` (`SessionSummary.baroAvailable`)
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/JumpDetector.swift:6-48` (quota opzionale), `ios/KiteWatchCore/Sources/KiteWatchCore/ImuAggregator.swift:6-48` (quota opzionale)
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/PayloadAssembler.swift:53-56` (`baroAvailable` in recovery)
- Modify: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecorderTests.swift:6-22` (fake con `setSamplingMode`), `ios/KiteWatchCore/Tests/KiteWatchCoreTests/JumpDetectorTests.swift` (+1 test), `ios/KiteWatchCore/Tests/KiteWatchCoreTests/PayloadTests.swift` (+1 test)
- Modify: `ios/KiteWatch/Sensors/MotionProvider.swift:15-81` (autorizzazione/errore altimetro, cadenza adattiva)
- Modify: `ios/KiteWatch/Sensors/LocationProvider.swift` (`setSamplingMode`)
- Modify: `ios/KiteWatch/Views/InSessionView.swift` (`jumpText` senza altezza quando il baro manca)
- Modify: `lib/domain/session_summary.dart:3-29`, `lib/domain/session_metrics.dart:7-44`, `lib/metrics/metrics_engine.dart:12-28`, `lib/ui/screens/session/session_detail_screen.dart:264` e `:1173-1194`
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/SamplingPolicyTests.swift`, `test/metrics/metrics_engine_test.dart`, `test/domain/watch_payload_test.dart`, `test/ui/session_detail_test.dart`
**Interfaces:**
- Consumes: `WatchThresholds.idleSpeedMs` (E3.5); `SessionRecorder.onLive` e `WatchTheme` (E3.7); `LocationSampleMapper` (E3.1, resta invariato: `LocationSample` non cambia); `SessionRecorder.resume(draft:events:recovered:)` (E3.2).
- Produces: `public enum SamplingMode: Equatable { case full, eco }`; `public struct SamplingPolicy { var mode: SamplingMode { get }; mutating func observe(speedMs: Double, tMs: Int) -> SamplingMode?; mutating func reset() }`; `LocationProviding.setSamplingMode(_:)` e `MotionProviding.setSamplingMode(_:)` (nuovi requisiti di protocollo); `MotionSample.altM: Double?`; `SessionSummary.baroAvailable: Bool` (Swift, default `true`) e `SessionSummary.baroAvailable` (Dart, default `true`); `SessionMetrics.jumpsWithoutHeight: int` (Dart, default `0`); `SessionRecorder.onSamplingMode: ((SamplingMode) -> Void)?`. E3.10/E3.11 non toccano queste firme; E4 (trim sessione) continua a leggere `payload.jumpsOnDevice` invariato — `Jump` non cambia forma.

**Perché il flag di sessione e non un'altezza nullable per salto:** rendere `Jump.heightM` opzionale lato Dart romperebbe una quindicina di call site non-null in E1/E4/E5/E6 (`j.heightM.isNaN`, `units.height(jump.heightM)`, riduzioni `reduce(max)`), per un caso in cui O TUTTI i salti della sessione hanno la quota o NESSUNO ne ha (il barometro è disponibile o no per l'intera sessione). Il flag `summary.baroAvailable` porta esattamente la stessa informazione e il motore metriche lo traduce in `SessionMetrics.jumps` vuoto + `jumpsWithoutHeight: N`: PB, classifiche, medie e grafici — che leggono tutti `metrics.jumps` — non vedono più uno 0.0 inventato, e i loro empty state esistenti (`'—'`) scattano da soli.

- [ ] **Step 1: Scrivi il test che fallisce**

```swift
// ios/KiteWatchCore/Tests/KiteWatchCoreTests/SamplingPolicyTests.swift
import XCTest
@testable import KiteWatchCore

final class SamplingPolicyTests: XCTestCase {

  func testStartsAtFullRate() {
    let p = SamplingPolicy()
    XCTAssertEqual(p.mode, .full)
  }

  func testDropsToEcoOnlyAfterSustainedLowSpeed() {
    var p = SamplingPolicy()
    XCTAssertNil(p.observe(speedMs: 0.2, tMs: 0))
    XCTAssertNil(p.observe(speedMs: 0.2, tMs: WatchThresholds.ecoAfterIdleMs - 1000),
                 "fermo da poco: ancora full, il rider sta solo aspettando una raffica")
    XCTAssertEqual(p.observe(speedMs: 0.2, tMs: WatchThresholds.ecoAfterIdleMs), .eco)
    XCTAssertNil(p.observe(speedMs: 0.2, tMs: WatchThresholds.ecoAfterIdleMs + 5000),
                 "già in eco: nessuna riemissione")
    XCTAssertEqual(p.mode, .eco)
  }

  func testReturnsToFullOnTheFirstMovingFix() {
    var p = SamplingPolicy()
    _ = p.observe(speedMs: 0.1, tMs: 0)
    XCTAssertEqual(p.observe(speedMs: 0.1, tMs: WatchThresholds.ecoAfterIdleMs), .eco)
    XCTAssertEqual(p.observe(speedMs: WatchThresholds.idleSpeedMs, tMs: WatchThresholds.ecoAfterIdleMs + 1000),
                   .full, "riparte a pieno regime al primo fix in movimento, senza attese")
    XCTAssertEqual(p.mode, .full)
  }

  func testBriefStopDoesNotDropToEco() {
    var p = SamplingPolicy()
    _ = p.observe(speedMs: 8, tMs: 0)
    _ = p.observe(speedMs: 0.4, tMs: 1000)
    _ = p.observe(speedMs: 8, tMs: 30_000)                      // riparte: timer azzerato
    XCTAssertNil(p.observe(speedMs: 0.4, tMs: 30_000 + WatchThresholds.ecoAfterIdleMs - 1000))
  }

  func testResetRearmsFullRate() {
    var p = SamplingPolicy()
    _ = p.observe(speedMs: 0.1, tMs: 0)
    _ = p.observe(speedMs: 0.1, tMs: WatchThresholds.ecoAfterIdleMs)
    p.reset()
    XCTAssertEqual(p.mode, .full)
  }
}
```

```swift
// ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecorderTests.swift — aggiungere

  // MARK: (12) N152 — la cadenza dei provider segue la velocità

  func testProvidersSwitchToEcoWhenStoppedAndBackToFullWhenMoving() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile())

    try recorder.start(sport: .kite)
    location.emit(LocationSample(tMs: 0, lat: 43, lon: 10, speedMs: 0.2, accuracyM: 5))
    location.emit(LocationSample(tMs: WatchThresholds.ecoAfterIdleMs, lat: 43, lon: 10,
                                 speedMs: 0.2, accuracyM: 5))
    XCTAssertEqual(motion.modes, [.eco])
    XCTAssertEqual(location.modes, [.eco])

    location.emit(LocationSample(tMs: WatchThresholds.ecoAfterIdleMs + 1000, lat: 43, lon: 10,
                                 speedMs: 9.0, accuracyM: 5))
    XCTAssertEqual(motion.modes, [.eco, .full])
    XCTAssertEqual(location.modes, [.eco, .full])
  }

  // MARK: (13) N317 — senza altimetro nessuna altezza, e il payload lo dichiara

  func testMissingBarometerMarksSummaryAndNeverInventsHeights() throws {
    let location = FakeLocationProvider(); let motion = FakeMotionProvider()
    let workout = FakeWorkoutController()
    let recorder = makeRecorder(location, motion, workout, storeURL: tempFile())

    try recorder.start(sport: .kite)
    // stesso stream di feedJumpStream ma senza quota (altM nil = baro negato)
    var t = 0
    func step(_ v: Double) { motion.emit(MotionSample(tMs: t, vertG: v, altM: nil)); t += 20 }
    for _ in 0..<100 { step(1.0) }
    step(4.5)
    for _ in 0..<40 { step(0.1) }
    step(3.5)
    for _ in 0..<50 { step(1.0) }

    let payload = try recorder.stop()
    XCTAssertEqual(payload.jumpsOnDevice.count, 1, "il salto si rileva lo stesso: vertG basta")
    XCTAssertFalse(payload.summary.baroAvailable)
    XCTAssertNil(payload.imu.first?.baroAltM)

    // Con il baro presente il flag resta true (controprova).
    let recorder2 = makeRecorder(FakeLocationProvider(), FakeMotionProvider(),
                                  FakeWorkoutController(), storeURL: tempFile())
    try recorder2.start(sport: .kite)
    XCTAssertTrue(try recorder2.stop().summary.baroAvailable == false,
                  "nessun campione motion: nessuna prova di barometro, flag false")
  }
```

```swift
// ios/KiteWatchCore/Tests/KiteWatchCoreTests/JumpDetectorTests.swift — aggiungere

  func testJumpWithoutAltitudeKeepsAirtimeAndReportsZeroHeight() {
    var d = JumpDetector()
    var jump: Jump?
    var t = 0
    func step(_ v: Double) {
      if let j = d.add(vertG: v, altM: nil, tMs: t) { jump = j }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }
    step(4.5)
    for _ in 0..<40 { step(0.1) }   // 800 ms di airtime
    step(3.0)

    XCTAssertNotNil(jump)
    XCTAssertEqual(jump?.airtimeMs, 820)
    XCTAssertEqual(jump?.heightM, 0,
                   "senza quota l'altezza non è misurabile: 0 nel payload, ma summary.baroAvailable=false la rende non mostrabile")
  }
```

```dart
// test/metrics/metrics_engine_test.dart — aggiungere
  test('senza barometro i salti non entrano nelle metriche ma vengono contati', () {
    final s = buildKiteSession();               // 2 salti, baro presente
    final noBaro = WatchPayload(
      summary: SessionSummary(
        id: s.payload.summary.id,
        sport: s.payload.summary.sport,
        startedAt: s.payload.summary.startedAt,
        durationS: s.payload.summary.durationS,
        baroAvailable: false,
      ),
      track: s.payload.track,
      imu: s.payload.imu,
      jumpsOnDevice: s.payload.jumpsOnDevice,
    );

    final r = analyzeSession(noBaro);
    expect(r.metrics.jumps, isEmpty,
        reason: 'nessuna altezza misurata: mai un 0.0 in PB/medie/classifiche');
    expect(r.metrics.jumpsWithoutHeight, 2);
    expect(r.metrics.speed.maxSpeedMs, closeTo(12, 0.5), reason: 'il resto resta intatto');
    expect(SessionMetrics.fromJson(r.metrics.toJson()).jumpsWithoutHeight, 2);
  });
```

```dart
// test/domain/watch_payload_test.dart — aggiungere
  test('baroAvailable: assente = true (payload watch pre-N317), false rispettato', () {
    expect(WatchPayload.fromJson(_validJson()).summary.baroAvailable, isTrue);

    final j = _validJson();
    (j['summary'] as Map<String, dynamic>)['baroAvailable'] = false;
    final p = WatchPayload.fromJson(j);
    expect(p.summary.baroAvailable, isFalse);
    expect(WatchPayload.fromJson(p.toJson()).summary.baroAvailable, isFalse);
  });
```

```dart
// test/ui/session_detail_test.dart — aggiungere
  testWidgets('sessione senza altimetro: nessuna altezza, ma i salti sono dichiarati', (
    tester,
  ) async {
    await db.sessionDao.insertFullSession(
      summary: SessionSummary(
        id: 'no-baro-session',
        sport: Sport.kite,
        startedAt: DateTime(2026, 2, 2, 15),
        durationS: 1800,
        baroAvailable: false,
      ),
      metrics: const SessionMetrics(
        speed: SpeedStats(
          maxSpeedMs: 11,
          avgMovingSpeedMs: 8,
          distanceM: 9000,
          movingTimeS: 1200,
        ),
        jumps: [],
        maneuvers: [],
        foil: null,
        issues: [],
        jumpsWithoutHeight: 4,
      ),
      cleanedTrack: const [],
      spotName: 'No Baro Spot',
    );

    await tester.pumpWidget(_appWith(db, 'no-baro-session'));
    await tester.pumpAndSettle();

    expect(find.text('4 jumps · height not measured'), findsOneWidget);
    expect(find.text('Enable Motion & Fitness on the watch to measure height'),
        findsOneWidget);
    expect(find.text('0.00'), findsNothing, reason: 'mai un\'altezza inventata');

    await _settle(tester);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`cd ios/KiteWatchCore && swift test` → `error: cannot find 'SamplingPolicy' in scope`, `value of type 'FakeMotionProvider' has no member 'modes'`, `value of type 'SessionSummary' has no member 'baroAvailable'`, `cannot convert value 'nil' to expected argument type 'Double'`.
`flutter test test/metrics/metrics_engine_test.dart test/domain/watch_payload_test.dart test/ui/session_detail_test.dart` → `No named parameter with the name 'baroAvailable'`, `No named parameter with the name 'jumpsWithoutHeight'`, `Expected: exactly one matching candidate  Actual: _TextFinder:<zero widgets>`.

- [ ] **Step 3: Implementazione minima**

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift — aggiungere in coda
  /// Fermo continuo (sotto `idleSpeedMs`) oltre cui si scende a cadenza eco
  /// (ms). Spec §4.1 "autonomia 5h+: campionamento adattivo", §12 "requisito,
  /// non ottimizzazione". Un minuto: più lungo di qualsiasi pausa di manovra,
  /// molto più corto di un'attesa di vento a riva.
  public static let ecoAfterIdleMs = 60_000
```

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/SamplingPolicy.swift
/// Cadenza dei sensori. `full` = IMU 50 Hz + GPS BestForNavigation (rider in
/// acqua, salti da rilevare); `eco` = IMU 10 Hz + GPS Best (rider fermo a
/// riva: nessun salto possibile, ma la sessione resta aperta e tracciata).
public enum SamplingMode: Equatable { case full, eco }

/// N152: gate di velocità sul campionamento (spec §4.1/§12). Isteresi
/// asimmetrica deliberata — si scende in eco solo dopo `ecoAfterIdleMs`
/// continui sotto soglia, si risale a `full` al PRIMO fix in movimento: la
/// latenza di ritorno è al massimo un fix GPS (1 s), e un salto richiede
/// comunque secondi di planata prima dello stacco, quindi nessun salto può
/// cadere nella finestra a 10 Hz.
public struct SamplingPolicy {
  public private(set) var mode: SamplingMode = .full
  private var slowSinceTMs: Int?

  public init() {}

  /// Ritorna la nuova modalità SOLO quando cambia (niente riconfigurazioni
  /// ridondanti dei provider a ogni fix).
  public mutating func observe(speedMs: Double, tMs: Int) -> SamplingMode? {
    if speedMs >= WatchThresholds.idleSpeedMs {
      slowSinceTMs = nil
      guard mode != .full else { return nil }
      mode = .full
      return .full
    }
    let since = slowSinceTMs ?? tMs
    slowSinceTMs = since
    guard mode != .eco, tMs - since >= WatchThresholds.ecoAfterIdleMs else { return nil }
    mode = .eco
    return .eco
  }

  public mutating func reset() {
    mode = .full
    slowSinceTMs = nil
  }
}
```

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift

// righe 16-24: la quota può mancare (N317)
/// `altM` è `nil` quando il barometro non è disponibile o non autorizzato
/// (Movimento e fitness negato): l'altezza dei salti NON è misurabile e non
/// va sostituita con uno 0 — cfr. `SessionSummary.baroAvailable`.
public struct MotionSample: Equatable {
  public let tMs: Int
  public let vertG: Double
  public let altM: Double?

  public init(tMs: Int, vertG: Double, altM: Double?) {
    self.tMs = tMs; self.vertG = vertG; self.altM = altM
  }
}

// righe 26-36: i provider sanno cambiare cadenza
public protocol LocationProviding: AnyObject {
  var onSample: ((LocationSample) -> Void)? { get set }
  func start()
  func stop()
  func setSamplingMode(_ mode: SamplingMode)
}

public protocol MotionProviding: AnyObject {
  var onSample: ((MotionSample) -> Void)? { get set }
  func start()
  func stop()
  func setSamplingMode(_ mode: SamplingMode)
}

// nuove stored property (accanto a jumpDetector, riga 61)
  private var sampling = SamplingPolicy()
  /// N317: prova che il barometro ha davvero prodotto una lettura in questa
  /// sessione. Falso ⇒ nessuna altezza di salto è misurata.
  private var sawBaro = false
  public var onSamplingMode: ((SamplingMode) -> Void)?

// in start() (blocco reset, righe 100-108) e in resume(): 
    sampling.reset()
    sawBaro = false
    location.setSamplingMode(.full)
    motion.setSamplingMode(.full)

// stop(), righe 157-158: il summary dichiara la disponibilità del baro
    let summary = SessionSummary(id: id, sport: sport, startedAt: startedAt,
                                  durationS: lastTMs / 1000, baroAvailable: sawBaro)

// handle(_ sample: LocationSample): dopo emitLive(nowTMs:)
    if let mode = sampling.observe(speedMs: sample.speedMs, tMs: sample.tMs) {
      location.setSamplingMode(mode)
      motion.setSamplingMode(mode)
      onSamplingMode?(mode)
    }

// handle(_ sample: MotionSample), riga 187:
    if let alt = sample.altM {
      lastAltM = alt
      sawBaro = true
    }
    // (il resto invariato: jumpDetector.add(vertG:altM:tMs:) e
    //  imuAggregator.add(...) ricevono ora `sample.altM` opzionale)
    if let jump = jumpDetector.add(vertG: sample.vertG, altM: sample.altM, tMs: sample.tMs) { … }
    if let window = imuAggregator.add(vertG: sample.vertG, altM: sample.altM, tMs: sample.tMs) { … }
```

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/JumpDetector.swift — quota opzionale
  private enum State {
    case riding
    case takeoff(tMs: Int, baseAlt: Double?)
    case airborne(tMs: Int, baseAlt: Double?, maxAlt: Double?)
  }

  public mutating func add(vertG: Double, altM: Double?, tMs: Int) -> Jump? {
    switch state {
    case .riding:
      if vertG >= WatchThresholds.jumpTakeoffPeakG {
        state = .takeoff(tMs: tMs, baseAlt: altM)
      }
      return nil

    case .takeoff(let t0, let baseAlt):
      if tMs - t0 > WatchThresholds.jumpFreefallWindowMs {
        state = .riding
      } else if vertG <= WatchThresholds.jumpFreefallMaxG {
        state = .airborne(tMs: t0, baseAlt: baseAlt, maxAlt: altM)
      }
      return nil

    case .airborne(let t0, let baseAlt, let maxAlt):
      // `nil` propaga: se una sola delle due quote manca, l'altezza non è
      // misurabile e vale 0 — il consumatore la scarta via
      // `SessionSummary.baroAvailable == false` (N317), non la mostra.
      let newMax: Double? = [maxAlt, altM].compactMap { $0 }.max()
      let airtime = tMs - t0
      if airtime > WatchThresholds.jumpMaxAirtimeMs {
        state = .riding
        return nil
      }
      if vertG >= WatchThresholds.jumpLandingMinPeakG {
        state = .riding
        guard airtime >= WatchThresholds.jumpMinAirtimeMs else { return nil }
        let height: Double
        if let base = baseAlt, let peak = newMax { height = max(0, peak - base) } else { height = 0 }
        return Jump(tTakeoffMs: t0, airtimeMs: airtime, heightM: height, landingPeakG: vertG)
      }
      state = .airborne(tMs: t0, baseAlt: baseAlt, maxAlt: newMax)
      return nil
    }
  }
```

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/ImuAggregator.swift — quota opzionale
  private var lastAlt: Double?

  public mutating func add(vertG: Double, altM: Double?, tMs: Int) -> ImuWindow? { … lastAlt = altM ?? lastAlt … }

  private func makeWindow() -> ImuWindow {
    let mean = sum / Double(count)
    let variance = max(0, sumSq / Double(count) - mean * mean)
    return ImuWindow(tMs: second * 1000, vertPeakG: peak,
                     vertRmsG: variance.squareRoot(), baroAltM: lastAlt)
  }

  private mutating func reset() {
    peak = 0; sum = 0; sumSq = 0; count = 0   // lastAlt NON si azzera: è l'ultima quota nota
  }
```

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/Payload.swift

// righe 22-32: la quota della finestra può mancare (chiave omessa nel JSON)
public struct ImuWindow: Codable, Equatable {
  public let tMs: Int
  public let vertPeakG: Double
  public let vertRmsG: Double
  public let baroAltM: Double?

  public init(tMs: Int, vertPeakG: Double, vertRmsG: Double, baroAltM: Double?) {
    self.tMs = tMs; self.vertPeakG = vertPeakG
    self.vertRmsG = vertRmsG; self.baroAltM = baroAltM
  }
}

// righe 46-58: flag di sessione
public struct SessionSummary: Codable, Equatable {
  public let id: String
  public let sport: Sport
  /// ISO-8601 UTC con millisecondi e suffisso Z.
  public let startedAt: String
  public let durationS: Int
  /// N317: `false` quando il barometro non ha prodotto nessuna lettura
  /// (CMAltimeter non disponibile o "Movimento e fitness" negato). Le altezze
  /// dei salti di questa sessione NON sono misurate e non vanno mostrate.
  /// Default `true` per non toccare i call site esistenti (test/fixture).
  public let baroAvailable: Bool

  public init(id: String, sport: Sport, startedAt: String, durationS: Int,
              baroAvailable: Bool = true) {
    self.id = id; self.sport = sport
    self.startedAt = startedAt; self.durationS = durationS
    self.baroAvailable = baroAvailable
  }
}
```

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/PayloadAssembler.swift — righe 53-56
    guard let draft else { return nil }
    // Percorso di recovery: il flag `sawBaro` del recorder live non è
    // persistito, quindi si deduce dagli eventi. Una sola quota diversa da
    // nil in una finestra imu (o in un track point) dimostra che il
    // barometro stava misurando. Se non ce n'è nessuna, tutte le altezze
    // ricostruite varrebbero comunque 0: dichiararlo è l'unica lettura onesta.
    let baroSeen = imu.contains { $0.baroAltM != nil } || track.contains { $0.baroAltM != nil }
    let summary = SessionSummary(id: draft.id, sport: draft.sport,
                                  startedAt: draft.startedAt, durationS: lastTMs / 1000,
                                  baroAvailable: baroSeen)
    return WatchPayload(summary: summary, track: track, imu: imu, jumpsOnDevice: jumps)
```

```swift
// ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecorderTests.swift — righe 6-22: fake aggiornati
final class FakeLocationProvider: LocationProviding {
  var onSample: ((LocationSample) -> Void)?
  private(set) var startCount = 0
  private(set) var stopCount = 0
  private(set) var modes: [SamplingMode] = []
  func start() { startCount += 1 }
  func stop() { stopCount += 1 }
  func setSamplingMode(_ mode: SamplingMode) { modes.append(mode) }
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
  func emit(_ s: MotionSample) { onSample?(s) }
}
```
Nota: `start()`/`resume()` chiamano `setSamplingMode(.full)` prima di ogni test, quindi i test (12) confrontano `modes` DOPO aver rimosso il primo elemento — nel test sopra `modes` è letta solo dopo lo start e il primo `.full` iniziale è quello che la policy non riemette; per non dipendere dall'ordine, i fake espongono `modes` e il test (12) asserisce `[.eco]`/`[.eco, .full]` **dopo** aver svuotato l'array in coda a `start` (`location.modes.removeAll()` non è disponibile su una `private(set)`: aggiungere `func resetModes() { modes.removeAll() }` ai due fake e chiamarla subito dopo `try recorder.start(sport:)` nel test).

```swift
// ios/KiteWatch/Sensors/MotionProvider.swift
import CoreMotion
import KiteWatchCore
import os.log

private let motionLog = Logger(subsystem: "com.enzocorsiero.kite.watch", category: "MotionProvider")

final class MotionProvider: NSObject, MotionProviding {
  var onSample: ((MotionSample) -> Void)?

  private let motionManager = CMMotionManager()
  private let altimeter = CMAltimeter()
  private var startDate: Date?
  /// `nil` finché il barometro non consegna una lettura valida: mai 0 di
  /// default (N317 — con 0 ogni salto risultava alto 0.00 m).
  private var lastAltM: Double?
  private var firstMotionTimestamp: TimeInterval?
  private var firstSampleOffsetMs: Double = 0
  private var mode: SamplingMode = .full

  /// Cadenza deviceMotion per modalità (N152): 50 Hz servono a rilevare
  /// stacco/atterraggio, 10 Hz bastano a tenere viva la sessione da fermo.
  private static func interval(for mode: SamplingMode) -> TimeInterval {
    mode == .full ? 0.02 : 0.1
  }

  func start() {
    startDate = Date()
    firstMotionTimestamp = nil
    firstSampleOffsetMs = 0
    lastAltM = nil

    startAltimeter()

    guard motionManager.isDeviceMotionAvailable else {
      motionLog.error("deviceMotion non disponibile: nessun salto sarà rilevato")
      return
    }
    motionManager.deviceMotionUpdateInterval = Self.interval(for: mode)
    motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, error in
      guard let self else { return }
      if let error {
        motionLog.error("deviceMotion error: \(error.localizedDescription, privacy: .public)")
        return
      }
      guard let motion, let startDate = self.startDate else { return }
      … // mappatura tMs/vertG invariata (righe 55-72)
      self.onSample?(MotionSample(tMs: tMs, vertG: vertG, altM: self.lastAltM))
    }
  }

  /// N317: l'altimetro richiede "Movimento e fitness". Prima si scartava
  /// l'errore (`guard let data else { return }`) e `lastAltM` restava 0,
  /// quindi ogni salto finiva a 0.00 m in PB e classifiche.
  private func startAltimeter() {
    guard CMAltimeter.isRelativeAltitudeAvailable() else {
      motionLog.error("altimetro assente su questo hardware: altezze non misurabili")
      return
    }
    let status = CMAltimeter.authorizationStatus()
    guard status != .denied, status != .restricted else {
      motionLog.error("altimetro non autorizzato (status \(status.rawValue, privacy: .public)): altezze non misurabili")
      return
    }
    altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, error in
      if let error {
        motionLog.error("altimetro in errore: \(error.localizedDescription, privacy: .public)")
        self?.lastAltM = nil
        return
      }
      guard let data else { return }
      self?.lastAltM = data.relativeAltitude.doubleValue
    }
  }

  /// N152. L'altimetro NON si ferma in eco: `stopRelativeAltitudeUpdates`
  /// azzererebbe la baseline relativa (i delta di quota dei due tratti
  /// diventerebbero incomparabili) a fronte di un consumo trascurabile
  /// rispetto a IMU e GPS.
  func setSamplingMode(_ mode: SamplingMode) {
    guard mode != self.mode else { return }
    self.mode = mode
    guard motionManager.isDeviceMotionActive else { return }
    motionManager.deviceMotionUpdateInterval = Self.interval(for: mode)
    motionLog.info("cadenza IMU → \(mode == .full ? "50Hz" : "10Hz", privacy: .public)")
  }

  func stop() {
    motionManager.stopDeviceMotionUpdates()
    altimeter.stopRelativeAltitudeUpdates()
    mode = .full
  }
}
```

```swift
// ios/KiteWatch/Sensors/LocationProvider.swift — aggiungere
  private var mode: SamplingMode = .full

  /// N152: da fermo BestForNavigation non serve (è il profilo GPS più
  /// costoso) e un `distanceFilter` di 10 m evita di svegliare il chip a ogni
  /// oscillazione del fix a riva.
  func setSamplingMode(_ mode: SamplingMode) {
    guard mode != self.mode else { return }
    self.mode = mode
    manager.desiredAccuracy = mode == .full ? kCLLocationAccuracyBestForNavigation
                                            : kCLLocationAccuracyBest
    manager.distanceFilter = mode == .full ? kCLDistanceFilterNone : 10
  }

// in start(): ripristinare il profilo pieno prima di startUpdatingLocation()
    mode = .full
    manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
    manager.distanceFilter = kCLDistanceFilterNone
```

```swift
// ios/KiteWatch/Views/InSessionView.swift — jumpText: senza baro niente altezza
  private func jumpText(_ jump: Jump) -> String {
    let airtimeS = Double(jump.airtimeMs) / 1000
    guard model.baroAvailable else { return String(format: "H — · %.1fs", airtimeS) }
    return String(format: "≈ H %.1fm · %.1fs", jump.heightM, airtimeS)
  }
```
`AppModel.baroAvailable` è la stessa informazione lato UI: `public private(set) var baroAvailable = true`, aggiornata in `wire(recorder)` con `recorder.onSamplingMode` no — con un nuovo callback semplice `recorder.onBaroState = { [weak self] ok in DispatchQueue.main.async { self?.baroAvailable = ok } }`, invocato dal recorder la prima volta che `sawBaro` passa a `true` e (una sola volta) dopo 5 s di sessione senza nessuna quota.

```dart
// lib/domain/session_summary.dart
class SessionSummary {
  final String id;
  final Sport sport;
  final DateTime startedAt;
  final int durationS;

  /// N317: `false` se il watch non aveva il barometro (o il permesso
  /// "Movimento e fitness" era negato) — nessuna altezza di salto misurata.
  /// Default `true`: i payload scritti prima di questo campo venivano da
  /// watch con barometro attivo.
  final bool baroAvailable;

  const SessionSummary({
    required this.id,
    required this.sport,
    required this.startedAt,
    required this.durationS,
    this.baroAvailable = true,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'sport': sport.name,
        'startedAt': startedAt.toIso8601String(),
        'durationS': durationS,
        'baroAvailable': baroAvailable,
      };

  factory SessionSummary.fromJson(Map<String, dynamic> j) => SessionSummary(
        id: j['id'] as String,
        sport: Sport.fromName(j['sport'] as String),
        startedAt: DateTime.parse(j['startedAt'] as String),
        durationS: j['durationS'] as int,
        baroAvailable: j['baroAvailable'] as bool? ?? true,
      );
}
```

```dart
// lib/domain/session_metrics.dart — campo additivo (default 0: nessuna
// costruzione esistente va toccata)
  /// N317: salti rilevati dal watch ma senza altezza misurabile (altimetro
  /// non disponibile). Non entrano in [jumps] — un 0.00 m in PB, medie e
  /// classifiche sarebbe un dato inventato — ma il conteggio resta visibile
  /// in Session Detail.
  final int jumpsWithoutHeight;

  const SessionMetrics({
    required this.speed,
    required this.jumps,
    required this.maneuvers,
    required this.foil,
    required this.issues,
    this.jumpsWithoutHeight = 0,
  });

  Map<String, dynamic> toJson() => {
        …,
        'jumpsWithoutHeight': jumpsWithoutHeight,
      };

  factory SessionMetrics.fromJson(Map<String, dynamic> j) => SessionMetrics(
        …,
        jumpsWithoutHeight: j['jumpsWithoutHeight'] as int? ?? 0,
      );
```

```dart
// lib/metrics/metrics_engine.dart
import 'thresholds.dart';

({SessionMetrics metrics, List<TrackPoint> cleanedTrack}) analyzeSession(
    WatchPayload payload) {
  final track = cleanTrack(payload.track);
  // N317: senza barometro le altezze on-device valgono tutte 0. Tenerle
  // significherebbe scrivere PB e medie a 0.00 m; scartarle e dichiararne il
  // numero è l'unica lettura onesta dei dati raccolti.
  final bool heightsMeasured = payload.summary.baroAvailable;
  final jumps = heightsMeasured
      ? refineJumps(onDevice: payload.jumpsOnDevice, imu: payload.imu)
      : const <Jump>[];
  final int jumpsWithoutHeight = heightsMeasured
      ? 0
      : payload.jumpsOnDevice
          .where((j) => j.airtimeMs >= kJumpMinAirtimeMs)
          .length;
  final maneuvers = detectManeuvers(track);
  final metrics = SessionMetrics(
    speed: computeSpeedStats(track),
    jumps: jumps,
    maneuvers: maneuvers,
    foil: payload.summary.sport == Sport.wing
        ? computeFoilMetrics(track: track, imu: payload.imu)
        : null,
    issues: detectIssues(
        jumps: jumps, maneuvers: maneuvers, track: track, imu: payload.imu),
    jumpsWithoutHeight: jumpsWithoutHeight,
  );
  return (metrics: metrics, cleanedTrack: track);
}
```
`lib/metrics/jump_refiner.dart` e `lib/metrics/error_detector.dart` leggono `w.baroAltM` (ora `double?` lato Dart solo se il payload lo omette): filtrare le finestre senza quota prima delle riduzioni —
`final withBaro = windows.where((w) => w.baroAltM != null).toList(); if (withBaro.isEmpty) return j;` in `refineJumps` (righe 26-31) e la stessa guardia in `error_detector.dart:50-51`; `lib/domain/imu_window.dart:5,11,18,25` passa a `final double? baroAltM` con `baroAltM: (j['baroAltM'] as num?)?.toDouble()`.

```dart
// lib/ui/screens/session/session_detail_screen.dart:264 — passare il conteggio
                ] else
                  _EmptyJumpsCard(
                    colors: colors,
                    jumpsWithoutHeight: detail.metrics.jumpsWithoutHeight,
                  ),

// righe 1173-1194
class _EmptyJumpsCard extends StatelessWidget {
  const _EmptyJumpsCard({required this.colors, this.jumpsWithoutHeight = 0});

  final KiteColors colors;

  /// N317: salti realmente rilevati ma senza altezza misurabile. Diverso da
  /// "nessun salto": va detto, con il motivo e senza inventare un numero.
  final int jumpsWithoutHeight;

  @override
  Widget build(BuildContext context) {
    final bool measured = jumpsWithoutHeight == 0;
    return KiteCard(
      colors: colors,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                measured
                    ? 'No jumps this session'
                    : '$jumpsWithoutHeight jumps · height not measured',
                textAlign: TextAlign.center,
                style: KiteText.note(color: colors.textTertiary),
              ),
              if (!measured) ...[
                const SizedBox(height: 6),
                Text(
                  'Enable Motion & Fitness on the watch to measure height',
                  textAlign: TextAlign.center,
                  style: KiteText.note(color: colors.textTertiary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
```

- [ ] **Step 4: Esegui e verifica che passi**

`cd ios/KiteWatchCore && swift test` → verdi: 5 nuovi in `SamplingPolicyTests`, (12)/(13) in `SessionRecorderTests`, +1 in `JumpDetectorTests`, suite esistenti invariate.
`xcodebuild -project ios/Runner.xcodeproj -scheme KiteWatch -destination 'generic/platform=watchOS Simulator' build CODE_SIGNING_ALLOWED=NO` → `** BUILD SUCCEEDED **`.
`flutter test` → `All tests passed!` (360 + i 3 nuovi). `flutter analyze` → `No issues found!`.
Controprova consumo (spec §12, misura reale non stimata): sessione di 30 min sul simulatore watchOS con `xcrun simctl spawn <udid> log stream --predicate 'subsystem == "com.enzocorsiero.kite.watch"'` → il passaggio `cadenza IMU → 10Hz` compare dopo 60 s di fix sotto 1,5 m/s e `→ 50Hz` al primo fix in movimento; la misura di batteria vera resta al field test on-device di E13.

- [ ] **Step 5: Commit**

```
git add ios/KiteWatchCore ios/KiteWatch lib/domain/session_summary.dart lib/domain/session_metrics.dart lib/domain/imu_window.dart lib/metrics/metrics_engine.dart lib/metrics/jump_refiner.dart lib/metrics/error_detector.dart lib/ui/screens/session/session_detail_screen.dart test/metrics/metrics_engine_test.dart test/domain/watch_payload_test.dart test/ui/session_detail_test.dart ios/Runner.xcodeproj/project.pbxproj
git commit -m "feat(watch): campionamento adattivo sotto soglia e nessuna altezza inventata senza altimetro (N152, N317)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

---

### Task E3.10: WatchInbox — quarantena dei payload irrecuperabili, ack serializzato, drain su scene e handshake `ready`

**Chiude:** A32, A87, N4, N154, N155
**Files:**
- Create: `ios/Runner/WatchInbox.swift`
- Create: `ios/RunnerTests/WatchInboxTests.swift`
- Modify: `ios/Runner/AppDelegate.swift:45-96` (property `inbox`/`dartReady`, handshake `ready`, override morto rimosso), `:99-179` (drain delegato a `WatchInbox` + quarantena), `:198-257` (ack serializzato)
- Modify: `ios/Runner/SceneDelegate.swift:4-6`
- Modify: `lib/platform/watch_sync.dart:24-43` (annuncio `ready` dopo `setMethodCallHandler`)
- Modify: `test/platform/watch_sync_test.dart:12-14` (+1 test)
- Test: `ios/RunnerTests/WatchInboxTests.swift`, `test/platform/watch_sync_test.dart`
**Interfaces:**
- Consumes: `tool/add_source_file.rb <target> <gruppo> <path>` (E3.1); `KiteLog.warn(String tag, Object error, StackTrace stack)` (E0); `MethodChannelWatchSync({Future<String> Function(Map<String, dynamic>)? onPayload})` (`lib/platform/watch_sync.dart:15-47`).
- Produces: `struct WatchInbox { init(directory: URL); let directory: URL; var quarantineDirectory: URL; @discardableResult func spool(_ data: Data, sessionId: String) throws -> URL; func pending() -> [URL]; func remove(_ url: URL) throws; @discardableResult func quarantine(_ url: URL) throws -> URL; func requeueQuarantined() throws -> [URL]; static func sessionId(of url: URL) -> String; static func mergeAck(existing: [String], adding sessionId: String, limit: Int = 50) -> [String]; static let permanentFailureCodes: Set<String> }`; `AppDelegate.drainInbox()` (da `private` a internal, chiamata da `SceneDelegate.sceneDidBecomeActive`); metodo Dart→iOS `ready` sul canale `kite/watch_sync`. E3.12 aggiunge una seconda extension allo stesso `AppDelegate` e riusa `watchSession` (`:56`).

Invariante dell'inbox dopo questo task: un file in `watch-inbox/` è un payload che vale la pena riconsegnare a Dart; un file in `watch-inbox/quarantine/` è un payload che questo binario non saprà mai ingerire (`unsupported_schema` = watch più nuovo dell'iPhone, `malformed_payload` = JSON rotto) e che torna in coda una sola volta, al primo avvio dopo un aggiornamento dell'app (`CFBundleVersion` cambiato). Nessun file viene mai cancellato senza un ack partito.

- [ ] **Step 1: Scrivi il test che fallisce**

```swift
// ios/RunnerTests/WatchInboxTests.swift
import XCTest
@testable import Runner

final class WatchInboxTests: XCTestCase {
  private func tempDir() -> URL {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try! FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
  }

  private func payload(_ id: String) -> Data { Data(#"{"schemaVersion":1,"id":"\#(id)"}"#.utf8) }

  // N4: spool + pending, in ordine di arrivo (FIFO)
  func testSpooledFilesAreListedOldestFirst() throws {
    let inbox = WatchInbox(directory: tempDir())
    let first = try inbox.spool(payload("a"), sessionId: "a")
    // creationDate ha risoluzione al secondo su alcuni filesystem: forziamo
    // un ordine osservabile invece di affidarci alla velocità del test.
    try FileManager.default.setAttributes([.creationDate: Date().addingTimeInterval(-60)],
                                          ofItemAtPath: first.path)
    let second = try inbox.spool(payload("b"), sessionId: "b")

    XCTAssertEqual(inbox.pending(), [first, second])
    XCTAssertEqual(WatchInbox.sessionId(of: second), "b")
  }

  // A32: un payload messo in quarantena esce dal giro di consegna
  func testQuarantinedFileIsNoLongerPending() throws {
    let inbox = WatchInbox(directory: tempDir())
    let url = try inbox.spool(payload("a"), sessionId: "a")

    let moved = try inbox.quarantine(url)

    XCTAssertTrue(inbox.pending().isEmpty, "un file in quarantena non va mai riconsegnato a Dart")
    XCTAssertTrue(FileManager.default.fileExists(atPath: moved.path), "e non va nemmeno perso")
    XCTAssertEqual(moved.deletingLastPathComponent().lastPathComponent, "quarantine")
  }

  // A32: dopo l'aggiornamento dell'app la quarantena torna in coda una volta
  func testRequeueQuarantinedBringsFilesBackIntoPending() throws {
    let inbox = WatchInbox(directory: tempDir())
    let url = try inbox.spool(payload("a"), sessionId: "a")
    try inbox.quarantine(url)

    let back = try inbox.requeueQuarantined()

    XCTAssertEqual(back.map { $0.lastPathComponent }, ["a.json"])
    XCTAssertEqual(inbox.pending().map { $0.lastPathComponent }, ["a.json"])
    XCTAssertTrue(try inbox.requeueQuarantined().isEmpty, "seconda chiamata: niente da rimettere in coda")
  }

  // A87: merge degli ack senza perdite, senza duplicati, con cap FIFO
  func testMergeAckKeepsEveryPendingIdAndCapsTheList() {
    let one = WatchInbox.mergeAck(existing: ["a"], adding: "b")
    XCTAssertEqual(one, ["a", "b"], "il secondo ack non sovrascrive il primo")
    XCTAssertEqual(WatchInbox.mergeAck(existing: ["a", "b"], adding: "a"), ["b", "a"],
                   "nessun duplicato: l'id ri-ackato torna in coda")

    let many = (1...60).map(String.init)
      .reduce([String]()) { WatchInbox.mergeAck(existing: $0, adding: $1) }
    XCTAssertEqual(many.count, 50)
    XCTAssertEqual(many.first, "11", "cadono i più vecchi, non i più recenti")
    XCTAssertEqual(many.last, "60")
  }
}
```

```dart
// test/platform/watch_sync_test.dart — aggiungere in fondo a main()
  test(
      'MethodChannelWatchSync annuncia `ready` al lato nativo appena il '
      'handler è registrato (N155)', () async {
    const MethodChannel channel = MethodChannel('kite/watch_sync');
    final List<String> nativeCalls = <String>[];
    final TestDefaultBinaryMessenger messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      nativeCalls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    MethodChannelWatchSync();
    await pumpEventQueue();

    // Senza questo annuncio il lato Swift drena l'inbox mentre Dart non ha
    // ancora un handler: il buffer del canale (capacità 1) risponde `null`
    // a tutti i file tranne l'ultimo.
    expect(nativeCalls, <String>['ready']);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
ruby tool/add_source_file.rb Runner Runner Runner/WatchInbox.swift
ruby tool/add_source_file.rb RunnerTests RunnerTests RunnerTests/WatchInboxTests.swift
xcodebuild test -project ios/Runner.xcodeproj -scheme Runner \
  -destination 'platform=iOS Simulator,name=iPhone 16' -only-testing:RunnerTests
```
→ `error: cannot find 'WatchInbox' in scope` (5 occorrenze in `WatchInboxTests.swift`).

`flutter test test/platform/watch_sync_test.dart` → `Expected: ['ready'] Actual: []`.

- [ ] **Step 3: Implementazione minima**

```swift
// ios/Runner/WatchInbox.swift
import Foundation

// Nessun logger qui: ogni operazione che può fallire `throw`, e chi la
// chiama (`AppDelegate`) logga con il contesto che serve.

/// Inbox app-owned dei payload arrivati dal watch: Foundation puro, nessun
/// WatchConnectivity e nessun Flutter, così `AppDelegate` resta solo colla e
/// questa logica è esercitabile in `RunnerTests` con una directory
/// temporanea (N4).
struct WatchInbox {
  /// Codici `FlutterError` che descrivono un payload che NON diventerà
  /// ingeribile riprovando lo stesso file con lo stesso binario (A32):
  /// ritentarlo a ogni drain è solo lavoro sprecato, e il file non uscirebbe
  /// mai dall'inbox.
  static let permanentFailureCodes: Set<String> = ["unsupported_schema", "malformed_payload"]

  let directory: URL

  var quarantineDirectory: URL {
    directory.appendingPathComponent("quarantine", isDirectory: true)
  }

  init(directory: URL) { self.directory = directory }

  @discardableResult
  func spool(_ data: Data, sessionId: String) throws -> URL {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appendingPathComponent("\(sessionId).json")
    try data.write(to: url, options: .atomic)
    return url
  }

  /// Solo la root, mai `quarantine/` (che è una sottodirectory: per questo
  /// `skipsSubdirectoryDescendants`). Ordine FIFO per data di creazione, così
  /// due sessioni della stessa giornata raggiungono Dart nell'ordine in cui
  /// sono state registrate.
  func pending() -> [URL] {
    let files = (try? FileManager.default.contentsOfDirectory(
      at: directory,
      includingPropertiesForKeys: [.creationDateKey],
      options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants])) ?? []
    return files
      .filter { $0.pathExtension == "json" }
      .sorted { (Self.creationDate($0) ?? .distantPast) < (Self.creationDate($1) ?? .distantPast) }
  }

  func remove(_ url: URL) throws {
    try FileManager.default.removeItem(at: url)
  }

  /// Sposta in `quarantine/`: il payload non viene mai cancellato (potrebbe
  /// tornare ingeribile con un aggiornamento dell'app, vedi
  /// `requeueQuarantined`), ma esce dal giro di consegna.
  @discardableResult
  func quarantine(_ url: URL) throws -> URL {
    try FileManager.default.createDirectory(at: quarantineDirectory, withIntermediateDirectories: true)
    let dest = quarantineDirectory.appendingPathComponent(url.lastPathComponent)
    if FileManager.default.fileExists(atPath: dest.path) {
      try FileManager.default.removeItem(at: dest)
    }
    try FileManager.default.moveItem(at: url, to: dest)
    return dest
  }

  /// Rimette in coda tutto ciò che è in quarantena. Il chiamante
  /// (`AppDelegate`) la invoca una sola volta per build dell'app: il caso
  /// tipico di `unsupported_schema` è "watchOS ha aggiornato la watch app
  /// prima dell'iPhone", e si risolve esattamente con l'aggiornamento
  /// dell'iPhone.
  func requeueQuarantined() throws -> [URL] {
    let files = (try? FileManager.default.contentsOfDirectory(
      at: quarantineDirectory, includingPropertiesForKeys: nil)) ?? []
    var moved: [URL] = []
    for url in files where url.pathExtension == "json" {
      let dest = directory.appendingPathComponent(url.lastPathComponent)
      if FileManager.default.fileExists(atPath: dest.path) {
        // Il watch ha già ritrasmesso lo stesso payload: la copia fresca
        // vince, quella in quarantena si butta.
        try FileManager.default.removeItem(at: url)
        continue
      }
      try FileManager.default.moveItem(at: url, to: dest)
      moved.append(dest)
    }
    return moved
  }

  static func sessionId(of url: URL) -> String {
    url.deletingPathExtension().lastPathComponent
  }

  /// Merge cumulativo degli ack in attesa (A87). Dedup preservando l'ordine
  /// (il più recente in coda) e cap FIFO a `limit`: i più vecchi che cadono
  /// sono ack che il watch non ha mai visto e per cui si è già auto-riparato
  /// ritrasmettendo il payload, mentre una lista illimitata verrebbe
  /// rispedita per intero a ogni `updateApplicationContext`.
  static func mergeAck(existing: [String], adding sessionId: String, limit: Int = 50) -> [String] {
    var out = existing.filter { $0 != sessionId }
    out.append(sessionId)
    if out.count > limit { out.removeFirst(out.count - limit) }
    return out
  }

  private static func creationDate(_ url: URL) -> Date? {
    (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate
  }
}
```

```swift
// ios/Runner/AppDelegate.swift — corpo della classe (righe 45-96)
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var watchChannel: FlutterMethodChannel?

  /// N155: `true` solo dopo che Dart ha chiamato `ready` sul canale, cioè
  /// dopo `setMethodCallHandler` lato Dart. Prima di quel momento
  /// `invokeMethod` finirebbe nel buffer del canale — capacità 1
  /// (`channel_buffers.dart:319`), che risponde `null` a tutti i messaggi in
  /// overflow: con due file in inbox ne sopravviveva solo l'ultimo.
  private var dartReady = false

  /// `nil` sui dispositivi senza capability di pairing col Watch (es.
  /// iPad): nessuna sessione, nessun crash.
  private let watchSession: WCSession? = WCSession.isSupported() ? .default : nil

  private let inbox = WatchInbox(directory: AppDelegate.inboxDirectoryURL())

  /// Nomi file (`<sessionId>.json`) per cui è già in corso una `invokeMethod`
  /// verso Dart: evita una seconda consegna concorrente dello stesso file se
  /// `drainInbox()` viene richiamato due volte a ridosso (handshake `ready` e
  /// `sceneDidBecomeActive` quasi simultanei al lancio) prima che la prima
  /// reply arrivi. Letto/scritto solo sul main thread.
  private var inboxDeliveryInFlight: Set<String> = []

  /// Build (`CFBundleVersion`) per cui la quarantena è già stata rimessa in
  /// coda: un aggiornamento dell'app è l'unico evento che può rendere
  /// ingeribile un payload `unsupported_schema`.
  private static let quarantineBuildKey = "watchInboxQuarantineBuild"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    watchSession?.delegate = self
    watchSession?.activate()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "kite/watch_sync",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    // N155: il drain NON parte qui. Il canale esiste, ma il `main()` Dart non
    // è ancora arrivato a `MethodChannelWatchSync` (registrato dopo
    // `await Supabase.initialize`, lib/main.dart:23-33): si aspetta `ready`.
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "ready" else { result(FlutterMethodNotImplemented); return }
      guard let self else { result(nil); return }
      self.dartReady = true
      self.requeueQuarantineOnNewBuild()
      self.drainInbox()
      result(nil)
    }
    watchChannel = channel
  }

  // N154: nessun override di `applicationDidBecomeActive` — con
  // `UIApplicationSceneManifest` dichiarato (Runner/Info.plist:37-57) UIKit
  // non lo chiama mai ("This method is not called if UIScene lifecycle has
  // been adopted", UIApplication.h). Il drain al foreground vive in
  // `SceneDelegate.sceneDidBecomeActive`.
}
```

```swift
// ios/Runner/AppDelegate.swift — extension "Inbox spool" (righe 99-179)
extension AppDelegate {
  static func inboxDirectoryURL() -> URL {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return base.appendingPathComponent("watch-inbox", isDirectory: true)
  }

  /// Copia SINCRONA di `file.fileURL` (temporaneo, cancellato dal sistema al
  /// return del delegate) nell'inbox app-owned. Invariata nella sostanza
  /// rispetto a prima: cambia solo il proprietario della scrittura
  /// (`WatchInbox.spool`).
  func copyToInbox(_ file: WCSessionFile) -> URL? {
    let sessionId = (file.metadata?["sessionId"] as? String) ?? UUID().uuidString
    do {
      return try inbox.spool(Data(contentsOf: file.fileURL), sessionId: sessionId)
    } catch {
      os_log("watch-inbox: spool fallito per sessionId %{public}@: %{public}@",
             log: watchSyncLog, type: .error, sessionId, error.localizedDescription)
      return nil
    }
  }

  /// Drena l'inbox: consegna ogni file pendente a Dart, ack + cancella SOLO
  /// sulla reply String di successo (semantica ack-after-persist, vincolo 1
  /// di `docs/notes/fase1b-vincoli-da-review.md`, invariata). Internal, non
  /// più private: la chiama anche `SceneDelegate` (N154).
  func drainInbox() {
    guard dartReady, let channel = watchChannel else { return }

    for url in inbox.pending() {
      let name = url.lastPathComponent
      guard !inboxDeliveryInFlight.contains(name) else { continue }
      guard let data = try? Data(contentsOf: url), let json = String(data: data, encoding: .utf8) else {
        os_log("watch-inbox: file illeggibile, salto senza cancellare: %{public}@",
               log: watchSyncLog, type: .error, name)
        continue
      }

      inboxDeliveryInFlight.insert(name)
      channel.invokeMethod("sessionPayload", arguments: json) { [weak self] result in
        guard let self else { return }
        self.inboxDeliveryInFlight.remove(name)

        // Solo una String (l'id ritornato da `ingestWatchPayload`) è un
        // successo: persistito, ack, file cancellato.
        if let sessionId = result as? String {
          do { try self.inbox.remove(url) } catch {
            os_log("watch-inbox: cancellazione fallita per %{public}@: %{public}@",
                   log: watchSyncLog, type: .error, name, error.localizedDescription)
          }
          self.sendAck(sessionId)
          return
        }

        // A32: errore permanente. Ritentare lo stesso file con lo stesso
        // binario darebbe sempre lo stesso esito: quarantena, così l'inbox
        // non cresce a ogni uscita in acqua.
        if let flutterError = result as? FlutterError,
           WatchInbox.permanentFailureCodes.contains(flutterError.code) {
          os_log("watch-inbox: %{public}@ per %{public}@ → quarantena (%{public}@)",
                 log: watchSyncLog, type: .error, flutterError.code, name,
                 flutterError.message ?? "-")
          do { try self.inbox.quarantine(url) } catch {
            os_log("watch-inbox: quarantena fallita per %{public}@: %{public}@",
                   log: watchSyncLog, type: .error, name, error.localizedDescription)
          }
          // `malformed_payload`: il JSON è rotto, nessuna versione futura
          // dell'app lo leggerà — l'ack libera l'outbox del watch, che
          // altrimenti lo ritrasmetterebbe per sempre. `unsupported_schema`
          // NON viene ackato: quel payload è valido e più nuovo di noi, il
          // watch deve conservarlo finché l'iPhone non si aggiorna.
          if flutterError.code == "malformed_payload" {
            self.sendAck(WatchInbox.sessionId(of: url))
          }
          return
        }

        // FlutterMethodNotImplemented / nil / errore DB: transitorio, il
        // file resta in inbox per il prossimo drain.
        os_log("watch-inbox: consegna non confermata per %{public}@, ritento più tardi",
               log: watchSyncLog, type: .info, name)
      }
    }
  }

  /// A32: una sola volta per build, i payload in quarantena tornano in coda —
  /// è l'aggiornamento dell'app l'evento che può renderli ingeribili.
  private func requeueQuarantineOnNewBuild() {
    let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""
    let defaults = UserDefaults.standard
    guard defaults.string(forKey: Self.quarantineBuildKey) != build else { return }
    defaults.set(build, forKey: Self.quarantineBuildKey)
    do {
      let back = try inbox.requeueQuarantined()
      if !back.isEmpty {
        os_log("watch-inbox: %d payload rimessi in coda dopo l'aggiornamento a build %{public}@",
               log: watchSyncLog, type: .info, back.count, build)
      }
    } catch {
      os_log("watch-inbox: requeue quarantena fallito: %{public}@",
             log: watchSyncLog, type: .error, error.localizedDescription)
    }
  }
}
```

```swift
// ios/Runner/AppDelegate.swift — ack (sostituisce le righe 247-257)
  /// Coda seriale dedicata: `sendAckViaApplicationContext` è un
  /// read-modify-write e veniva chiamato sia dal completion di `invokeMethod`
  /// (main thread) sia dall'`errorHandler` di `sendMessage` (coda di
  /// WatchConnectivity). Due ack ravvicinati potevano leggere lo stesso stato
  /// e l'ultima scrittura vinceva, perdendo un id (A87).
  private static let ackQueue = DispatchQueue(label: "com.enzocorsiero.kite.watchAck")
  /// Stato in volo app-owned: `watchSession.applicationContext` è l'ultimo
  /// context che abbiamo inviato *con successo*, quindi un
  /// `updateApplicationContext` fallito lo lasciava indietro.
  private static let ackPendingKey = "watchAckPending"

  private func sendAckViaApplicationContext(_ sessionId: String) {
    guard let watchSession else { return }
    Self.ackQueue.async {
      let defaults = UserDefaults.standard
      let merged = WatchInbox.mergeAck(
        existing: defaults.stringArray(forKey: Self.ackPendingKey) ?? [],
        adding: sessionId)
      do {
        try watchSession.updateApplicationContext(["ackSessionIds": merged])
        defaults.set(merged, forKey: Self.ackPendingKey)
      } catch {
        os_log("watch-sync: updateApplicationContext ack fallito per %{public}@: %{public}@",
               log: watchSyncLog, type: .error, sessionId, error.localizedDescription)
      }
    }
  }
```

```swift
// ios/Runner/SceneDelegate.swift
import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  /// N154: con `UIApplicationSceneManifest` dichiarato (Runner/Info.plist:
  /// 37-57) `applicationDidBecomeActive` sull'AppDelegate non viene MAI
  /// chiamato. Il drain al ritorno in foreground — file spoolati mentre
  /// l'engine non era pronto, o consegne fallite in modo transitorio — vive
  /// qui.
  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    (UIApplication.shared.delegate as? AppDelegate)?.drainInbox()
  }
}
```

```dart
// lib/platform/watch_sync.dart — costruttore (righe 24-43)
  MethodChannelWatchSync({this.onPayload}) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'sessionPayload') {
        try {
          final decoded = (jsonDecode(call.arguments as String) as Map)
              .cast<String, dynamic>();
          final id = await onPayload?.call(decoded);
          _controller.add(decoded);
          return id;
        } on UnsupportedSchemaError catch (e) {
          throw PlatformException(code: 'unsupported_schema', message: '$e');
        } on FormatException catch (e) {
          throw PlatformException(code: 'malformed_payload', message: '$e');
        } on TypeError catch (e) {
          throw PlatformException(code: 'malformed_payload', message: '$e');
        }
      }
      return null;
    });
    unawaited(_announceReady());
  }

  /// N155: il lato Swift tiene i payload in `watch-inbox/` e li consegna solo
  /// dopo questo annuncio. Drenare prima significava spedirli su un canale
  /// senza handler: il buffer di Flutter tiene UN messaggio per canale
  /// (`channel_buffers.dart`, `kDefaultBufferSize = 1`) e risponde `null` a
  /// quelli in overflow, quindi con due sessioni in coda solo l'ultima
  /// veniva ingerita per avvio.
  Future<void> _announceReady() async {
    try {
      await _channel.invokeMethod<void>('ready');
    } catch (e, st) {
      // Nessun bridge nativo (host di test, futuro Android): non c'è inbox
      // da drenare, e non è un errore per l'utente.
      KiteLog.warn('watch_sync.ready', e, st);
    }
  }
```

Aggiungere in testa a `lib/platform/watch_sync.dart` l'import `import '../core/log.dart';` (E0).

- [ ] **Step 4: Esegui e verifica che passi**

```
xcodebuild test -project ios/Runner.xcodeproj -scheme Runner \
  -destination 'platform=iOS Simulator,name=iPhone 16' -only-testing:RunnerTests
```
→ `Test Suite 'WatchInboxTests' passed` (4 test), `** TEST SUCCEEDED **`.

`flutter test test/platform/watch_sync_test.dart` → `+6: All tests passed!`. `flutter analyze` → `No issues found!`. `xcodebuild -project ios/Runner.xcodeproj -scheme Runner -destination 'generic/platform=iOS' build CODE_SIGNING_ALLOWED=NO` → `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**

```
git add ios/Runner/WatchInbox.swift ios/Runner/AppDelegate.swift ios/Runner/SceneDelegate.swift ios/RunnerTests/WatchInboxTests.swift ios/Runner.xcodeproj/project.pbxproj lib/platform/watch_sync.dart test/platform/watch_sync_test.dart
git commit -m "fix(ios): quarantena inbox watch, ack serializzato, drain su scene con handshake ready (A32, A87, N4, N154, N155)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E3.11: Backoff dei trasferimenti, esito del transfer loggato, target `KiteWatchTests`

**Chiude:** N160, N161, N5
**Files:**
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/TransferRetryPolicy.swift`
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/AckParser.swift`
- Create: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/TransferRetryPolicyTests.swift`
- Create: `ios/KiteWatchTests/TransferManagerTests.swift`
- Create: `tool/add_watch_test_target.rb`
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/TransferOutbox.swift:32-95` (stato per sessione, `retryPending(now:)`, `markDelivered`/`markFailed`)
- Modify: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/TransferOutboxTests.swift` (+2 test)
- Modify: `ios/KiteWatch/Transfer/TransferManager.swift:59-116` (`Logger`, `didFinish`, `handleAck` su `AckParser`)
- Modify: `ios/Runner.xcodeproj/xcshareddata/xcschemes/KiteWatch.xcscheme:28-31` (`<Testables>`, generato dal ruby)
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/TransferRetryPolicyTests.swift`, `TransferOutboxTests.swift`, `ios/KiteWatchTests/TransferManagerTests.swift`
**Interfaces:**
- Consumes: `TransferOutbox(directory:sender:)`, `PayloadSending.sendPayloadFile(_:sessionId:)` (`TransferOutbox.swift:8-10`), `FakePayloadSender` (`TransferOutboxTests.swift:6-21`), `Logger` (stesso uso di `ios/KiteWatch/Sensors/WorkoutController.swift:5`); `SessionRecovery.sweep(directory:outbox:)` (E3.4) resta compatibile: usa solo `enqueue`.
- Produces: `public struct TransferState: Codable, Equatable { public var deliveredAt: Date?; public var failures: Int; public var lastAttemptAt: Date? }`; `public enum TransferRetryPolicy { static let deliveredCooldownS: TimeInterval = 900; static let firstBackoffS: TimeInterval = 30; static let maxBackoffS: TimeInterval = 300; static func backoffS(failures: Int) -> TimeInterval; static func shouldSend(_ state: TransferState?, now: Date) -> Bool }`; `TransferOutbox.retryPending(now: Date = Date())`, `.markDelivered(sessionId:now:)`, `.markFailed(sessionId:now:)`, `.state(for:) -> TransferState?`; `public enum AckParser { static func sessionIds(from payload: [String: Any]) -> [String] }`; `TransferManager.handleAck(_:)` internal; target Xcode `KiteWatchTests` (watchOS unit test bundle, host `KiteWatch.app`) inserito nei `<Testables>` di `KiteWatch.xcscheme`.

Nota sul perimetro di `KiteWatchTests` (N5): `WCSession` non è costruibile né mockabile, quindi il bundle non "testa WatchConnectivity". Testa ciò che è realmente esercitabile con `TransferManager(outboxDirectory:session: nil)` — l'orchestrazione ack → outbox — mentre la logica pura (parsing ack, politica di retry, sweep di recovery di E3.4, mapping GPS di E3.1) vive nel package e resta coperta da `swift test`. Il valore del target è che d'ora in poi ESISTE un posto dove un test sul codice del polso può essere scritto senza device.

- [ ] **Step 1: Scrivi il test che fallisce**

```swift
// ios/KiteWatchCore/Tests/KiteWatchCoreTests/TransferRetryPolicyTests.swift
import XCTest
@testable import KiteWatchCore

final class TransferRetryPolicyTests: XCTestCase {
  let t0 = Date(timeIntervalSince1970: 1_785_580_200)

  // N161: mai inviato → si invia subito
  func testUnknownSessionIsSentImmediately() {
    XCTAssertTrue(TransferRetryPolicy.shouldSend(nil, now: t0))
  }

  // N161: consegnato e in attesa di ack → niente ritrasmissione per 15 min
  func testDeliveredPayloadIsNotResentDuringCooldown() {
    let state = TransferState(deliveredAt: t0, failures: 0, lastAttemptAt: t0)
    XCTAssertFalse(TransferRetryPolicy.shouldSend(state, now: t0.addingTimeInterval(60)))
    XCTAssertFalse(TransferRetryPolicy.shouldSend(state, now: t0.addingTimeInterval(899)))
    XCTAssertTrue(TransferRetryPolicy.shouldSend(state, now: t0.addingTimeInterval(901)))
  }

  // N160: backoff esponenziale 30 s → 5 min sui fallimenti
  func testBackoffGrowsAndSaturates() {
    XCTAssertEqual(TransferRetryPolicy.backoffS(failures: 0), 30)
    XCTAssertEqual(TransferRetryPolicy.backoffS(failures: 1), 60)
    XCTAssertEqual(TransferRetryPolicy.backoffS(failures: 2), 120)
    XCTAssertEqual(TransferRetryPolicy.backoffS(failures: 10), 300, "cap a 5 min")
  }

  func testFailedTransferWaitsItsBackoff() {
    let state = TransferState(deliveredAt: nil, failures: 1, lastAttemptAt: t0)
    XCTAssertFalse(TransferRetryPolicy.shouldSend(state, now: t0.addingTimeInterval(59)))
    XCTAssertTrue(TransferRetryPolicy.shouldSend(state, now: t0.addingTimeInterval(61)))
  }

  // N5: parsing ack estratto dal target app e testato qui
  func testAckParserReadsBothKeysWithoutDuplicates() {
    XCTAssertEqual(AckParser.sessionIds(from: ["ackSessionId": "a"]), ["a"])
    XCTAssertEqual(AckParser.sessionIds(from: ["ackSessionIds": ["a", "b"]]), ["a", "b"])
    XCTAssertEqual(AckParser.sessionIds(from: ["ackSessionId": "a", "ackSessionIds": ["a", "b"]]),
                   ["a", "b"])
    XCTAssertTrue(AckParser.sessionIds(from: ["ackSessionIds": 42, "altro": true]).isEmpty)
  }
}
```

```swift
// ios/KiteWatchCore/Tests/KiteWatchCoreTests/TransferOutboxTests.swift — aggiungere
  // N161: un payload già consegnato non riparte a ogni reachability change
  func testRetryPendingSkipsRecentlyDeliveredPayload() throws {
    let dir = tempDir()
    let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: dir, sender: sender)
    let t0 = Date(timeIntervalSince1970: 1_785_580_200)
    try outbox.enqueue(samplePayload(id: "s1"))
    outbox.markDelivered(sessionId: "s1", now: t0)
    sender.resetSent()

    outbox.retryPending(now: t0.addingTimeInterval(60))
    XCTAssertTrue(sender.sentSessionIds.isEmpty,
                  "consegnato 1 minuto fa: ritrasmettere 4 MB via BLE è solo batteria bruciata")

    outbox.retryPending(now: t0.addingTimeInterval(TransferRetryPolicy.deliveredCooldownS + 1))
    XCTAssertEqual(sender.sentSessionIds, ["s1"], "scaduto il cooldown senza ack, si ritenta")
  }

  // N160: un transfer fallito riparte, ma non prima del suo backoff
  func testRetryPendingRespectsBackoffAfterFailure() throws {
    let dir = tempDir()
    let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: dir, sender: sender)
    let t0 = Date(timeIntervalSince1970: 1_785_580_200)
    try outbox.enqueue(samplePayload(id: "s1"))
    outbox.markFailed(sessionId: "s1", now: t0)
    sender.resetSent()

    outbox.retryPending(now: t0.addingTimeInterval(10))
    XCTAssertTrue(sender.sentSessionIds.isEmpty)

    outbox.retryPending(now: t0.addingTimeInterval(31))
    XCTAssertEqual(sender.sentSessionIds, ["s1"])
    XCTAssertEqual(outbox.state(for: "s1")?.failures, 1)
  }

  // Lo stato non deve mai essere scambiato per una sessione in coda
  func testStateFileIsNotMistakenForAPendingSession() throws {
    let dir = tempDir()
    let outbox = TransferOutbox(directory: dir, sender: FakePayloadSender())
    try outbox.enqueue(samplePayload(id: "s1"))
    outbox.markDelivered(sessionId: "s1", now: Date())

    XCTAssertEqual(outbox.pendingSessionIds, ["s1"])
  }
```

```swift
// ios/KiteWatchTests/TransferManagerTests.swift
import XCTest
import KiteWatchCore
@testable import KiteWatch

/// Primo test del target watch (N5). `TransferManager` accetta
/// `session: nil` (`TransferManager.swift:34`), quindi l'orchestrazione
/// ack → outbox è esercitabile senza `WCSession` e senza device.
final class TransferManagerTests: XCTestCase {
  private func tempDir() -> URL {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try! FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
  }

  private func payload(_ id: String) -> WatchPayload {
    WatchPayload(
      summary: SessionSummary(id: id, sport: .kite, startedAt: "2026-08-03T10:00:00.000Z", durationS: 10),
      track: [TrackPoint(tMs: 0, lat: 43, lon: 10, speedMs: 5)],
      imu: [], jumpsOnDevice: [])
  }

  func testAckFromApplicationContextReleasesTheOutbox() throws {
    let manager = TransferManager(outboxDirectory: tempDir(), session: nil)
    try manager.outbox.enqueue(payload("s1"))
    try manager.outbox.enqueue(payload("s2"))
    XCTAssertEqual(Set(manager.outbox.pendingSessionIds), ["s1", "s2"])

    manager.handleAck(["ackSessionIds": ["s1", "s2"]])

    XCTAssertTrue(manager.outbox.pendingSessionIds.isEmpty)
  }

  func testAckForUnknownSessionIsHarmless() throws {
    let manager = TransferManager(outboxDirectory: tempDir(), session: nil)
    try manager.outbox.enqueue(payload("s1"))

    manager.handleAck(["ackSessionId": "mai-vista"])

    XCTAssertEqual(manager.outbox.pendingSessionIds, ["s1"])
  }
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`cd ios/KiteWatchCore && swift test` → `error: cannot find 'TransferRetryPolicy' in scope`, `cannot find 'AckParser' in scope`, `value of type 'TransferOutbox' has no member 'markDelivered'`.

`ruby tool/add_watch_test_target.rb && xcodebuild test -project ios/Runner.xcodeproj -scheme KiteWatch -destination 'platform=watchOS Simulator,name=Apple Watch Ultra 2 (49mm)'` → `error: 'handleAck' is inaccessible due to 'private' protection level`.

- [ ] **Step 3: Implementazione minima**

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/AckParser.swift
import Foundation

/// Parsing degli ack inviati dall'iPhone (`ios/Runner/AppDelegate.swift`):
/// `ackSessionId` (String, fast path via `sendMessage`) e `ackSessionIds`
/// ([String], fallback cumulativo via `updateApplicationContext`). Estratto
/// da `TransferManager` per essere testabile senza WatchConnectivity (N5).
public enum AckParser {
  public static func sessionIds(from payload: [String: Any]) -> [String] {
    var out: [String] = []
    if let one = payload["ackSessionId"] as? String { out.append(one) }
    if let many = payload["ackSessionIds"] as? [String] { out.append(contentsOf: many) }
    var seen = Set<String>()
    return out.filter { seen.insert($0).inserted }
  }
}
```

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/TransferRetryPolicy.swift
import Foundation

/// Stato di consegna di un payload in outbox. Persistito accanto ai file di
/// sessione (`transfer-state.state`, estensione diversa da `.json` così non
/// viene mai scambiato per una sessione in coda).
public struct TransferState: Codable, Equatable {
  public var deliveredAt: Date?
  public var failures: Int
  public var lastAttemptAt: Date?

  public init(deliveredAt: Date? = nil, failures: Int = 0, lastAttemptAt: Date? = nil) {
    self.deliveredAt = deliveredAt
    self.failures = failures
    self.lastAttemptAt = lastAttemptAt
  }
}

/// Quando ha senso (ri)spedire un payload.
///
/// N161: `retryPending` scattava a ogni cambio di reachability e rispediva
/// per intero anche i payload già consegnati e in attesa del solo ack Dart —
/// e l'ack arriva solo quando l'utente apre l'app iPhone, quindi anche ore
/// dopo. Un payload consegnato si ritenta solo dopo `deliveredCooldownS`.
///
/// N160: un transfer fallito (telefono fuori range) si ritenta con backoff
/// esponenziale, non a raffica.
public enum TransferRetryPolicy {
  public static let deliveredCooldownS: TimeInterval = 900   // 15 min
  public static let firstBackoffS: TimeInterval = 30
  public static let maxBackoffS: TimeInterval = 300          // 5 min

  public static func backoffS(failures: Int) -> TimeInterval {
    min(maxBackoffS, firstBackoffS * pow(2, Double(max(0, failures))))
  }

  public static func shouldSend(_ state: TransferState?, now: Date) -> Bool {
    guard let state else { return true }
    if let deliveredAt = state.deliveredAt {
      return now.timeIntervalSince(deliveredAt) >= deliveredCooldownS
    }
    guard let lastAttemptAt = state.lastAttemptAt else { return true }
    return now.timeIntervalSince(lastAttemptAt) >= backoffS(failures: state.failures)
  }
}
```

```swift
// ios/KiteWatchCore/Sources/KiteWatchCore/TransferOutbox.swift — aggiunte alla classe
  private var states: [String: TransferState] = [:]

  private var stateURL: URL { directory.appendingPathComponent("transfer-state.state") }

  // in `init`, dopo la createDirectory:
  //   states = Self.loadStates(from: directory.appendingPathComponent("transfer-state.state"))

  /// `enqueue` invariato salvo la registrazione del primo tentativo.
  public func enqueue(_ payload: WatchPayload) throws {
    try queue.sync {
      let id = payload.summary.id
      let url = fileURL(for: id)
      try payload.jsonData().write(to: url, options: .atomic)
      states[id] = TransferState(deliveredAt: nil, failures: 0, lastAttemptAt: Date())
      saveStatesLocked()
      sender.sendPayloadFile(url, sessionId: id)
    }
  }

  public func acknowledge(sessionId: String) throws {
    try queue.sync {
      states.removeValue(forKey: sessionId)
      saveStatesLocked()
      let url = fileURL(for: sessionId)
      guard FileManager.default.fileExists(atPath: url.path) else { return }
      try FileManager.default.removeItem(at: url)
    }
  }

  /// Ritenta solo ciò che la policy considera dovuto (N160/N161).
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

  private func saveStatesLocked() {
    do {
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      try encoder.encode(states).write(to: stateURL, options: .atomic)
    } catch {
      // Stato di sola ottimizzazione: perderlo significa al più una
      // ritrasmissione in più, mai una sessione persa. Nessun throw.
      NSLog("TransferOutbox: salvataggio stato fallito: \(error.localizedDescription)")
    }
  }

  private static func loadStates(from url: URL) -> [String: TransferState] {
    guard let data = try? Data(contentsOf: url) else { return [:] }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return (try? decoder.decode([String: TransferState].self, from: data)) ?? [:]
  }
```

`pendingSessionIdsLocked()` resta invariato: filtra `pathExtension == "json"`, e `transfer-state.state` non lo è.

```swift
// ios/KiteWatch/Transfer/TransferManager.swift — aggiunte
import os

private let transferLog = Logger(subsystem: "com.enzocorsiero.kite", category: "Transfer")

  /// Backoff schedulato fuori dal main thread del polso.
  private let retryQueue = DispatchQueue(label: "com.enzocorsiero.kite.TransferRetry")

  /// Internal (non più private): esercitato da `KiteWatchTests` (N5).
  func handleAck(_ payload: [String: Any]) {
    for sessionId in AckParser.sessionIds(from: payload) {
      do {
        try outbox.acknowledge(sessionId: sessionId)
      } catch {
        transferLog.error("ack \(sessionId, privacy: .public) non applicato: \(error.localizedDescription, privacy: .public)")
      }
    }
  }
```

```swift
// ios/KiteWatch/Transfer/TransferManager.swift — nella extension WCSessionDelegate
  /// N160: senza questo delegate un transfer fallito era invisibile nei log e
  /// ripartiva solo al prossimo cambio di reachability (se la watch app era
  /// ancora viva). Ora l'esito è tracciato e il retry è schedulato.
  public func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer,
                      error: Error?) {
    let sessionId = (fileTransfer.file.metadata?["sessionId"] as? String) ?? "sconosciuta"
    guard let error else {
      transferLog.info("transfer \(sessionId, privacy: .public) consegnato, in attesa di ack")
      outbox.markDelivered(sessionId: sessionId)
      return
    }
    transferLog.error("transfer \(sessionId, privacy: .public) fallito: \(error.localizedDescription, privacy: .public)")
    outbox.markFailed(sessionId: sessionId)
    let delay = TransferRetryPolicy.backoffS(failures: outbox.state(for: sessionId)?.failures ?? 1)
    retryQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
      self?.outbox.retryPending()
    }
  }
```

```ruby
# tool/add_watch_test_target.rb
#!/usr/bin/env ruby
# Aggiunge il target watchOS di unit test "KiteWatchTests" al Runner.xcodeproj
# e lo inserisce nei <Testables> dello scheme KiteWatch (N5: oggi lo scheme
# non ha alcun test target e la logica del polso non è esercitabile senza
# device). Idempotente: abortisce se il target esiste già.
# Uso: ruby tool/add_watch_test_target.rb   (dalla root del repo)
require 'xcodeproj'

PROJ_PATH = 'ios/Runner.xcodeproj'
NAME = 'KiteWatchTests'
HOST = 'KiteWatch'

proj = Xcodeproj::Project.open(PROJ_PATH)
abort('target già esistente') if proj.targets.any? { |t| t.name == NAME }
host = proj.targets.find { |t| t.name == HOST } or abort("target #{HOST} non trovato")

tests = proj.new_target(:unit_test_bundle, NAME, :watchos, '10.0')
tests.build_configurations.each do |cfg|
  s = cfg.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.enzocorsiero.kite.watchkitapp.tests'
  s['SDKROOT'] = 'watchos'
  # Stessa ragione del target app: le config Profile/Release di progetto
  # impongono SUPPORTED_PLATFORMS = iphoneos e il target la erediterebbe.
  s['SUPPORTED_PLATFORMS'] = 'watchos watchsimulator'
  s['TARGETED_DEVICE_FAMILY'] = '4'
  s['SWIFT_VERSION'] = '5.0'
  s['GENERATE_INFOPLIST_FILE'] = 'YES'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  # `@testable import KiteWatch` richiede host + bundle loader.
  s['TEST_HOST'] = "$(BUILT_PRODUCTS_DIR)/#{HOST}.app/#{HOST}"
  s['BUNDLE_LOADER'] = '$(TEST_HOST)'
end

group = proj.main_group.new_group(NAME, NAME)
Dir.glob("ios/#{NAME}/*.swift").sort.each do |path|
  tests.add_file_references([group.new_file(File.basename(path))])
end

dep = proj.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
dep.product_name = 'KiteWatchCore'
tests.package_product_dependencies << dep
tests.add_dependency(host)
proj.save

scheme_path = File.join(Xcodeproj::XCScheme.shared_data_dir(PROJ_PATH).to_s, "#{HOST}.xcscheme")
scheme = Xcodeproj::XCScheme.new(scheme_path)
scheme.add_test_target(tests)
scheme.save_as(PROJ_PATH, HOST, true)

puts "OK: target #{NAME} + Testables in #{HOST}.xcscheme"
```

- [ ] **Step 4: Esegui e verifica che passi**

`cd ios/KiteWatchCore && swift test` → tutte le suite verdi, incluse le 5 di `TransferRetryPolicyTests` e le 3 nuove di `TransferOutboxTests`.

```
ruby tool/add_watch_test_target.rb
xcodebuild test -project ios/Runner.xcodeproj -scheme KiteWatch \
  -destination 'platform=watchOS Simulator,name=Apple Watch Ultra 2 (49mm)'
```
→ `Test Suite 'TransferManagerTests' passed` (2 test), `** TEST SUCCEEDED **`. Verificare inoltre che `KiteWatch.xcscheme` contenga ora `<TestableReference ... BlueprintName = "KiteWatchTests">` (era `<Testables></Testables>`, riga 30).

- [ ] **Step 5: Commit**

```
git add ios/KiteWatchCore/Sources/KiteWatchCore/TransferRetryPolicy.swift ios/KiteWatchCore/Sources/KiteWatchCore/AckParser.swift ios/KiteWatchCore/Sources/KiteWatchCore/TransferOutbox.swift ios/KiteWatchCore/Tests/KiteWatchCoreTests/TransferRetryPolicyTests.swift ios/KiteWatchCore/Tests/KiteWatchCoreTests/TransferOutboxTests.swift ios/KiteWatch/Transfer/TransferManager.swift ios/KiteWatchTests tool/add_watch_test_target.rb ios/Runner.xcodeproj
git commit -m "fix(watch): esito dei transfer loggato, backoff su retry, target KiteWatchTests (N160, N161, N5)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E3.12: Stato reale dell'Apple Watch — canale `kite/watch_status`, provider Dart, Home a tre rami

**Chiude:** C1
**Files:**
- Create: `ios/Runner/WatchStatusSnapshot.swift`
- Create: `lib/platform/watch_status.dart`
- Create: `test/platform/watch_status_test.dart`
- Modify: `ios/Runner/AppDelegate.swift:76-96` (`installWatchStatusChannel` chiamata dall'engine bridge), `:183-196` (delegate: `activationDidCompleteWith` + `sessionWatchStateDidChange`), nuova extension "Watch status" in coda al file
- Modify: `lib/ui/screens/home/home_screen.dart:100-101` (watch del provider), `:149-156` (ramo empty), `:656-676` (`_EmptyLastSessionCard` a tre rami)
- Modify: `test/ui/home_test.dart:53-63` (`_appWith` invariato, si usa `extraOverrides`), + 3 test
- Test: `test/platform/watch_status_test.dart`, `test/ui/home_test.dart`
**Interfaces:**
- Consumes: `AppDelegate.watchSession` (`ios/Runner/AppDelegate.swift:56`) e `FlutterImplicitEngineBridge` (E3.10, `didInitializeImplicitFlutterEngine`); `KiteLog.warn(String tag, Object error, StackTrace stack)` (E0); `KiteCard`, `KiteText.note`, `KiteColors` (`home_screen.dart:656-676`); `_settle(WidgetTester)` e `_appWith(KiteDb, KitePreferences, {List<Override> extraOverrides})` (`test/ui/home_test.dart:53-91`).
- Produces: canale `kite/watch_status` (iOS→Dart: metodo `watchStatus` → `{supported: bool, isPaired: bool, isWatchAppInstalled: bool, activationState: String}`; push `watchStatusChanged` con lo stesso map); `enum WatchPairing { unknown, unsupported, notPaired, appNotInstalled, ready }`; `class WatchStatus { const WatchStatus({required bool supported, required bool isPaired, required bool isWatchAppInstalled, required String activationState}); WatchPairing get pairing; }`; `abstract interface class WatchStatusSource { Future<WatchStatus?> current(); Stream<WatchStatus> changes(); }`; `MethodChannelWatchStatusSource`, `FakeWatchStatusSource(WatchStatus? status)`; `watchStatusSourceProvider = Provider<WatchStatusSource>`; `watchStatusProvider = StreamProvider<WatchStatus?>`.

**Coordinamento con E5.4 (A103):** C1 e A103 si sovrappongono sulla sola riga "Watch app" del Profilo. Questo task produce l'UNICO bridge di stato Watch dell'app; E5.4 non crea un secondo canale `kite/watch_state` né un secondo provider: consuma `watchStatusProvider`/`WatchPairing` e mappa i rami sulle etichette della riga (`ready` → `PAIRED`, `appNotInstalled` → `APP NOT INSTALLED`, `notPaired` → `NOT PAIRED`, `unsupported`/`unknown` → `—`). Qui si chiude ciò che A103 non copre: l'assenza totale del canale e l'empty state di Home che non spiega perché non arriva nulla.

- [ ] **Step 1: Scrivi il test che fallisce**

```dart
// test/platform/watch_status_test.dart
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/platform/watch_status.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel channel = MethodChannel('kite/watch_status');
  final TestDefaultBinaryMessenger messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('current() decodifica la risposta nativa di watchStatus', () async {
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      expect(call.method, 'watchStatus');
      return <String, Object?>{
        'supported': true,
        'isPaired': true,
        'isWatchAppInstalled': false,
        'activationState': 'activated',
      };
    });

    final WatchStatus? status = await MethodChannelWatchStatusSource().current();

    expect(status, isNotNull);
    expect(status!.pairing, WatchPairing.appNotInstalled);
  });

  test('current() → null senza bridge nativo, nessun crash', () async {
    // Host di test: il canale non è implementato (MissingPluginException).
    expect(await MethodChannelWatchStatusSource().current(), isNull);
  });

  test('changes() emette i push watchStatusChanged', () async {
    final MethodChannelWatchStatusSource source = MethodChannelWatchStatusSource();
    final Future<WatchStatus> next = source.changes().first;

    await messenger.handlePlatformMessage(
      'kite/watch_status',
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('watchStatusChanged', <String, Object?>{
          'supported': true,
          'isPaired': true,
          'isWatchAppInstalled': true,
          'activationState': 'activated',
        }),
      ),
      (_) {},
    );

    expect((await next).pairing, WatchPairing.ready);
  });

  test('pairing copre ogni combinazione, senza inventare uno stato', () {
    WatchStatus make({bool supported = true, bool paired = true, bool installed = true}) =>
        WatchStatus(
          supported: supported,
          isPaired: paired,
          isWatchAppInstalled: installed,
          activationState: 'activated',
        );
    expect(make(supported: false).pairing, WatchPairing.unsupported);
    expect(make(paired: false).pairing, WatchPairing.notPaired);
    expect(make(installed: false).pairing, WatchPairing.appNotInstalled);
    expect(make().pairing, WatchPairing.ready);
  });
}
```

```dart
// test/ui/home_test.dart — import aggiuntivo
import 'package:kite/platform/watch_status.dart';

// e un nuovo gruppo in fondo a main()
  group('Empty state e stato Watch (C1)', () {
    Widget appWithPairing(KiteDb db, KitePreferences prefs, WatchStatus? status) => _appWith(
      db,
      prefs,
      extraOverrides: <Override>[
        watchStatusSourceProvider.overrideWithValue(FakeWatchStatusSource(status)),
      ],
    );

    testWidgets('nessun Watch abbinato: l\'empty state dice perché non arriva nulla', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(appWithPairing(db, prefs, const WatchStatus(
        supported: true, isPaired: false, isWatchAppInstalled: false, activationState: 'activated',
      )));
      await tester.pumpAndSettle();

      expect(find.textContaining('Apple Watch'), findsOneWidget);
      expect(find.text('No sessions yet — your first ride will land here'), findsNothing);

      await _settle(tester);
    });

    testWidgets('Watch abbinato ma app non installata: istruzione, non silenzio', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(appWithPairing(db, prefs, const WatchStatus(
        supported: true, isPaired: true, isWatchAppInstalled: false, activationState: 'activated',
      )));
      await tester.pumpAndSettle();

      expect(find.textContaining('Watch app on your iPhone'), findsOneWidget);

      await _settle(tester);
    });

    testWidgets('stato sconosciuto (nessun bridge nativo): copy neutro, nessuna diagnosi inventata', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(appWithPairing(db, prefs, null));
      await tester.pumpAndSettle();

      expect(find.text('No sessions yet — your first ride will land here'), findsOneWidget);
      expect(find.textContaining('Apple Watch'), findsNothing);

      await _settle(tester);
    });
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/platform/watch_status_test.dart test/ui/home_test.dart` → `Target of URI doesn't exist: 'package:kite/platform/watch_status.dart'` e, una volta creato il file, `Undefined name 'watchStatusSourceProvider'`.

- [ ] **Step 3: Implementazione minima**

```dart
// lib/platform/watch_status.dart
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log.dart';

/// Stato reale dell'abbinamento con l'Apple Watch, letto da `WCSession` lato
/// iOS (C1). Prima di questo bridge l'app non sapeva se un Watch esistesse:
/// un utente senza orologio (o con la watch app non installata) vedeva solo
/// un empty state generico, e il Profilo mostrava "ULTRA 2" con il pallino
/// verde qualunque cosa.
enum WatchPairing {
  /// Nessuna risposta dal bridge: piattaforma senza canale nativo o engine
  /// non pronto. Non è "assente", è "non lo sappiamo" — nessuna diagnosi.
  unknown,

  /// `WCSession.isSupported() == false` (iPad, simulatore senza pairing).
  unsupported,

  /// Nessun Apple Watch abbinato a questo iPhone.
  notPaired,

  /// Watch abbinato, ma la nostra watch app non è installata sul polso
  /// (installazione automatica disattivata nell'app Watch).
  appNotInstalled,

  /// Tutto a posto: le sessioni possono arrivare.
  ready,
}

class WatchStatus {
  const WatchStatus({
    required this.supported,
    required this.isPaired,
    required this.isWatchAppInstalled,
    required this.activationState,
  });

  factory WatchStatus.fromMap(Map<Object?, Object?> map) => WatchStatus(
    supported: map['supported'] as bool? ?? false,
    isPaired: map['isPaired'] as bool? ?? false,
    isWatchAppInstalled: map['isWatchAppInstalled'] as bool? ?? false,
    activationState: map['activationState'] as String? ?? 'notActivated',
  );

  final bool supported;
  final bool isPaired;
  final bool isWatchAppInstalled;

  /// `notActivated` / `inactive` / `activated`, così com'è lato `WCSession`.
  final String activationState;

  WatchPairing get pairing {
    if (!supported) return WatchPairing.unsupported;
    if (!isPaired) return WatchPairing.notPaired;
    if (!isWatchAppInstalled) return WatchPairing.appNotInstalled;
    return WatchPairing.ready;
  }
}

abstract interface class WatchStatusSource {
  /// `null` quando il bridge nativo non risponde: stato sconosciuto.
  Future<WatchStatus?> current();

  Stream<WatchStatus> changes();
}

class MethodChannelWatchStatusSource implements WatchStatusSource {
  MethodChannelWatchStatusSource() {
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'watchStatusChanged') {
        _controller.add(WatchStatus.fromMap(
          (call.arguments as Map).cast<Object?, Object?>(),
        ));
      }
      return null;
    });
  }

  static const MethodChannel _channel = MethodChannel('kite/watch_status');
  final StreamController<WatchStatus> _controller =
      StreamController<WatchStatus>.broadcast();

  @override
  Future<WatchStatus?> current() async {
    try {
      final Map<Object?, Object?>? map =
          await _channel.invokeMethod<Map<Object?, Object?>>('watchStatus');
      return map == null ? null : WatchStatus.fromMap(map);
    } catch (e, st) {
      // Nessun bridge (host di test, futuro Android) o errore nativo: lo
      // stato resta `unknown`, mai un valore inventato.
      KiteLog.warn('watch_status.current', e, st);
      return null;
    }
  }

  @override
  Stream<WatchStatus> changes() => _controller.stream;
}

class FakeWatchStatusSource implements WatchStatusSource {
  FakeWatchStatusSource(this.status);

  final WatchStatus? status;
  final StreamController<WatchStatus> controller =
      StreamController<WatchStatus>.broadcast();

  void emit(WatchStatus next) => controller.add(next);

  @override
  Future<WatchStatus?> current() async => status;

  @override
  Stream<WatchStatus> changes() => controller.stream;
}

final Provider<WatchStatusSource> watchStatusSourceProvider =
    Provider<WatchStatusSource>((ref) => MethodChannelWatchStatusSource());

/// Prima emissione = lettura puntuale (`watchStatus`), poi i push del
/// delegate `sessionWatchStateDidChange` (l'utente installa la watch app o
/// cambia orologio mentre l'app è aperta).
final StreamProvider<WatchStatus?> watchStatusProvider =
    StreamProvider<WatchStatus?>((ref) async* {
  final WatchStatusSource source = ref.watch(watchStatusSourceProvider);
  yield await source.current();
  yield* source.changes();
});
```

```swift
// ios/Runner/WatchStatusSnapshot.swift
import Foundation
import WatchConnectivity

/// Fotografia dello stato `WCSession` verso Dart (C1). Tipo a parte, così la
/// forma del map sul canale è dichiarata in un posto solo.
struct WatchStatusSnapshot: Equatable {
  let supported: Bool
  let isPaired: Bool
  let isWatchAppInstalled: Bool
  let activationState: String

  static let unsupported = WatchStatusSnapshot(
    supported: false, isPaired: false, isWatchAppInstalled: false, activationState: "notActivated")

  var asDictionary: [String: Any] {
    [
      "supported": supported,
      "isPaired": isPaired,
      "isWatchAppInstalled": isWatchAppInstalled,
      "activationState": activationState,
    ]
  }

  static func name(of state: WCSessionActivationState) -> String {
    switch state {
    case .notActivated: return "notActivated"
    case .inactive: return "inactive"
    case .activated: return "activated"
    @unknown default: return "unknown"
    }
  }
}
```

```swift
// ios/Runner/AppDelegate.swift — extension in coda al file
// MARK: - Watch status (C1)

extension AppDelegate {
  /// Canale separato da `kite/watch_sync`: quello ha già un
  /// `setMethodCallHandler` per lato (payload verso Dart, `ready` verso
  /// Swift) e mescolarci lo stato renderebbe entrambi i handler dei
  /// dispatcher su `call.method`.
  func installWatchStatusChannel(_ engineBridge: FlutterImplicitEngineBridge) {
    let channel = FlutterMethodChannel(
      name: "kite/watch_status",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "watchStatus" else { result(FlutterMethodNotImplemented); return }
      result((self?.watchStatusSnapshot() ?? .unsupported).asDictionary)
    }
    watchStatusChannel = channel
    pushWatchStatus()
  }

  func watchStatusSnapshot() -> WatchStatusSnapshot {
    guard let watchSession else { return .unsupported }
    // `isPaired`/`isWatchAppInstalled` esistono solo lato iOS di
    // WatchConnectivity (WCSession.h) — qui siamo nel target Runner.
    return WatchStatusSnapshot(
      supported: true,
      isPaired: watchSession.isPaired,
      isWatchAppInstalled: watchSession.isWatchAppInstalled,
      activationState: WatchStatusSnapshot.name(of: watchSession.activationState))
  }

  /// I delegate WatchConnectivity arrivano su una coda di background: il
  /// canale Flutter si tocca solo dal main thread.
  func pushWatchStatus() {
    let snapshot = watchStatusSnapshot()
    DispatchQueue.main.async { [weak self] in
      self?.watchStatusChannel?.invokeMethod("watchStatusChanged", arguments: snapshot.asDictionary)
    }
  }
}
```

Nel corpo della classe (accanto a `watchChannel`, E3.10) aggiungere `private var watchStatusChannel: FlutterMethodChannel?` — con `fileprivate`/internal se l'extension sta in un altro file; qui resta nello stesso `AppDelegate.swift`, quindi `private` va bene. In `didInitializeImplicitFlutterEngine`, dopo `watchChannel = channel`, aggiungere `installWatchStatusChannel(engineBridge)`.

```swift
// ios/Runner/AppDelegate.swift — extension WCSessionDelegate (righe 183-196)
  func session(
    _ session: WCSession,
    activationDidCompleteWith activationState: WCSessionActivationState,
    error: Error?
  ) {
    if let error {
      os_log("watch-sync: activation fallita: %{public}@",
             log: watchSyncLog, type: .error, error.localizedDescription)
    }
    pushWatchStatus()
  }

  func sessionDidBecomeInactive(_ session: WCSession) { pushWatchStatus() }

  func sessionDidDeactivate(_ session: WCSession) {
    session.activate()
    pushWatchStatus()
  }

  /// C1: l'utente abbina/disabbina un Watch, o installa la watch app dal
  /// telefono, mentre l'app è aperta.
  func sessionWatchStateDidChange(_ session: WCSession) {
    pushWatchStatus()
  }
```

```dart
// lib/ui/screens/home/home_screen.dart — dopo `isPB` (riga 101)
    // C1 — stato reale del Watch: senza di esso l'empty state qui sotto non
    // saprebbe distinguere "nessuna sessione ancora" da "non hai un Apple
    // Watch" o "la watch app non è installata".
    final WatchPairing pairing = ref.watch(watchStatusProvider).when<WatchPairing>(
      data: (WatchStatus? s) => s?.pairing ?? WatchPairing.unknown,
      loading: () => WatchPairing.unknown,
      error: (_, _) => WatchPairing.unknown,
    );
```

```dart
// lib/ui/screens/home/home_screen.dart — riga 149
              lastSession == null
                  ? _EmptyLastSessionCard(colors: colors, pairing: pairing)
```

```dart
// lib/ui/screens/home/home_screen.dart — _EmptyLastSessionCard (righe 656-676)
class _EmptyLastSessionCard extends StatelessWidget {
  const _EmptyLastSessionCard({required this.colors, required this.pairing});

  final KiteColors colors;

  /// C1: senza sessioni, il motivo conta più del fatto. Tre rami reali —
  /// nessun Watch, watch app da installare, tutto pronto — e un quarto
  /// (`unknown`) che non diagnostica nulla perché non sa nulla.
  final WatchPairing pairing;

  String get _message {
    switch (pairing) {
      case WatchPairing.notPaired:
      case WatchPairing.unsupported:
        return 'Kite records from your Apple Watch — pair one to start tracking';
      case WatchPairing.appNotInstalled:
        return 'Install Kite on your wrist: Watch app on your iPhone → Kite → Install';
      case WatchPairing.ready:
        return 'Start a session from your wrist — it lands here when you stop';
      case WatchPairing.unknown:
        return 'No sessions yet — your first ride will land here';
    }
  }

  @override
  Widget build(BuildContext context) {
    return KiteCard(
      colors: colors,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 22),
          child: Text(
            _message,
            textAlign: TextAlign.center,
            style: KiteText.note(color: colors.textTertiary),
          ),
        ),
      ),
    );
  }
}
```

Aggiungere in testa a `home_screen.dart` l'import `import '../../../platform/watch_status.dart';`.

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/platform/watch_status_test.dart test/ui/home_test.dart` → `All tests passed!`. `flutter test` → 360+ test verdi. `flutter analyze` → `No issues found!`. `xcodebuild -project ios/Runner.xcodeproj -scheme Runner -destination 'generic/platform=iOS' build CODE_SIGNING_ALLOWED=NO` → `** BUILD SUCCEEDED **`. Verifica manuale rimandata a E13: su iPhone senza Watch abbinato la Home deve mostrare "pair one to start tracking".

- [ ] **Step 5: Commit**

```
git add ios/Runner/WatchStatusSnapshot.swift ios/Runner/AppDelegate.swift ios/Runner.xcodeproj/project.pbxproj lib/platform/watch_status.dart lib/ui/screens/home/home_screen.dart test/platform/watch_status_test.dart test/ui/home_test.dart
git commit -m "feat(watch): stato reale del Watch via kite/watch_status, empty state Home a tre rami (C1)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

Prima del commit: `ruby tool/add_source_file.rb Runner Runner Runner/WatchStatusSnapshot.swift`.

---

### Task E3.13: `WKBackgroundModes` ripulito e guardia sul plist; Action Button e "riassunto subito" come decisioni datate

**Chiude:** N118, N57, N62
**Files:**
- Create: `tool/check_watch_plist.sh`
- Modify: `ios/KiteWatch/Info.plist:12` (riga `<string>location</string>` dentro `WKBackgroundModes`, rimossa)
- Modify: `scripts/deploy_adhoc.sh:150-158` (la verifica dell'IPA chiama la guardia invece di duplicarla)
- Modify: `docs/notes/fase1b-vincoli-da-review.md:60-66` (decisioni N57/N62 con criterio di riapertura)
- Test: `tool/check_watch_plist.sh` (è esso stesso il test: esce ≠ 0 sul plist rotto)
**Interfaces:**
- Consumes: `ok`/`die` di `scripts/deploy_adhoc.sh:1-40` (invariati), `$WATCH_APP` (`scripts/deploy_adhoc.sh:144`).
- Produces: `tool/check_watch_plist.sh [percorso Info.plist]` → exit 0/1, usato dalla verifica dell'IPA in `scripts/deploy_adhoc.sh` e invocabile da solo sul sorgente.
**Prerequisito [UTENTE]:** validazione dell'archive con Transporter o `xcrun altool --validate-app` prima del primo upload TestFlight (richiede l'account App Store Connect). Il resto del task non dipende da questo passo.

Perché N57 e N62 si chiudono con una decisione scritta e non con del codice: entrambi sono deviazioni **consce** già registrate. L'Action Button "marca evento" (spec §4.1) è esplicitamente rinviato dal piano 1b a dopo il primo field test (`docs/superpowers/plans/2026-08-03-fase1b-watch-app.md:930`) e non compare né nel MoSCoW Must né nella lista fase 3 approvata dal founder; il trasferimento monolitico invece di "riassunto subito, raw in background" è annotato in `docs/notes/fase1b-vincoli-da-review.md:65` con la condizione "rivalutare se i tempi di sync su sessioni lunghe risultassero fastidiosi". Implementarli ora significherebbe aggiungere uno `schemaVersion 2` e un secondo canale di ingest a un'app che deve andare in review, contro una condizione ancora non misurata. La chiusura consiste nel trasformare due note vaghe in due decisioni con data, motivazione e **soglia numerica di riapertura**, così che il field test (E13) le riapra da solo se i numeri lo dicono, invece di lasciarle come voci d'audit riscoperte a ogni giro.

- [ ] **Step 1: Scrivi il test che fallisce**

```bash
# tool/check_watch_plist.sh
#!/usr/bin/env bash
# Guardia sull'Info.plist della watch app.
#
# 1) UIBackgroundModes DEVE contenere `location`: è la chiave che CoreLocation
#    legge (CLClientIsBackgroundable); senza, l'app aborta al primo Start —
#    sul device e solo lì.
# 2) WKBackgroundModes deve contenere SOLO valori documentati da Apple
#    (developer.apple.com/documentation/bundleresources/information-property-list/
#    wkbackgroundmodes): workout-processing, self-care, mindfulness,
#    physical-therapy, alarm, underwater-depth. `location` NON è tra questi:
#    era un residuo ridondante rispetto a UIBackgroundModes e, nel caso
#    peggiore, un "Invalid Info.plist value" alla validazione di App Store
#    Connect al primo upload TestFlight (N118).
#
# Uso: tool/check_watch_plist.sh [percorso Info.plist]   (default: sorgente)
set -euo pipefail

PLIST="${1:-ios/KiteWatch/Info.plist}"
ALLOWED=(workout-processing self-care mindfulness physical-therapy alarm underwater-depth)

die() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

[[ -f "$PLIST" ]] || die "plist non trovato: $PLIST"

/usr/libexec/PlistBuddy -c 'Print :UIBackgroundModes' "$PLIST" 2>/dev/null | grep -q 'location' \
  || die "UIBackgroundModes:location assente da $PLIST (al tap su Start CoreLocation aborta)"

modes=$(/usr/libexec/PlistBuddy -c 'Print :WKBackgroundModes' "$PLIST" 2>/dev/null \
  | sed -e '1d' -e '$d' -e 's/^[[:space:]]*//' -e '/^$/d')

while IFS= read -r mode; do
  [[ -n "$mode" ]] || continue
  found=0
  for allowed in "${ALLOWED[@]}"; do
    [[ "$mode" == "$allowed" ]] && { found=1; break; }
  done
  (( found )) || die "WKBackgroundModes contiene '$mode', non documentato da Apple ($PLIST)"
done <<< "$modes"

printf 'OK: %s (UIBackgroundModes:location presente, WKBackgroundModes solo valori documentati)\n' "$PLIST"
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```
chmod +x tool/check_watch_plist.sh
tool/check_watch_plist.sh
```
→ `FAIL: WKBackgroundModes contiene 'location', non documentato da Apple (ios/KiteWatch/Info.plist)`, exit code 1.

- [ ] **Step 3: Implementazione minima**

```xml
<!-- ios/KiteWatch/Info.plist — righe 9-13 -->
	<key>WKBackgroundModes</key>
	<array>
		<string>workout-processing</string>
	</array>
```
(`location` resta solo in `UIBackgroundModes`, righe 5-8: è quella la chiave che CoreLocation legge.)

```bash
# scripts/deploy_adhoc.sh — sostituire le righe 150-158
# CoreLocation, non WatchKit, decide se l'app può tenere su il GPS: il setter
# di `allowsBackgroundLocationUpdates` fa un assert su CLClientIsBackgroundable,
# che legge UIBackgroundModes — WKBackgroundModes non lo soddisfa. Senza la
# chiave l'app abortisce (SIGABRT, eccezione ObjC non catturabile da Swift) al
# primo Start, sul device e solo lì: build, firma e installazione passano tutte.
# La stessa guardia controlla che WKBackgroundModes non contenga valori non
# documentati (N118), che la validazione di App Store Connect può rifiutare.
"$(dirname "$0")/../tool/check_watch_plist.sh" "$WATCH_APP/Info.plist" \
  || die "Info.plist del watch non conforme (vedi sopra)"
ok "background modes del watch verificati"
```

```markdown
<!-- docs/notes/fase1b-vincoli-da-review.md — sostituire la riga 65 e aggiungere sotto -->
- **Decisione 2026-09-05 (N62) — trasferimento monolitico, non "riassunto subito + raw in background".**
  La spec §4.1 prevede il riassunto immediato; oggi `TransferOutbox.enqueue`
  scrive un solo `<sessionId>.json` con l'intero `WatchPayload` e
  `TransferManager` lo manda con `transferFile`. Resta così per la 1.0: la
  voce non è nel MoSCoW Must, e il costo (schema di ingest a due fasi, riga
  Drift `partial` da promuovere, un secondo canale da ackare) è alto su
  un'app che deve entrare in review. **Riapertura automatica** se il field
  test (E13) misura, su una sessione ≥ 2 h con iPhone in tasca, un tempo fra
  lo stop al polso e la comparsa in History > 5 min con i due device
  raggiungibili. Il numero va annotato in E13 accanto a questa riga.
- **Decisione 2026-09-05 (N57) — Action Button Ultra "marca evento" rinviato.**
  Spec §4.1 lo prevede su Ultra; il piano 1b lo rimanda esplicitamente a dopo
  il primo field test (`plans/2026-08-03-fase1b-watch-app.md:930`) e non è né
  Must né fase 3 approvata. Implementarlo significa un App Intent watchOS 10,
  un nuovo caso `StoreEvent.marker(tMs)`, `schemaVersion 2` con fallback Dart
  e un marker sulla traccia in Session Detail: un incremento di superficie che
  non serve alla pubblicazione. **Riapertura** quando il founder, dopo il
  field test, conferma di volere i marker manuali; in quel caso il lavoro è un
  epic a sé (watch + payload + replay), non una riga.
```

- [ ] **Step 4: Esegui e verifica che passi**

`tool/check_watch_plist.sh` → `OK: ios/KiteWatch/Info.plist (UIBackgroundModes:location presente, WKBackgroundModes solo valori documentati)`, exit 0.

`xcodebuild -project ios/Runner.xcodeproj -scheme KiteWatch -destination 'generic/platform=watchOS' build CODE_SIGNING_ALLOWED=NO` → `** BUILD SUCCEEDED **` (l'Info.plist sorgente è quello che finisce nel bundle: il pbxproj non genera alcuna `INFOPLIST_KEY_*BackgroundModes`).

Verifica di regressione della guardia: `printf '%s\n' '<string>location</string>' >/dev/null` non serve — basta rieseguire lo Step 2 su una copia temporanea:
```
cp ios/KiteWatch/Info.plist /tmp/rotto.plist
/usr/libexec/PlistBuddy -c 'Add :WKBackgroundModes: string location' /tmp/rotto.plist
tool/check_watch_plist.sh /tmp/rotto.plist   # deve uscire 1
rm /tmp/rotto.plist
```

- [ ] **Step 5: Commit**

```
git add tool/check_watch_plist.sh ios/KiteWatch/Info.plist scripts/deploy_adhoc.sh docs/notes/fase1b-vincoli-da-review.md
git commit -m "fix(watch): togli location da WKBackgroundModes con guardia sul plist; datazione decisioni Action Button e summary-first (N118, N57, N62)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E3.14: DistanceAccumulator — distanza del watch uguale a quella dell'iPhone, gap GPS scartati

**Chiude:** N165
**Files:**
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/DistanceAccumulator.swift`
- Create: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/DistanceAccumulatorTests.swift`
- Create: `lib/metrics/track_distance.dart`
- Create: `test/metrics/track_distance_test.dart`
- Create: `test/fixtures/cross/gps_dropout_track.json`
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift:15-16` (tre soglie in coda, dopo `jumpLandingMinPeakG`)
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift:76-77` (le due stored property della distanza diventano `distance`), `:105-106` (reset in `start`), `:163-184` (`handle(_ sample: LocationSample)`: il blocco `speedMs * dtS` sparisce), `resume(draft:events:recovered:)` (introdotta da E3.2, `distanceM = 0; lastLocationTMs = nil` e `lastLocationTMs = p.tMs` nel replay), `emitLive(nowTMs:)` (introdotta da E3.7, legge `distance.totalM`)
- Modify: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecorderTests.swift:97-124` (test (2), riscritto da E3.7 su `onLive`: l'asserzione `6.0 * 1.0` diventa haversine; +1 test sul dropout)
- Modify: `ios/KiteWatch/Views/SummaryView.swift:4-12` (commento di intestazione), `:61-63` (`distanceText` ricalcolata dal payload)
- Modify: `lib/metrics/thresholds.dart:9-10` (+`kMaxTrackGapMs` accanto alle soglie GPS)
- Modify: `lib/metrics/speed_stats.dart:1-3` (import: via `geo.dart`, dentro `track_distance.dart`), `:33-62` (la distanza passa da `trackDistanceM`)
- Modify: `test/metrics/speed_stats_test.dart:14-28` (+1 test: il gap non è più sommato)
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/DistanceAccumulatorTests.swift`, `ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecorderTests.swift`, `test/metrics/track_distance_test.dart`, `test/metrics/speed_stats_test.dart`
**Interfaces:**
- Consumes: `Geo.haversineM(_:_:_:_:)` (E3.1); `LocationSample` e `TrackPoint` (`SessionRecorder.swift:3-14`, `Payload.swift:7-20`); `SessionRecorder.emitLive(nowTMs:)` e `LiveSnapshot.distanceM` (E3.7); `SessionRecorder.resume(draft:events:recovered:)` (E3.2); lato Dart `haversineM` (`lib/metrics/geo.dart:7`), `cleanTrack` (`lib/metrics/clean_track.dart:6`), `kMaxGpsAccuracyM`/`kMaxPlausibleSpeedMs` (`lib/metrics/thresholds.dart:7-10`).
- Produces: `public struct DistanceAccumulator { public private(set) var totalM: Double; init(); static func usable(speedMs: Double, accuracyM: Double?) -> Bool; @discardableResult mutating func add(tMs: Int, lat: Double, lon: Double, speedMs: Double, accuracyM: Double?) -> Double; @discardableResult mutating func add(_ sample: LocationSample) -> Double; mutating func rebuild(from track: [TrackPoint]); mutating func reset(); static func totalM(track: [TrackPoint]) -> Double }`; `WatchThresholds.maxTrackGapMs: Int`, `WatchThresholds.maxGpsAccuracyM: Double`, `WatchThresholds.maxPlausibleSpeedMs: Double`; lato Dart `const int kMaxTrackGapMs`, `bool usableForDistance(TrackPoint)`, `bool distanceSegmentCounts(TrackPoint, TrackPoint)`, `double trackDistanceM(List<TrackPoint>)` in `lib/metrics/track_distance.dart`; la fixture condivisa `test/fixtures/cross/gps_dropout_track.json` (chiavi `expectedDistanceM`, `toleranceM`, `naiveSpeedTimesDtM`, `track`) letta sia da `flutter test` sia da `swift test`.

> **Nota di esecuzione (E3.14, fix round 1 — il contratto landed differisce qui).**
> `kMaxTrackGapMs` / `WatchThresholds.maxTrackGapMs` **non esistono**: nessun
> simbolo con quel nome è stato creato. La soglia del buco è quella che E2 aveva
> già landato sui due lati, `kMaxSampleGapMs` = `WatchThresholds.maxSampleGapMs`
> = 5000 ms, e la riga di `distanceSegmentCounts` la legge da lì. Motivo: la
> giustificazione dei 30 s scritta sopra ("eco di E3.9: `distanceFilter` 10 m,
> ~25 s") non è più vera — la review di E3.9 ha riportato `distanceFilterM` a 0
> anche in modalità eco (`SamplingPolicy.swift:40-41`), quindi i fix arrivano a
> ~1 Hz in entrambi i profili e un secondo nome per la stessa soglia sarebbe
> stato solo un modo per farle divergere. Chi cita questo `Produces` usi
> `kMaxSampleGapMs` / `maxSampleGapMs`.
>
> Due altri punti in cui il codice landed diverge da questa sezione, per lo
> stesso motivo (la sezione è stata scritta prima che E2 landasse):
> `usableForDistance` / `DistanceAccumulator.usable` **scartano**
> `accuracyM == null` invece di accettarlo (i due test gemelli sono invertiti
> rispetto a quelli scritti qui): `accuracyM == null` è come
> `LocationSampleMapper.map` codifica `horizontalAccuracy < 0`, cioè coordinata
> non valida, e `clean_track.dart` lo scarta già; e `distanceSegmentCounts` ha
> in più il gate di movimento `b.speedMs >= kMovingSpeedMs`
> (`WatchThresholds.idleSpeedMs` sul watch), che è A54 già landato da E2 e che
> senza questa riga tornerebbe a sommare il jitter GPS di una pausa a riva.

**Ordine:** dopo E3.9, che è l'ultimo task dell'epic a riscrivere `SessionRecorder.handle(_:)`; presuppone quindi anche E3.2 (`resume`) ed E3.7 (`onLive`/`emitLive`). Nessuna dipendenza da E2: la fixture e le due implementazioni sono autoconsistenti, ma E2.2 (A48/A53/A54, che riscrive le stesse righe di `computeSpeedStats`) trova qui il test che la obbliga a tenere allineati i due lati — vedi lo Step 3.

**Perché il watch sbagliava.** `SessionRecorder.swift:170-178` accumula `sample.speedMs * dtS` fra un fix e il successivo, senza limite su `dtS`: un dropout GPS di 90 s seguito da un fix a 8 m/s aggiunge 720 m che nessuno ha percorso, e la stessa cifra finisce nel riassunto di fine sessione (`SummaryView.swift:61-62` legge il valore live). L'iPhone, sulla stessa traccia, somma haversine fra fix consecutivi (`lib/metrics/speed_stats.dart:48`): due numeri diversi per la stessa sessione, quello del polso sempre più alto. La correzione porta il watch sulla stessa regola dell'app — somma di archi haversine — e aggiunge su **entrambi** i lati la sola cosa che oggi manca a tutti e due: un segmento con `dt` oltre `kMaxTrackGapMs` (30 s) non si conta, perché la corda fra due fix a un minuto e mezzo di distanza non è una stima di percorso, è un'invenzione. Il riassunto smette di leggere il contatore live e ricalcola dalla traccia del payload: stessa funzione pura, valore corretto anche dopo una recovery post-crash.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/fixtures/cross/gps_dropout_track.json` (nuovo) — è la fixture condivisa: la leggono sia il test Dart sia il test Swift, così il confronto fra i due motori è sugli stessi byte e non su due copie che possono divergere.

```json
{
  "note": "Traccia sintetica per il confronto motore Dart / DistanceAccumulator del watch (N165). 1 Hz verso nord a 8 m/s, passi da 8 m. A t=5s un fix con accuratezza 45 m (oltre kMaxGpsAccuracyM: ignorato da cleanTrack e dal watch, la catena non si spezza). Fra t=9s e t=100s un dropout GPS di 91 s durante il quale il rider si sposta di 700 m: il segmento non conta su nessuno dei due lati. expectedDistanceM e' il valore della regola condivisa; naiveSpeedTimesDtM e' quello che il watch mostrava prima del fix (somma speed*dt su tutti i fix).",
  "expectedDistanceM": 151.9668,
  "toleranceM": 0.02,
  "naiveSpeedTimesDtM": 880.0,
  "track": [
    {"tMs": 0, "lat": 43.00000000, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 1000, "lat": 43.00007193, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 2000, "lat": 43.00014386, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 3000, "lat": 43.00021579, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 4000, "lat": 43.00028772, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 5000, "lat": 43.00118772, "lon": 10.0, "speedMs": 8.0, "accuracyM": 45.0},
    {"tMs": 6000, "lat": 43.00043158, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 7000, "lat": 43.00050351, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 8000, "lat": 43.00057544, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 9000, "lat": 43.00064737, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 100000, "lat": 43.00694262, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 101000, "lat": 43.00701455, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 102000, "lat": 43.00708648, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 103000, "lat": 43.00715841, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 104000, "lat": 43.00723034, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 105000, "lat": 43.00730227, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 106000, "lat": 43.00737420, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 107000, "lat": 43.00744613, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 108000, "lat": 43.00751806, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 109000, "lat": 43.00758999, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0},
    {"tMs": 110000, "lat": 43.00766192, "lon": 10.0, "speedMs": 8.0, "accuracyM": 4.0}
  ]
}
```

`test/metrics/track_distance_test.dart` (nuovo):

```dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/clean_track.dart';
import 'package:kite/metrics/speed_stats.dart';
import 'package:kite/metrics/thresholds.dart';
import 'package:kite/metrics/track_distance.dart';

/// Percorsi relativi alla root del repo: `flutter test` gira da lì.
const String kFixturePath = 'test/fixtures/cross/gps_dropout_track.json';
const String kWatchThresholdsPath =
    'ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift';

/// ~8 m di passo verso nord (0.00007193° di latitudine).
const double kStepLat = 0.00007193;

TrackPoint _p(int tMs, double lat, {double speedMs = 8, double? accuracyM = 4}) =>
    TrackPoint(tMs: tMs, lat: lat, lon: 10.0, speedMs: speedMs, accuracyM: accuracyM);

Map<String, dynamic> _fixture() {
  final File f = File(kFixturePath);
  expect(f.existsSync(), isTrue,
      reason: 'fixture condivisa mancante: $kFixturePath (la legge anche swift test)');
  return jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
}

void main() {
  test('gap oltre kMaxTrackGapMs: il segmento non conta', () {
    final List<TrackPoint> track = <TrackPoint>[
      _p(0, 43.0),
      _p(kMaxTrackGapMs + 1000, 43.0 + 100 * kStepLat), // ~800 m dopo un buco
    ];
    expect(trackDistanceM(track), 0,
        reason: 'un buco piu lungo della soglia non e una distanza percorsa');
  });

  test('gap esattamente alla soglia: il segmento conta', () {
    final List<TrackPoint> track = <TrackPoint>[
      _p(0, 43.0),
      _p(kMaxTrackGapMs, 43.0 + kStepLat),
    ];
    expect(trackDistanceM(track), closeTo(7.998, 0.01));
  });

  test('fix inaccurato ignorato, la catena non si spezza', () {
    final List<TrackPoint> track = <TrackPoint>[
      _p(0, 43.0),
      _p(1000, 43.0 + 12 * kStepLat, accuracyM: kMaxGpsAccuracyM + 25), // spurio
      _p(2000, 43.0 + 2 * kStepLat),
    ];
    expect(trackDistanceM(track), closeTo(15.996, 0.02),
        reason: 'la distanza e quella fra i due fix buoni, non zero e non il salto');
  });

  test('velocita impossibile: il fix e ignorato come da cleanTrack', () {
    final List<TrackPoint> track = <TrackPoint>[
      _p(0, 43.0),
      _p(1000, 43.0 + 12 * kStepLat, speedMs: kMaxPlausibleSpeedMs + 10),
      _p(2000, 43.0 + 2 * kStepLat),
    ];
    expect(trackDistanceM(track), closeTo(15.996, 0.02));
  });

  test('fix con tempo non crescente: nessun contributo negativo o doppio', () {
    final List<TrackPoint> track = <TrackPoint>[
      _p(1000, 43.0 + kStepLat),
      _p(1000, 43.0 + 2 * kStepLat), // stesso istante
      _p(0, 43.0), // arretrato
    ];
    expect(trackDistanceM(track), 0);
  });

  test('accuratezza sconosciuta: punto accettato, come fa cleanTrack oggi', () {
    final List<TrackPoint> track = <TrackPoint>[
      _p(0, 43.0, accuracyM: null),
      _p(1000, 43.0 + kStepLat, accuracyM: null),
    ];
    expect(trackDistanceM(track), closeTo(7.998, 0.01));
  });

  test('fixture con dropout: il motore Dart produce expectedDistanceM', () {
    final Map<String, dynamic> fx = _fixture();
    final List<TrackPoint> raw = (fx['track'] as List<dynamic>)
        .map((dynamic e) => TrackPoint.fromJson(e as Map<String, dynamic>))
        .toList();
    final double expected = (fx['expectedDistanceM'] as num).toDouble();
    final double tol = (fx['toleranceM'] as num).toDouble();

    // Il percorso reale dell'app: cleanTrack + computeSpeedStats.
    expect(computeSpeedStats(cleanTrack(raw)).distanceM, closeTo(expected, tol));
    // E la funzione pura, sulla traccia grezza: stessa cifra.
    expect(trackDistanceM(raw), closeTo(expected, tol));

    // Documenta il difetto: la vecchia formula del watch (somma speed*dt su
    // tutti i fix) valeva quasi sei volte tanto sulla stessa traccia.
    double naive = 0;
    for (int i = 1; i < raw.length; i++) {
      naive += raw[i].speedMs * (raw[i].tMs - raw[i - 1].tMs) / 1000.0;
    }
    expect(naive, closeTo((fx['naiveSpeedTimesDtM'] as num).toDouble(), 0.01));
    expect(naive - expected, greaterThan(700),
        reason: 'e questa la differenza che N165 elimina');
  });

  test('le soglie del watch sono le stesse dichiarate qui', () {
    final File f = File(kWatchThresholdsPath);
    expect(f.existsSync(), isTrue, reason: 'file soglie watch mancante: $kWatchThresholdsPath');
    final String src = f.readAsStringSync();

    double swiftValue(String name) {
      final RegExpMatch? m =
          RegExp('static let $name = ([0-9_.]+)').firstMatch(src);
      expect(m, isNotNull, reason: 'WatchThresholds.$name non dichiarata');
      return double.parse(m!.group(1)!.replaceAll('_', ''));
    }

    expect(swiftValue('maxTrackGapMs'), kMaxTrackGapMs.toDouble());
    expect(swiftValue('maxGpsAccuracyM'), kMaxGpsAccuracyM);
    expect(swiftValue('maxPlausibleSpeedMs'), kMaxPlausibleSpeedMs);
  });
}
```

`test/metrics/speed_stats_test.dart` — aggiungere in coda al `main()` esistente (dopo il test 'round-trip JSON'):

```dart
  test('dropout GPS: il segmento oltre soglia non entra nella distanza', () {
    // Stessa geometria del test 'max, media...' ma con 91 s di buco in mezzo:
    // la distanza resta quella dei due tratti misurati (N165).
    final track = [
      const TrackPoint(tMs: 0, lat: 43.000, lon: 10.0, speedMs: 10, accuracyM: 5),
      const TrackPoint(tMs: 1000, lat: 43.001, lon: 10.0, speedMs: 10, accuracyM: 5),
      const TrackPoint(tMs: 92000, lat: 43.010, lon: 10.0, speedMs: 10, accuracyM: 5),
      const TrackPoint(tMs: 93000, lat: 43.011, lon: 10.0, speedMs: 10, accuracyM: 5),
    ];
    final s = computeSpeedStats(track);
    expect(s.distanceM, closeTo(222.4, 2), reason: '111.2 m + 111.2 m, il buco non conta');
  });
```

`ios/KiteWatchCore/Tests/KiteWatchCoreTests/DistanceAccumulatorTests.swift` (nuovo):

```swift
import XCTest
@testable import KiteWatchCore

final class DistanceAccumulatorTests: XCTestCase {

  /// ~8 m di passo verso nord.
  let stepLat = 0.00007193

  func sample(_ tMs: Int, _ lat: Double, speed: Double = 8, acc: Double? = 4) -> LocationSample {
    LocationSample(tMs: tMs, lat: lat, lon: 10.0, speedMs: speed, accuracyM: acc)
  }

  func testStartsAtZero() {
    XCTAssertEqual(DistanceAccumulator().totalM, 0)
  }

  func testSingleFixAddsNothing() {
    var a = DistanceAccumulator()
    a.add(sample(0, 43.0))
    XCTAssertEqual(a.totalM, 0)
  }

  func testConsecutiveFixesSumHaversineArcs() {
    var a = DistanceAccumulator()
    a.add(sample(0, 43.0))
    a.add(sample(1000, 43.0 + stepLat))
    a.add(sample(2000, 43.0 + 2 * stepLat))
    XCTAssertEqual(a.totalM, 15.996, accuracy: 0.02)
  }

  // N165: il caso dell'audit — 90 s di buco, poi un fix a 700 m.
  func testGapBeyondThresholdIsNotCounted() {
    var a = DistanceAccumulator()
    a.add(sample(0, 43.0))
    a.add(sample(1000, 43.0 + stepLat))
    a.add(sample(92_000, 43.0 + 100 * stepLat))
    XCTAssertEqual(a.totalM, 7.998, accuracy: 0.01,
                   "il buco non deve aggiungere ne la corda ne 720 m di speed*dt")
    // Il fix dopo il buco resta l'ancora per i successivi: la traccia riparte.
    a.add(sample(93_000, 43.0 + 101 * stepLat))
    XCTAssertEqual(a.totalM, 15.996, accuracy: 0.02)
  }

  func testGapExactlyAtThresholdIsCounted() {
    var a = DistanceAccumulator()
    a.add(sample(0, 43.0))
    a.add(sample(WatchThresholds.maxTrackGapMs, 43.0 + stepLat))
    XCTAssertEqual(a.totalM, 7.998, accuracy: 0.01)
  }

  func testInaccurateFixIsSkippedWithoutBreakingTheChain() {
    var a = DistanceAccumulator()
    a.add(sample(0, 43.0))
    a.add(sample(1000, 43.0 + 12 * stepLat, acc: WatchThresholds.maxGpsAccuracyM + 25))
    a.add(sample(2000, 43.0 + 2 * stepLat))
    XCTAssertEqual(a.totalM, 15.996, accuracy: 0.02,
                   "il fix spurio non e ne un capo di segmento ne un'interruzione")
  }

  func testImplausibleSpeedFixIsSkipped() {
    var a = DistanceAccumulator()
    a.add(sample(0, 43.0))
    a.add(sample(1000, 43.0 + 12 * stepLat, speed: WatchThresholds.maxPlausibleSpeedMs + 10))
    a.add(sample(2000, 43.0 + 2 * stepLat))
    XCTAssertEqual(a.totalM, 15.996, accuracy: 0.02)
  }

  func testUnknownAccuracyIsAcceptedLikeCleanTrackDoes() {
    var a = DistanceAccumulator()
    a.add(sample(0, 43.0, acc: nil))
    a.add(sample(1000, 43.0 + stepLat, acc: nil))
    XCTAssertEqual(a.totalM, 7.998, accuracy: 0.01)
  }

  func testNonMonotonicTimestampsAddNothing() {
    var a = DistanceAccumulator()
    a.add(sample(1000, 43.0 + stepLat))
    a.add(sample(1000, 43.0 + 2 * stepLat))   // stesso istante
    a.add(sample(0, 43.0))                    // arretrato
    XCTAssertEqual(a.totalM, 0)
  }

  func testResetClearsTotalAndAnchor() {
    var a = DistanceAccumulator()
    a.add(sample(0, 43.0))
    a.add(sample(1000, 43.0 + stepLat))
    a.reset()
    XCTAssertEqual(a.totalM, 0)
    a.add(sample(2000, 43.0 + 2 * stepLat))
    XCTAssertEqual(a.totalM, 0, "dopo il reset il primo fix e solo un'ancora")
  }

  func testRebuildFromTrackEqualsIncrementalAdds() {
    let track = (0...5).map {
      TrackPoint(tMs: $0 * 1000, lat: 43.0 + Double($0) * stepLat, lon: 10.0,
                 speedMs: 8, accuracyM: 4)
    }
    var incremental = DistanceAccumulator()
    for p in track {
      incremental.add(tMs: p.tMs, lat: p.lat, lon: p.lon,
                      speedMs: p.speedMs, accuracyM: p.accuracyM)
    }
    var rebuilt = DistanceAccumulator()
    rebuilt.rebuild(from: track)
    XCTAssertEqual(rebuilt.totalM, incremental.totalM, accuracy: 0.0001)
    XCTAssertEqual(DistanceAccumulator.totalM(track: track), incremental.totalM, accuracy: 0.0001)
  }

  // MARK: N165 — confronto con il motore Dart sulla fixture condivisa

  private struct Fixture: Decodable {
    let expectedDistanceM: Double
    let toleranceM: Double
    let naiveSpeedTimesDtM: Double
    let track: [TrackPoint]
  }

  /// `<repo>/ios/KiteWatchCore/Tests/KiteWatchCoreTests/DistanceAccumulatorTests.swift`
  /// → cinque livelli sopra c'e `<repo>`. Stessa tecnica di GoldenFixtures
  /// (E2.1): nessuna risorsa da dichiarare in Package.swift, nessun JSON
  /// duplicato, i due motori leggono gli stessi byte.
  private var fixtureURL: URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()   // KiteWatchCoreTests
      .deletingLastPathComponent()   // Tests
      .deletingLastPathComponent()   // KiteWatchCore
      .deletingLastPathComponent()   // ios
      .deletingLastPathComponent()   // <repo>
      .appendingPathComponent("test/fixtures/cross/gps_dropout_track.json")
  }

  func testMatchesDartEngineOnTrackWithDropout() throws {
    let data = try Data(contentsOf: fixtureURL)
    let fx = try JSONDecoder().decode(Fixture.self, from: data)

    let watch = DistanceAccumulator.totalM(track: fx.track)
    XCTAssertEqual(watch, fx.expectedDistanceM, accuracy: fx.toleranceM,
                   "il watch deve dire la stessa cifra che l'iPhone ricalcola "
                   + "(test/metrics/track_distance_test.dart, stessa fixture)")

    // La vecchia formula sulla stessa traccia: quasi sei volte tanto.
    var naive = 0.0
    for i in 1..<fx.track.count {
      naive += fx.track[i].speedMs * Double(fx.track[i].tMs - fx.track[i - 1].tMs) / 1000.0
    }
    XCTAssertEqual(naive, fx.naiveSpeedTimesDtM, accuracy: 0.01)
    XCTAssertGreaterThan(naive - watch, 700)
  }
}
```

`ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecorderTests.swift` — nel test (2) (`testTrackPointsCarryLastKnownBaroAltitudeAndFeedOnLive`, riscritto da E3.7 a partire dalle righe 97-124) sostituire le ultime due righe:

```swift
    // distanza = arco haversine fra i due fix (43.0,10.0 → 43.0005,10.0006),
    // la stessa che ricalcola lib/metrics/speed_stats.dart. NON speedMs*dt.
    XCTAssertEqual(lives[1].distanceM, 73.972, accuracy: 0.02)
  }

  // MARK: (12) N165 — il dropout GPS non gonfia la distanza live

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

    // 90 s senza un fix, poi il rider ricompare 700 m piu in la.
    location.emit(LocationSample(tMs: 91_000, lat: 43.00636, lon: 10.0, speedMs: 8.0, accuracyM: 4.0))
    XCTAssertEqual(lives.last?.distanceM ?? -1, 7.998, accuracy: 0.01,
                   "il buco non vale ne 700 m di corda ne 720 m di speed*dt")

    location.emit(LocationSample(tMs: 92_000, lat: 43.00643193, lon: 10.0, speedMs: 8.0, accuracyM: 4.0))
    XCTAssertEqual(lives.last?.distanceM ?? -1, 15.996, accuracy: 0.02,
                   "dopo il buco la misura riprende dal primo fix buono")
  }
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`cd ios/KiteWatchCore && swift test` →
`error: cannot find 'DistanceAccumulator' in scope` (DistanceAccumulatorTests) e `error: type 'WatchThresholds' has no member 'maxTrackGapMs'`; una volta compilato il resto, `testTrackPointsCarryLastKnownBaroAltitudeAndFeedOnLive` fallisce con `XCTAssertEqual failed: ("6.0") is not equal to ("73.972")` e `testLiveDistanceSkipsTheDropoutSegment` con `("727.998") is not equal to ("7.998")`.

`flutter test test/metrics/track_distance_test.dart test/metrics/speed_stats_test.dart` →
`Error: Couldn't resolve the package 'kite/metrics/track_distance.dart'` / `Target of URI doesn't exist`, poi `Undefined name 'kMaxTrackGapMs'`, `The function 'trackDistanceM' isn't defined`; il test aggiunto a `speed_stats_test.dart` fallisce con `Expected: a numeric value within <2.0> of <222.4> Actual: <1223.4...>` (i 1001 m del buco sommati oggi come corda).

- [ ] **Step 3: Implementazione minima**

`lib/metrics/thresholds.dart` — inserire dopo la riga 10 (`const double kMaxGpsAccuracyM = 20;`):

```dart
/// Buco temporale fra due fix GPS oltre il quale il segmento NON entra nella
/// distanza: la corda fra due punti separati da mezzo minuto di silenzio non
/// e una misura del percorso. Speculare a `WatchThresholds.maxTrackGapMs`
/// (ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift): i due
/// valori sono verificati uguali da test/metrics/track_distance_test.dart.
/// 30 s copre con margine sia il campionamento pieno (1 Hz) sia quello eco di
/// E3.9 (distanceFilter 10 m: ~25 s a 0,4 m/s).
const int kMaxTrackGapMs = 30000;
```

`lib/metrics/track_distance.dart` (nuovo):

```dart
import '../domain/track_point.dart';
import 'geo.dart';
import 'thresholds.dart';

/// Un fix entra nel calcolo della distanza solo se supera lo stesso filtro
/// punto-punto di `cleanTrack` (accuratezza nota entro `kMaxGpsAccuracyM`,
/// velocita nel dominio fisico). Ripeterlo qui serve a due cose: la distanza
/// non cambia a seconda che il chiamante abbia gia ripulito la traccia, e il
/// watch — che non ha `cleanTrack` — puo applicare la stessa identica regola
/// in `DistanceAccumulator`.
bool usableForDistance(TrackPoint p) =>
    (p.accuracyM == null || p.accuracyM! <= kMaxGpsAccuracyM) &&
    p.speedMs >= 0 &&
    p.speedMs <= kMaxPlausibleSpeedMs;

/// Il segmento fra due fix utilizzabili conta solo se il tempo avanza e il
/// buco resta sotto `kMaxTrackGapMs`.
bool distanceSegmentCounts(TrackPoint a, TrackPoint b) {
  final int dtMs = b.tMs - a.tMs;
  return dtMs > 0 && dtMs <= kMaxTrackGapMs;
}

/// Distanza percorsa: somma degli archi haversine fra fix consecutivi
/// utilizzabili, saltando i segmenti che scavalcano un dropout GPS.
/// Un fix scartato non spezza la catena: l'ancora resta l'ultimo fix buono.
double trackDistanceM(List<TrackPoint> track) {
  double total = 0;
  TrackPoint? last;
  for (final TrackPoint p in track) {
    if (!usableForDistance(p)) continue;
    if (last != null && distanceSegmentCounts(last, p)) {
      total += haversineM(last.lat, last.lon, p.lat, p.lon);
    }
    last = p;
  }
  return total;
}
```

`lib/metrics/speed_stats.dart` — sostituire `computeSpeedStats` (righe 33-62) con:

```dart
SpeedStats computeSpeedStats(List<TrackPoint> track) {
  if (track.isEmpty) {
    return const SpeedStats(
        maxSpeedMs: 0, avgMovingSpeedMs: 0, distanceM: 0, movingTimeS: 0);
  }
  var maxS = 0.0;
  var movingMs = 0;
  var movingSpeedSum = 0.0;
  var movingCount = 0;
  for (var i = 0; i < track.length; i++) {
    final p = track[i];
    if (p.speedMs > maxS) maxS = p.speedMs;
    if (i > 0) {
      final prev = track[i - 1];
      if (p.speedMs >= kMovingSpeedMs) movingMs += p.tMs - prev.tMs;
    }
    if (p.speedMs >= kMovingSpeedMs) {
      movingSpeedSum += p.speedMs;
      movingCount++;
    }
  }
  return SpeedStats(
    maxSpeedMs: maxS,
    avgMovingSpeedMs: movingCount == 0 ? 0 : movingSpeedSum / movingCount,
    // Regola unica, condivisa con il watch (`DistanceAccumulator`): mai
    // sommare un segmento che scavalca un buco GPS. Passata separata sulla
    // stessa lista: O(N), fusa con questo ciclo solo se E2.11 lo richiede.
    distanceM: trackDistanceM(track),
    movingTimeS: movingMs ~/ 1000,
  );
}
```

e sistemare gli import in testa al file (righe 1-3): `haversineM` non e piu usato qui, `trackDistanceM` si. Le tre righe diventano:

```dart
import '../domain/track_point.dart';
import 'thresholds.dart';
import 'track_distance.dart';
```

(`import 'geo.dart';` rimosso: resterebbe inutilizzato e `flutter analyze` lo segnala.)

> Nota per E2.2 (A53/A54): `movingMs` accredita ancora l'intero gap ed e li che va corretto; la distanza invece e gia sotto contratto condiviso — se E2.2 cambia la regola (gate di movimento, plausibilita geometrica) deve cambiarla dentro `track_distance.dart` e rispecchiarla in `DistanceAccumulator.swift`, altrimenti il test `fixture con dropout` di `track_distance_test.dart` e il gemello Swift falliscono entrambi.

`ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift` — aggiungere in coda, prima della `}` di riga 16:

```swift
  /// Buco temporale fra due fix GPS oltre il quale il segmento non entra
  /// nella distanza (ms; speculare a kMaxTrackGapMs Dart).
  public static let maxTrackGapMs = 30_000
  /// Accuratezza orizzontale oltre cui il fix e ignorato (m; speculare a
  /// kMaxGpsAccuracyM Dart, filtro di cleanTrack).
  public static let maxGpsAccuracyM = 20.0
  /// Velocita oltre cui il fix e considerato spurio (m/s; speculare a
  /// kMaxPlausibleSpeedMs Dart).
  public static let maxPlausibleSpeedMs = 40.0
```

`ios/KiteWatchCore/Sources/KiteWatchCore/DistanceAccumulator.swift` (nuovo):

```swift
import Foundation

/// Distanza percorsa nella sessione: somma degli archi haversine fra fix GPS
/// consecutivi e utilizzabili, esattamente come `lib/metrics/track_distance.dart`
/// lato iPhone (N165). Prima il recorder accumulava `speedMs * dt`, che su un
/// dropout GPS di 90 s a 8 m/s aggiungeva 720 m mai percorsi e faceva divergere
/// il numero del polso da quello che l'app ricalcola dalla traccia.
///
/// Regola (identica sui due lati, soglie in `WatchThresholds` / `thresholds.dart`,
/// uguaglianza verificata da `test/metrics/track_distance_test.dart`):
/// 1. un fix con accuratezza nota peggiore di `maxGpsAccuracyM`, o con velocita
///    fuori dal dominio fisico, e ignorato — non e un capo di segmento e non
///    spezza la catena (e cio che fa `cleanTrack` prima di `computeSpeedStats`);
/// 2. il segmento fra l'ultimo fix buono e quello corrente conta solo se il
///    tempo avanza e il buco resta entro `maxTrackGapMs`.
public struct DistanceAccumulator {
  public private(set) var totalM: Double = 0

  private var lastTMs: Int?
  private var lastLat: Double = 0
  private var lastLon: Double = 0

  public init() {}

  /// Stesso predicato del filtro punto-punto di `cleanTrack`.
  public static func usable(speedMs: Double, accuracyM: Double?) -> Bool {
    if let acc = accuracyM, acc > WatchThresholds.maxGpsAccuracyM { return false }
    return speedMs >= 0 && speedMs <= WatchThresholds.maxPlausibleSpeedMs
  }

  @discardableResult
  public mutating func add(tMs: Int, lat: Double, lon: Double,
                           speedMs: Double, accuracyM: Double?) -> Double {
    guard Self.usable(speedMs: speedMs, accuracyM: accuracyM) else { return totalM }
    if let prevTMs = lastTMs {
      let dtMs = tMs - prevTMs
      if dtMs > 0 && dtMs <= WatchThresholds.maxTrackGapMs {
        totalM += Geo.haversineM(lastLat, lastLon, lat, lon)
      }
    }
    // L'ancora avanza anche quando il segmento non conta (buco, campione
    // arretrato): il fix e comunque la posizione nota piu recente, come lo e
    // `last` nel ciclo di `trackDistanceM`.
    lastTMs = tMs; lastLat = lat; lastLon = lon
    return totalM
  }

  @discardableResult
  public mutating func add(_ sample: LocationSample) -> Double {
    add(tMs: sample.tMs, lat: sample.lat, lon: sample.lon,
        speedMs: sample.speedMs, accuracyM: sample.accuracyM)
  }

  public mutating func reset() {
    totalM = 0; lastTMs = nil; lastLat = 0; lastLon = 0
  }

  /// Ricostruisce lo stato da una traccia gia acquisita (recovery post-crash:
  /// `SessionRecorder.resume`), lasciando l'accumulatore pronto a proseguire.
  public mutating func rebuild(from track: [TrackPoint]) {
    reset()
    for p in track {
      add(tMs: p.tMs, lat: p.lat, lon: p.lon, speedMs: p.speedMs, accuracyM: p.accuracyM)
    }
  }

  /// Distanza di una traccia completa (riassunto di fine sessione).
  public static func totalM(track: [TrackPoint]) -> Double {
    var a = DistanceAccumulator()
    a.rebuild(from: track)
    return a.totalM
  }
}
```

`ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift`:

```swift
// righe 76-77: le due stored property della distanza diventano una sola
  private var distance = DistanceAccumulator()

// in start(), righe 105-106 (`distanceM = 0` / `lastLocationTMs = nil`):
    distance.reset()

// handle(_ sample: LocationSample): il blocco righe 170-179 (commento
// "Distanza: accumulo speedMs * dt..." + if let prev + lastLocationTMs)
// si riduce a una riga, subito dopo store.append(.track(point)):
    distance.add(sample)

// emitLive(nowTMs:) (E3.7): la riga `distanceM: distanceM,` diventa
      distanceM: distance.totalM,

// resume(draft:events:recovered:) (E3.2): la riga
// `distanceM = 0; lastLocationTMs = nil` diventa
    distance.reset()
// e nel replay degli eventi il caso .track
//   `trackPoints.append(p); updateLastTMs(p.tMs); lastLocationTMs = p.tMs`
// diventa
      case .track(let p):
        trackPoints.append(p); updateLastTMs(p.tMs)
        distance.add(tMs: p.tMs, lat: p.lat, lon: p.lon,
                     speedMs: p.speedMs, accuracyM: p.accuracyM)
```

`ios/KiteWatch/Views/SummaryView.swift` — sostituire il commento di intestazione (righe 4-12) e `distanceText` (righe 61-63):

```swift
/// Schermata di fine sessione: durata, distanza, numero salti, salto max
/// (contratto Task 7).
///
/// La distanza NON viene letta dal contatore live: e ricalcolata qui dai
/// `track` del payload con `DistanceAccumulator.totalM(track:)`, la stessa
/// funzione pura che alimenta il contatore durante la sessione e la stessa
/// regola di `lib/metrics/track_distance.dart` sull'iPhone (N165). Cosi il
/// riassunto e corretto anche quando la sessione arriva da una recovery
/// post-crash (`resume`), dove il contatore live non ha mai girato, e la
/// cifra combacia con quella che l'app mostrera sulla stessa sessione.
```

```swift
  private var distanceText: String {
    String(format: "%.2f km", DistanceAccumulator.totalM(track: payload.track) / 1000)
  }
```

- [ ] **Step 4: Esegui e verifica che passi**

```
cd ios/KiteWatchCore && swift test
```
→ `Executed N tests, with 0 failures`, con `DistanceAccumulatorTests` (13 test, compreso `testMatchesDartEngineOnTrackWithDropout`) e `SessionRecorderTests` verdi.

```
flutter test test/metrics/ test/fixtures/
flutter analyze
```
→ `All tests passed!` (compresi `track_distance_test.dart` con la parita delle soglie e i test esistenti di `metrics_engine_test.dart` / `error_detector_test.dart`, che leggono la distanza attraverso `computeSpeedStats`) e `No issues found!`.

```
flutter test
```
→ suite completa verde: nessun'altra schermata legge `SpeedStats.distanceM` con un valore atteso hardcoded (`grep -rn "distanceM" test/` per conferma prima del commit).

- [ ] **Step 5: Commit**

```
git add ios/KiteWatchCore/Sources/KiteWatchCore/DistanceAccumulator.swift \
        ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift \
        ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift \
        ios/KiteWatchCore/Tests/KiteWatchCoreTests/DistanceAccumulatorTests.swift \
        ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecorderTests.swift \
        ios/KiteWatch/Views/SummaryView.swift \
        lib/metrics/track_distance.dart lib/metrics/speed_stats.dart \
        lib/metrics/thresholds.dart \
        test/metrics/track_distance_test.dart test/metrics/speed_stats_test.dart \
        test/fixtures/cross/gps_dropout_track.json
git commit -m "fix(watch): distanza come somma di archi haversine, segmenti oltre il gap GPS scartati

Il recorder accumulava speedMs*dt senza limite su dt: un dropout di 90 s a
8 m/s aggiungeva 720 m fantasma alla schermata live e al riassunto, e il
watch mostrava una distanza diversa da quella che l'iPhone ricalcola dalla
traccia. Ora entrambi i lati sommano archi haversine fra fix consecutivi
utilizzabili e scartano i segmenti che scavalcano un buco piu lungo di
kMaxTrackGapMs (30 s), soglia dichiarata sui due lati e verificata uguale da
un test. Il riassunto ricalcola dal payload invece di fidarsi del contatore
live, cosi e corretto anche dopo una recovery post-crash. Fixture condivisa
test/fixtures/cross/gps_dropout_track.json letta da flutter test e swift test.

Chiude: N165

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```
