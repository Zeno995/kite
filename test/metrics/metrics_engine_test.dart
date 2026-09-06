import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/maneuver.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_wind.dart';
import 'package:kite/domain/watch_payload.dart';
import 'package:kite/metrics/metrics_engine.dart';
import '../fixtures/synth.dart';

void main() {
  test('sessione kite: velocità, salti e manovre popolati, foil null', () {
    final s = buildKiteSession();
    final r = analyzeSession(s.payload);
    expect(r.metrics.speed.maxSpeedMs, closeTo(12, 0.5));
    expect(r.metrics.jumps, hasLength(2));
    expect(r.metrics.maneuvers, hasLength(s.expectedManeuvers));
    expect(r.metrics.foil, isNull);
    expect(r.cleanedTrack, isNotEmpty);
  });

  test('sessione wing: foil popolato, zero salti', () {
    final s = buildWingSession();
    final r = analyzeSession(s.payload);
    expect(r.metrics.foil, isNotNull);
    expect(r.metrics.foil!.foilTimeS, greaterThan(0));
    expect(r.metrics.jumps, isEmpty);
  });

  test('SessionMetrics round-trip JSON (kite e wing)', () {
    for (final s in [buildKiteSession(), buildWingSession()]) {
      final m = analyzeSession(s.payload).metrics;
      expect(SessionMetrics.fromJson(m.toJson()).toJson(), m.toJson());
    }
  });

  test('wing senza IMU: foil assente (null), non zero (N319)', () {
    final SynthSession s = buildWingSession();
    final WatchPayload noImu = WatchPayload(
      summary: s.payload.summary,
      track: s.payload.track,
      imu: const [],
      jumpsOnDevice: const [],
    );
    expect(analyzeSession(noImu).metrics.foil, isNull);
  });

  test('analyzeSession senza forecast: wind null e manovre non classificate', () {
    final SynthSession s = buildKiteSession();
    final SessionMetrics m = analyzeSession(s.payload).metrics;
    expect(m.wind, isNull);
    expect(m.maneuvers.every((Maneuver x) => x.kind == null), isTrue);
  });

  test('analyzeSession con forecast: wind persistito e manovre etichettate', () {
    final SynthSession s = buildKiteSession();
    final SessionMetrics m =
        analyzeSession(s.payload, forecastWindFromDeg: 195).metrics;
    expect(m.wind, isNotNull);
    expect(m.wind!.source, WindSource.forecastAxis);
    expect(m.maneuvers.every((Maneuver x) => x.kind != null), isTrue);
  });

  test('relabelWithWind etichetta senza toccare velocità, salti e foil', () {
    final SynthSession s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    final SessionMetrics before = analyzed.metrics;

    final SessionMetrics after = relabelWithWind(
      metrics: before,
      cleanedTrack: analyzed.cleanedTrack,
      wind: const SessionWind(fromDeg: 180, source: WindSource.forecastAxis),
    );

    expect(after.wind!.fromDeg, 180);
    expect(after.maneuvers.map((Maneuver m) => m.kind),
        everyElement(ManeuverKind.tack));
    expect(after.maneuvers.map((Maneuver m) => m.tStartMs).toList(),
        before.maneuvers.map((Maneuver m) => m.tStartMs).toList());
    expect(after.speed.toJson(), before.speed.toJson());
    expect(after.jumps.map((j) => j.toJson()).toList(),
        before.jumps.map((j) => j.toJson()).toList());
    expect(after.foil?.toJson(), before.foil?.toJson());
  });

  test('SessionMetrics round-trip JSON con wind e kind assenti', () {
    final SessionMetrics m = analyzeSession(buildKiteSession().payload).metrics;
    expect(SessionMetrics.fromJson(m.toJson()).toJson(), m.toJson());
    expect(SessionMetrics.fromJson(m.toJson()).wind, isNull);
  });
}
