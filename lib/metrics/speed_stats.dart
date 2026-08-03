import '../domain/track_point.dart';
import 'geo.dart';
import 'thresholds.dart';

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
  var distance = 0.0;
  var movingMs = 0;
  var movingSpeedSum = 0.0;
  var movingCount = 0;
  for (var i = 0; i < track.length; i++) {
    final p = track[i];
    if (p.speedMs > maxS) maxS = p.speedMs;
    if (i > 0) {
      final prev = track[i - 1];
      distance += haversineM(prev.lat, prev.lon, p.lat, p.lon);
      if (p.speedMs >= kMovingSpeedMs) movingMs += p.tMs - prev.tMs;
    }
    if (p.speedMs >= kMovingSpeedMs) {
      movingSpeedSum += p.speedMs;
      movingCount++;
    }
  }
  return SpeedStats(
    maxSpeedMs: maxS,
    avgMovingSpeedMs: movingCount == 0 ? 0 : movingSpeedSum / movingCount,
    distanceM: distance,
    movingTimeS: movingMs ~/ 1000,
  );
}
