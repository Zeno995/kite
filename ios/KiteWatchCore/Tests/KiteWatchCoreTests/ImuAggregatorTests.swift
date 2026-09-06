import XCTest
@testable import KiteWatchCore

final class ImuAggregatorTests: XCTestCase {
  func testWindowAggregation() {
    var agg = ImuAggregator()
    var out: [ImuWindow] = []
    // secondo 0: 50 campioni costanti a 1.0g tranne uno spike a 4.5, alt 0
    for i in 0..<50 {
      let v = i == 25 ? 4.5 : 1.0
      if let w = agg.add(vertG: v, altM: 0.0, tMs: i * 20) { out.append(w) }
    }
    // primo campione del secondo 1 chiude la finestra 0
    if let w = agg.add(vertG: 1.0, altM: 2.5, tMs: 1000) { out.append(w) }
    XCTAssertEqual(out.count, 1)
    XCTAssertEqual(out[0].tMs, 0)
    XCTAssertEqual(out[0].vertPeakG, 4.5, accuracy: 0.001)
    XCTAssertGreaterThan(out[0].vertRmsG, 0.1) // lo spike alza la deviazione
    XCTAssertEqual(out[0].baroAltM, 0.0)
  }

  func testSteadySignalHasNearZeroRms() {
    var agg = ImuAggregator()
    for i in 0..<50 { _ = agg.add(vertG: 1.0, altM: 0.6, tMs: i * 20) }
    let w = agg.flush()
    XCTAssertNotNil(w)
    XCTAssertEqual(w!.vertRmsG, 0.0, accuracy: 0.0001)
    XCTAssertEqual(w!.vertPeakG, 1.0, accuracy: 0.0001)
    XCTAssertEqual(w!.baroAltM, 0.6)
  }

  func testFlushEmptyReturnsNil() {
    var agg = ImuAggregator()
    XCTAssertNil(agg.flush())
  }

  func testChopRms() {
    var agg = ImuAggregator()
    // oscillazione ±0.3 attorno a 1g → std ≈ 0.3
    for i in 0..<50 { _ = agg.add(vertG: 1.0 + (i % 2 == 0 ? 0.3 : -0.3), altM: 0, tMs: i * 20) }
    let w = agg.flush()!
    XCTAssertEqual(w.vertRmsG, 0.3, accuracy: 0.01)
  }

  func testWindowKeepsMinAndMaxAltitudeNotJustTheLastSample() {
    var agg = ImuAggregator()
    // salita e ridiscesa dentro lo stesso secondo: l'apice è a metà finestra
    for (i, alt) in [0.0, 1.2, 3.1, 1.4, 0.2].enumerated() {
      _ = agg.add(vertG: 1.0, altM: alt, tMs: i * 20)
    }
    let w = agg.flush()!
    XCTAssertEqual(w.baroAltM, 0.2, "ultimo campione: contratto invariato")
    XCTAssertEqual(w.baroMinAltM, 0.0)
    XCTAssertEqual(w.baroMaxAltM, 3.1, "l'apice dentro il secondo non va più perso")
  }

  func testMinAndMaxResetEveryWindowWhileLastAltitudeSurvives() {
    var agg = ImuAggregator()
    _ = agg.add(vertG: 1.0, altM: 5.0, tMs: 0)
    _ = agg.add(vertG: 1.0, altM: 1.0, tMs: 500)
    let first = agg.add(vertG: 1.0, altM: nil, tMs: 1000) // chiude la finestra 0
    XCTAssertEqual(first?.baroMinAltM, 1.0)
    XCTAssertEqual(first?.baroMaxAltM, 5.0)

    let second = agg.flush()!
    XCTAssertEqual(second.baroAltM, 1.0, "quota non aggiornata: resta l'ultima nota")
    XCTAssertNil(second.baroMinAltM, "nessuna quota misurata in questa finestra: non se ne inventa una")
    XCTAssertNil(second.baroMaxAltM)
  }
}
