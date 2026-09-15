import '../domain/imu_window.dart';
import '../domain/track_point.dart';
import 'imu_index.dart';
import 'thresholds.dart';

class FoilMetrics {
  final int foilTimeS;

  /// Frazione di tempo sul foil sul solo tempo in movimento **misurato**
  /// (secondi con una finestra IMU): i secondi senza finestra non sono
  /// "fuori dal foil", sono tempo di cui non sappiamo nulla (A50).
  final double foilRatio;

  final int pumpCount;

  /// Secondi in movimento con finestra IMU disponibile (denominatore di
  /// [foilRatio]).
  final int measuredMovingS;

  /// Secondi in movimento senza finestra IMU: tempo non misurato, dichiarato
  /// invece che sommato al denominatore.
  final int unknownMovingS;

  const FoilMetrics({
    required this.foilTimeS,
    required this.foilRatio,
    required this.pumpCount,
    this.measuredMovingS = 0,
    this.unknownMovingS = 0,
  });

  /// Frazione del tempo in movimento effettivamente coperta dall'IMU.
  double get coverage {
    final int total = measuredMovingS + unknownMovingS;
    return total == 0 ? 0 : measuredMovingS / total;
  }

  /// Vero solo se l'IMU ha coperto almeno [kMinFoilCoverage] del tempo in
  /// movimento. Un blob v1 (senza i due contatori) non sa dirlo e vale
  /// `false`: la UI mostrerà `—` invece di una percentuale non verificabile.
  bool get isReliable => coverage >= kMinFoilCoverage;

  Map<String, dynamic> toJson() => {
        'foilTimeS': foilTimeS,
        'foilRatio': foilRatio,
        'pumpCount': pumpCount,
        'measuredMovingS': measuredMovingS,
        'unknownMovingS': unknownMovingS,
      };

  factory FoilMetrics.fromJson(Map<String, dynamic> j) => FoilMetrics(
        foilTimeS: j['foilTimeS'] as int,
        foilRatio: (j['foilRatio'] as num).toDouble(),
        pumpCount: j['pumpCount'] as int,
        // assenti nei blob v1: copertura sconosciuta, mai dedotta
        measuredMovingS: (j['measuredMovingS'] as num?)?.toInt() ?? 0,
        unknownMovingS: (j['unknownMovingS'] as num?)?.toInt() ?? 0,
      );
}

/// On-foil: velocità ≥ kFoilMinSpeedMs con RMS verticale ≤ kFoilMaxRmsG
/// (scafo fuori dall'acqua = niente vibrazioni da chop).
/// Pump: burst con RMS ≥ kPumpMinRmsG a velocità di dislocamento/decollo
/// (tra kMovingSpeedMs e kFoilMinSpeedMs + kPumpMaxSpeedOverFoilMs).
///
/// `null` quando non c'è nulla da misurare (traccia troppo corta o nessuna
/// finestra IMU): una sessione wing registrata senza CoreMotion non ha
/// "0:00 di foil", non ha foil time (N319).
FoilMetrics? computeFoilMetrics({
  required List<TrackPoint> track,
  required List<ImuWindow> imu,
  ImuIndex? imuIndex,
}) {
  if (track.length < 2 || imu.isEmpty) return null;
  // E2.9: indice condiviso con `refineJumps`/`detectIssues` invece di una
  // mappa per-secondo ricostruita qui (N266).
  final ImuIndex index = imuIndex ?? ImuIndex(imu);
  var foilMs = 0;
  var measuredMovingMs = 0;
  var unknownMovingMs = 0;
  var pumpCount = 0;
  var inPump = false;
  for (var i = 1; i < track.length; i++) {
    final TrackPoint p = track[i];
    final int dt = p.tMs - track[i - 1].tMs;
    // A53: oltre kMaxSampleGapMs l'intervallo è un buco, non un secondo di
    // sessione — non è né foil, né tempo misurato, né tempo "non misurato
    // dall'IMU": è tempo che la sessione non ha vissuto. Interrompe anche
    // l'eventuale burst di pumping in corso.
    if (dt <= 0 || dt > kMaxSampleGapMs) {
      inPump = false;
      continue;
    }
    final bool moving = p.speedMs >= kMovingSpeedMs;
    final ImuWindow? w = index.at(p.tMs);
    if (w == null) {
      // A50: il secondo senza finestra non entra nel denominatore (non è
      // "non sul foil") e non chiude il burst di pumping in corso (un buco
      // a metà burst lo faceva ripartire, raddoppiando i pump/min).
      if (moving) unknownMovingMs += dt;
      continue;
    }
    if (moving) measuredMovingMs += dt;
    if (p.speedMs >= kFoilMinSpeedMs && w.vertRmsG <= kFoilMaxRmsG) {
      foilMs += dt;
    }
    final bool pumping = moving &&
        p.speedMs < kFoilMinSpeedMs + kPumpMaxSpeedOverFoilMs &&
        w.vertRmsG >= kPumpMinRmsG;
    if (pumping && !inPump) {
      pumpCount++;
      inPump = true;
    } else if (!pumping) {
      inPump = false;
    }
  }
  return FoilMetrics(
    foilTimeS: foilMs ~/ 1000,
    foilRatio: measuredMovingMs == 0 ? 0 : foilMs / measuredMovingMs,
    pumpCount: pumpCount,
    measuredMovingS: measuredMovingMs ~/ 1000,
    unknownMovingS: unknownMovingMs ~/ 1000,
  );
}
