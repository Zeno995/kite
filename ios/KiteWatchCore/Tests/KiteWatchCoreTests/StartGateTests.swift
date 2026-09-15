import XCTest
@testable import KiteWatchCore

final class StartGateTests: XCTestCase {
  func testBothAuthorizedCanStart() {
    XCTAssertNil(StartGate.check(location: .authorized, health: .authorized))
  }
  func testLocationDeniedBlocks() {
    XCTAssertEqual(StartGate.check(location: .denied, health: .authorized), .locationDenied)
  }
  func testHealthDeniedBlocks() {
    XCTAssertEqual(StartGate.check(location: .authorized, health: .denied), .healthDenied)
  }
  func testLocationStillPendingBlocksBeforeHealth() {
    // senza posizione non esiste sessione: la posizione ha precedenza sul messaggio
    XCTAssertEqual(StartGate.check(location: .notDetermined, health: .denied), .locationPending)
  }
  func testBlockerMessagesAreUserFacing() {
    XCTAssertEqual(StartBlocker.locationDenied.message, "Posizione disattivata: abilitala in Impostazioni › Privacy › Posizione › Kite")
    XCTAssertEqual(StartBlocker.healthDenied.message, "Salute non autorizzata: abilita Kite in Impostazioni › Salute")
    XCTAssertEqual(StartBlocker.locationPending.message, "In attesa del permesso Posizione…")
  }
}
