import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/imu_window.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/domain/watch_payload.dart';
import 'package:kite/metrics/imu_index.dart';
import 'package:kite/metrics/metrics_engine.dart';
import 'package:kite/metrics/track_analysis.dart';

import '../fixtures/synth.dart';

/// Sessione lunga sintetica: [legs] bordi da [legSeconds] secondi con virate
/// di 8 s fra l'uno e l'altro. Serve solo a misurare come scala il motore.
WatchPayload _longSession({required int legs, int legSeconds = 60}) {
  double lat = 43.0;
  double lon = 10.0;
  int tMs = 0;
  final List<TrackPoint> track = <TrackPoint>[];
  final List<ImuWindow> imu = <ImuWindow>[];
  void step(double speedMs, double headingDeg) {
    final double h = headingDeg * pi / 180;
    lat += speedMs * cos(h) / 111111;
    lon += speedMs * sin(h) / (111111 * cos(lat * pi / 180));
    track.add(TrackPoint(
        tMs: tMs, lat: lat, lon: lon, speedMs: speedMs, accuracyM: 5));
    imu.add(ImuWindow(
        tMs: tMs, vertPeakG: 1.0, vertRmsG: 0.3, baroAltM: 0));
    tMs += 1000;
  }

  for (int leg = 0; leg < legs; leg++) {
    final double heading = leg.isEven ? 90.0 : 270.0;
    for (int s = 0; s < legSeconds; s++) {
      step(12, heading);
    }
    if (leg < legs - 1) {
      final double from = leg.isEven ? 90.0 : 270.0;
      final double to = leg.isEven ? 270.0 : 90.0;
      for (int s = 0; s < 8; s++) {
        step(6, (from + (to - from) * ((s + 1) / 8) + 360) % 360);
      }
    }
  }
  return WatchPayload(
    summary: SessionSummary(
        id: 'perf-${track.length}',
        sport: Sport.kite,
        startedAt: DateTime.utc(2026, 8, 1, 10),
        durationS: tMs ~/ 1000),
    track: track,
    imu: imu,
    jumpsOnDevice: const [],
  );
}

void main() {
  test('TrackAnalysis calcola heading, asse e velocità in una passata', () {
    final SynthSession s = buildKiteSession();
    final TrackAnalysis a = TrackAnalysis.of(s.payload.track);

    expect(a.headings, hasLength(s.payload.track.length));
    expect(a.travelAxisDeg, isNotNull);
    expect(a.travelAxisDeg!, closeTo(90, 10));
    expect(a.speed.maxSpeedMs, closeTo(12, 0.5));
  });

  test('traccia tutta ferma: nessun asse, mai lo zero di comodo', () {
    final SynthSession still =
        buildStationaryJitterSession(seconds: 120, jitterM: 5);
    expect(TrackAnalysis.of(still.payload.track).travelAxisDeg, isNull);
  });

  test('ImuIndex: lookup per secondo e finestra per intervallo', () {
    final SynthSession s = buildKiteSession();
    final ImuIndex index = ImuIndex(s.payload.imu);

    expect(index.isEmpty, isFalse);
    expect(index.at(s.payload.imu[10].tMs)?.tMs, s.payload.imu[10].tMs);
    expect(index.at(-1), isNull);

    final List<ImuWindow> range = index.range(10000, 14000);
    expect(range.map((ImuWindow w) => w.tMs),
        s.payload.imu
            .where((ImuWindow w) => w.tMs >= 10000 && w.tMs <= 14000)
            .map((ImuWindow w) => w.tMs));
  });

  test('il costo di analyzeSession cresce circa linearmente (N266)', () {
    // Un limite in millisecondi sarebbe un numero inventato: dipende dalla
    // macchina. Il rapporto fra due dimensioni no — con le scansioni O(M×N)
    // di prima, 10× punti (e 10× manovre) costavano ~100×.
    final WatchPayload small = _longSession(legs: 8);    // ~550 punti
    final WatchPayload big = _longSession(legs: 80);     // ~5.400 punti

    analyzeSession(small); // scalda i percorsi caldi, esclude il primo JIT
    final Stopwatch t1 = Stopwatch()..start();
    for (int i = 0; i < 5; i++) {
      analyzeSession(small);
    }
    t1.stop();
    final Stopwatch t2 = Stopwatch()..start();
    for (int i = 0; i < 5; i++) {
      analyzeSession(big);
    }
    t2.stop();

    final double ratio =
        t2.elapsedMicroseconds / max(1, t1.elapsedMicroseconds);
    expect(ratio, lessThan(25),
        reason: '10× punti non devono costare ~100×: rapporto misurato $ratio');
  });
}
