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
