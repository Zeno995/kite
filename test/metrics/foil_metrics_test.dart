import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/imu_window.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/foil_metrics.dart';
import '../fixtures/synth.dart';

void main() {
  test('foil time e pump count sulla sessione wing sintetica', () {
    final SynthSession s = buildWingSession(foilSegments: 2, pumpBursts: 2);
    final FoilMetrics? m =
        computeFoilMetrics(track: s.payload.track, imu: s.payload.imu);
    expect(m, isNotNull);
    expect(m!.foilTimeS, closeTo(s.expectedFoilTimeS, 3));
    expect(m.pumpCount, s.expectedPumpCount);
    expect(m.foilRatio, greaterThan(0.4));
    expect(m.foilRatio, lessThanOrEqualTo(1.0));
    expect(m.unknownMovingS, 0);
    expect(m.coverage, 1.0);
    expect(m.isReliable, isTrue);
  });

  test('sessione kite senza salti (chop costante, rms ≥0.2) → zero foil time', () {
    final SynthSession s = buildKiteSession(jumpCount: 0);
    final FoilMetrics? m =
        computeFoilMetrics(track: s.payload.track, imu: s.payload.imu);
    expect(m, isNotNull);
    expect(m!.foilTimeS, 0);
  });

  test('nessuna finestra IMU → metriche foil assenti, non zero (N319)', () {
    final SynthSession s = buildWingSession();
    expect(computeFoilMetrics(track: s.payload.track, imu: const []), isNull);
    expect(computeFoilMetrics(track: const [], imu: const []), isNull);
  });

  test('buchi IMU: non diluiscono il ratio e non raddoppiano i burst (A50)', () {
    final SynthSession full = buildWingSession(foilSegments: 2, pumpBursts: 2);
    final SynthSession holed =
        buildWingSession(foilSegments: 2, pumpBursts: 2, imuDropEveryN: 4);

    final FoilMetrics a =
        computeFoilMetrics(track: full.payload.track, imu: full.payload.imu)!;
    final FoilMetrics b =
        computeFoilMetrics(track: holed.payload.track, imu: holed.payload.imu)!;

    // il tempo non misurato è dichiarato, non contato come "non sul foil"
    expect(b.unknownMovingS, greaterThan(0));
    expect(b.coverage, lessThan(1.0));
    expect(b.foilRatio, closeTo(a.foilRatio, 0.05),
        reason: 'i secondi senza finestra IMU non stanno nel denominatore');
    // un buco dentro un burst non riapre il burst
    expect(b.pumpCount, a.pumpCount);
  });

  test('copertura sotto soglia → isReliable false', () {
    const FoilMetrics m = FoilMetrics(
      foilTimeS: 30,
      foilRatio: 0.5,
      pumpCount: 3,
      measuredMovingS: 60,
      unknownMovingS: 200,
    );
    expect(m.coverage, closeTo(60 / 260, 0.001));
    expect(m.isReliable, isFalse);
  });

  test('round-trip JSON', () {
    const FoilMetrics m = FoilMetrics(
      foilTimeS: 10,
      foilRatio: 0.5,
      pumpCount: 3,
      measuredMovingS: 20,
      unknownMovingS: 2,
    );
    expect(FoilMetrics.fromJson(m.toJson()).toJson(), m.toJson());
  });

  test('blob v1 senza i contatori: copertura sconosciuta, mai inventata', () {
    final FoilMetrics m = FoilMetrics.fromJson(
        const {'foilTimeS': 10, 'foilRatio': 0.5, 'pumpCount': 3});
    expect(m.measuredMovingS, 0);
    expect(m.unknownMovingS, 0);
    expect(m.isReliable, isFalse);
  });

  // A53 (E2.2) — il buco temporale non entra né nel foil time né nel
  // denominatore, e non è nemmeno "tempo non misurato dall'IMU": non è
  // tempo di sessione affatto.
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
    final FoilMetrics m = computeFoilMetrics(track: track, imu: imu)!;
    expect(m.foilTimeS, 4, reason: '2 s + 2 s di volo, non 605 s');
    expect(m.foilRatio, closeTo(1.0, 0.001));
    expect(m.unknownMovingS, 0, reason: 'il buco non è tempo di sessione');
  });
}
