import Foundation

/// Fix GPS grezzo, indipendente da CoreLocation (testabile su macOS).
public struct GpsFix: Equatable {
  public let timestamp: Date
  public let lat: Double
  public let lon: Double
  /// < 0 = non disponibile (contratto CLLocation.speed).
  public let speedMs: Double
  /// < 0 = non valida (contratto CLLocation.horizontalAccuracy).
  public let horizontalAccuracyM: Double

  public init(timestamp: Date, lat: Double, lon: Double, speedMs: Double, horizontalAccuracyM: Double) {
    self.timestamp = timestamp; self.lat = lat; self.lon = lon
    self.speedMs = speedMs; self.horizontalAccuracyM = horizontalAccuracyM
  }
}

/// Mappa un batch CLLocation → LocationSample (audit A5/A30/N232):
/// - scarta i fix antecedenti a `startDate` (fix in cache di casa) e quelli
///   più vecchi di `maxFixAgeS` rispetto a `now`;
/// - emette UN sample per fix, nell'ordine di consegna;
/// - speed < 0: derivata da haversine/dt sul sample precedente; senza
///   precedente, o se il precedente dista più di `maxDerivationGapS`, il fix
///   viene scartato (mai uno 0 inventato, mai una media su un buco GPS).
public enum LocationSampleMapper {
  public static let maxFixAgeS = 5.0
  /// Gap massimo fra il sample precedente e il fix per poter derivare la
  /// velocità. `prev` è l'ultimo sample EMESSO e sopravvive a un buco GPS di
  /// durata arbitraria (polso sott'acqua, tunnel): oltre questa soglia
  /// `dist/dt` sarebbe una media sul buco, non una velocità istantanea
  /// misurata, con semantica diversa dagli altri punti (data honesty).
  public static let maxDerivationGapS = maxFixAgeS
  /// Velocità derivata oltre questa soglia = fix implausibile. Una sola
  /// dichiarazione del valore, in `WatchThresholds` (gemello di
  /// kMaxPlausibleSpeedMs Dart): la stessa soglia filtra anche la distanza.
  public static let maxPlausibleSpeedMs = WatchThresholds.maxPlausibleSpeedMs

  public static func map(fixes: [GpsFix], startDate: Date, now: Date,
                         previous: LocationSample?) -> [LocationSample] {
    var out: [LocationSample] = []
    var prev = previous
    for fix in fixes {
      let dt = fix.timestamp.timeIntervalSince(startDate)
      guard dt >= 0 else { continue }
      guard now.timeIntervalSince(fix.timestamp) <= maxFixAgeS else { continue }
      let tMs = Int(dt * 1000)
      let accuracyM: Double? = fix.horizontalAccuracyM < 0 ? nil : fix.horizontalAccuracyM

      var speedMs = fix.speedMs
      if speedMs < 0 {
        guard let p = prev, tMs > p.tMs,
              tMs - p.tMs <= Int(maxDerivationGapS * 1000) else { continue }
        let dist = Geo.haversineM(p.lat, p.lon, fix.lat, fix.lon)
        speedMs = dist / (Double(tMs - p.tMs) / 1000)
        guard speedMs <= maxPlausibleSpeedMs else { continue }
      }
      let sample = LocationSample(tMs: tMs, lat: fix.lat, lon: fix.lon,
                                  speedMs: speedMs, accuracyM: accuracyM)
      out.append(sample)
      prev = sample
    }
    return out
  }
}
