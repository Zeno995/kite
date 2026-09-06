import Foundation
import KiteWatchCore

/// Legge gli stessi file di `test/fixtures/golden/` che usa `flutter test`.
/// Il percorso è risolto da `#filePath` risalendo alla root del repo, così non
/// serve dichiarare risorse in `Package.swift` né duplicare i JSON: la fixture
/// è letteralmente lo stesso byte per byte sui due lati (spec §10).
enum GoldenFixtures {

  struct ImuSample {
    let tMs: Int
    let vertG: Double
    let altM: Double?
  }

  struct GoldenSession {
    let name: String
    let payload: WatchPayload
    let truth: [String: Any]
    let rawImu: [ImuSample]
  }

  /// `<repo>/ios/KiteWatchCore/Tests/KiteWatchCoreTests/GoldenFixtures.swift`
  /// → quattro livelli sopra c'è `<repo>`.
  static var directory: URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()   // KiteWatchCoreTests
      .deletingLastPathComponent()   // Tests
      .deletingLastPathComponent()   // KiteWatchCore
      .deletingLastPathComponent()   // ios
      .deletingLastPathComponent()   // <repo>
      .appendingPathComponent("test/fixtures/golden")
  }

  static func sessions() throws -> [GoldenSession] {
    let fm = FileManager.default
    guard let entries = try? fm.contentsOfDirectory(at: directory,
                                                    includingPropertiesForKeys: nil)
    else { return [] }
    let jsons = entries
      .filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasSuffix(".imu.jsonl") }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }

    return try jsons.map { url in
      let data = try Data(contentsOf: url)
      guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let payloadObj = root["payload"]
      else { throw NSError(domain: "GoldenFixtures", code: 1,
                           userInfo: [NSLocalizedDescriptionKey:
                                        "\(url.lastPathComponent): manca la chiave 'payload'"]) }
      let payloadData = try JSONSerialization.data(withJSONObject: payloadObj)
      let payload = try JSONDecoder().decode(WatchPayload.self, from: payloadData)
      let name = url.deletingPathExtension().lastPathComponent
      let rawURL = directory.appendingPathComponent("\(name).imu.jsonl")
      var raw: [ImuSample] = []
      if let text = try? String(contentsOf: rawURL, encoding: .utf8) {
        for line in text.split(separator: "\n") where !line.isEmpty {
          guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                let tMs = obj["tMs"] as? Int, let vertG = obj["vertG"] as? Double
          else { continue }
          raw.append(ImuSample(tMs: tMs, vertG: vertG, altM: obj["altM"] as? Double))
        }
      }
      return GoldenSession(name: name,
                           payload: payload,
                           truth: (root["truth"] as? [String: Any]) ?? [:],
                           rawImu: raw)
    }
  }
}
