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

  struct DiskFull: Error {}

  func testFailedFlushRollsBackAndDoesNotDuplicateOnRetry() throws {
    let url = tempFile()
    var failNext = false
    // writer iniettato: scrive metà dei byte poi lancia, come un write parziale reale
    let store = CrashSafeStore(fileURL: url) { fileURL, data in
      let h = try FileHandle(forWritingTo: fileURL)
      defer { try? h.close() }
      h.seekToEndOfFile()
      if failNext {
        failNext = false
        try h.write(contentsOf: data.prefix(data.count / 2))
        throw DiskFull()
      }
      try h.write(contentsOf: data)
    }
    store.append(.track(TrackPoint(tMs: 0, lat: 43, lon: 10, speedMs: 5)))
    try store.flush()
    store.append(.track(TrackPoint(tMs: 1000, lat: 43, lon: 10, speedMs: 6)))
    store.append(.jump(Jump(tTakeoffMs: 900, airtimeMs: 700, heightM: 2.1, landingPeakG: 3)))
    failNext = true
    XCTAssertThrowsError(try store.flush())
    try store.flush() // retry con lo stesso buffer

    let recovered = CrashSafeStore.recover(fileURL: url)
    XCTAssertEqual(recovered.count, 3, "nessun evento duplicato dopo il retry")
    XCTAssertEqual(recovered.filter { if case .jump = $0 { return true }; return false }.count, 1)
  }
}
