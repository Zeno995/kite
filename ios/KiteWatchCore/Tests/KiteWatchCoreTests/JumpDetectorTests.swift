import XCTest
@testable import KiteWatchCore

final class JumpDetectorTests: XCTestCase {
  /// Stream 50Hz: crociera → spike stacco → freefall con bump baro → atterraggio.
  func feed(_ d: inout JumpDetector, airtimeMs: Int, peakLanding: Double,
            baroBump: Double = 3.0) -> [Jump] {
    var jumps: [Jump] = []
    var t = 0
    func step(_ v: Double, _ alt: Double) {
      if let j = d.add(vertG: v, altM: alt, tMs: t) { jumps.append(j) }
      t += 20
    }
    for _ in 0..<100 { step(1.0, 0) }            // crociera 2s
    step(4.5, 0)                                  // stacco
    let airborneSamples = airtimeMs / 20
    for i in 0..<airborneSamples {                // freefall con parabola baro
      let frac = Double(i) / Double(max(1, airborneSamples - 1))
      let alt = baroBump * (1 - (2 * frac - 1) * (2 * frac - 1))
      step(0.1, alt)
    }
    step(peakLanding, 0)                          // atterraggio
    for _ in 0..<50 { step(1.0, 0) }              // crociera dopo
    return jumps
  }

  func testDetectsJumpWithBaroHeight() {
    var d = JumpDetector()
    let jumps = feed(&d, airtimeMs: 800, peakLanding: 3.5)
    XCTAssertEqual(jumps.count, 1)
    let j = jumps[0]
    XCTAssertEqual(Double(j.airtimeMs), 820, accuracy: 60) // stacco+freefall
    XCTAssertEqual(j.heightM, 3.0, accuracy: 0.2)
    XCTAssertEqual(j.landingPeakG, 3.5, accuracy: 0.001)
  }

  func testShortAirtimeRejected() {
    var d = JumpDetector()
    let jumps = feed(&d, airtimeMs: 200, peakLanding: 3.0)
    XCTAssertTrue(jumps.isEmpty)
  }

  func testSpikeWithoutFreefallRejected() {
    var d = JumpDetector()
    var jumps: [Jump] = []
    var t = 0
    for i in 0..<300 {
      let v = i == 150 ? 4.0 : 1.0 // spike isolato, mai freefall
      if let j = d.add(vertG: v, altM: 0, tMs: t) { jumps.append(j) }
      t += 20
    }
    XCTAssertTrue(jumps.isEmpty)
  }

  func testTwoJumpsDetectedSeparately() {
    var d = JumpDetector()
    let first = feed(&d, airtimeMs: 600, peakLanding: 3.0)
    let second = feed(&d, airtimeMs: 900, peakLanding: 4.8)
    XCTAssertEqual(first.count, 1)
    XCTAssertEqual(second.count, 1)
    XCTAssertEqual(second[0].landingPeakG, 4.8, accuracy: 0.001)
  }

  func testLateFreefallAfterWindowRejected() {
    var d = JumpDetector()
    var jumps: [Jump] = []
    var t = 0
    func step(_ v: Double) {
      if let j = d.add(vertG: v, altM: 0, tMs: t) { jumps.append(j) }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }   // crociera
    step(4.5)                        // spike stacco
    for _ in 0..<26 { step(1.0) }    // 520ms senza freefall: finestra scaduta
    step(0.1)                        // freefall tardivo: da ignorare
    for _ in 0..<20 { step(0.1) }
    step(3.5)                        // "atterraggio": non deve chiudere nessun salto
    for _ in 0..<50 { step(1.0) }
    XCTAssertTrue(jumps.isEmpty)
  }
}
