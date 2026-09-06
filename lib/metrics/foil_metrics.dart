import '../domain/imu_window.dart';
import '../domain/track_point.dart';
import 'thresholds.dart';

class FoilMetrics {
  final int foilTimeS;
  final double foilRatio;
  final int pumpCount;

  const FoilMetrics({
    required this.foilTimeS,
    required this.foilRatio,
    required this.pumpCount,
  });

  Map<String, dynamic> toJson() =>
      {'foilTimeS': foilTimeS, 'foilRatio': foilRatio, 'pumpCount': pumpCount};

  factory FoilMetrics.fromJson(Map<String, dynamic> j) => FoilMetrics(
        foilTimeS: j['foilTimeS'] as int,
        foilRatio: (j['foilRatio'] as num).toDouble(),
        pumpCount: j['pumpCount'] as int,
      );
}

/// On-foil: velocità ≥ kFoilMinSpeedMs con RMS verticale ≤ kFoilMaxRmsG
/// (scafo fuori dall'acqua = niente vibrazioni da chop).
/// Pump: burst con RMS ≥ kPumpMinRmsG a velocità di dislocamento/decollo
/// (tra kMovingSpeedMs e kFoilMinSpeedMs + kPumpMaxSpeedOverFoilMs).
FoilMetrics computeFoilMetrics({
  required List<TrackPoint> track,
  required List<ImuWindow> imu,
}) {
  if (track.length < 2 || imu.isEmpty) {
    return const FoilMetrics(foilTimeS: 0, foilRatio: 0, pumpCount: 0);
  }
  final bySecond = {for (final w in imu) w.tMs ~/ 1000: w};
  var foilMs = 0;
  var movingMs = 0;
  var pumpCount = 0;
  var inPump = false;
  for (var i = 1; i < track.length; i++) {
    final TrackPoint p = track[i];
    final int dt = p.tMs - track[i - 1].tMs;
    // A53: oltre kMaxSampleGapMs l'intervallo è un buco, non un secondo di
    // sessione — né a numeratore (foil) né a denominatore (movimento), e
    // interrompe l'eventuale burst di pumping in corso.
    if (dt <= 0 || dt > kMaxSampleGapMs) {
      inPump = false;
      continue;
    }
    final ImuWindow? w = bySecond[p.tMs ~/ 1000];
    if (p.speedMs >= kMovingSpeedMs) movingMs += dt;
    if (w == null) {
      inPump = false;
      continue;
    }
    if (p.speedMs >= kFoilMinSpeedMs && w.vertRmsG <= kFoilMaxRmsG) {
      foilMs += dt;
    }
    final pumping = p.speedMs >= kMovingSpeedMs &&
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
    foilRatio: movingMs == 0 ? 0 : foilMs / movingMs,
    pumpCount: pumpCount,
  );
}
