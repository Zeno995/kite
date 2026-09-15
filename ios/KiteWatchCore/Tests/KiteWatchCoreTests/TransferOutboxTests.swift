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

    // `enqueue` registra il proprio tentativo (N161), quindi il retry è dovuto
    // solo dopo il primo backoff: prima di allora ritrasmettere sarebbe la
    // raffica che questo task elimina.
    outbox.retryPending(now: Date().addingTimeInterval(TransferRetryPolicy.firstBackoffS + 1))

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

    outbox.retryPending(now: Date().addingTimeInterval(TransferRetryPolicy.firstBackoffS + 1))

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

  // N161: un payload già consegnato non riparte a ogni reachability change
  func testRetryPendingSkipsRecentlyDeliveredPayload() throws {
    let dir = tempDir()
    let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: dir, sender: sender)
    let t0 = Date(timeIntervalSince1970: 1_785_580_200)
    try outbox.enqueue(samplePayload(id: "s1"))
    outbox.markDelivered(sessionId: "s1", now: t0)
    sender.resetSent()

    outbox.retryPending(now: t0.addingTimeInterval(60))
    XCTAssertTrue(sender.sentSessionIds.isEmpty,
                  "consegnato 1 minuto fa: ritrasmettere 4 MB via BLE è solo batteria bruciata")

    outbox.retryPending(now: t0.addingTimeInterval(TransferRetryPolicy.deliveredCooldownS + 1))
    XCTAssertEqual(sender.sentSessionIds, ["s1"], "scaduto il cooldown senza ack, si ritenta")
  }

  // N160: un transfer fallito riparte, ma non prima del suo backoff
  func testRetryPendingRespectsBackoffAfterFailure() throws {
    let dir = tempDir()
    let sender = FakePayloadSender()
    let outbox = TransferOutbox(directory: dir, sender: sender)
    let t0 = Date(timeIntervalSince1970: 1_785_580_200)
    try outbox.enqueue(samplePayload(id: "s1"))
    outbox.markFailed(sessionId: "s1", now: t0)
    sender.resetSent()

    outbox.retryPending(now: t0.addingTimeInterval(10))
    XCTAssertTrue(sender.sentSessionIds.isEmpty)

    // Un fallimento registrato ⇒ attesa `backoffS(failures: 1)` = 60 s.
    outbox.retryPending(now: t0.addingTimeInterval(61))
    XCTAssertEqual(sender.sentSessionIds, ["s1"])
    XCTAssertEqual(outbox.state(for: "s1")?.failures, 1)
  }

  // MARK: stato persistito: riletto se valido, mai fatale se corrotto

  // Il caso sano: lo stato sopravvive alla riapertura dell'app.
  func testStateSurvivesReopeningTheOutbox() throws {
    let dir = tempDir()
    let t0 = Date(timeIntervalSince1970: 1_785_580_200)
    let first = TransferOutbox(directory: dir, sender: FakePayloadSender())
    try first.enqueue(samplePayload(id: "s1"))
    first.markFailed(sessionId: "s1", now: t0)

    let sender = FakePayloadSender()
    let reopened = TransferOutbox(directory: dir, sender: sender)
    XCTAssertEqual(reopened.state(for: "s1")?.failures, 1,
                   "il conteggio dei fallimenti deve sopravvivere al riavvio, o il backoff riparte da zero")

    reopened.retryPending(now: t0.addingTimeInterval(10))
    XCTAssertTrue(sender.sentSessionIds.isEmpty, "backoff ancora in corso dopo il riavvio")
  }

  // Il caso rotto: file di stato troncato/corrotto ⇒ si riparte da stato
  // vuoto (il payload resta in coda e riparte subito), senza crash. La
  // perdita è loggata da `loadStates`, non inghiottita in silenzio.
  func testCorruptStateFileDoesNotLoseThePendingPayload() throws {
    let dir = tempDir()
    let t0 = Date(timeIntervalSince1970: 1_785_580_200)
    let first = TransferOutbox(directory: dir, sender: FakePayloadSender())
    try first.enqueue(samplePayload(id: "s1"))
    first.markFailed(sessionId: "s1", now: t0)

    let stateURL = dir.appendingPathComponent("transfer-state.state")
    XCTAssertTrue(FileManager.default.fileExists(atPath: stateURL.path))
    try Data("{\"s1\":{\"failur".utf8).write(to: stateURL, options: .atomic)

    let sender = FakePayloadSender()
    let reopened = TransferOutbox(directory: dir, sender: sender)
    XCTAssertNil(reopened.state(for: "s1"), "stato illeggibile ⇒ si riparte da vuoto, non da dati inventati")
    XCTAssertEqual(reopened.pendingSessionIds, ["s1"], "il payload in coda non si perde mai con lo stato")

    reopened.retryPending(now: t0.addingTimeInterval(1))
    XCTAssertEqual(sender.sentSessionIds, ["s1"], "senza stato si ritenta subito, mai si abbandona la sessione")
  }

  // Lo stato non deve mai essere scambiato per una sessione in coda
  func testStateFileIsNotMistakenForAPendingSession() throws {
    let dir = tempDir()
    let outbox = TransferOutbox(directory: dir, sender: FakePayloadSender())
    try outbox.enqueue(samplePayload(id: "s1"))
    outbox.markDelivered(sessionId: "s1", now: Date())

    XCTAssertEqual(outbox.pendingSessionIds, ["s1"])
  }
}
