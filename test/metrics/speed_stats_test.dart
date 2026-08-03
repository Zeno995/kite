import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/speed_stats.dart';

void main() {
  test('traccia vuota → tutto zero', () {
    final s = computeSpeedStats([]);
    expect(s.maxSpeedMs, 0);
    expect(s.avgMovingSpeedMs, 0);
    expect(s.distanceM, 0);
    expect(s.movingTimeS, 0);
  });

  test('max, media in movimento, distanza e tempo su traccia nota', () {
    // 3 punti a 1s di distanza, spostamento 0.001° lat ≈ 111.2 m ciascuno.
    // Il punto fermo (0.5 m/s) non conta per media e tempo in movimento.
    final track = [
      const TrackPoint(tMs: 0, lat: 43.000, lon: 10.0, speedMs: 10),
      const TrackPoint(tMs: 1000, lat: 43.001, lon: 10.0, speedMs: 14),
      const TrackPoint(tMs: 2000, lat: 43.002, lon: 10.0, speedMs: 0.5),
    ];
    final s = computeSpeedStats(track);
    expect(s.maxSpeedMs, 14);
    expect(s.avgMovingSpeedMs, closeTo(12, 0.001)); // (10+14)/2
    expect(s.distanceM, closeTo(222.4, 2));
    expect(s.movingTimeS, 1); // solo il secondo 0→1000 termina su punto in movimento
  });

  test('round-trip JSON', () {
    const s = SpeedStats(maxSpeedMs: 1, avgMovingSpeedMs: 2, distanceM: 3, movingTimeS: 4);
    expect(SpeedStats.fromJson(s.toJson()).toJson(), s.toJson());
  });
}
