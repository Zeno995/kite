import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/imu_window.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/foil_metrics.dart';
import '../fixtures/synth.dart';

void main() {
  test('foil time e pump count sulla sessione wing sintetica', () {
    final s = buildWingSession(foilSegments: 2, pumpBursts: 2);
    final m = computeFoilMetrics(track: s.payload.track, imu: s.payload.imu);
    expect(m.foilTimeS, closeTo(s.expectedFoilTimeS, 3));
    expect(m.pumpCount, s.expectedPumpCount);
    expect(m.foilRatio, greaterThan(0.4));
    expect(m.foilRatio, lessThanOrEqualTo(1.0));
  });

  test('sessione kite senza salti (chop costante, rms ≥0.2) → zero foil time', () {
    // jumpCount 0: le finestre IMU "lisce" dei salti (rms ≤0.15) verrebbero
    // altrimenti classificate come foil — per il kite l'engine non chiama
    // comunque questa funzione (Task 11)
    final s = buildKiteSession(jumpCount: 0);
    final m = computeFoilMetrics(track: s.payload.track, imu: s.payload.imu);
    expect(m.foilTimeS, 0);
  });

  test('input vuoto → zero', () {
    final m = computeFoilMetrics(track: const [], imu: const []);
    expect(m.foilTimeS, 0);
    expect(m.pumpCount, 0);
    expect(m.foilRatio, 0);
  });

  test('round-trip JSON', () {
    const m = FoilMetrics(foilTimeS: 10, foilRatio: 0.5, pumpCount: 3);
    expect(FoilMetrics.fromJson(m.toJson()).toJson(), m.toJson());
  });

  // A53 — il buco temporale non entra né nel foil time né nel denominatore
  test('buco temporale di 600 s tra due tratti on-foil: non diventa foil time', () {
    final List<TrackPoint> track = <TrackPoint>[
      for (var s = 0; s < 3; s++)
        TrackPoint(tMs: s * 1000, lat: 43.0 + s * 0.00005, lon: 10.0, speedMs: 5, accuracyM: 5),
      for (var s = 0; s < 3; s++)
        TrackPoint(
            tMs: 603000 + s * 1000, lat: 43.001 + s * 0.00005, lon: 10.0, speedMs: 5, accuracyM: 5),
    ];
    final List<ImuWindow> imu = <ImuWindow>[
      for (final TrackPoint p in track)
        ImuWindow(tMs: p.tMs, vertPeakG: 1.0, vertRmsG: 0.05, baroAltM: 0.6),
    ];
    final FoilMetrics m = computeFoilMetrics(track: track, imu: imu);
    expect(m.foilTimeS, 4, reason: '2 s + 2 s di volo, non 605 s');
    expect(m.foilRatio, closeTo(1.0, 0.001));
  });
}
