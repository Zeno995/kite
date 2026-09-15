import XCTest
@testable import KiteWatchCore

final class WatchUiStateTests: XCTestCase {

  // MARK: N166 — riga "in attesa di sync"

  func testNoBadgeWhenOutboxIsEmpty() {
    XCTAssertNil(SyncBadge.text(pending: 0, reachable: true))
    XCTAssertNil(SyncBadge.text(pending: 0, reachable: false))
  }

  func testBadgeDistinguishesReachableFromWaiting() {
    XCTAssertEqual(SyncBadge.text(pending: 1, reachable: true), "Invio di 1 sessione…")
    XCTAssertEqual(SyncBadge.text(pending: 3, reachable: false), "3 sessioni in attesa di iPhone")
    XCTAssertEqual(SyncBadge.text(pending: 1, reachable: false), "1 sessione in attesa di iPhone")
  }

  // MARK: N172 — sport ricordato fra i lanci

  func testSportPreferenceDefaultsToKiteWhenNothingStored() {
    XCTAssertEqual(SportPreference.decode(nil), .kite)
    XCTAssertEqual(SportPreference.decode(""), .kite)
    XCTAssertEqual(SportPreference.decode("windsurf"), .kite, "valore ignoto: nessun crash, default kite")
  }

  func testSportPreferenceRoundTrip() {
    for sport in [Sport.kite, Sport.wing] {
      XCTAssertEqual(SportPreference.decode(SportPreference.encode(sport)), sport)
    }
    XCTAssertEqual(SportPreference.decode("wing"), .wing)
  }
}
