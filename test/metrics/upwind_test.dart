import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/session_wind.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/thresholds.dart';
import 'package:kite/metrics/upwind.dart';

import '../fixtures/upwind.dart';

const SessionWind _northWind =
    SessionWind(fromDeg: 0, source: WindSource.forecastAxis);

void main() {
  test('bolina a 45°: VMG ≈ v·cos45 e angolo medio ≈ 45° (N223)', () {
    final UpwindStats s = computeUpwindStats(
      track: upwindTrack(legAngleDeg: 45),
      wind: _northWind,
    );

    expect(s.pointCount, greaterThan(200));
    expect(s.avgAngleDeg, closeTo(45, 3));
    expect(s.avgSpeedMs, closeTo(8, 0.3));
    expect(s.vmgMs, closeTo(8 * cos(45 * pi / 180), 0.4));
    expect(s.efficiency, closeTo(0.707, 0.05));
  });

  test('bordi al traverso con rumore di heading: nessuna bolina misurata (N225)',
      () {
    final UpwindStats s = computeUpwindStats(
      track: beamReachWithJitter(),
      wind: _northWind,
    );

    // i punti "in cono" sono singoli picchi di rumore, non tratti di bolina
    expect(s.pointCount, lessThan(kMinUpwindPoints),
        reason: 'un punto isolato dentro il cono non è un bordo di bolina');
  });

  test('esclusione delle manovre: i punti in virata non entrano nella statistica',
      () {
    final List<TrackPoint> track = upwindTrack(legAngleDeg: 45);
    final UpwindStats all = computeUpwindStats(track: track, wind: _northWind);
    final UpwindStats cut = computeUpwindStats(
      track: track,
      wind: _northWind,
      excludeRanges: const [(0, 60000)],
    );
    expect(cut.pointCount, lessThan(all.pointCount));
  });

  test('round-trip JSON', () {
    const UpwindStats s = UpwindStats(
        vmgMs: 5.6, avgAngleDeg: 45.2, avgSpeedMs: 8.0, pointCount: 210);
    expect(UpwindStats.fromJson(s.toJson()).toJson(), s.toJson());
  });
}
