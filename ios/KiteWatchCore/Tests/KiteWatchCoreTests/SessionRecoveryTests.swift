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
