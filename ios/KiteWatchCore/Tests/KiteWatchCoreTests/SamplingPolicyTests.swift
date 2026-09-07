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
