import XCTest
@testable import KiteWatchCore

final class SmokeTests: XCTestCase {
  func testSchemaVersion() { XCTAssertEqual(KiteWatchCore.schemaVersion, 1) }
}
