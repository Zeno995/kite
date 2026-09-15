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

  /// Un fix preciso ma vecchio non è "buono": è l'ultima posizione nota, e la
  /// UI non deve dire "GPS" con l'icona verde mentre il segnale è fermo da
  /// mezzo minuto (N157). Sotto `gpsLostAfterMs` non è ancora "perso": è debole.
  func testGpsQualityDowngradesAnAccurateButStaleFixToWeak() {
    XCTAssertEqual(GpsQuality.evaluate(lastFixAgeMs: WatchThresholds.gpsFixStaleAfterMs + 1,
                                       accuracyM: 4.0), .weak)
    XCTAssertEqual(GpsQuality.evaluate(lastFixAgeMs: WatchThresholds.gpsFixStaleAfterMs,
                                       accuracyM: 4.0), .good)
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
