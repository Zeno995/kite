import '../domain/track_point.dart';
import 'thresholds.dart';

/// Pulisce la traccia GPS: scarta punti inaccurati o impossibili, poi
/// appiattisce gli spike isolati di velocità con un filtro mediano (finestra 3).
List<TrackPoint> cleanTrack(List<TrackPoint> raw) {
  final filtered = raw
      .where((p) =>
          (p.accuracyM == null || p.accuracyM! <= kMaxGpsAccuracyM) &&
          p.speedMs >= 0 &&
          p.speedMs <= kMaxPlausibleSpeedMs)
      .toList();
  if (filtered.length < 3) return filtered;

  final out = <TrackPoint>[filtered.first];
  for (var i = 1; i < filtered.length - 1; i++) {
    final w = [
      filtered[i - 1].speedMs,
      filtered[i].speedMs,
      filtered[i + 1].speedMs,
    ]..sort();
    out.add(filtered[i].copyWith(speedMs: w[1]));
  }
  out.add(filtered.last);
  return out;
}
