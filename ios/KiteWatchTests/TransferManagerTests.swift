import XCTest
import KiteWatchCore
@testable import KiteWatch

/// Primo test del target watch (N5). `TransferManager` accetta
/// `session: nil`, quindi l'orchestrazione ack → outbox è esercitabile senza
/// `WCSession` e senza device.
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
