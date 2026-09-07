import XCTest
@testable import KiteWatchCore

final class TransferRetryPolicyTests: XCTestCase {
  let t0 = Date(timeIntervalSince1970: 1_785_580_200)

  // N161: mai inviato → si invia subito
  func testUnknownSessionIsSentImmediately() {
    XCTAssertTrue(TransferRetryPolicy.shouldSend(nil, now: t0))
  }

  // N161: consegnato e in attesa di ack → niente ritrasmissione per 15 min
  func testDeliveredPayloadIsNotResentDuringCooldown() {
    let state = TransferState(deliveredAt: t0, failures: 0, lastAttemptAt: t0)
    XCTAssertFalse(TransferRetryPolicy.shouldSend(state, now: t0.addingTimeInterval(60)))
    XCTAssertFalse(TransferRetryPolicy.shouldSend(state, now: t0.addingTimeInterval(899)))
    XCTAssertTrue(TransferRetryPolicy.shouldSend(state, now: t0.addingTimeInterval(901)))
  }

  // N160: backoff esponenziale 30 s → 5 min sui fallimenti
  func testBackoffGrowsAndSaturates() {
    XCTAssertEqual(TransferRetryPolicy.backoffS(failures: 0), 30)
    XCTAssertEqual(TransferRetryPolicy.backoffS(failures: 1), 60)
    XCTAssertEqual(TransferRetryPolicy.backoffS(failures: 2), 120)
    XCTAssertEqual(TransferRetryPolicy.backoffS(failures: 10), 300, "cap a 5 min")
  }

  func testFailedTransferWaitsItsBackoff() {
    let state = TransferState(deliveredAt: nil, failures: 1, lastAttemptAt: t0)
    XCTAssertFalse(TransferRetryPolicy.shouldSend(state, now: t0.addingTimeInterval(59)))
    XCTAssertTrue(TransferRetryPolicy.shouldSend(state, now: t0.addingTimeInterval(61)))
  }

  // N5: parsing ack estratto dal target app e testato qui
  func testAckParserReadsBothKeysWithoutDuplicates() {
    XCTAssertEqual(AckParser.sessionIds(from: ["ackSessionId": "a"]), ["a"])
    XCTAssertEqual(AckParser.sessionIds(from: ["ackSessionIds": ["a", "b"]]), ["a", "b"])
    XCTAssertEqual(AckParser.sessionIds(from: ["ackSessionId": "a", "ackSessionIds": ["a", "b"]]),
                   ["a", "b"])
    XCTAssertTrue(AckParser.sessionIds(from: ["ackSessionIds": 42, "altro": true]).isEmpty)
  }
}
