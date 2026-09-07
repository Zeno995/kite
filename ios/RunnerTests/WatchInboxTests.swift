import XCTest
@testable import Runner

final class WatchInboxTests: XCTestCase {
  private func tempDir() -> URL {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try! FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
  }

  private func payload(_ id: String) -> Data { Data(#"{"schemaVersion":1,"id":"\#(id)"}"#.utf8) }

  // N4: spool + pending, in ordine di arrivo (FIFO)
  func testSpooledFilesAreListedOldestFirst() throws {
    let inbox = WatchInbox(directory: tempDir())
    let first = try inbox.spool(payload("a"), sessionId: "a")
    // creationDate ha risoluzione al secondo su alcuni filesystem: forziamo
    // un ordine osservabile invece di affidarci alla velocità del test.
    try FileManager.default.setAttributes([.creationDate: Date().addingTimeInterval(-60)],
                                          ofItemAtPath: first.path)
    let second = try inbox.spool(payload("b"), sessionId: "b")

    XCTAssertEqual(try inbox.pending(), [first, second])
    XCTAssertEqual(WatchInbox.sessionId(of: second), "b")
  }

  // A32: un payload messo in quarantena esce dal giro di consegna
  func testQuarantinedFileIsNoLongerPending() throws {
    let inbox = WatchInbox(directory: tempDir())
    let url = try inbox.spool(payload("a"), sessionId: "a")

    let moved = try inbox.quarantine(url)

    XCTAssertTrue(try inbox.pending().isEmpty, "un file in quarantena non va mai riconsegnato a Dart")
    XCTAssertTrue(FileManager.default.fileExists(atPath: moved.path), "e non va nemmeno perso")
    XCTAssertEqual(moved.deletingLastPathComponent().lastPathComponent, "quarantine")
  }

  // A32: dopo l'aggiornamento dell'app la quarantena torna in coda una volta
  func testRequeueQuarantinedBringsFilesBackIntoPending() throws {
    let inbox = WatchInbox(directory: tempDir())
    let url = try inbox.spool(payload("a"), sessionId: "a")
    try inbox.quarantine(url)

    let back = try inbox.requeueQuarantined()

    XCTAssertEqual(back.map { $0.lastPathComponent }, ["a.json"])
    XCTAssertEqual(try inbox.pending().map { $0.lastPathComponent }, ["a.json"])
    XCTAssertTrue(try inbox.requeueQuarantined().isEmpty, "seconda chiamata: niente da rimettere in coda")
  }

  // A87: merge degli ack senza perdite, senza duplicati, con cap FIFO
  func testMergeAckKeepsEveryPendingIdAndCapsTheList() {
    let one = WatchInbox.mergeAck(existing: ["a"], adding: "b")
    XCTAssertEqual(one, ["a", "b"], "il secondo ack non sovrascrive il primo")
    XCTAssertEqual(WatchInbox.mergeAck(existing: ["a", "b"], adding: "a"), ["b", "a"],
                   "nessun duplicato: l'id ri-ackato torna in coda")

    let many = (1...60).map(String.init)
      .reduce([String]()) { WatchInbox.mergeAck(existing: $0, adding: $1) }
    XCTAssertEqual(many.count, 50)
    XCTAssertEqual(many.first, "11", "cadono i più vecchi, non i più recenti")
    XCTAssertEqual(many.last, "60")
  }

  // Round di fix 1: "directory assente" è lo stato normale del primo avvio e
  // vale lista vuota — non un errore, e non un `try?` che maschera anche gli
  // errori veri (permessi, I/O).
  func testMissingDirectoriesAreEmptyNotAnError() throws {
    let root = tempDir().appendingPathComponent("mai-creata", isDirectory: true)
    let inbox = WatchInbox(directory: root)

    XCTAssertEqual(try inbox.pending(), [])
    XCTAssertEqual(try inbox.requeueQuarantined(), [],
                   "nessuna quarantena ancora creata: niente da rimettere in coda")
  }

  // Round di fix 1: una quarantena esistente ma vuota non è un errore.
  func testEmptyQuarantineRequeuesNothing() throws {
    let inbox = WatchInbox(directory: tempDir())
    try FileManager.default.createDirectory(at: inbox.quarantineDirectory,
                                            withIntermediateDirectories: true)

    XCTAssertEqual(try inbox.requeueQuarantined(), [])
  }
}
