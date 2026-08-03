# Fase 1b — Watch app SwiftUI (sensori, salti on-device, sync con ack) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** App Apple Watch nativa: registra sessioni (GPS 1Hz, IMU 50Hz, barometro), rileva salti in tempo reale, persiste crash-safe, trasferisce all'iPhone il payload schema v1 con ack-after-persist.

**Architecture:** Logica pura in un package SwiftPM locale `ios/KiteWatchCore` (testato con `swift test` su macOS, niente simulatore). App target `KiteWatch` (SwiftUI) con provider protocol-based per sensori/HealthKit/WatchConnectivity, così il recorder si testa con fake. Lato iOS: `AppDelegate` inoltra il payload al canale `kite/watch_sync` e invia l'ack al watch SOLO dopo che Dart ha persistito. Vincoli da `docs/notes/fase1b-vincoli-da-review.md`.

**Tech Stack:** Swift 5 / SwiftUI / HealthKit / CoreLocation / CoreMotion / WatchConnectivity; ruby xcodeproj 1.27 (script già verificato); Flutter lato iOS invariato salvo `lib/platform/watch_sync.dart` e wiring in `main.dart`.

## Global Constraints

- Spec: `docs/superpowers/specs/2026-08-03-kite-app-design.md` §4.1; vincoli review: `docs/notes/fase1b-vincoli-da-review.md` (ACK = persistito, catch TypeError/FormatException lato Dart, lifecycle handler).
- **Comandi verificati nello spike** (usarli tali e quali):
  - test package: `swift test` eseguito in `ios/KiteWatchCore`
  - build watch: `xcodebuild -project ios/Runner.xcodeproj -scheme KiteWatch -destination 'generic/platform=watchOS Simulator' build CODE_SIGNING_ALLOWED=NO`
  - `tool/add_watch_target.rb` è GIÀ VERIFICATO (target+package+scheme): eseguirlo, non riscriverlo.
- Payload schema v1: chiavi JSON identiche a `lib/domain/*.dart` (camelCase: `tMs`, `speedMs`, `vertPeakG`, `jumpsOnDevice`, ...); `startedAt` ISO-8601 UTC con millisecondi e suffisso `Z` (es. `2026-08-01T10:30:00.000Z`); `schemaVersion` = 1.
- Soglie watch in `WatchThresholds.swift` (package), documentate come `lib/metrics/thresholds.dart` — mai numeri magici nei moduli.
- Fine di ogni task: `swift test` verde (package), build scheme verde (dal task 1 in poi), `flutter test` verde (invariato fino al task 9, poi con i nuovi test).
- Commit con trailer `Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>`.
- **Deviazione dichiarata dal no-placeholder**: i task 6-9 toccano API di sistema (HealthKit/CoreMotion/WatchConnectivity/Flutter iOS embedding) soggette a drift su watchOS 26/Xcode 26 — per quei task il piano fissa protocolli esatti, contratti di comportamento e requisiti di test puntuali (le asserzioni da coprire), lasciando all'implementer la stesura del codice e la verifica delle API correnti sulla documentazione (context7/Apple docs); la review di task fa da rete. I task 1-5 restano a codice completo.
- Field test su device reale (Watch Ultra dell'utente) = checkpoint utente a fine piano, fuori automazione.

---

### Task 1: Scaffold target watch + package KiteWatchCore

**Files:**
- Esiste già: `tool/add_watch_target.rb` (verificato)
- Create: `ios/KiteWatch/KiteWatchApp.swift`, `ios/KiteWatchCore/Package.swift`, `ios/KiteWatchCore/Sources/KiteWatchCore/KiteWatchCore.swift`, `ios/KiteWatchCore/Tests/KiteWatchCoreTests/SmokeTests.swift`
- Modify: `ios/Runner.xcodeproj` (via script), scheme condiviso generato

**Interfaces:**
- Produces: target `KiteWatch` compilabile con dipendenza dal package; `swift test` funzionante; base per tutti i task successivi.

- [ ] **Step 1: Sorgenti minimi**

`ios/KiteWatchCore/Package.swift`:

```swift
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "KiteWatchCore",
    platforms: [.watchOS(.v10), .macOS(.v13), .iOS(.v16)],
    products: [.library(name: "KiteWatchCore", targets: ["KiteWatchCore"])],
    targets: [
        .target(name: "KiteWatchCore"),
        .testTarget(name: "KiteWatchCoreTests", dependencies: ["KiteWatchCore"]),
    ]
)
```

`ios/KiteWatchCore/Sources/KiteWatchCore/KiteWatchCore.swift`:

```swift
public enum KiteWatchCore {
  public static let schemaVersion = 1
}
```

`ios/KiteWatchCore/Tests/KiteWatchCoreTests/SmokeTests.swift`:

```swift
import XCTest
@testable import KiteWatchCore

final class SmokeTests: XCTestCase {
  func testSchemaVersion() { XCTAssertEqual(KiteWatchCore.schemaVersion, 1) }
}
```

`ios/KiteWatch/KiteWatchApp.swift`:

```swift
import SwiftUI
import KiteWatchCore

@main
struct KiteWatchApp: App {
  var body: some Scene {
    WindowGroup { Text("Kite v\(KiteWatchCore.schemaVersion)") }
  }
}
```

- [ ] **Step 2: Esegui lo script (dalla root)**

Run: `ruby tool/add_watch_target.rb`
Expected: `OK: target KiteWatch + package + scheme`

- [ ] **Step 3: Verifiche**

Run (in `ios/KiteWatchCore`): `swift test` → 1 test verde.
Run (root): `xcodebuild -project ios/Runner.xcodeproj -scheme KiteWatch -destination 'generic/platform=watchOS Simulator' build CODE_SIGNING_ALLOWED=NO` → `** BUILD SUCCEEDED **`.
Run (root): `flutter build ios --simulator --no-codesign -d <ID-simulatore-iPhone>` → build Runner verde con embed watch. Con una companion watch Flutter ESIGE `-d`: ricavare l'ID con `flutter devices` (riga "iPhone ... (simulator)"). Se fallisce SOLO per l'embed watch, riportare BLOCKED con l'errore.
Run: `flutter test` → 52/52 verdi (invariati).

- [ ] **Step 4: Commit**

```bash
git add tool ios/KiteWatch ios/KiteWatchCore ios/Runner.xcodeproj
git commit -m "feat(watch): target KiteWatch con package KiteWatchCore

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 2: Modelli payload Swift (schema v1) + golden test

**Files:**
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/Payload.swift`
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/PayloadTests.swift`

**Interfaces:**
- Produces: `Sport`, `TrackPoint`, `ImuWindow`, `Jump`, `SessionSummary`, `WatchPayload` (tutti `Codable`+`Equatable`, campi identici ai modelli Dart), `WatchPayload.jsonData()`, `Iso8601Millis.format(_:)`.

- [ ] **Step 1: Test**

`PayloadTests.swift`:

```swift
import XCTest
@testable import KiteWatchCore

final class PayloadTests: XCTestCase {
  func makePayload() -> WatchPayload {
    WatchPayload(
      summary: SessionSummary(id: "abc-123", sport: .kite,
                              startedAt: "2026-08-01T10:30:00.000Z", durationS: 3600),
      track: [TrackPoint(tMs: 0, lat: 43.0, lon: 10.0, speedMs: 8.5, accuracyM: 5.0, baroAltM: 0.0),
              TrackPoint(tMs: 1000, lat: 43.0001, lon: 10.0, speedMs: 9.0)],
      imu: [ImuWindow(tMs: 0, vertPeakG: 1.1, vertRmsG: 0.3, baroAltM: 0.0)],
      jumpsOnDevice: [Jump(tTakeoffMs: 500, airtimeMs: 800, heightM: 2.5, landingPeakG: 3.2)])
  }

  func testGoldenKeysMatchDartSchema() throws {
    let data = try makePayload().jsonData()
    let obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    XCTAssertEqual(obj["schemaVersion"] as? Int, 1)
    let summary = obj["summary"] as! [String: Any]
    XCTAssertEqual(summary["id"] as? String, "abc-123")
    XCTAssertEqual(summary["sport"] as? String, "kite")
    XCTAssertEqual(summary["startedAt"] as? String, "2026-08-01T10:30:00.000Z")
    XCTAssertEqual(summary["durationS"] as? Int, 3600)
    let track = obj["track"] as! [[String: Any]]
    XCTAssertEqual(track.count, 2)
    XCTAssertEqual(track[0]["tMs"] as? Int, 0)
    XCTAssertEqual(track[0]["speedMs"] as? Double, 8.5)
    XCTAssertEqual(track[0]["accuracyM"] as? Double, 5.0)
    let imu = obj["imu"] as! [[String: Any]]
    XCTAssertEqual(imu[0]["vertPeakG"] as? Double, 1.1)
    XCTAssertEqual(imu[0]["vertRmsG"] as? Double, 0.3)
    let jumps = obj["jumpsOnDevice"] as! [[String: Any]]
    XCTAssertEqual(jumps[0]["tTakeoffMs"] as? Int, 500)
    XCTAssertEqual(jumps[0]["airtimeMs"] as? Int, 800)
    XCTAssertEqual(jumps[0]["landingPeakG"] as? Double, 3.2)
  }

  func testRoundTrip() throws {
    let p = makePayload()
    let back = try JSONDecoder().decode(WatchPayload.self, from: p.jsonData())
    XCTAssertEqual(back, p)
  }

  func testIso8601MillisFormat() {
    let date = Date(timeIntervalSince1970: 1_785_580_200) // 2026-08-01T10:30:00Z
    XCTAssertEqual(Iso8601Millis.format(date), "2026-08-01T10:30:00.000Z")
  }

  func testWingSportName() throws {
    let data = try JSONEncoder().encode(Sport.wing)
    XCTAssertEqual(String(data: data, encoding: .utf8), "\"wing\"")
  }
}
```

Nota: se il timestamp del test `testIso8601MillisFormat` non corrisponde a quella data, correggere l'epoch nel test (calcolarlo, non cambiare il formato atteso).

- [ ] **Step 2: Verifica fallimento** — `swift test` in `ios/KiteWatchCore` → FAIL (tipi mancanti)

- [ ] **Step 3: Implementazione**

`Payload.swift`:

```swift
import Foundation

public enum Sport: String, Codable, Equatable {
  case kite, wing
}

public struct TrackPoint: Codable, Equatable {
  public let tMs: Int
  public let lat: Double
  public let lon: Double
  public let speedMs: Double
  public let accuracyM: Double?
  public let baroAltM: Double?

  public init(tMs: Int, lat: Double, lon: Double, speedMs: Double,
              accuracyM: Double? = nil, baroAltM: Double? = nil) {
    self.tMs = tMs; self.lat = lat; self.lon = lon
    self.speedMs = speedMs; self.accuracyM = accuracyM; self.baroAltM = baroAltM
  }
}

public struct ImuWindow: Codable, Equatable {
  public let tMs: Int
  public let vertPeakG: Double
  public let vertRmsG: Double
  public let baroAltM: Double

  public init(tMs: Int, vertPeakG: Double, vertRmsG: Double, baroAltM: Double) {
    self.tMs = tMs; self.vertPeakG = vertPeakG
    self.vertRmsG = vertRmsG; self.baroAltM = baroAltM
  }
}

public struct Jump: Codable, Equatable {
  public let tTakeoffMs: Int
  public let airtimeMs: Int
  public let heightM: Double
  public let landingPeakG: Double

  public init(tTakeoffMs: Int, airtimeMs: Int, heightM: Double, landingPeakG: Double) {
    self.tTakeoffMs = tTakeoffMs; self.airtimeMs = airtimeMs
    self.heightM = heightM; self.landingPeakG = landingPeakG
  }
}

public struct SessionSummary: Codable, Equatable {
  public let id: String
  public let sport: Sport
  /// ISO-8601 UTC con millisecondi e suffisso Z: deve combaciare con
  /// DateTime.parse/toIso8601String lato Dart.
  public let startedAt: String
  public let durationS: Int

  public init(id: String, sport: Sport, startedAt: String, durationS: Int) {
    self.id = id; self.sport = sport
    self.startedAt = startedAt; self.durationS = durationS
  }
}

public struct WatchPayload: Codable, Equatable {
  public static let supportedSchemaVersion = 1

  public let schemaVersion: Int
  public let summary: SessionSummary
  public let track: [TrackPoint]
  public let imu: [ImuWindow]
  public let jumpsOnDevice: [Jump]

  public init(summary: SessionSummary, track: [TrackPoint],
              imu: [ImuWindow], jumpsOnDevice: [Jump]) {
    self.schemaVersion = Self.supportedSchemaVersion
    self.summary = summary; self.track = track
    self.imu = imu; self.jumpsOnDevice = jumpsOnDevice
  }

  public func jsonData() throws -> Data {
    let enc = JSONEncoder()
    enc.outputFormatting = [.sortedKeys]
    return try enc.encode(self)
  }
}

public enum Iso8601Millis {
  public static func format(_ date: Date) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    f.timeZone = TimeZone(identifier: "UTC")
    return f.string(from: date)
  }
}
```

- [ ] **Step 4: Verifica** — `swift test` verde; build scheme verde.

- [ ] **Step 5: Commit** — `feat(watch): modelli payload schema v1` + trailer.

---

### Task 3: ImuAggregator (50Hz → finestre 1s)

**Files:**
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/ImuAggregator.swift`
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/ImuAggregatorTests.swift`

**Interfaces:**
- Produces: `struct ImuAggregator { mutating func add(vertG: Double, altM: Double, tMs: Int) -> ImuWindow?; mutating func flush() -> ImuWindow? }`
- Semantica (documentarla nel codice): `vertG` = accelerazione verticale TOTALE in g (≈1.0 da fermo). `vertPeakG` = max |vertG| nella finestra. `vertRmsG` = deviazione standard di vertG nella finestra (RMS degli scarti dalla media: da fermo ≈0, chop ≈0.3, freefall/foil liscio ≈0). `baroAltM` = ultima quota della finestra. Finestra = secondo intero `tMs/1000`; `add` ritorna la finestra COMPLETATA quando arriva il primo campione del secondo successivo; `flush()` ritorna l'eventuale parziale.

- [ ] **Step 1: Test**

```swift
import XCTest
@testable import KiteWatchCore

final class ImuAggregatorTests: XCTestCase {
  func testWindowAggregation() {
    var agg = ImuAggregator()
    var out: [ImuWindow] = []
    // secondo 0: 50 campioni costanti a 1.0g tranne uno spike a 4.5, alt 0
    for i in 0..<50 {
      let v = i == 25 ? 4.5 : 1.0
      if let w = agg.add(vertG: v, altM: 0.0, tMs: i * 20) { out.append(w) }
    }
    // primo campione del secondo 1 chiude la finestra 0
    if let w = agg.add(vertG: 1.0, altM: 2.5, tMs: 1000) { out.append(w) }
    XCTAssertEqual(out.count, 1)
    XCTAssertEqual(out[0].tMs, 0)
    XCTAssertEqual(out[0].vertPeakG, 4.5, accuracy: 0.001)
    XCTAssertGreaterThan(out[0].vertRmsG, 0.1) // lo spike alza la deviazione
    XCTAssertEqual(out[0].baroAltM, 0.0, accuracy: 0.001)
  }

  func testSteadySignalHasNearZeroRms() {
    var agg = ImuAggregator()
    for i in 0..<50 { _ = agg.add(vertG: 1.0, altM: 0.6, tMs: i * 20) }
    let w = agg.flush()
    XCTAssertNotNil(w)
    XCTAssertEqual(w!.vertRmsG, 0.0, accuracy: 0.0001)
    XCTAssertEqual(w!.vertPeakG, 1.0, accuracy: 0.0001)
    XCTAssertEqual(w!.baroAltM, 0.6, accuracy: 0.0001)
  }

  func testFlushEmptyReturnsNil() {
    var agg = ImuAggregator()
    XCTAssertNil(agg.flush())
  }

  func testChopRms() {
    var agg = ImuAggregator()
    // oscillazione ±0.3 attorno a 1g → std ≈ 0.3
    for i in 0..<50 { _ = agg.add(vertG: 1.0 + (i % 2 == 0 ? 0.3 : -0.3), altM: 0, tMs: i * 20) }
    let w = agg.flush()!
    XCTAssertEqual(w.vertRmsG, 0.3, accuracy: 0.01)
  }
}
```

- [ ] **Step 2: FAIL** — `swift test`

- [ ] **Step 3: Implementazione**

```swift
import Foundation

/// Aggrega campioni IMU 50Hz in finestre da 1 secondo (schema ImuWindow v1).
/// vertG è l'accelerazione verticale totale in g (≈1.0 da fermo).
/// vertRmsG = deviazione standard nella finestra (vibrazione, non offset da 1g).
public struct ImuAggregator {
  private var second: Int = -1
  private var peak = 0.0
  private var sum = 0.0
  private var sumSq = 0.0
  private var count = 0
  private var lastAlt = 0.0

  public init() {}

  public mutating func add(vertG: Double, altM: Double, tMs: Int) -> ImuWindow? {
    let s = tMs / 1000
    var completed: ImuWindow?
    if s != second, count > 0 {
      completed = makeWindow()
      reset()
    }
    second = s
    peak = max(peak, abs(vertG))
    sum += vertG
    sumSq += vertG * vertG
    count += 1
    lastAlt = altM
    return completed
  }

  public mutating func flush() -> ImuWindow? {
    guard count > 0 else { return nil }
    let w = makeWindow()
    reset()
    return w
  }

  private func makeWindow() -> ImuWindow {
    let mean = sum / Double(count)
    let variance = max(0, sumSq / Double(count) - mean * mean)
    return ImuWindow(tMs: second * 1000, vertPeakG: peak,
                     vertRmsG: variance.squareRoot(), baroAltM: lastAlt)
  }

  private mutating func reset() {
    peak = 0; sum = 0; sumSq = 0; count = 0
  }
}
```

- [ ] **Step 4: Verifica** — `swift test` verde; build scheme verde.
- [ ] **Step 5: Commit** — `feat(watch): aggregatore IMU a finestre 1s` + trailer.

---

### Task 4: JumpDetector on-device (feedback <1s)

**Files:**
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/WatchThresholds.swift`, `ios/KiteWatchCore/Sources/KiteWatchCore/JumpDetector.swift`
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/JumpDetectorTests.swift`

**Interfaces:**
- Produces: `enum WatchThresholds` (soglie documentate, speculari a thresholds.dart dove esistono) e `struct JumpDetector { mutating func add(vertG: Double, altM: Double, tMs: Int) -> Jump? }` — emette il `Jump` al campione di atterraggio.

- [ ] **Step 1: Test**

```swift
import XCTest
@testable import KiteWatchCore

final class JumpDetectorTests: XCTestCase {
  /// Stream 50Hz: crociera → spike stacco → freefall con bump baro → atterraggio.
  func feed(_ d: inout JumpDetector, airtimeMs: Int, peakLanding: Double,
            baroBump: Double = 3.0) -> [Jump] {
    var jumps: [Jump] = []
    var t = 0
    func step(_ v: Double, _ alt: Double) {
      if let j = d.add(vertG: v, altM: alt, tMs: t) { jumps.append(j) }
      t += 20
    }
    for _ in 0..<100 { step(1.0, 0) }            // crociera 2s
    step(4.5, 0)                                  // stacco
    let airborneSamples = airtimeMs / 20
    for i in 0..<airborneSamples {                // freefall con parabola baro
      let frac = Double(i) / Double(max(1, airborneSamples - 1))
      let alt = baroBump * (1 - (2 * frac - 1) * (2 * frac - 1))
      step(0.1, alt)
    }
    step(peakLanding, 0)                          // atterraggio
    for _ in 0..<50 { step(1.0, 0) }              // crociera dopo
    return jumps
  }

  func testDetectsJumpWithBaroHeight() {
    var d = JumpDetector()
    let jumps = feed(&d, airtimeMs: 800, peakLanding: 3.5)
    XCTAssertEqual(jumps.count, 1)
    let j = jumps[0]
    XCTAssertEqual(Double(j.airtimeMs), 820, accuracy: 60) // stacco+freefall
    XCTAssertEqual(j.heightM, 3.0, accuracy: 0.2)
    XCTAssertEqual(j.landingPeakG, 3.5, accuracy: 0.001)
  }

  func testShortAirtimeRejected() {
    var d = JumpDetector()
    let jumps = feed(&d, airtimeMs: 200, peakLanding: 3.0)
    XCTAssertTrue(jumps.isEmpty)
  }

  func testSpikeWithoutFreefallRejected() {
    var d = JumpDetector()
    var jumps: [Jump] = []
    var t = 0
    for i in 0..<300 {
      let v = i == 150 ? 4.0 : 1.0 // spike isolato, mai freefall
      if let j = d.add(vertG: v, altM: 0, tMs: t) { jumps.append(j) }
      t += 20
    }
    XCTAssertTrue(jumps.isEmpty)
  }

  func testTwoJumpsDetectedSeparately() {
    var d = JumpDetector()
    let first = feed(&d, airtimeMs: 600, peakLanding: 3.0)
    let second = feed(&d, airtimeMs: 900, peakLanding: 4.8)
    XCTAssertEqual(first.count, 1)
    XCTAssertEqual(second.count, 1)
    XCTAssertEqual(second[0].landingPeakG, 4.8, accuracy: 0.001)
  }
}
```

- [ ] **Step 2: FAIL** — `swift test`

- [ ] **Step 3: Implementazione**

`WatchThresholds.swift`:

```swift
/// Soglie on-device. Dove esiste l'equivalente, il valore è speculare a
/// lib/metrics/thresholds.dart — mantenerli allineati in fase di calibrazione.
public enum WatchThresholds {
  /// Picco g totale che candida uno stacco (Dart: analogo a kJumpTakeoffPeakG concettuale).
  public static let jumpTakeoffPeakG = 2.5
  /// Sotto questo g totale il rider è in caduta libera (unità g; range 0.3-0.8).
  public static let jumpFreefallMaxG = 0.6
  /// Entro quanto dallo spike deve comparire il freefall (ms; range 200-800).
  public static let jumpFreefallWindowMs = 500
  /// Airtime minimo valido (ms; speculare a kJumpMinAirtimeMs Dart).
  public static let jumpMinAirtimeMs = 300
  /// Airtime oltre cui il candidato è scartato come falso (ms; range 3000-8000).
  public static let jumpMaxAirtimeMs = 5000
  /// Picco g totale che chiude il salto come atterraggio (unità g; range 1.5-3).
  public static let jumpLandingMinPeakG = 2.0
}
```

`JumpDetector.swift`:

```swift
import Foundation

/// Rilevatore salti in tempo reale su stream 50Hz (vertG totale + quota baro).
/// Macchina a stati: riding → takeoff (spike) → airborne (freefall) → Jump all'atterraggio.
public struct JumpDetector {
  private enum State {
    case riding
    case takeoff(tMs: Int, baseAlt: Double)
    case airborne(tMs: Int, baseAlt: Double, maxAlt: Double)
  }

  private var state: State = .riding

  public init() {}

  public mutating func add(vertG: Double, altM: Double, tMs: Int) -> Jump? {
    switch state {
    case .riding:
      if vertG >= WatchThresholds.jumpTakeoffPeakG {
        state = .takeoff(tMs: tMs, baseAlt: altM)
      }
      return nil

    case .takeoff(let t0, let baseAlt):
      if tMs - t0 > WatchThresholds.jumpFreefallWindowMs {
        state = .riding // spike senza freefall in finestra: non era uno stacco
      } else if vertG <= WatchThresholds.jumpFreefallMaxG {
        state = .airborne(tMs: t0, baseAlt: baseAlt, maxAlt: altM)
      }
      return nil

    case .airborne(let t0, let baseAlt, let maxAlt):
      let newMax = max(maxAlt, altM)
      let airtime = tMs - t0
      if airtime > WatchThresholds.jumpMaxAirtimeMs {
        state = .riding
        return nil
      }
      if vertG >= WatchThresholds.jumpLandingMinPeakG {
        state = .riding
        guard airtime >= WatchThresholds.jumpMinAirtimeMs else { return nil }
        return Jump(tTakeoffMs: t0, airtimeMs: airtime,
                    heightM: max(0, newMax - baseAlt), landingPeakG: vertG)
      }
      state = .airborne(tMs: t0, baseAlt: baseAlt, maxAlt: newMax)
      return nil
    }
  }
}
```

- [ ] **Step 4: Verifica** — `swift test` verde; build scheme verde. Se un'asserzione numerica fallisce di poco, ricontrollare la macchina a stati (es. quando parte l'airtime) prima di toccare le tolleranze: l'airtime parte dallo spike di stacco.
- [ ] **Step 5: Commit** — `feat(watch): rilevamento salti on-device` + trailer.

---

### Task 5: CrashSafeStore (JSONL, flush 5s, recovery)

**Files:**
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/CrashSafeStore.swift`
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/CrashSafeStoreTests.swift`

**Interfaces:**
- Produces:
  - `enum StoreEvent: Codable, Equatable { case started(SessionSummaryDraft); case track(TrackPoint); case imu(ImuWindow); case jump(Jump) }` con `struct SessionSummaryDraft: Codable, Equatable { let id: String; let sport: Sport; let startedAt: String }`
  - `final class CrashSafeStore { init(fileURL: URL); func append(_ e: StoreEvent); func flush() throws; static func recover(fileURL: URL) -> [StoreEvent]; func clear() throws }`
- Semantica: append accumula in memoria; `flush()` scrive in append JSONL (una riga JSON per evento) e svuota il buffer; `recover` legge il file riga per riga ignorando righe corrotte (ultima riga troncata da crash); `clear` cancella il file. Il chiamante (recorder, Task 6) invoca `flush()` ogni 5s.

- [ ] **Step 1: Test**

```swift
import XCTest
@testable import KiteWatchCore

final class CrashSafeStoreTests: XCTestCase {
  func tempFile() -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString).appendingPathExtension("jsonl")
  }

  func testFlushAndRecover() throws {
    let url = tempFile()
    let store = CrashSafeStore(fileURL: url)
    let draft = SessionSummaryDraft(id: "s1", sport: .wing, startedAt: "2026-08-02T15:00:00.000Z")
    store.append(.started(draft))
    store.append(.track(TrackPoint(tMs: 0, lat: 43, lon: 10, speedMs: 5)))
    store.append(.jump(Jump(tTakeoffMs: 100, airtimeMs: 700, heightM: 2.1, landingPeakG: 3.0)))
    try store.flush()

    let recovered = CrashSafeStore.recover(fileURL: url)
    XCTAssertEqual(recovered.count, 3)
    XCTAssertEqual(recovered[0], .started(draft))
    if case .jump(let j) = recovered[2] { XCTAssertEqual(j.heightM, 2.1, accuracy: 0.001) }
    else { XCTFail("terzo evento non è un jump") }
  }

  func testRecoverSkipsCorruptedLastLine() throws {
    let url = tempFile()
    let store = CrashSafeStore(fileURL: url)
    store.append(.track(TrackPoint(tMs: 0, lat: 43, lon: 10, speedMs: 5)))
    try store.flush()
    let handle = try FileHandle(forWritingTo: url)
    handle.seekToEndOfFile()
    handle.write("{\"troncat".data(using: .utf8)!) // riga corrotta senza newline
    try handle.close()

    let recovered = CrashSafeStore.recover(fileURL: url)
    XCTAssertEqual(recovered.count, 1)
  }

  func testUnflushedEventsAreLostButFlushedSurvive() throws {
    let url = tempFile()
    let store = CrashSafeStore(fileURL: url)
    store.append(.track(TrackPoint(tMs: 0, lat: 43, lon: 10, speedMs: 5)))
    try store.flush()
    store.append(.track(TrackPoint(tMs: 1000, lat: 43, lon: 10, speedMs: 6))) // mai flushato
    XCTAssertEqual(CrashSafeStore.recover(fileURL: url).count, 1)
  }

  func testClearRemovesFile() throws {
    let url = tempFile()
    let store = CrashSafeStore(fileURL: url)
    store.append(.track(TrackPoint(tMs: 0, lat: 43, lon: 10, speedMs: 5)))
    try store.flush()
    try store.clear()
    XCTAssertTrue(CrashSafeStore.recover(fileURL: url).isEmpty)
  }

  func testRecoverMissingFileReturnsEmpty() {
    XCTAssertTrue(CrashSafeStore.recover(fileURL: tempFile()).isEmpty)
  }
}
```

- [ ] **Step 2: FAIL** — `swift test`

- [ ] **Step 3: Implementazione**

```swift
import Foundation

public struct SessionSummaryDraft: Codable, Equatable {
  public let id: String
  public let sport: Sport
  public let startedAt: String
  public init(id: String, sport: Sport, startedAt: String) {
    self.id = id; self.sport = sport; self.startedAt = startedAt
  }
}

public enum StoreEvent: Codable, Equatable {
  case started(SessionSummaryDraft)
  case track(TrackPoint)
  case imu(ImuWindow)
  case jump(Jump)
}

/// Persistenza crash-safe append-only in JSONL. Il chiamante decide la cadenza
/// di flush (5s da spec §4.1); recover ignora l'eventuale ultima riga troncata.
public final class CrashSafeStore {
  private let fileURL: URL
  private var buffer: [StoreEvent] = []
  private let encoder = JSONEncoder()

  public init(fileURL: URL) {
    self.fileURL = fileURL
  }

  public func append(_ e: StoreEvent) {
    buffer.append(e)
  }

  public func flush() throws {
    guard !buffer.isEmpty else { return }
    var data = Data()
    for e in buffer {
      data.append(try encoder.encode(e))
      data.append(0x0A)
    }
    if FileManager.default.fileExists(atPath: fileURL.path) {
      let h = try FileHandle(forWritingTo: fileURL)
      defer { try? h.close() }
      h.seekToEndOfFile()
      h.write(data)
    } else {
      try data.write(to: fileURL, options: .atomic)
    }
    buffer.removeAll()
  }

  public static func recover(fileURL: URL) -> [StoreEvent] {
    guard let data = try? Data(contentsOf: fileURL) else { return [] }
    let decoder = JSONDecoder()
    return data.split(separator: 0x0A).compactMap {
      try? decoder.decode(StoreEvent.self, from: $0)
    }
  }

  public func clear() throws {
    buffer.removeAll()
    if FileManager.default.fileExists(atPath: fileURL.path) {
      try FileManager.default.removeItem(at: fileURL)
    }
  }
}
```

- [ ] **Step 4: Verifica** — `swift test` verde; build scheme verde.
- [ ] **Step 5: Commit** — `feat(watch): store crash-safe JSONL` + trailer.

---

### Task 6: SessionRecorder (composizione protocol-based)

**Files:**
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift`
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/SessionRecorderTests.swift`
- Create (app target, implementazioni reali sottili): `ios/KiteWatch/Sensors/LocationProvider.swift`, `ios/KiteWatch/Sensors/MotionProvider.swift`, `ios/KiteWatch/Sensors/WorkoutController.swift`

**Interfaces (nel package, tutte da definire esattamente così):**

```swift
public struct LocationSample: Equatable {
  public let tMs: Int; public let lat: Double; public let lon: Double
  public let speedMs: Double; public let accuracyM: Double?
  public init(tMs: Int, lat: Double, lon: Double, speedMs: Double, accuracyM: Double?)
}
public struct MotionSample: Equatable {
  public let tMs: Int; public let vertG: Double; public let altM: Double
  public init(tMs: Int, vertG: Double, altM: Double)
}
public protocol LocationProviding: AnyObject { var onSample: ((LocationSample) -> Void)? { get set }; func start(); func stop() }
public protocol MotionProviding: AnyObject { var onSample: ((MotionSample) -> Void)? { get set }; func start(); func stop() }
public protocol WorkoutControlling: AnyObject { func begin(sport: Sport) throws; func end() }

public final class SessionRecorder {
  public private(set) var lastJump: Jump?
  public var onJump: ((Jump) -> Void)?          // feedback UI <1s
  public var onTick: ((_ speedMs: Double, _ distanceM: Double, _ elapsedS: Int) -> Void)?
  public init(location: LocationProviding, motion: MotionProviding,
              workout: WorkoutControlling, store: CrashSafeStore,
              now: @escaping () -> Date = Date.init)
  public func start(sport: Sport) throws
  public func stop() throws -> WatchPayload
}
```

**Comportamento richiesto (contratto per l'implementer):**
- `start`: genera id UUID, `startedAt = Iso8601Millis.format(now())`, `workout.begin`, `store.append(.started(...))`, avvia provider. I tMs dei campioni sono relativi allo start.
- Ogni `LocationSample` → `TrackPoint` (baroAltM = ultima quota nota) → store `.track` + aggiorna distanza (haversine semplificata o accumulo `speedMs*dt` — documentare la scelta) → `onTick`.
- Ogni `MotionSample` → `JumpDetector.add` (emissione → store `.jump`, `lastJump`, `onJump`) e `ImuAggregator.add` (finestra completata → store `.imu`).
- Flush dello store ogni 5s (confronta timestamp campioni, niente Timer: testabilità).
- `stop`: ferma provider, `workout.end`, `flush`, aggrega gli eventi dello store in un `WatchPayload` (durationS = ultimo tMs/1000) e lo ritorna.
- Nessun import di CoreLocation/CoreMotion/HealthKit NEL PACKAGE: solo i protocolli sopra.

**Test (da scrivere per intero, con fake in-file):** fake providers che emettono stream sintetici; asserzioni: (1) payload con summary corretto (sport, id non vuoto, startedAt dal clock iniettato); (2) track points nel payload = campioni location con baro riempito; (3) un salto sintetico (riusa la forma dello stream del Task 4) emette `onJump` e finisce in `jumpsOnDevice`; (4) le finestre imu coprono i secondi della sessione; (5) dopo un flush intermedio, `CrashSafeStore.recover` contiene gli eventi già flushati (crash-safety); (6) `durationS` coerente con l'ultimo campione.

**Implementazioni reali (app target — contratto, verifica API su doc correnti):**
- `LocationProvider`: CLLocationManager, `kCLLocationAccuracyBestForNavigation`, delegate → `LocationSample` (speed <0 → 0; accuracy negativa → nil).
- `MotionProvider`: CMMotionManager deviceMotion a 50Hz (`deviceMotionUpdateInterval = 0.02`): vertG = proiezione di (userAcceleration + gravity) sull'asse gravità, in g, con segno tale che fermo ≈ +1.0; CMAltimeter relative altitude per altM.
- `WorkoutController`: HKWorkoutSession + HKLiveWorkoutBuilder, activityType `.surfingSports` (o `.sailing` se più adatto — decidere e documentare), locationType `.outdoor`.
- Compile-only gate: build scheme verde.

- [ ] **Step 1: test del recorder (fake) → FAIL** · **Step 2: implementazione package → test verdi** · **Step 3: provider reali nel target → build scheme verde** · **Step 4: `swift test` + build + commit** — `feat(watch): session recorder con provider protocol-based` + trailer.

---

### Task 7: UI watch minima (placeholder pre-design)

**Files:**
- Create: `ios/KiteWatch/Views/StartView.swift`, `ios/KiteWatch/Views/InSessionView.swift`, `ios/KiteWatch/Views/SummaryView.swift`, `ios/KiteWatch/AppModel.swift`
- Modify: `ios/KiteWatch/KiteWatchApp.swift`

**Contratto (styling placeholder, la grafica arriverà da claude design):**
- `AppModel` (`@Observable` o `ObservableObject`): stati `idle / recording / summary(WatchPayload)`; costruisce `SessionRecorder` con i provider reali; espone `start(sport:)`, `stop()`.
- StartView: picker Kite/Wing (bottoni grandi), bottone Start. InSessionView: velocità in nodi (conversione `* 1.94384`, 1 decimale), durata mm:ss, distanza km, ultimo salto "H 2.4m · 0.8s" appena rilevato (onJump), bottone Stop grande. SummaryView: durata, distanza, n. salti, salto max; bottone "Fine".
- Tap target ≥ 44pt, testo alto contrasto (mani bagnate/sole — spec §2 UX).
- Niente logica di trasferimento qui (Task 8).

**Verifica:** build scheme verde; `swift test` invariato. Commit `feat(watch): UI minima sessione` + trailer.

---

### Task 8: TransferManager (WatchConnectivity con ack-after-persist)

**Files:**
- Create: `ios/KiteWatchCore/Sources/KiteWatchCore/TransferOutbox.swift` (logica pura testabile)
- Create: `ios/KiteWatch/Transfer/TransferManager.swift` (WCSession reale)
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/TransferOutboxTests.swift`

**Interfaces (package):**

```swift
public protocol PayloadSending: AnyObject {
  /// Invia il file payload; il completion riflette solo la CONSEGNA, non l'ack.
  func sendPayloadFile(_ url: URL, sessionId: String)
}
public final class TransferOutbox {
  public init(directory: URL, sender: PayloadSending)
  /// Scrive il payload su disco (outbox/<id>.json) e tenta l'invio.
  public func enqueue(_ payload: WatchPayload) throws
  /// Ack dall'iPhone (id sessione persistita lato Dart): elimina il file.
  public func acknowledge(sessionId: String) throws
  /// Richiamato a ogni activation/reachability: ritenta tutti i file pendenti.
  public func retryPending()
  public var pendingSessionIds: [String] { get }
}
```

**Contratto:** il file resta nell'outbox finché non arriva `acknowledge` con quell'id (vincolo review: ACK = persistito). `retryPending` re-invia ogni file presente. Nessun WatchConnectivity nel package.

**Test outbox (fake sender, da scrivere per intero):** enqueue scrive il file e invia; acknowledge rimuove SOLO l'id giusto; retryPending re-invia i pendenti; enqueue di 2 sessioni → 2 file distinti; acknowledge di id sconosciuto non lancia.

**TransferManager reale (contratto):** WCSession.default, `transferFile` con metadata `{"sessionId": id}`; riceve l'ack via `didReceiveMessage`/`didReceiveApplicationContext` con chiave `ackSessionId` → `outbox.acknowledge`; su `activationDidComplete`/`sessionReachabilityDidChange` → `outbox.retryPending`. Integrare in `AppModel.stop()`: `outbox.enqueue(payload)` dopo il summary.

**Recovery post-crash (contratto, spec §4.1 "mai una sessione persa"):** all'avvio dell'app watch (init di `AppModel`), se il file dello store contiene eventi (sessione interrotta da crash), ricostruire il `WatchPayload` parziale dagli eventi recuperati (stessa aggregazione di `SessionRecorder.stop`), fare `outbox.enqueue` e poi `store.clear()`. Coprire con un test nel package (funzione pura di ricostruzione eventi→payload, es. `PayloadAssembler.assemble(events:)` condivisa tra recorder e recovery).

**Verifica:** `swift test` verde; build scheme verde. Commit `feat(watch): outbox trasferimento con ack-after-persist` + trailer.

---

### Task 9: Bridge iOS + ack-after-persist lato Dart

**Files:**
- Modify: `ios/Runner/AppDelegate.swift`
- Modify: `lib/platform/watch_sync.dart`
- Modify: `lib/main.dart`
- Test: `test/platform/watch_sync_test.dart` (esteso)

**Dart (codice completo — sostituire `MethodChannelWatchSync` così):**

```dart
class MethodChannelWatchSync implements WatchSync {
  static const MethodChannel _channel = MethodChannel('kite/watch_sync');
  final StreamController<Map<String, dynamic>> _controller =
      StreamController.broadcast();
  final Future<String> Function(Map<String, dynamic> payload)? onPayload;

  /// [onPayload] persiste il payload e ritorna l'id sessione: la reply del
  /// canale (=ack verso il watch) parte SOLO dopo che la persistenza è
  /// completata (docs/notes/fase1b-vincoli-da-review.md, vincolo 1).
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
  }

  @override
  Stream<Map<String, dynamic>> incomingPayloads() => _controller.stream;
}
```

(aggiungere gli import necessari: `package:flutter/services.dart` già c'è, più `../domain/watch_payload.dart`; `FakeWatchSync` resta invariato.)

**Test Dart (aggiungere):** (1) handler con `onPayload` fake → la reply del canale contiene l'id ritornato e arriva DOPO il completamento del future di ingest (usare un Completer per ritardare e verificare l'ordine); (2) payload con `schemaVersion: 99` e `onPayload = repo.ingestWatchPayload` reale (db in memoria) → la reply è un errore `unsupported_schema` e il DB resta vuoto; (3) JSON malformato (`"{non-json"`) → errore `malformed_payload`. Usare `TestDefaultBinaryMessengerBinding` come nel test esistente, leggendo la reply binaria con `StandardMethodCodec().decodeEnvelope`.

**main.dart wiring (codice completo):**

```dart
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final db = KiteDb(driftDatabase(name: 'kite'));
  final repository = SessionRepository(db);
  MethodChannelWatchSync(onPayload: repository.ingestWatchPayload);
  runApp(ProviderScope(overrides: [
    sessionRepositoryProvider.overrideWithValue(repository),
  ], child: const KiteApp()));
}
```

con `sessionRepositoryProvider` (`Provider<SessionRepository>` che lancia `UnimplementedError` senza override) in un nuovo `lib/data/providers.dart`. `driftDatabase` viene da `package:drift_flutter/drift_flutter.dart`. Il widget test smoke resta verde (non tocca il canale).

**AppDelegate.swift (contratto, verifica API su doc correnti):** attiva `WCSession` se supportata; `didReceive file:` → leggi Data → String JSON → sul main thread `FlutterMethodChannel(name: "kite/watch_sync", binaryMessenger: controller.binaryMessenger)` → `invokeMethod("sessionPayload", json)` → nel result callback: se successo (id non-error) invia al watch l'ack `["ackSessionId": id]` via `sendMessage` quando reachable con fallback `updateApplicationContext` (il TransferManager watch consuma ack da didReceiveMessage/didReceiveApplicationContext — NON usare transferUserInfo, non ha handler); se errore, nessun ack (il watch ritenterà). Gestire il caso file non leggibile senza crash.

**Verifica:** `flutter test` verde (52 + nuovi); `flutter build ios --simulator --no-codesign` verde; `swift test` + build scheme verdi (invariati). Commit `feat: bridge iOS→Dart con ack-after-persist` + trailer.

---

### Task 10: Permessi, entitlements, background e build finale

**Files:**
- Create: `ios/KiteWatch/KiteWatch.entitlements`, `ios/Runner/Runner.entitlements` (HealthKit)
- Modify: build settings via `tool/add_entitlements.rb` (nuovo script xcodeproj: imposta `CODE_SIGN_ENTITLEMENTS` sui due target) e Info.plist Runner
- Modify: `ios/Runner/Info.plist`

**Contratto:**
- Entitlements: `com.apple.developer.healthkit` = true su Runner e KiteWatch.
- Watch (via build settings `INFOPLIST_KEY_*` nello script o file plist): `NSHealthShareUsageDescription`, `NSHealthUpdateUsageDescription`, `NSLocationWhenInUseUsageDescription` (testi in EN, brevi, onesti: tracking sessione sportiva), `WKBackgroundModes` = `workout-processing`.
- Runner Info.plist: le stesse usage description Health + location.
- Lo script segue il pattern di `tool/add_watch_target.rb` (aprire progetto, settare `CODE_SIGN_ENTITLEMENTS`, salvare) ed è idempotente.
- **Verifica finale dell'intero piano:** `swift test` verde; build scheme watch verde; `flutter build ios --simulator --no-codesign` verde; `flutter test` verde; `flutter analyze` 0 issues.
- Aggiornare `docs/notes/fase1b-vincoli-da-review.md` spuntando i vincoli 1-3 come implementati (breve nota su dove).

Commit `feat: entitlements e permessi Health/Location/background` + trailer.

---

## Fuori da questo piano

- Deploy su device fisico + field test in acqua (serve firma con team Apple Developer dell'utente + TestFlight): checkpoint utente dopo il piano.
- UI definitiva watch e telefono (attende claude design).
- Calibrazione soglie con dati reali; import fixture reali nel golden dataset (fase dedicata).
- Campionamento adattivo per batteria 5h+ (spec §4.1: IMU pieno solo sopra soglia velocità) e Action Button su Ultra: ottimizzazioni dopo il primo field test, quando ci saranno misure reali di consumo.
- Sync BE, community, AI coach (fasi 2-3).
