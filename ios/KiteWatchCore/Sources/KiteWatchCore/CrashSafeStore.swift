import Foundation

public struct SessionSummaryDraft: Codable, Equatable {
  public let id: String
  public let sport: Sport
  public let startedAt: String
  public init(id: String, sport: Sport, startedAt: String) {
    self.id = id; self.sport = sport; self.startedAt = startedAt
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
  /// File di backing. Pubblico perché il chiamante deve poter riconoscere lo
  /// store della sessione VIVA ed escluderlo dalla sweep di recovery, che
  /// altrimenti lo enqueue-erebbe e lo cancellerebbe sotto i piedi.
  public let fileURL: URL
  private var buffer: [StoreEvent] = []
  private let encoder = JSONEncoder()

  public init(fileURL: URL) {
    self.fileURL = fileURL
  }

  public func append(_ e: StoreEvent) {
    buffer.append(e)
  }

  public func flush() throws {
    guard !buffer.isEmpty else { return }
    var data = Data()
    for e in buffer {
      data.append(try encoder.encode(e))
      data.append(0x0A)
    }
    if FileManager.default.fileExists(atPath: fileURL.path) {
      let h = try FileHandle(forWritingTo: fileURL)
      defer { try? h.close() }
      h.seekToEndOfFile()
      // `write(contentsOf:)` (Foundation, watchOS 6.2+/iOS 13.4+, verificato
      // sullo swiftinterface dell'SDK locale) al posto del legacy
      // `write(_:)`: quest'ultimo, su fallimento (es. disco pieno), lancia
      // un'eccezione Objective-C non catturabile da Swift — crash garantito
      // invece di un `Error` gestibile. Stesso comportamento altrimenti:
      // `flush()` è già `throws`, quindi l'errore propaga normalmente.
      try h.write(contentsOf: data)
    } else {
      try data.write(to: fileURL, options: .atomic)
    }
    buffer.removeAll()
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
