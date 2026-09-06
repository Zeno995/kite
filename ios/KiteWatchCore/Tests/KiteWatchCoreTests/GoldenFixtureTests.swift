import XCTest
@testable import KiteWatchCore

/// Le stesse fixture che `flutter test` legge da `test/fixtures/golden/`
/// (spec §10: "algoritmo salti Swift con stesse fixture condivise"): qui si
/// verifica che il payload prodotto dal watch sia decodificabile dal tipo
/// Swift e che, dove esiste lo stream 50 Hz grezzo, `JumpDetector` riproduca
/// esattamente i salti della verità misurata.
final class GoldenFixtureTests: XCTestCase {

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
}
