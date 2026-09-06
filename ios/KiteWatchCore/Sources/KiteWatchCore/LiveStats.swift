import Foundation

/// Stato dell'aggancio GPS mostrato al polso (N157/N59): un rider allo spot
/// deve poter distinguere "sto cercando il fix" da "app bloccata".
public enum GpsQuality: Equatable {
  /// Nessun fix da inizio sessione (cold fix, tipicamente 30-60 s).
  case searching
  /// Fix ricevuto ma più vecchio di `gpsLostAfterMs` (dropout in acqua).
  case lost
  /// Fix recente ma impreciso, accuratezza sconosciuta, oppure fix preciso ma
  /// più vecchio di `gpsFixStaleAfterMs` (ultima posizione nota, non attuale).
  case weak
  /// Fix recente entro `gpsGoodAccuracyM`.
  case good

  public static func evaluate(lastFixAgeMs: Int?, accuracyM: Double?) -> GpsQuality {
    guard let age = lastFixAgeMs else { return .searching }
    if age > WatchThresholds.gpsLostAfterMs { return .lost }
    // Un fix stantio non è "buono" per quanto preciso fosse quando è arrivato:
    // è la stessa soglia oltre cui la velocità smette di alimentare la UI, e
    // le due non devono raccontare cose diverse (icona verde + velocità "—").
    if age > WatchThresholds.gpsFixStaleAfterMs { return .weak }
    guard let accuracy = accuracyM, accuracy <= WatchThresholds.gpsGoodAccuracyM else { return .weak }
    return .good
  }
}

/// Istantanea live per la UI, emessa a 1 Hz (ui-spec §1.7: "Watch redraws at
/// 1 Hz — never faster"). `speedMs` è opzionale per contratto: senza un fix
/// recente la velocità è ignota e la view mostra "—", mai uno 0 inventato
/// (regola data honesty).
public struct LiveSnapshot: Equatable {
  public let elapsedS: Int
  public let speedMs: Double?
  public let distanceM: Double
  public let gps: GpsQuality

  public init(elapsedS: Int, speedMs: Double?, distanceM: Double, gps: GpsQuality) {
    self.elapsedS = elapsedS; self.speedMs = speedMs
    self.distanceM = distanceM; self.gps = gps
  }
}

/// Formattazione durata (N164): mm:ss sotto l'ora, h:mm:ss da un'ora in su —
/// una sessione di 5h non può leggersi "300:00".
public enum DurationFormat {
  public static func hms(_ seconds: Int) -> String {
    let total = max(0, seconds)
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s)
                 : String(format: "%02d:%02d", m, s)
  }
}

/// N158: throttle degli haptic di salto. Due salti ravvicinati (o un doppio
/// rilevamento) non devono produrre una raffica di vibrazioni.
public struct HapticThrottle {
  private let minIntervalMs: Int
  private var lastFiredTMs: Int?

  public init(minIntervalMs: Int = WatchThresholds.jumpHapticMinIntervalMs) {
    self.minIntervalMs = minIntervalMs
  }

  public mutating func allow(tMs: Int) -> Bool {
    if let last = lastFiredTMs, tMs - last < minIntervalMs { return false }
    lastFiredTMs = tMs
    return true
  }
}
