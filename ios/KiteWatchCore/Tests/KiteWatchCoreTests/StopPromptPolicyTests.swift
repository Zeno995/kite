import XCTest
@testable import KiteWatchCore

final class StopPromptPolicyTests: XCTestCase {
  func testIdleOpensThePromptWhenNothingIsShown() {
    XCTAssertEqual(
      StopPromptPolicy.onIdle(current: nil, reason: .stationary, secondsLeft: 30),
      .open(.idle(.stationary, secondsLeft: 30)))
  }

  func testManualPromptIsPromotedInsteadOfSwallowingTheAutoStop() {
    // Il rider tocca Stop a riva e non conferma; 5 min dopo il detector emette.
    // Se questa emissione venisse scartata, la watch registrerebbe per ore:
    // ferma com'è, nessun campione veloce riarmerebbe mai il detector.
    XCTAssertEqual(
      StopPromptPolicy.onIdle(current: .manual, reason: .stationary, secondsLeft: 30),
      .open(.idle(.stationary, secondsLeft: 30)))
    XCTAssertEqual(
      StopPromptPolicy.onIdle(current: .manual, reason: .noGps, secondsLeft: 30),
      .open(.idle(.noGps, secondsLeft: 30)))
  }

  func testRunningCountdownAbsorbsASecondReason() {
    // Sta già chiudendo la sessione: nessun secondo haptic, nessun countdown
    // rifondato. Un "continua" riarma comunque il detector (`rearmIdle`).
    XCTAssertEqual(
      StopPromptPolicy.onIdle(current: .idle(.stationary, secondsLeft: 12),
                              reason: .noGps, secondsLeft: 30),
      .ignore)
  }
}
