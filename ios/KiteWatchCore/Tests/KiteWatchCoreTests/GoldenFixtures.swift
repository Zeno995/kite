import Foundation
import KiteWatchCore

/// Errori del loader: cartella nel posto sbagliato o file malformato sono
/// fallimenti duri, mai uno skip silenzioso (il Dart si comporta allo stesso
/// modo — `test/fixtures/golden.dart`).
enum GoldenFixturesError: Error, CustomStringConvertible {
  case directoryMissing(URL)
  case missingPayload(String)
  case malformedImuLine(file: String, line: Int, detail: String)

  var description: String {
    switch self {
    case let .directoryMissing(url):
      return """
      cartella dei golden non trovata: \(url.path). Non è "nessun golden \
      registrato": è il loader che guarda nel posto sbagliato (cartella \
      spostata o rinominata rispetto a #filePath). Aggiornare \
      GoldenFixtures.directory.
      """
    case let .missingPayload(file):
      return "\(file): manca la chiave 'payload'"
    case let .malformedImuLine(file, line, detail):
      return "\(file): riga IMU \(line) malformata (\(detail))"
    }
  }
}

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
  /// → cinque livelli sopra c'è `<repo>`.
  static var directory: URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()   // KiteWatchCoreTests
      .deletingLastPathComponent()   // Tests
      .deletingLastPathComponent()   // KiteWatchCore
      .deletingLastPathComponent()   // ios
      .deletingLastPathComponent()   // <repo>
      .appendingPathComponent("test/fixtures/golden")
  }

  /// `true` solo se `directory` esiste ed è una cartella. Cartella vuota e
  /// cartella assente restano distinte: la prima è uno skip legittimo (nessun
  /// golden registrato, field test E13), la seconda un errore.
  static var directoryExists: Bool { exists(directory) }

  private static func exists(_ url: URL) -> Bool {
    var isDir: ObjCBool = false
    let ok = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
    return ok && isDir.boolValue
  }

  /// `dir` serve solo ai test di questo loader (cartella inesistente, riga IMU
  /// malformata): in produzione è sempre `GoldenFixtures.directory`.
  static func sessions(in dir: URL = GoldenFixtures.directory) throws -> [GoldenSession] {
    guard exists(dir) else { throw GoldenFixturesError.directoryMissing(dir) }
    // contentsOfDirectory propaga l'errore se la cartella è illeggibile:
    // anche quello deve essere visibile, non uno skip.
    let entries = try FileManager.default.contentsOfDirectory(at: dir,
                                                             includingPropertiesForKeys: nil)
    let jsons = entries
      .filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasSuffix(".imu.jsonl") }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }

    return try jsons.map { url in
      let data = try Data(contentsOf: url)
      guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let payloadObj = root["payload"]
      else { throw GoldenFixturesError.missingPayload(url.lastPathComponent) }
      let payloadData = try JSONSerialization.data(withJSONObject: payloadObj)
      let payload = try JSONDecoder().decode(WatchPayload.self, from: payloadData)
      let name = url.deletingPathExtension().lastPathComponent
      let rawURL = dir.appendingPathComponent("\(name).imu.jsonl")
      return GoldenSession(name: name,
                           payload: payload,
                           truth: (root["truth"] as? [String: Any]) ?? [:],
                           rawImu: try rawImu(at: rawURL))
    }
  }

  /// Parse dello stream IMU 50 Hz grezzo. Una riga malformata è un errore, non
  /// una riga da saltare: se il Dart (`golden.dart`) lancia sullo stesso file e
  /// lo Swift lo ignora, i due lati non stanno più leggendo gli stessi dati e
  /// il replay del `JumpDetector` fallirebbe con un conteggio fuorviante.
  private static func rawImu(at url: URL) throws -> [ImuSample] {
    guard FileManager.default.fileExists(atPath: url.path) else { return [] }
    let text = try String(contentsOf: url, encoding: .utf8)
    let file = url.lastPathComponent
    var samples: [ImuSample] = []
    for (index, rawLine) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      if line.isEmpty { continue }
      let number = index + 1
      let object: Any
      do {
        object = try JSONSerialization.jsonObject(with: Data(line.utf8))
      } catch {
        throw GoldenFixturesError.malformedImuLine(file: file, line: number,
                                                   detail: "JSON illeggibile: \(error)")
      }
      guard let obj = object as? [String: Any] else {
        throw GoldenFixturesError.malformedImuLine(file: file, line: number,
                                                   detail: "non è un oggetto JSON")
      }
      guard let tMs = obj["tMs"] as? NSNumber else {
        throw GoldenFixturesError.malformedImuLine(file: file, line: number,
                                                   detail: "'tMs' assente o non numerico")
      }
      guard let vertG = obj["vertG"] as? NSNumber else {
        throw GoldenFixturesError.malformedImuLine(file: file, line: number,
                                                   detail: "'vertG' assente o non numerico")
      }
      var altM: Double?
      if let alt = obj["altM"], !(alt is NSNull) {
        guard let altNumber = alt as? NSNumber else {
          throw GoldenFixturesError.malformedImuLine(file: file, line: number,
                                                     detail: "'altM' non numerico")
        }
        altM = altNumber.doubleValue
      }
      // `.rounded()` come il Dart (`(m['tMs'] as num).round()`): stessi byte,
      // stessi campioni.
      samples.append(ImuSample(tMs: Int(tMs.doubleValue.rounded()),
                               vertG: vertG.doubleValue,
                               altM: altM))
    }
    return samples
  }
}
