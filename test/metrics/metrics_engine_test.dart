import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/session_metrics.dart';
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
}
