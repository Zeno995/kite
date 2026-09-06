import XCTest
@testable import KiteWatchCore

final class LocationSampleMapperTests: XCTestCase {
  let start = Date(timeIntervalSince1970: 1_785_580_200) // 2026-08-01T10:30:00Z

  func fix(_ dtS: Double, lat: Double = 43.0, lon: Double = 10.0,
           speed: Double = 5.0, acc: Double = 4.0) -> GpsFix {
    GpsFix(timestamp: start.addingTimeInterval(dtS), lat: lat, lon: lon,
           speedMs: speed, horizontalAccuracyM: acc)
  }

  // A5: fix in cache anteriore allo start → scartato, non clampato a tMs 0
  func testFixBeforeStartIsDropped() {
    let out = LocationSampleMapper.map(fixes: [fix(-120, lat: 43.2, lon: 10.2)],
                                       startDate: start, now: start, previous: nil)
    XCTAssertTrue(out.isEmpty)
  }

  // A5: fix più vecchio di maxFixAgeS rispetto a `now` → scartato
  func testStaleFixIsDropped() {
    let now = start.addingTimeInterval(30)
    let out = LocationSampleMapper.map(fixes: [fix(20)], startDate: start, now: now, previous: nil)
    XCTAssertTrue(out.isEmpty, "fix di 10 s fa: oltre maxFixAgeS=\(LocationSampleMapper.maxFixAgeS)")
    let fresh = LocationSampleMapper.map(fixes: [fix(28)], startDate: start, now: now, previous: nil)
    XCTAssertEqual(fresh.map { $0.tMs }, [28_000])
  }

  // A30: ogni fix del batch produce un sample, in ordine
  func testEveryFixInBatchIsEmitted() {
    let out = LocationSampleMapper.map(fixes: [fix(1), fix(2), fix(3)],
                                       startDate: start, now: start.addingTimeInterval(3), previous: nil)
    XCTAssertEqual(out.map { $0.tMs }, [1000, 2000, 3000])
  }

  // N232: speed < 0 → derivata da haversine/dt rispetto al sample precedente
  func testInvalidSpeedIsDerivedFromPreviousSample() {
    let prev = LocationSample(tMs: 1000, lat: 43.0, lon: 10.0, speedMs: 5, accuracyM: 4)
    // 0.0001° lat ≈ 11.1 m in 1 s → ~11.1 m/s
    let out = LocationSampleMapper.map(fixes: [fix(2, lat: 43.0001, speed: -1)],
                                       startDate: start, now: start.addingTimeInterval(2), previous: prev)
    XCTAssertEqual(out.count, 1)
    XCTAssertEqual(out[0].speedMs, 11.1, accuracy: 0.2)
  }

  // N232: speed < 0 senza precedente → fix scartato (mai uno 0 inventato)
  func testInvalidSpeedWithoutPreviousIsDropped() {
    let out = LocationSampleMapper.map(fixes: [fix(2, speed: -1)],
                                       startDate: start, now: start.addingTimeInterval(2), previous: nil)
    XCTAssertTrue(out.isEmpty)
  }

  // accuracy < 0 → nil (contratto invariato)
  func testNegativeAccuracyBecomesNil() {
    let out = LocationSampleMapper.map(fixes: [fix(1, acc: -1)],
                                       startDate: start, now: start.addingTimeInterval(1), previous: nil)
    XCTAssertNil(out[0].accuracyM)
  }

  // N232: buco GPS lungo → niente derivazione, il fix è scartato
  // (dist/60s sarebbe una media sul buco, non una velocità istantanea).
  func testInvalidSpeedWithStalePreviousIsDropped() {
    let prev = LocationSample(tMs: 1000, lat: 43.0, lon: 10.0, speedMs: 5, accuracyM: 4)
    let out = LocationSampleMapper.map(fixes: [fix(70, lat: 43.0050, speed: -1)],
                                       startDate: start, now: start.addingTimeInterval(70),
                                       previous: prev)
    XCTAssertTrue(out.isEmpty, "gap 69 s > maxDerivationGapS=\(LocationSampleMapper.maxDerivationGapS)")
  }

  // il gap massimo è inclusivo: esattamente maxDerivationGapS → si deriva
  func testInvalidSpeedAtMaxGapIsDerived() {
    let prev = LocationSample(tMs: 1000, lat: 43.0, lon: 10.0, speedMs: 5, accuracyM: 4)
    // 0.0001° lat ≈ 11.1 m in 5 s → ~2.2 m/s
    let out = LocationSampleMapper.map(fixes: [fix(6, lat: 43.0001, speed: -1)],
                                       startDate: start, now: start.addingTimeInterval(6),
                                       previous: prev)
    XCTAssertEqual(out.count, 1)
    XCTAssertEqual(out[0].speedMs, 2.22, accuracy: 0.05)
  }

  // dopo un buco lungo un fix con speed VALIDA passa comunque: il cap tocca
  // solo la derivazione, non il fix misurato.
  func testValidSpeedAfterLongGapIsKept() {
    let prev = LocationSample(tMs: 1000, lat: 43.0, lon: 10.0, speedMs: 5, accuracyM: 4)
    let out = LocationSampleMapper.map(fixes: [fix(70, lat: 43.0050, speed: 8)],
                                       startDate: start, now: start.addingTimeInterval(70),
                                       previous: prev)
    XCTAssertEqual(out.map { $0.tMs }, [70_000])
    XCTAssertEqual(out[0].speedMs, 8)
  }

  // il gap si misura sull'ultimo sample EMESSO: dentro il batch la catena
  // riparte dal fix valido, quindi il successivo si deriva di nuovo.
  func testGapIsMeasuredAgainstLastEmittedSample() {
    let prev = LocationSample(tMs: 1000, lat: 43.0, lon: 10.0, speedMs: 5, accuracyM: 4)
    let out = LocationSampleMapper.map(
      fixes: [fix(70, lat: 43.0050, speed: -1),   // scartato: gap 69 s
              fix(71, lat: 43.0050, speed: 8),    // valido, riapre la catena
              fix(72, lat: 43.0051, speed: -1)],  // derivato su 1 s
      startDate: start, now: start.addingTimeInterval(72), previous: prev)
    XCTAssertEqual(out.map { $0.tMs }, [71_000, 72_000])
    XCTAssertEqual(out[1].speedMs, 11.1, accuracy: 0.2)
  }

  func testHaversineKnownDistance() {
    // 1° di latitudine ≈ 111.19 km
    XCTAssertEqual(Geo.haversineM(43, 10, 44, 10), 111_195, accuracy: 100)
  }
}
