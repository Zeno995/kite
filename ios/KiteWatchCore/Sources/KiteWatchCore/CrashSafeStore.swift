import Foundation

public struct SessionSummaryDraft: Codable, Equatable {
  public let id: String
  public let sport: Sport
  public let startedAt: String
  /// Modello del watch che sta registrando, catturato all'avvio: il payload
  /// ricostruito dal recovery post-crash lo ritrova qui (nel live sta nel
  /// recorder). `nil` per i draft scritti prima di questo campo.
  public let deviceModel: String?
  public init(id: String, sport: Sport, startedAt: String, deviceModel: String? = nil) {
    self.id = id; self.sport = sport; self.startedAt = startedAt
    self.deviceModel = deviceModel
  }
}

public enum StoreEvent: Codable, Equatable {
  case started(SessionSummaryDraft)
  case track(TrackPoint)
  case imu(ImuWindow)
  case jump(Jump)
}

/// Persistenza crash-safe append-only in JSONL. Il chiamante decide la cadenza
/// di flush (5s da spec §4.1); recover ignora l'eventuale ultima riga troncata.
public final class CrashSafeStore {
  /// Firma dell'append su file. Iniettabile SOLO dai test, per simulare una
  /// scrittura parziale (disco pieno a metà `write`), che è esattamente il
  /// caso che `flush()` deve saper annullare.
  public typealias AppendWriter = (URL, Data) throws -> Void

  /// File di backing. Pubblico perché il chiamante deve poter riconoscere lo
  /// store della sessione VIVA ed escluderlo dalla sweep di recovery, che
  /// altrimenti lo enqueue-erebbe e lo cancellerebbe sotto i piedi.
  public let fileURL: URL
  private var buffer: [StoreEvent] = []
  private let encoder = JSONEncoder()
  private let appendWriter: AppendWriter

  public init(fileURL: URL, appendWriter: AppendWriter? = nil) {
    self.fileURL = fileURL
    self.appendWriter = appendWriter ?? Self.defaultAppend
  }

  public func append(_ e: StoreEvent) {
    buffer.append(e)
  }

  /// N230: il buffer viene svuotato solo dopo un append andato a buon fine, e
  /// su errore il file viene troncato all'offset che aveva PRIMA del flush.
  /// Senza il troncamento un write parziale (disco pieno) lascerebbe su disco
  /// mezza riga più le righe già scritte, e il retry con lo stesso buffer le
  /// riappenderebbe: eventi duplicati nel payload recuperato.
  public func flush() throws {
    guard !buffer.isEmpty else { return }
    var data = Data()
    for e in buffer {
      data.append(try encoder.encode(e))
      data.append(0x0A)
    }
    if FileManager.default.fileExists(atPath: fileURL.path) {
      let sizeBefore = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? UInt64) ?? 0
      do {
        try appendWriter(fileURL, data)
      } catch {
        // Rollback best-effort: se nemmeno il troncamento riesce, `recover`
        // scarta comunque l'ultima riga troncata, ma le righe intere già
        // scritte resterebbero duplicate. Nulla di meglio è possibile qui.
        if let h = try? FileHandle(forWritingTo: fileURL) {
          try? h.truncate(atOffset: sizeBefore)
          try? h.close()
        }
        throw error
      }
    } else {
      try data.write(to: fileURL, options: .atomic)
    }
    buffer.removeAll()
  }

  /// `write(contentsOf:)` (Foundation, watchOS 6.2+/iOS 13.4+, verificato
  /// sullo swiftinterface dell'SDK locale) al posto del legacy `write(_:)`:
  /// quest'ultimo, su fallimento (es. disco pieno), lancia un'eccezione
  /// Objective-C non catturabile da Swift — crash garantito invece di un
  /// `Error` gestibile. `flush()` è già `throws`, quindi l'errore propaga.
  private static func defaultAppend(_ url: URL, _ data: Data) throws {
    let h = try FileHandle(forWritingTo: url)
    defer { try? h.close() }
    h.seekToEndOfFile()
    try h.write(contentsOf: data)
  }

  public static func recover(fileURL: URL) -> [StoreEvent] {
    guard let data = try? Data(contentsOf: fileURL) else { return [] }
    let decoder = JSONDecoder()
    return data.split(separator: 0x0A).compactMap {
      try? decoder.decode(StoreEvent.self, from: $0)
    }
  }

  public func clear() throws {
    buffer.removeAll()
    if FileManager.default.fileExists(atPath: fileURL.path) {
      try FileManager.default.removeItem(at: fileURL)
    }
  }
}
