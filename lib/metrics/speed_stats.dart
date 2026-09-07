import '../domain/track_point.dart';
import 'thresholds.dart';
import 'track_distance.dart';

class SpeedStats {
  final double maxSpeedMs;
  final double avgMovingSpeedMs;
  final double distanceM;
  final int movingTimeS;

  const SpeedStats({
    required this.maxSpeedMs,
    required this.avgMovingSpeedMs,
    required this.distanceM,
    required this.movingTimeS,
  });

  Map<String, dynamic> toJson() => {
        'maxSpeedMs': maxSpeedMs,
        'avgMovingSpeedMs': avgMovingSpeedMs,
        'distanceM': distanceM,
        'movingTimeS': movingTimeS,
      };

  factory SpeedStats.fromJson(Map<String, dynamic> j) => SpeedStats(
        maxSpeedMs: (j['maxSpeedMs'] as num).toDouble(),
        avgMovingSpeedMs: (j['avgMovingSpeedMs'] as num).toDouble(),
        distanceM: (j['distanceM'] as num).toDouble(),
        movingTimeS: j['movingTimeS'] as int,
      );
}

SpeedStats computeSpeedStats(List<TrackPoint> track) {
  if (track.isEmpty) {
    return const SpeedStats(
        maxSpeedMs: 0, avgMovingSpeedMs: 0, distanceM: 0, movingTimeS: 0);
  }
  var maxS = 0.0;
  var movingMs = 0;
  var movingSpeedSum = 0.0;
  var movingCount = 0;
  for (var i = 0; i < track.length; i++) {
    final TrackPoint p = track[i];
    if (p.speedMs > maxS) maxS = p.speedMs;
    if (i > 0) {
      final TrackPoint prev = track[i - 1];
      // Stesso identico predicato che decide se il segmento entra nella
      // distanza (A53 buchi, A54 fermo): tempo in movimento e distanza sono
      // due letture dello stesso intervallo misurato, e devono includerne ed
      // escluderne esattamente gli stessi. Ripeterlo qui a mano — come faceva
      // questo ciclo fino al fix round 2 — significa che il prossimo cambio
      // della regola aggiorna `distanceM` e lascia indietro `movingTimeS`.
      if (distanceSegmentCounts(prev, p)) movingMs += p.tMs - prev.tMs;
    }
    if (p.speedMs >= kMovingSpeedMs) {
      movingSpeedSum += p.speedMs;
      movingCount++;
    }
  }
  return SpeedStats(
    maxSpeedMs: maxS,
    avgMovingSpeedMs: movingCount == 0 ? 0 : movingSpeedSum / movingCount,
    // Regola unica, condivisa con il watch (`DistanceAccumulator`): mai
    // sommare un segmento che scavalca un buco GPS o un fermo, mai un fix con
    // coordinata non valida. Passata separata sulla stessa lista: O(N).
    distanceM: trackDistanceM(track),
    movingTimeS: movingMs ~/ 1000,
  );
}
