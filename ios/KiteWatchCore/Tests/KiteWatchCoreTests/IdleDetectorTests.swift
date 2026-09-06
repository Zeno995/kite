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

  func testResetRearmsNoGpsFromNowInsteadOfRefiringImmediately() {
    var d = IdleDetector()
    XCTAssertNil(d.observe(sample: sample(0, speed: 6)))
    XCTAssertEqual(d.tick(nowTMs: WatchThresholds.gpsSilenceAfterMs), .noGps)
    d.reset()   // l'utente ha risposto "continua"
    XCTAssertNil(d.tick(nowTMs: WatchThresholds.gpsSilenceAfterMs + 1000),
                 "il tick dopo il reset rifonda l'origine, non ri-annuncia lo stesso silenzio")
    XCTAssertNil(d.tick(nowTMs: 2 * WatchThresholds.gpsSilenceAfterMs))
    XCTAssertEqual(d.tick(nowTMs: 2 * WatchThresholds.gpsSilenceAfterMs + 1000), .noGps)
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
