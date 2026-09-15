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

  // A29: finché la recovery HealthKit non ha deciso, nessun .active si tocca —
  // potrebbe essere quello che `resume` sta per adottare.
  func testActiveFileIsLeftAloneWhileRecoveryIsUndecided() throws {
    let dir = tempDir(); let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: dir.appendingPathComponent("outbox"), sender: sender)
    let file = dir.appendingPathComponent("session-B.active")
    try write([.started(draft), .track(TrackPoint(tMs: 500, lat: 43, lon: 10, speedMs: 5))], to: file)

    let out = SessionRecovery.sweep(directory: dir, outbox: outbox, activeOwnership: .undecided)

    XCTAssertEqual(out, [SweepOutcome(file: file, result: .skippedActive)])
    XCTAssertTrue(sender.sentSessionIds.isEmpty)
    XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
  }

  // A29: il file adottato dalla sessione ripresa resta intoccato anche se
  // "vecchio" — è sotto un recorder vivo che ci sta scrivendo.
  func testResumedActiveFileIsLeftAlone() throws {
    let dir = tempDir(); let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: dir.appendingPathComponent("outbox"), sender: sender)
    let file = dir.appendingPathComponent("session-B.active")
    try write([.started(draft), .track(TrackPoint(tMs: 500, lat: 43, lon: 10, speedMs: 5))], to: file)
    // Sessione ferma da minuti: la vecchia grazia sull'mtime l'avrebbe
    // cancellata sotto il recorder appena montato.
    try FileManager.default.setAttributes(
      [.modificationDate: Date().addingTimeInterval(-600)], ofItemAtPath: file.path)

    let out = SessionRecovery.sweep(directory: dir, outbox: outbox,
                                    activeOwnership: .decided(resumed: file))

    XCTAssertEqual(out, [SweepOutcome(file: file, result: .skippedActive)])
    XCTAssertTrue(sender.sentSessionIds.isEmpty)
    XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
  }

  // N151/A29: la recovery non ha ripreso nulla → il .active è un orfano di
  // crash, recuperato subito anche se scritto un istante fa (senza questo, la
  // ripresa post-crash restava di fatto disattivata).
  func testActiveFileIsRecoveredOnceRecoveryDeclinedIt() throws {
    let dir = tempDir(); let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: dir.appendingPathComponent("outbox"), sender: sender)
    let file = dir.appendingPathComponent("session-C.active")
    try write([.started(draft), .imu(ImuWindow(tMs: 0, vertPeakG: 1, vertRmsG: 0, baroAltM: 0))], to: file)

    let out = SessionRecovery.sweep(directory: dir, outbox: outbox,
                                    activeOwnership: .decided(resumed: nil))

    XCTAssertEqual(out.first?.result, .enqueued(sessionId: "c1"))
    XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
  }

  // A29: ripresa una sessione, le ALTRE .active restano orfani da recuperare.
  func testOtherActiveFilesAreRecoveredWhileResumedOneIsKept() throws {
    let dir = tempDir(); let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: dir.appendingPathComponent("outbox"), sender: sender)
    let live = dir.appendingPathComponent("session-A.active")
    let orphan = dir.appendingPathComponent("session-B.active")
    try write([.started(draft), .track(TrackPoint(tMs: 1, lat: 43, lon: 10, speedMs: 5))], to: live)
    try write([.started(SessionSummaryDraft(id: "c2", sport: .wing, startedAt: "2026-08-01T09:00:00.000Z")),
               .track(TrackPoint(tMs: 2, lat: 43, lon: 10, speedMs: 6))], to: orphan)

    let out = SessionRecovery.sweep(directory: dir, outbox: outbox,
                                    activeOwnership: .decided(resumed: live))

    XCTAssertEqual(out, [SweepOutcome(file: live, result: .skippedActive),
                         SweepOutcome(file: orphan, result: .enqueued(sessionId: "c2"))])
    XCTAssertEqual(sender.sentSessionIds, ["c2"])
    XCTAssertTrue(FileManager.default.fileExists(atPath: live.path))
    XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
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

  // Enqueue fallito: diagnosi corretta e file INTATTO (si ritenta).
  func testEnqueueFailureLeavesFileIntact() throws {
    let root = tempDir()
    let dir = root.appendingPathComponent("sessions")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let sender = FakePayloadSender()
    // Directory dell'outbox resa non scrivibile: `enqueue` fallisce sul write.
    let outboxDir = root.appendingPathComponent("outbox")
    try FileManager.default.createDirectory(at: outboxDir, withIntermediateDirectories: true)
    let outbox = TransferOutbox(directory: outboxDir, sender: sender)
    let file = dir.appendingPathComponent("session-E.jsonl")
    try write([.started(draft), .track(TrackPoint(tMs: 500, lat: 43, lon: 10, speedMs: 5))], to: file)
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: outboxDir.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: outboxDir.path) }

    let out = SessionRecovery.sweep(directory: dir, outbox: outbox)

    guard case .enqueueFailed? = out.first?.result else {
      return XCTFail("atteso .enqueueFailed, ottenuto \(String(describing: out.first?.result))")
    }
    XCTAssertTrue(sender.sentSessionIds.isEmpty)
    XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    XCTAssertEqual(CrashSafeStore.recover(fileURL: file).count, 2, "file di sessione integro")
  }

  // Enqueue riuscito + pulizia fallita: esito DISTINTO da .enqueueFailed e
  // nessun ri-trasferimento della stessa sessione alla sweep successiva.
  func testClearFailureIsDistinctAndDoesNotReEnqueue() throws {
    let root = tempDir()
    let dir = root.appendingPathComponent("sessions")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: root.appendingPathComponent("outbox"), sender: sender)
    let file = dir.appendingPathComponent("session-F.jsonl")
    try write([.started(draft), .track(TrackPoint(tMs: 500, lat: 43, lon: 10, speedMs: 5))], to: file)
    // Directory di sola lettura: `removeItem` fallisce, il troncamento no.
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path) }

    let out = SessionRecovery.sweep(directory: dir, outbox: outbox)

    guard case .clearFailed(let sessionId, _)? = out.first?.result else {
      return XCTFail("atteso .clearFailed, ottenuto \(String(describing: out.first?.result))")
    }
    XCTAssertEqual(sessionId, "c1")
    XCTAssertEqual(sender.sentSessionIds, ["c1"])

    let second = SessionRecovery.sweep(directory: dir, outbox: outbox)
    XCTAssertEqual(second.first?.result, .skippedEmpty)
    XCTAssertEqual(sender.sentSessionIds, ["c1"], "sessione già consegnata, mai ri-accodata")
  }

  // MARK: - RecoveryGate

  func testGateReturnsDecisionAsSoonAsRecoveryDecides() async {
    let gate = RecoveryGate()
    let file = URL(fileURLWithPath: "/tmp/session-G.active")
    Task { await gate.decide(resumed: file) }
    let ownership = await gate.ownership(timeoutS: 5)
    XCTAssertEqual(ownership, .decided(resumed: file))
  }

  func testGateFallsBackToUndecidedOnTimeout() async {
    let gate = RecoveryGate()
    let ownership = await gate.ownership(timeoutS: 0.15, pollS: 0.01)
    XCTAssertEqual(ownership, .undecided, "HealthKit muta: la sweep non deve restare appesa")
  }

  func testGateKeepsTheFirstDecision() async {
    let gate = RecoveryGate()
    let file = URL(fileURLWithPath: "/tmp/session-H.active")
    await gate.decide(resumed: file)
    await gate.decide(resumed: nil)
    let ownership = await gate.ownership(timeoutS: 0.1)
    XCTAssertEqual(ownership, .decided(resumed: file))
  }
}
