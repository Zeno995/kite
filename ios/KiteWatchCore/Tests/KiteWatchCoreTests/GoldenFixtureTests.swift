import XCTest
@testable import KiteWatchCore

/// Le stesse fixture che `flutter test` legge da `test/fixtures/golden/`
/// (spec §10: "algoritmo salti Swift con stesse fixture condivise"): qui si
/// verifica che il payload prodotto dal watch sia decodificabile dal tipo
/// Swift e che, dove esiste lo stream 50 Hz grezzo, `JumpDetector` riproduca
/// esattamente i salti della verità misurata.
final class GoldenFixtureTests: XCTestCase {

  /// Senza questo test uno skip "nessun golden" sarebbe indistinguibile da un
  /// loader che risolve `#filePath` su una cartella che non esiste più: i test
  /// golden resterebbero skipped per sempre senza che nessuno se ne accorga.
  func testGoldenDirectoryIsWhereTheLoaderLooks() throws {
    let dir = GoldenFixtures.directory
    XCTAssertTrue(GoldenFixtures.directoryExists,
                  "cartella dei golden non trovata in \(dir.path)")
    XCTAssertTrue(FileManager.default.fileExists(atPath:
                    dir.appendingPathComponent("README.md").path),
                  "la cartella trovata non è quella del protocollo: manca README.md in \(dir.path)")
  }

  func testGoldenPayloadsDecodeWithTheSwiftSchema() throws {
    let sessions = try GoldenFixtures.sessions()
    try XCTSkipIf(sessions.isEmpty,
                  "nessun golden in test/fixtures/golden/ — vedi il README (field test E13)")
    for s in sessions {
      XCTAssertFalse(s.payload.track.isEmpty, "\(s.name): traccia vuota")
      XCTAssertEqual(s.payload.schemaVersion, WatchPayload.supportedSchemaVersion, s.name)
      if let expected = s.truth["jumpCount"] as? Int {
        XCTAssertEqual(s.payload.jumpsOnDevice.count, expected, "\(s.name): salti nel payload")
      }
    }
  }

  func testJumpDetectorReplaysTheRawStream() throws {
    // `JumpDetector.add` vuole ancora `altM: Double` non opzionale (E3.9 lo
    // renderà `Double?`): finché è così solo gli stream con la quota su ogni
    // campione sono rigiocabili, e gli altri restano fuori invece di essere
    // completati con zeri inventati.
    let sessions = try GoldenFixtures.sessions()
      .filter { !$0.rawImu.isEmpty && $0.rawImu.allSatisfy { $0.altM != nil } }
    try XCTSkipIf(sessions.isEmpty, "nessun golden con stream IMU 50 Hz grezzo")
    for s in sessions {
      var detector = JumpDetector()
      var jumps: [Jump] = []
      for sample in s.rawImu {
        guard let altM = sample.altM else { continue }
        if let j = detector.add(vertG: sample.vertG, altM: altM, tMs: sample.tMs) {
          jumps.append(j)
        }
      }
      if let expected = s.truth["jumpCount"] as? Int {
        XCTAssertEqual(jumps.count, expected, "\(s.name): salti ricostruiti dallo stream grezzo")
      }
    }
  }

  // MARK: - il loader fallisce forte invece di dichiararsi vuoto

  private func makeTempDir() throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("kite-golden-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: url) }
    return url
  }

  private func writeProbeGolden(in dir: URL, imuLines: String) throws {
    let payload = WatchPayload(
      summary: SessionSummary(id: "probe", sport: .kite,
                              startedAt: "2026-08-01T10:30:00.000Z", durationS: 3),
      track: [TrackPoint(tMs: 0, lat: 43, lon: 10, speedMs: 12,
                         accuracyM: 5, baroAltM: 0)],
      imu: [ImuWindow(tMs: 0, vertPeakG: 4.5, vertRmsG: 0.1, baroAltM: 1.5)],
      jumpsOnDevice: [Jump(tTakeoffMs: 0, airtimeMs: 1600, heightM: 2.6, landingPeakG: 3.0)])
    let root: [String: Any] = [
      "payload": try JSONSerialization.jsonObject(with: payload.jsonData()),
      "truth": ["jumpCount": 1],
    ]
    try JSONSerialization.data(withJSONObject: root)
      .write(to: dir.appendingPathComponent("probe.json"))
    try imuLines.write(to: dir.appendingPathComponent("probe.imu.jsonl"),
                       atomically: true, encoding: .utf8)
  }

  func testMissingDirectoryThrowsInsteadOfReturningNoSessions() throws {
    let missing = try makeTempDir().appendingPathComponent("non-esiste")
    XCTAssertThrowsError(try GoldenFixtures.sessions(in: missing)) { error in
      guard case GoldenFixturesError.directoryMissing = error else {
        return XCTFail("errore inatteso: \(error)")
      }
    }
  }

  func testEmptyDirectoryReturnsNoSessions() throws {
    XCTAssertTrue(try GoldenFixtures.sessions(in: try makeTempDir()).isEmpty)
  }

  func testMalformedImuLineThrowsInsteadOfBeingSkipped() throws {
    let dir = try makeTempDir()
    try writeProbeGolden(in: dir, imuLines: """
    {"tMs":0,"vertG":1.0,"altM":0.0}
    {"tMs":20,"vertG":
    """)
    XCTAssertThrowsError(try GoldenFixtures.sessions(in: dir)) { error in
      guard case GoldenFixturesError.malformedImuLine = error else {
        return XCTFail("errore inatteso: \(error)")
      }
    }
  }

  func testWellFormedGoldenIsActuallyRead() throws {
    let dir = try makeTempDir()
    try writeProbeGolden(in: dir, imuLines: """
    {"tMs":0,"vertG":1.0,"altM":0.0}
    {"tMs":20,"vertG":1.4,"altM":0.1}
    """)
    let sessions = try GoldenFixtures.sessions(in: dir)
    XCTAssertEqual(sessions.count, 1)
    XCTAssertEqual(sessions[0].name, "probe")
    XCTAssertEqual(sessions[0].payload.schemaVersion, WatchPayload.supportedSchemaVersion)
    XCTAssertEqual(sessions[0].truth["jumpCount"] as? Int, 1)
    XCTAssertEqual(sessions[0].rawImu.count, 2)
    XCTAssertEqual(sessions[0].rawImu[1].tMs, 20)
    XCTAssertEqual(sessions[0].rawImu[1].altM ?? .nan, 0.1, accuracy: 1e-9)
  }
}
