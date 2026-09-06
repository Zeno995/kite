import XCTest
@testable import KiteWatchCore

// MARK: - Fake sender (in-file, niente WatchConnectivity nel package)

final class FakePayloadSender: PayloadSending {
  private(set) var sentSessionIds: [String] = []
  private(set) var sentURLs: [URL] = []

  func sendPayloadFile(_ url: URL, sessionId: String) {
    sentSessionIds.append(sessionId)
    sentURLs.append(url)
  }

  /// Isola gli invii successivi (es. `retryPending`) da quelli già osservati
  /// (es. gli invii impliciti di `enqueue`), senza esporre un setter mutabile.
  func resetSent() {
    sentSessionIds.removeAll()
    sentURLs.removeAll()
  }
}

final class TransferOutboxTests: XCTestCase {
  func tempDir() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  }

  func samplePayload(id: String) -> WatchPayload {
    WatchPayload(
      summary: SessionSummary(id: id, sport: .kite, startedAt: "2026-08-03T10:00:00.000Z", durationS: 10),
      track: [TrackPoint(tMs: 0, lat: 43, lon: 10, speedMs: 5)],
      imu: [], jumpsOnDevice: [])
  }

  // MARK: (1) enqueue scrive il file e invia

  func testEnqueueWritesFileAndSendsIt() throws {
    let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: tempDir(), sender: sender)

    try outbox.enqueue(samplePayload(id: "s1"))

    XCTAssertEqual(sender.sentSessionIds, ["s1"])
    XCTAssertTrue(FileManager.default.fileExists(atPath: sender.sentURLs[0].path),
                   "enqueue deve scrivere il payload su disco prima di invocare il sender")
    XCTAssertEqual(outbox.pendingSessionIds, ["s1"])
  }

  // MARK: (2) acknowledge rimuove SOLO l'id giusto

  func testAcknowledgeRemovesOnlyMatchingId() throws {
    let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: tempDir(), sender: sender)

    try outbox.enqueue(samplePayload(id: "s1"))
    try outbox.enqueue(samplePayload(id: "s2"))

    try outbox.acknowledge(sessionId: "s1")

    XCTAssertEqual(outbox.pendingSessionIds, ["s2"])
  }

  // MARK: (3) retryPending re-invia ogni file presente

  func testRetryPendingResendsAllPendingFiles() throws {
    let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: tempDir(), sender: sender)

    try outbox.enqueue(samplePayload(id: "s1"))
    try outbox.enqueue(samplePayload(id: "s2"))
    sender.resetSent() // isola gli invii di retryPending da quelli dell'enqueue

    outbox.retryPending()

    XCTAssertEqual(Set(sender.sentSessionIds), Set(["s1", "s2"]))
    XCTAssertEqual(sender.sentSessionIds.count, 2, "ogni file pendente deve essere re-inviato esattamente una volta")
  }

  // MARK: retryPending non re-invia file già acknowledged

  func testRetryPendingSkipsAcknowledgedFiles() throws {
    let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: tempDir(), sender: sender)

    try outbox.enqueue(samplePayload(id: "s1"))
    try outbox.enqueue(samplePayload(id: "s2"))
    try outbox.acknowledge(sessionId: "s1")
    sender.resetSent()

    outbox.retryPending()

    XCTAssertEqual(sender.sentSessionIds, ["s2"])
  }

  // MARK: (4) enqueue di 2 sessioni → 2 file distinti

  func testEnqueueTwoSessionsCreatesTwoDistinctFiles() throws {
    let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: tempDir(), sender: sender)

    try outbox.enqueue(samplePayload(id: "s1"))
    try outbox.enqueue(samplePayload(id: "s2"))

    XCTAssertEqual(Set(outbox.pendingSessionIds), Set(["s1", "s2"]))
    XCTAssertNotEqual(sender.sentURLs[0], sender.sentURLs[1])
  }

  // MARK: (5) acknowledge di id sconosciuto non lancia

  func testAcknowledgeUnknownIdDoesNotThrow() throws {
    let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: tempDir(), sender: sender)

    try outbox.enqueue(samplePayload(id: "s1"))

    XCTAssertNoThrow(try outbox.acknowledge(sessionId: "unknown"))
    XCTAssertEqual(outbox.pendingSessionIds, ["s1"], "un ack sconosciuto non deve toccare i file esistenti")
  }

  // MARK: concorrenza (review Finding 2): recovery (thread di init) e
  // ack/retry (coda di background WCSessionDelegate) toccano la stessa
  // directory — TransferOutbox deve serializzare internamente.

  func testConcurrentRetryAndAcknowledgeDoesNotCrashAndEndsConsistent() throws {
    let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: tempDir(), sender: sender)

    let ids = (0..<20).map { "s\($0)" }
    for id in ids { try outbox.enqueue(samplePayload(id: id)) }
    let toAcknowledge = Set(ids.prefix(10))

    // Ogni iterazione è dedicata in modo deterministico a `ids[i]` (nessuna
    // dipendenza dall'interleaving reale dei thread per la copertura),
    // mentre `retryPending`/`pendingSessionIds` girano davvero in
    // concorrenza su tutte le iterazioni via `DispatchQueue.concurrentPerform`
    // (più thread reali sulla stessa istanza `outbox`). Senza la
    // serializzazione interna della review questo può crashare/corrompere i
    // file; con la coda seriale privata deve restare deterministico.
    DispatchQueue.concurrentPerform(iterations: ids.count) { i in
      outbox.retryPending()
      let id = ids[i]
      if toAcknowledge.contains(id) {
        try? outbox.acknowledge(sessionId: id)
      } else {
        _ = outbox.pendingSessionIds
      }
    }

    XCTAssertEqual(Set(outbox.pendingSessionIds), Set(ids).subtracting(toAcknowledge),
                   "l'accesso concorrente non deve corrompere lo stato: solo gli id acknowledged devono mancare")
  }

  // MARK: (N166) enqueue/acknowledge notificano il numero di pendenti

  func testPendingChangedFiresOnEnqueueAndAcknowledge() throws {
    let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: tempDir(), sender: sender)
    var observed: [Int] = []
    outbox.onPendingChanged = { observed.append($0) }

    try outbox.enqueue(samplePayload(id: "s1"))
    try outbox.enqueue(samplePayload(id: "s2"))
    try outbox.acknowledge(sessionId: "s1")
    try outbox.acknowledge(sessionId: "sconosciuta")   // no-op: nessun cambio

    XCTAssertEqual(observed, [1, 2, 1, 1])
  }
}
