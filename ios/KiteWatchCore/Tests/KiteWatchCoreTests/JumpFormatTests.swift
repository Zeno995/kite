import XCTest
@testable import KiteWatchCore

/// N317 / review finale (finding 6): al polso un'altezza non misurata si
/// scrive "—", mai 0.0m.
final class JumpFormatTests: XCTestCase {
  private func jump(airtimeMs: Int, heightM: Double) -> Jump {
    Jump(tTakeoffMs: airtimeMs, airtimeMs: airtimeMs, heightM: heightM, landingPeakG: 4)
  }

  func testSingleJumpWithBaro() {
    XCTAssertEqual(
      JumpFormat.text(heightM: 2.42, airtimeMs: 830, baroAvailable: true),
      "≈ H 2.4m · 0.8s"
    )
  }

  func testSingleJumpWithoutBaroHidesHeightKeepsAirtime() {
    XCTAssertEqual(
      JumpFormat.text(heightM: 0, airtimeMs: 1200, baroAvailable: false),
      "H — · 1.2s",
      "senza barometro l'altezza non è misurata: mai uno 0 spacciato per misura"
    )
  }

  func testMaxJumpTextPicksHighestWhenBaroAvailable() {
    let jumps = [jump(airtimeMs: 2000, heightM: 1.1), jump(airtimeMs: 900, heightM: 3.4)]
    XCTAssertEqual(
      JumpFormat.maxJumpText(jumps: jumps, baroAvailable: true),
      "≈ H 3.4m · 0.9s"
    )
  }

  func testMaxJumpTextWithoutBaroHidesHeightAndRanksByAirtime() {
    // Senza barometro JumpDetector scrive height = 0 su TUTTI i salti: il
    // "massimo per altezza" sarebbe un salto a caso. L'airtime è l'unica
    // dimensione misurata, quindi è quella che ordina.
    let jumps = [jump(airtimeMs: 1200, heightM: 0), jump(airtimeMs: 2100, heightM: 0)]
    XCTAssertEqual(
      JumpFormat.maxJumpText(jumps: jumps, baroAvailable: false),
      "H — · 2.1s"
    )
  }

  func testMaxJumpTextWithoutJumps() {
    XCTAssertEqual(JumpFormat.maxJumpText(jumps: [], baroAvailable: true), "—")
    XCTAssertEqual(JumpFormat.maxJumpText(jumps: [], baroAvailable: false), "—")
  }
}
