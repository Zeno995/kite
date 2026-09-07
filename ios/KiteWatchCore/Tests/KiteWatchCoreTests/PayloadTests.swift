import XCTest
@testable import KiteWatchCore

final class PayloadTests: XCTestCase {
  func makePayload() -> WatchPayload {
    WatchPayload(
      summary: SessionSummary(id: "abc-123", sport: .kite,
                              startedAt: "2026-08-01T10:30:00.000Z", durationS: 3600,
                              deviceModel: "Apple Watch Ultra 2"),
      track: [TrackPoint(tMs: 0, lat: 43.0, lon: 10.0, speedMs: 8.5, accuracyM: 5.0, baroAltM: 0.0),
              TrackPoint(tMs: 1000, lat: 43.0001, lon: 10.0, speedMs: 9.0)],
      imu: [ImuWindow(tMs: 0, vertPeakG: 1.1, vertRmsG: 0.3, baroAltM: 0.0)],
      jumpsOnDevice: [Jump(tTakeoffMs: 500, airtimeMs: 800, heightM: 2.5, landingPeakG: 3.2)])
  }

  func testGoldenKeysMatchDartSchema() throws {
    let data = try makePayload().jsonData()
    let obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    XCTAssertEqual(obj["schemaVersion"] as? Int, 1)
    let summary = obj["summary"] as! [String: Any]
    XCTAssertEqual(summary["id"] as? String, "abc-123")
    XCTAssertEqual(summary["sport"] as? String, "kite")
    XCTAssertEqual(summary["startedAt"] as? String, "2026-08-01T10:30:00.000Z")
    XCTAssertEqual(summary["durationS"] as? Int, 3600)
    XCTAssertEqual(summary["deviceModel"] as? String, "Apple Watch Ultra 2")
    let track = obj["track"] as! [[String: Any]]
    XCTAssertEqual(track.count, 2)
    XCTAssertEqual(track[0]["tMs"] as? Int, 0)
    XCTAssertEqual(track[0]["speedMs"] as? Double, 8.5)
    XCTAssertEqual(track[0]["accuracyM"] as? Double, 5.0)
    let imu = obj["imu"] as! [[String: Any]]
    XCTAssertEqual(imu[0]["vertPeakG"] as? Double, 1.1)
    XCTAssertEqual(imu[0]["vertRmsG"] as? Double, 0.3)
    let jumps = obj["jumpsOnDevice"] as! [[String: Any]]
    XCTAssertEqual(jumps[0]["tTakeoffMs"] as? Int, 500)
    XCTAssertEqual(jumps[0]["airtimeMs"] as? Int, 800)
    XCTAssertEqual(jumps[0]["landingPeakG"] as? Double, 3.2)
  }

  func testRoundTrip() throws {
    let p = makePayload()
    let back = try JSONDecoder().decode(WatchPayload.self, from: p.jsonData())
    XCTAssertEqual(back, p)
  }

  func testIso8601MillisFormat() {
    let date = Date(timeIntervalSince1970: 1_785_580_200) // 2026-08-01T10:30:00Z
    XCTAssertEqual(Iso8601Millis.format(date), "2026-08-01T10:30:00.000Z")
  }

  /// N317: il flag di sessione viaggia nel JSON e un payload scritto prima
  /// che il campo esistesse si legge come "barometro c'era" — è ciò che era
  /// vero per ogni watch che li ha prodotti.
  func testBaroAvailableIsEncodedAndDefaultsToTrueWhenTheKeyIsMissing() throws {
    let data = try makePayload().jsonData()
    let obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    XCTAssertEqual((obj["summary"] as! [String: Any])["baroAvailable"] as? Bool, true)

    var legacy = obj
    var summary = legacy["summary"] as! [String: Any]
    summary.removeValue(forKey: "baroAvailable")
    legacy["summary"] = summary
    let legacyData = try JSONSerialization.data(withJSONObject: legacy)
    let decoded = try JSONDecoder().decode(WatchPayload.self, from: legacyData)
    XCTAssertTrue(decoded.summary.baroAvailable)

    let denied = SessionSummary(id: "no-baro", sport: .kite,
                                startedAt: "2026-08-01T10:30:00.000Z", durationS: 10,
                                baroAvailable: false)
    let back = try JSONDecoder().decode(SessionSummary.self,
                                        from: try JSONEncoder().encode(denied))
    XCTAssertFalse(back.baroAvailable)
  }

  func testDeviceModelIsOptionalOnDecode() throws {
    // Payload scritto da una watch app precedente (senza deviceModel):
    // deve ancora decodificare, deviceModel nil.
    let json = """
    {"schemaVersion":1,"summary":{"id":"old-1","sport":"wing","startedAt":"2026-08-01T10:30:00.000Z","durationS":60},
     "track":[],"imu":[],"jumpsOnDevice":[]}
    """
    let back = try JSONDecoder().decode(WatchPayload.self, from: Data(json.utf8))
    XCTAssertNil(back.summary.deviceModel)
  }

  func testWingSportName() throws {
    let data = try JSONEncoder().encode(Sport.wing)
    XCTAssertEqual(String(data: data, encoding: .utf8), "\"wing\"")
  }
}
