import Foundation

/// Distanza percorsa nella sessione: somma degli archi haversine fra fix GPS
/// consecutivi e utilizzabili, esattamente come `lib/metrics/track_distance.dart`
/// lato iPhone (N165). Prima il recorder accumulava `speedMs * dt`: due numeri
/// diversi per la stessa sessione — quello del polso sistematicamente più alto,
/// perché la velocità dell'ultimo fix veniva integrata su tutto l'intervallo
/// anche quando il rider aveva rallentato o girato.
///
/// Regola (identica sui due lati, soglie in `WatchThresholds` /
/// `lib/metrics/thresholds.dart`, uguaglianza dei valori verificata da
/// `test/metrics/track_distance_test.dart` e del risultato da
/// `test/fixtures/cross/gps_dropout_track.json`):
/// 1. un fix senza accuratezza (coordinata dichiarata non valida dal mapper),
///    con accuratezza peggiore di `maxGpsAccuracyM`, o con velocità fuori dal
///    dominio fisico, è ignorato — non è un capo di segmento e non spezza la
///    catena (è ciò che fa `cleanTrack` prima di `computeSpeedStats`);
/// 2. il segmento fra l'ultimo fix buono e quello corrente conta solo se il
///    tempo avanza, il buco resta entro `maxSampleGapMs` (A53: sopra, del
///    tratto non si sa nulla e la corda non lo stima) e la velocità è almeno
///    `idleSpeedMs` (A54: da fermo lo spostamento fra due fix è jitter GPS).
public struct DistanceAccumulator {
  public private(set) var totalM: Double = 0

  private var lastTMs: Int?
  private var lastLat: Double = 0
  private var lastLon: Double = 0

  public init() {}

  /// Stesso predicato del filtro punto-punto di `cleanTrack`.
  public static func usable(speedMs: Double, accuracyM: Double?) -> Bool {
    guard let acc = accuracyM, acc <= WatchThresholds.maxGpsAccuracyM else { return false }
    return speedMs >= 0 && speedMs <= WatchThresholds.maxPlausibleSpeedMs
  }

  @discardableResult
  public mutating func add(tMs: Int, lat: Double, lon: Double,
                           speedMs: Double, accuracyM: Double?) -> Double {
    guard Self.usable(speedMs: speedMs, accuracyM: accuracyM) else { return totalM }
    if let prevTMs = lastTMs {
      let dtMs = tMs - prevTMs
      if dtMs > 0, dtMs <= WatchThresholds.maxSampleGapMs,
         speedMs >= WatchThresholds.idleSpeedMs {
        totalM += Geo.haversineM(lastLat, lastLon, lat, lon)
      }
    }
    // L'ancora avanza anche quando il segmento non conta (buco, fermo,
    // campione arretrato): il fix è comunque la posizione nota più recente,
    // come lo è `last` nel ciclo di `trackDistanceM`.
    lastTMs = tMs; lastLat = lat; lastLon = lon
    return totalM
  }

  @discardableResult
  public mutating func add(_ sample: LocationSample) -> Double {
    add(tMs: sample.tMs, lat: sample.lat, lon: sample.lon,
        speedMs: sample.speedMs, accuracyM: sample.accuracyM)
  }

  public mutating func reset() {
    totalM = 0; lastTMs = nil; lastLat = 0; lastLon = 0
  }

  /// Dimentica l'ancora tenendo il totale: il prossimo fix è solo un capo
  /// nuovo, e il segmento che lo unisce al passato NON viene mai contato,
  /// qualunque `dt` risulti fra i due.
  ///
  /// Serve dove il buco è noto per costruzione ma la sua durata non è
  /// misurabile dai `tMs`: la ripresa post-crash (`SessionRecorder.resume`).
  /// Lì i nuovi campioni sono traslati di `tMsOffset`, che vale
  /// `max(lastTMs, elapsedMs)`; se `startedAt` non è parsabile o l'orologio
  /// di sistema è stato spostato indietro, `tMsOffset` collassa su `lastTMs`
  /// e il primo fix dopo la ripresa dista un secondo dall'ultimo fix
  /// pre-crash — sotto `maxSampleGapMs`, quindi la corda che scavalca tutto
  /// l'outage verrebbe sommata come se fosse un tratto misurato. Affidare la
  /// protezione al solo confronto dei `tMs` significa fidarsi di un orologio
  /// che in quel percorso è per ipotesi inaffidabile.
  public mutating func breakChain() {
    lastTMs = nil; lastLat = 0; lastLon = 0
  }

  /// Ricostruisce lo stato da una traccia già acquisita (recovery post-crash:
  /// `SessionRecorder.resume`), lasciando l'accumulatore pronto a proseguire.
  public mutating func rebuild(from track: [TrackPoint]) {
    reset()
    for p in track {
      add(tMs: p.tMs, lat: p.lat, lon: p.lon, speedMs: p.speedMs, accuracyM: p.accuracyM)
    }
  }

  /// Distanza di una traccia completa (riassunto di fine sessione).
  public static func totalM(track: [TrackPoint]) -> Double {
    var a = DistanceAccumulator()
    a.rebuild(from: track)
    return a.totalM
  }
}
