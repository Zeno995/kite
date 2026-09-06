import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/imu_window.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/domain/watch_payload.dart';
import 'package:kite/metrics/imu_index.dart';
import 'package:kite/metrics/maneuver_detector.dart' as maneuver_detector;
import 'package:kite/metrics/metrics_engine.dart';
import 'package:kite/metrics/track_analysis.dart';

import '../fixtures/synth.dart';

/// Sessione lunga sintetica: [legs] bordi da [legSeconds] secondi con virate
/// di 8 s fra l'uno e l'altro.
///
/// Non misura solo come scala `TrackAnalysis`/le manovre: con [sport] =
/// `Sport.wing` e [withJumps] = `true` produce anche un salto a metà di ogni
/// bordo, così `analyzeSession` esercita PURE `refineJumps` (`ImuIndex.range`
/// intorno allo stacco), `computeFoilMetrics` (`ImuIndex.at` per ogni punto)
/// e il loop `touchdownInTurn` di `error_detector.dart` (`ImuIndex.range` per
/// ogni manovra) — non solo il ramo heading/asse/bolina. Prima di questa
/// review il fixture era sempre `Sport.kite` con `jumpsOnDevice: const []`:
/// i tre percorsi sopra non giravano mai, quindi una regressione O(J×N) o
/// O(M×N) su di loro non faceva fallire nessuna guardia di scala (review
/// round 1, rilievo 2).
WatchPayload _longSession({
  required int legs,
  int legSeconds = 60,
  Sport sport = Sport.kite,
  bool withJumps = false,
}) {
  double lat = 43.0;
  double lon = 10.0;
  int tMs = 0;
  final List<TrackPoint> track = <TrackPoint>[];
  final List<ImuWindow> imu = <ImuWindow>[];
  final List<Jump> jumps = <Jump>[];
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
    if (withJumps) {
      // Stacco a metà bordo, in piena planata (12 m/s ≥ kJumpMinTakeoffSpeedMs):
      // il sanity check GPS di `refineJumps` lo tiene, `_extreme` scansiona le
      // finestre IMU intorno a `tTakeoffMs` via `ImuIndex.range`. Un salto per
      // bordo scala con `legs` come i punti e le manovre, così un O(J×N)
      // reintrodotto in `refineJumps` (rilievo 3) pesherebbe sullo stesso
      // rapporto misurato sotto.
      jumps.add(Jump(
        tTakeoffMs: tMs - (legSeconds ~/ 2) * 1000,
        airtimeMs: 700,
        heightM: 1.5,
        landingPeakG: 2.0,
      ));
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
        sport: sport,
        startedAt: DateTime.utc(2026, 8, 1, 10),
        durationS: tMs ~/ 1000),
    track: track,
    imu: imu,
    jumpsOnDevice: jumps,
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

  test(
      'parità con headings()/estimateTravelAxisDeg() di maneuver_detector.dart '
      '(review round 1, rilievo 1)', () {
    // TrackAnalysis.of ricalcolava una seconda `bearingDeg` per punto e una
    // seconda statistica dell'angolo doppio, verbatim identiche a quelle di
    // maneuver_detector.dart: senza un test di parità, un fix al bearing
    // applicato a un solo file sarebbe passato la suite facendo divergere in
    // silenzio manovre e bolina (esattamente il pericolo che il dartdoc di
    // `headings()` descrive). Ora `TrackAnalysis.of` chiama quelle stesse
    // funzioni: qui si blocca la loro ri-divergenza futura.
    for (final SynthSession s in [
      buildKiteSession(),
      buildStationaryJitterSession(seconds: 120, jitterM: 5),
    ]) {
      final List<TrackPoint> track = s.payload.track;
      final TrackAnalysis a = TrackAnalysis.of(track);
      expect(a.headings, orderedEquals(maneuver_detector.headings(track)));
      if (a.travelAxisDeg == null) {
        // Unico scostamento voluto: `estimateTravelAxisDeg` non distingue
        // "nessun punto in movimento" da un vero asse nord-sud e restituisce
        // 0 (N266/E2.7); `wind.dart:34-38` intercetta il caso a monte con
        // `!hasMotion` prima di chiamarla, quindi il divario non è
        // osservabile a valle.
        expect(maneuver_detector.estimateTravelAxisDeg(track), 0);
      } else {
        expect(a.travelAxisDeg,
            closeTo(maneuver_detector.estimateTravelAxisDeg(track), 1e-9));
      }
    }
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

  test(
      'analyzeSession esercita refineJumps/computeFoilMetrics/touchdownInTurn '
      'via ImuIndex, non solo heading/manovre/bolina (review round 1, '
      'rilievo 2)', () {
    // La fixture di scala originale era sempre Sport.kite con
    // `jumpsOnDevice: const []`: `refineJumps`/`_extreme`, `computeFoilMetrics`
    // (ramo Sport.wing) e il loop `touchdownInTurn` di `error_detector.dart`
    // — le sole chiamate a `ImuIndex.range`/`.at` oltre alle manovre — non
    // partivano mai, quindi nessuna guardia coprisse una regressione lì.
    final WatchPayload payload =
        _longSession(legs: 4, sport: Sport.wing, withJumps: true);
    final ({SessionMetrics metrics, List<TrackPoint> cleanedTrack}) result =
        analyzeSession(payload);
    expect(result.metrics.jumps, isNotEmpty,
        reason: 'refineJumps/_extreme devono scansionare le finestre IMU '
            'intorno allo stacco tramite ImuIndex.range');
    expect(result.metrics.foil, isNotNull,
        reason: 'Sport.wing con IMU presente deve calcolare il foil '
            '(computeFoilMetrics con ImuIndex.at)');
    expect(result.metrics.maneuvers, isNotEmpty,
        reason: 'serve almeno una manovra perché il loop touchdownInTurn '
            '(ImuIndex.range per manovra) di error_detector.dart giri');
  });

  test('il costo di analyzeSession cresce circa linearmente (N266)', () {
    // Un limite in millisecondi sarebbe un numero inventato: dipende dalla
    // macchina. Il rapporto fra due dimensioni no — con le scansioni O(M×N)
    // di prima, 10× punti (e 10× manovre, 10× salti) costavano ~100×.
    // Sport.wing + withJumps: true esercita anche refineJumps/_extreme,
    // computeFoilMetrics e il loop touchdownInTurn (review round 1, rilievo
    // 2), non solo heading/manovre/bolina — inclusa la guardia sul possibile
    // O(J×N) di `_speedNear` (rilievo 3).
    final WatchPayload small =
        _longSession(legs: 8, sport: Sport.wing, withJumps: true); // ~550 punti
    final WatchPayload big =
        _longSession(legs: 80, sport: Sport.wing, withJumps: true); // ~5.400 punti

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
