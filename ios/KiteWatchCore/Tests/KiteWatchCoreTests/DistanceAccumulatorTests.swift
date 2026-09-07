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
    a.add(sample(WatchThresholds.maxSampleGapMs, 43.0 + stepLat))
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

  /// `accuracyM == nil` codifica `horizontalAccuracy < 0`, cioe una coordinata
  /// non valida (`LocationSampleMapper`): scartata qui come in `cleanTrack`.
  func testUnknownAccuracyIsSkippedLikeCleanTrackDoes() {
    var a = DistanceAccumulator()
    a.add(sample(0, 43.0, acc: nil))
    a.add(sample(1000, 43.0 + stepLat, acc: nil))
    XCTAssertEqual(a.totalM, 0)
  }

  /// A54, gemello di `computeSpeedStats`: sotto `idleSpeedMs` il rider e fermo
  /// e lo spostamento fra due fix e jitter GPS, non strada percorsa.
  func testSegmentUnderIdleSpeedIsNotCounted() {
    var a = DistanceAccumulator()
    a.add(sample(0, 43.0, speed: 0.4))
    a.add(sample(1000, 43.0 + stepLat, speed: 0.4))
    XCTAssertEqual(a.totalM, 0)
    // Il fix fermo resta l'ancora: il segmento che riparte in movimento conta.
    a.add(sample(2000, 43.0 + 2 * stepLat))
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

  // N165 (fix round 2, rilievo 1): la ripresa post-crash non può affidare la
  // protezione del buco al confronto dei tMs, perché lì l'orologio è per
  // ipotesi inaffidabile. `breakChain` la rende indipendente da `dt`.
  func testBreakChainKeepsTotalAndDropsTheNextSegment() {
    var a = DistanceAccumulator()
    a.add(sample(0, 43.0))
    a.add(sample(1000, 43.0 + stepLat))
    XCTAssertEqual(a.totalM, 7.998, accuracy: 0.01)

    a.breakChain()
    XCTAssertEqual(a.totalM, 7.998, accuracy: 0.01, "il gia percorso resta")

    // dt di 1 s (ben sotto maxSampleGapMs) ma 700 m di salto: e il caso del
    // crash con tMsOffset collassato su lastTMs. Non deve contare.
    a.add(sample(2000, 43.0 + 100 * stepLat))
    XCTAssertEqual(a.totalM, 7.998, accuracy: 0.01,
                   "dopo breakChain il primo fix e solo un'ancora, "
                   + "qualunque dt risulti fra i due")

    // Da li in poi la misura riprende normalmente.
    a.add(sample(3000, 43.0 + 101 * stepLat))
    XCTAssertEqual(a.totalM, 15.996, accuracy: 0.02)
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
