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

  // MARK: fix round 1, rilievo 3 — eco non può diradare la consegna dei fix

  func testEcoProfileLowersAccuracyButNeverThinsOutFixDelivery() {
    XCTAssertTrue(GpsProfile.of(.full).bestForNavigation)
    XCTAssertFalse(GpsProfile.of(.eco).bestForNavigation,
                   "il risparmio di eco è l'accuratezza richiesta, non la consegna")
    XCTAssertEqual(GpsProfile.of(.full).distanceFilterM, 0)
    XCTAssertEqual(GpsProfile.of(.eco).distanceFilterM, 0,
                   "un distanceFilter > 0 da fermo azzera i fix: GpsQuality e IdleDetector "
                   + "leggono da lì la salute della sessione")
  }

  /// Il perché dell'invariante sopra, scritto come conseguenza misurabile: a
  /// riva il rider è fermo per definizione, quindi un filtro di spostamento
  /// gli toglie TUTTI i fix. Con i fix che continuano ad arrivare, invece,
  /// l'icona GPS resta onesta e l'auto-stop arriva col motivo giusto.
  func testStationaryRiderInEcoKeepsGoodGpsAndGetsStationaryAutoStop() {
    var detector = IdleDetector()
    var reasons: [IdleReason] = []
    var t = 0
    // Sei minuti fermo a riva, un fix al secondo (nessun distanceFilter).
    while t <= 360_000 {
      if let r = detector.observe(sample: LocationSample(tMs: t, lat: 43, lon: 10,
                                                          speedMs: 0.2, accuracyM: 5)) {
        reasons.append(r)
      }
      // Un fix appena arrivato: il GPS non è "perso", perché non lo è.
      XCTAssertEqual(GpsQuality.evaluate(lastFixAgeMs: 0, accuracyM: 5), .good)
      t += 1000
    }
    XCTAssertEqual(reasons, [.stationary],
                   "auto-stop per fermo a 5 min, una volta sola e col motivo vero")

    // Controprova del bug: con un distanceFilter di 10 m il fix successivo a
    // 0,2 m/s arriverebbe dopo ~50 s, e sarebbe l'app a inventare il "GPS
    // perso" e a far scattare `.noGps` al posto di `.stationary`.
    XCTAssertEqual(GpsQuality.evaluate(lastFixAgeMs: 50_000, accuracyM: 5), .lost)
    var starved = IdleDetector()
    _ = starved.observe(sample: LocationSample(tMs: 0, lat: 43, lon: 10,
                                                speedMs: 0.2, accuracyM: 5))
    XCTAssertEqual(starved.tick(nowTMs: WatchThresholds.gpsSilenceAfterMs), .noGps)
  }
}
