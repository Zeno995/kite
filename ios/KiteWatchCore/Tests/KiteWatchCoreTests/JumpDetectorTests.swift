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
    XCTAssertEqual(j.airtimeMs, 800,
                   "N227: volo puro (2820-2020), non 820 = volo + latenza spike→freefall")
    XCTAssertEqual(j.tTakeoffMs, 2000, "lo spike resta l'ancora temporale per il replay")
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

  // MARK: N227 — l'airtime misura il volo, non l'attesa del freefall

  func testAirtimeExcludesTheSpikeToFreefallLatency() {
    var d = JumpDetector()
    var jumps: [Jump] = []
    var t = 0
    func step(_ v: Double) {
      if let j = d.add(vertG: v, altM: 0, tMs: t) { jumps.append(j) }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }     // crociera, t 0…980
    step(4.5)                          // spike di stacco a t = 1000
    for _ in 0..<20 { step(1.0) }      // 400 ms di carico prima del freefall
    for _ in 0..<30 { step(0.1) }      // freefall da t = 1420 a t = 2000
    step(3.0)                          // atterraggio a t = 2020
    for _ in 0..<50 { step(1.0) }

    XCTAssertEqual(jumps.count, 1)
    XCTAssertEqual(jumps[0].airtimeMs, 600,
                   "600 ms di volo: i 420 ms fra spike e freefall non sono hangtime (erano 1020)")
    XCTAssertEqual(jumps[0].tTakeoffMs, 1000)
  }

  func testChopSpikeWithTwentyMillisecondsOfFreefallIsNotAJump() {
    var d = JumpDetector()
    var jumps: [Jump] = []
    var t = 0
    func step(_ v: Double) {
      if let j = d.add(vertG: v, altM: 0, tMs: t) { jumps.append(j) }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }     // crociera
    step(4.5)                          // botta di chop a t = 1000
    for _ in 0..<24 { step(1.0) }      // 480 ms di carico: il rider non è mai in aria
    step(0.1)                          // un solo campione sotto soglia, t = 1500
    step(3.0)                          // colpo successivo a t = 1520
    for _ in 0..<50 { step(1.0) }

    XCTAssertTrue(jumps.isEmpty,
                  "20 ms di volo non superano jumpMinAirtimeMs; prima passavano come 520 ms")
  }

  // MARK: N228 — atterraggi morbidi e picco reale dell'impatto

  func testSoftLandingBelowTwoGClosesTheJump() {
    var d = JumpDetector()
    var jumps: [Jump] = []
    var t = 0
    func step(_ v: Double) {
      if let j = d.add(vertG: v, altM: 0, tMs: t) { jumps.append(j) }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }     // crociera
    step(4.5)                          // stacco a t = 1000
    for _ in 0..<35 { step(0.1) }      // freefall t = 1020…1700
    step(1.8)                          // tocco morbido su acqua piatta, t = 1720
    for _ in 0..<40 { step(1.0) }      // carico assestato da t = 1740

    XCTAssertEqual(jumps.count, 1, "un atterraggio a 1.8 g chiude il salto, non lo perde")
    XCTAssertEqual(jumps[0].airtimeMs, 720, "volo fino al primo campione assestato (1740-1020)")
    XCTAssertEqual(jumps[0].landingPeakG, 1.8, accuracy: 0.001,
                   "il picco vero dell'atterraggio, non la soglia di chiusura")
  }

  func testLandingPeakIsTheMaximumOfTheImpactNotTheCrossingSample() {
    var d = JumpDetector()
    var jumps: [Jump] = []
    var t = 0
    func step(_ v: Double) {
      if let j = d.add(vertG: v, altM: 0, tMs: t) { jumps.append(j) }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }     // crociera
    step(4.5)                          // stacco a t = 1000
    for _ in 0..<30 { step(0.1) }      // freefall t = 1020…1600
    step(2.2)                          // primo campione sopra soglia, t = 1620
    step(3.4)
    step(5.6)                          // impatto vero, t = 1660
    for _ in 0..<50 { step(1.0) }

    XCTAssertEqual(jumps.count, 1)
    XCTAssertEqual(jumps[0].airtimeMs, 600)
    XCTAssertEqual(jumps[0].landingPeakG, 5.6, accuracy: 0.001,
                   "prima usciva 2.2 g: grade A e nessun hardLanding su un botto da 5.6 g")
  }

  // MARK: N229 — il cap non scarta più i salti migliori

  func testSixSecondHangtimeIsStillAJump() {
    var d = JumpDetector()
    var jumps: [Jump] = []
    var t = 0
    func step(_ v: Double, _ alt: Double = 0) {
      if let j = d.add(vertG: v, altM: alt, tMs: t) { jumps.append(j) }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }
    step(4.5)                          // stacco a t = 1000
    for _ in 0..<300 { step(0.1, 6.0) } // 6 s di volo, t = 1020…7000
    step(4.0)                          // atterraggio a t = 7020
    for _ in 0..<50 { step(1.0) }

    XCTAssertEqual(jumps.count, 1, "6 s di hangtime sono un salto, non un artefatto")
    XCTAssertEqual(jumps[0].airtimeMs, 6000)
    XCTAssertEqual(d.rejectedOverMaxAirtimeCount, 0)
  }

  func testAbsurdHangtimeIsRejectedAndCounted() {
    var d = JumpDetector()
    var jumps: [Jump] = []
    var t = 0
    func step(_ v: Double) {
      if let j = d.add(vertG: v, altM: 0, tMs: t) { jumps.append(j) }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }
    step(4.5)                          // stacco a t = 1000
    for _ in 0..<550 { step(0.1) }      // 11 s "in aria": watch caduto, non un salto
    step(3.5)
    for _ in 0..<50 { step(1.0) }

    XCTAssertTrue(jumps.isEmpty)
    XCTAssertEqual(d.rejectedOverMaxAirtimeCount, 1, "lo scarto è osservabile, non silenzioso")
  }

  // MARK: quota assente (da E3.9 `MotionSample.altM` è opzionale: il
  // barometro negato arriva fin qui come `nil`)

  func testJumpWithoutAltitudeKeepsAirtimeAndReportsZeroHeight() {
    var d = JumpDetector()
    var jump: Jump?
    var t = 0
    func step(_ v: Double) {
      if let j = d.add(vertG: v, altM: nil, tMs: t) { jump = j }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }
    step(4.5)
    for _ in 0..<40 { step(0.1) }   // 800 ms di volo
    step(3.0)
    for _ in 0..<20 { step(1.0) }   // chiude la finestra di picco dell'atterraggio

    XCTAssertNotNil(jump)
    XCTAssertEqual(jump?.airtimeMs, 800)
    XCTAssertEqual(jump?.heightM, 0,
                   "senza quota l'altezza non è misurabile: 0 nel payload, ma summary.baroAvailable=false la rende non mostrabile")
  }

  // MARK: flush di fine sessione — l'ultimo salto non si perde

  func testFlushEmitsTheJumpStillInsideTheLandingPeakWindow() {
    var d = JumpDetector()
    var jumps: [Jump] = []
    var t = 0
    func step(_ v: Double) {
      if let j = d.add(vertG: v, altM: 0, tMs: t) { jumps.append(j) }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }     // crociera
    step(4.5)                          // stacco a t = 1000
    for _ in 0..<40 { step(0.1) }      // freefall t = 1020…1800
    step(3.0)                          // atterraggio a t = 1820
    step(4.2)                          // picco vero a t = 1840, dentro la finestra

    XCTAssertTrue(jumps.isEmpty, "l'emissione è ancora rinviata: la finestra di picco non è scaduta")
    let flushed = d.flush()
    XCTAssertEqual(flushed?.airtimeMs, 800, "800 ms di volo (1820-1020)")
    XCTAssertEqual(flushed?.tTakeoffMs, 1000)
    XCTAssertEqual(flushed?.landingPeakG ?? 0, 4.2, accuracy: 0.001,
                   "il massimo visto fin lì, non il campione di attraversamento")
    XCTAssertNil(d.flush(), "il flush consuma lo stato: nessun salto duplicato")
  }

  func testFlushEmitsTheSoftLandingNotYetConfirmed() {
    var d = JumpDetector()
    var jumps: [Jump] = []
    var t = 0
    func step(_ v: Double) {
      if let j = d.add(vertG: v, altM: 0, tMs: t) { jumps.append(j) }
      t += 20
    }
    for _ in 0..<50 { step(1.0) }     // crociera
    step(4.5)                          // stacco a t = 1000
    for _ in 0..<35 { step(0.1) }      // freefall t = 1020…1700
    step(1.8)                          // tocco morbido a t = 1720
    for _ in 0..<5 { step(1.0) }       // solo 100 ms assestati: jumpSettledMs non è scaduto

    XCTAssertTrue(jumps.isEmpty)
    let flushed = d.flush()
    XCTAssertEqual(flushed?.airtimeMs, 720, "volo fino al primo campione assestato (1740-1020)")
    XCTAssertEqual(flushed?.landingPeakG ?? 0, 1.8, accuracy: 0.001)
  }

  func testFlushWhileStillAirborneEmitsNothing() {
    var d = JumpDetector()
    var t = 0
    func step(_ v: Double) {
      _ = d.add(vertG: v, altM: 0, tMs: t)
      t += 20
    }
    for _ in 0..<50 { step(1.0) }
    step(4.5)
    for _ in 0..<40 { step(0.1) }      // stream interrotto in caduta libera

    XCTAssertNil(d.flush(),
                 "nessun atterraggio osservato: l'airtime non è misurato e non si inventa")
  }

  func testFlushRespectsTheMinimumAirtime() {
    var d = JumpDetector()
    var t = 0
    func step(_ v: Double) {
      _ = d.add(vertG: v, altM: 0, tMs: t)
      t += 20
    }
    for _ in 0..<50 { step(1.0) }
    step(4.5)                          // stacco a t = 1000
    for _ in 0..<10 { step(0.1) }      // 200 ms di volo: sotto jumpMinAirtimeMs
    step(3.0)                          // atterraggio a t = 1220

    XCTAssertNil(d.flush(), "il flush non fa passare candidati che lo stream avrebbe scartato")
  }
}
