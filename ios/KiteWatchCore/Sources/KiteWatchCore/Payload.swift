import Foundation

public enum Sport: String, Codable, Equatable {
  case kite, wing
}

public struct TrackPoint: Codable, Equatable {
  public let tMs: Int
  public let lat: Double
  public let lon: Double
  public let speedMs: Double
  public let accuracyM: Double?
  public let baroAltM: Double?

  public init(tMs: Int, lat: Double, lon: Double, speedMs: Double,
              accuracyM: Double? = nil, baroAltM: Double? = nil) {
    self.tMs = tMs; self.lat = lat; self.lon = lon
    self.speedMs = speedMs; self.accuracyM = accuracyM; self.baroAltM = baroAltM
  }
}

public struct ImuWindow: Codable, Equatable {
  public let tMs: Int
  public let vertPeakG: Double
  public let vertRmsG: Double
  /// Quota dell'ULTIMO campione della finestra (sample-and-hold). `nil` se il
  /// barometro non ha mai prodotto una lettura in questa sessione.
  public let baroAltM: Double?
  /// Quota minima e massima **misurate dentro la finestra**. Servono al
  /// refiner Dart: il minimo del secondo di stacco è la quota a terra prima
  /// del pop, il massimo dei secondi di volo è l'apice. `nil` quando in
  /// quella finestra non è arrivata nessuna lettura barometrica.
  public let baroMinAltM: Double?
  public let baroMaxAltM: Double?

  public init(tMs: Int, vertPeakG: Double, vertRmsG: Double, baroAltM: Double?,
              baroMinAltM: Double? = nil, baroMaxAltM: Double? = nil) {
    self.tMs = tMs; self.vertPeakG = vertPeakG
    self.vertRmsG = vertRmsG; self.baroAltM = baroAltM
    self.baroMinAltM = baroMinAltM; self.baroMaxAltM = baroMaxAltM
  }
}

public struct Jump: Codable, Equatable {
  public let tTakeoffMs: Int
  public let airtimeMs: Int
  public let heightM: Double
  public let landingPeakG: Double

  public init(tTakeoffMs: Int, airtimeMs: Int, heightM: Double, landingPeakG: Double) {
    self.tTakeoffMs = tTakeoffMs; self.airtimeMs = airtimeMs
    self.heightM = heightM; self.landingPeakG = landingPeakG
  }
}

public struct SessionSummary: Codable, Equatable {
  public let id: String
  public let sport: Sport
  /// ISO-8601 UTC con millisecondi e suffisso Z: deve combaciare con
  /// DateTime.parse/toIso8601String lato Dart.
  public let startedAt: String
  public let durationS: Int
  /// N317: `false` quando il barometro non ha prodotto nessuna lettura
  /// (CMAltimeter non disponibile o "Movimento e fitness" negato). Le altezze
  /// dei salti di questa sessione NON sono misurate e non vanno mostrate.
  /// Default `true` per non toccare i call site esistenti (test/fixture).
  public let baroAvailable: Bool
  /// `WKInterfaceDevice.current().model` (es. "Apple Watch Ultra 2"); nil
  /// per payload di versioni precedenti — la chiave manca dal JSON quando
  /// nil (Codable sintetizzato usa encodeIfPresent per gli Optional).
  public let deviceModel: String?

  public init(id: String, sport: Sport, startedAt: String, durationS: Int,
              baroAvailable: Bool = true, deviceModel: String? = nil) {
    self.id = id; self.sport = sport
    self.startedAt = startedAt; self.durationS = durationS
    self.baroAvailable = baroAvailable
    self.deviceModel = deviceModel
  }

  /// Decodifica tollerante: un payload scritto prima che il campo esistesse
  /// (o dal lato Dart, che lo omette allo stesso modo) viene da un watch con
  /// il barometro attivo — è l'unico caso in cui quei payload nascevano.
  /// Il `Decodable` sintetizzato fallirebbe invece l'intera sessione.
  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    sport = try c.decode(Sport.self, forKey: .sport)
    startedAt = try c.decode(String.self, forKey: .startedAt)
    durationS = try c.decode(Int.self, forKey: .durationS)
    baroAvailable = try c.decodeIfPresent(Bool.self, forKey: .baroAvailable) ?? true
    deviceModel = try c.decodeIfPresent(String.self, forKey: .deviceModel)
  }
}

public struct WatchPayload: Codable, Equatable {
  public static let supportedSchemaVersion = 1

  public let schemaVersion: Int
  public let summary: SessionSummary
  public let track: [TrackPoint]
  public let imu: [ImuWindow]
  public let jumpsOnDevice: [Jump]

  public init(summary: SessionSummary, track: [TrackPoint],
              imu: [ImuWindow], jumpsOnDevice: [Jump]) {
    self.schemaVersion = Self.supportedSchemaVersion
    self.summary = summary; self.track = track
    self.imu = imu; self.jumpsOnDevice = jumpsOnDevice
  }

  public func jsonData() throws -> Data {
    let enc = JSONEncoder()
    enc.outputFormatting = [.sortedKeys]
    return try enc.encode(self)
  }
}

public enum Iso8601Millis {
  private static func formatter() -> ISO8601DateFormatter {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    f.timeZone = TimeZone(identifier: "UTC")
    return f
  }

  public static func format(_ date: Date) -> String {
    formatter().string(from: date)
  }

  /// Inverso di `format`. `nil` se la stringa non è nel formato atteso: chi
  /// chiama deve avere un fallback esplicito, mai un valore inventato.
  public static func parse(_ string: String) -> Date? {
    formatter().date(from: string)
  }
}
