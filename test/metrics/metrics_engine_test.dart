import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/imu_window.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/maneuver.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/session_wind.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/domain/track_codec.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/domain/watch_payload.dart';
import 'package:kite/metrics/error_detector.dart';
import 'package:kite/metrics/maneuver_detector.dart';
import 'package:kite/metrics/metrics_engine.dart';
import 'package:kite/metrics/thresholds.dart';
import 'package:kite/metrics/upwind.dart';
import '../fixtures/synth.dart';
import '../fixtures/upwind.dart';

const SessionWind _north = SessionWind(fromDeg: 0, source: WindSource.forecast);

/// Sessione di sola bolina: quattro bordi da 60 s a ±45° da un vento da nord,
/// 1 Hz, 8 m/s. Nessuna finestra IMU e nessun salto: qui si guarda soltanto la
/// catena "statistica di bolina calcolata → metrica scritta in SessionMetrics".
WatchPayload _upwindPayload() {
  final List<TrackPoint> track = upwindTrack(legAngleDeg: 45);
  return WatchPayload(
    summary: SessionSummary(
      id: 'upwind-session',
      sport: Sport.wing,
      startedAt: DateTime.utc(2026, 1, 1, 10),
      durationS: track.length,
    ),
    track: track,
    imu: const <ImuWindow>[],
    jumpsOnDevice: const <Jump>[],
  );
}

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

  test('senza barometro i salti non entrano nelle metriche ma vengono contati', () {
    final s = buildKiteSession();               // 2 salti, baro presente
    final noBaro = WatchPayload(
      summary: SessionSummary(
        id: s.payload.summary.id,
        sport: s.payload.summary.sport,
        startedAt: s.payload.summary.startedAt,
        durationS: s.payload.summary.durationS,
        baroAvailable: false,
      ),
      track: s.payload.track,
      imu: s.payload.imu,
      jumpsOnDevice: s.payload.jumpsOnDevice,
    );

    final r = analyzeSession(noBaro);
    expect(r.metrics.jumps, isEmpty,
        reason: 'nessuna altezza misurata: mai un 0.0 in PB/medie/classifiche');
    expect(r.metrics.jumpsWithoutHeight, 2);
    expect(r.metrics.speed.maxSpeedMs, closeTo(12, 0.5), reason: 'il resto resta intatto');
    expect(SessionMetrics.fromJson(r.metrics.toJson()).jumpsWithoutHeight, 2);
  });

  test('senza barometro il conteggio non mostra i candidati che il motore '
      'scarta (fix round 1, rilievo 1)', () {
    // Rider fermo a riva per due minuti: il GPS dice 0-0,5 m/s per tutta la
    // sessione. I tre candidati qui sotto sono esattamente quelli che
    // `refineJumps` butta via — polso scosso allo stacco (velocità sotto
    // `kJumpMinTakeoffSpeedMs`), watch caduto (airtime oltre il massimo),
    // sussulto (airtime sotto il minimo) — e nessuno dei tre può comparire
    // nel "N jumps · height not measured": sarebbe un numero che la
    // pipeline stessa non crede.
    final SynthSession idle = buildStationaryJitterSession(seconds: 120);
    const List<Jump> candidates = <Jump>[
      Jump(tTakeoffMs: 30000, airtimeMs: 800, heightM: 0, landingPeakG: 2.5),
      Jump(
          tTakeoffMs: 60000,
          airtimeMs: kJumpMaxAirtimeMs + 1,
          heightM: 0,
          landingPeakG: 2.5),
      Jump(
          tTakeoffMs: 90000,
          airtimeMs: kJumpMinAirtimeMs - 1,
          heightM: 0,
          landingPeakG: 2.5),
    ];
    final WatchPayload noBaro = WatchPayload(
      summary: SessionSummary(
        id: 'no-baro-idle',
        sport: Sport.kite,
        startedAt: idle.payload.summary.startedAt,
        durationS: idle.payload.summary.durationS,
        baroAvailable: false,
      ),
      track: idle.payload.track,
      imu: idle.payload.imu,
      jumpsOnDevice: candidates,
    );

    final r = analyzeSession(noBaro);
    expect(r.metrics.jumps, isEmpty);
    expect(r.metrics.jumpsWithoutHeight, 0,
        reason: 'stesso gate di refineJumps, non il solo airtime minimo');
    // Controprova: con il barometro gli stessi tre candidati non producono
    // nessun salto, quindi il conteggio senza barometro deve valere 0 per
    // costruzione, non per caso.
    final WatchPayload withBaro = WatchPayload(
      summary: idle.payload.summary,
      track: idle.payload.track,
      imu: idle.payload.imu,
      jumpsOnDevice: candidates,
    );
    expect(analyzeSession(withBaro).metrics.jumps, isEmpty);
  });

  test('senza barometro le issue misurate dall\'IMU restano (fix round 1, '
      'rilievo 4)', () {
    final SynthSession s = buildKiteSession(jumpCount: 1, hardLanding: true);
    final WatchPayload noBaro = WatchPayload(
      summary: SessionSummary(
        id: s.payload.summary.id,
        sport: s.payload.summary.sport,
        startedAt: s.payload.summary.startedAt,
        durationS: s.payload.summary.durationS,
        baroAvailable: false,
      ),
      track: s.payload.track,
      imu: s.payload.imu,
      jumpsOnDevice: s.payload.jumpsOnDevice,
    );

    final r = analyzeSession(noBaro);
    expect(r.metrics.jumps, isEmpty);
    expect(r.metrics.jumpsWithoutHeight, 1);
    expect(r.metrics.issues.where((RidingIssue i) => i.kind == IssueKind.hardLanding),
        hasLength(1),
        reason: "landingPeakG lo misura l'IMU: senza altimetro l'atterraggio "
            'duro resta un dato misurato, non va perso in silenzio');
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

  // Il percorso reale (SessionEnricher) rietichetta sulla traccia riletta
  // dal DB, arrotondata da encodeTrackCompact a 6 decimali di lat/lon e 2 di
  // velocità: le manovre misurate all'ingest non devono cambiare di un ms né
  // di un esito, e le issue conservate restano ancorate ai loro tMs (fix
  // round 1).
  test('relabelWithWind sulla traccia persistita: manovre identiche', () {
    final SynthSession s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    final SessionMetrics before = analyzed.metrics;
    final List<TrackPoint> persisted =
        decodeTrack(encodeTrackCompact(analyzed.cleanedTrack));

    const SessionWind wind =
        SessionWind(fromDeg: 180, source: WindSource.forecastAxis);
    final SessionMetrics after = relabelWithWind(
      metrics: before,
      cleanedTrack: persisted,
      wind: wind,
    );

    expect(after.maneuvers, hasLength(before.maneuvers.length));
    for (int i = 0; i < before.maneuvers.length; i++) {
      final Maneuver b = before.maneuvers[i];
      final Maneuver a = after.maneuvers[i];
      expect(a.tStartMs, b.tStartMs);
      expect(a.tEndMs, b.tEndMs);
      expect(a.success, b.success);
      expect(a.entrySpeedMs, b.entrySpeedMs);
      expect(a.exitSpeedMs, b.exitSpeedMs);
      expect(a.kind, isNotNull);
    }
    // le issue non di bolina non vengono toccate: restano appese a manovre
    // che esistono ancora, con gli stessi tMs
    expect(
      after.issues
          .where((RidingIssue i) => i.kind != IssueKind.lowUpwindVmg)
          .map((RidingIssue i) => i.toJson())
          .toList(),
      before.issues
          .where((RidingIssue i) => i.kind != IssueKind.lowUpwindVmg)
          .map((RidingIssue i) => i.toJson())
          .toList(),
    );
    // e l'etichetta è la stessa che il rilevatore avrebbe messo all'ingest
    // se il vento fosse stato noto allora
    expect(
      after.maneuvers.map((Maneuver m) => m.kind).toList(),
      detectManeuvers(analyzed.cleanedTrack, wind: wind)
          .map((Maneuver m) => m.kind)
          .toList(),
    );
  });

  test('la VMG di bolina è una metrica persistita (N223)', () {
    final SynthSession s = buildKiteSession();
    // vento da sud: i bordi 90/270 sono al traverso, nessuna bolina
    final SessionMetrics beam =
        analyzeSession(s.payload, forecastWindFromDeg: 195).metrics;
    expect(beam.upwind,
        anyOf(isNull, predicate<UpwindStats>((u) => u.pointCount == 0)));

    // senza vento la metrica è assente, mai zero
    expect(analyzeSession(s.payload).metrics.upwind, isNull);
  });

  test('bolina a 45 gradi: la statistica finisce davvero in SessionMetrics '
      '(N223)', () {
    final SessionMetrics m =
        analyzeSession(_upwindPayload(), forecastWindFromDeg: 0).metrics;

    expect(m.wind, isNotNull);
    final UpwindStats? u = m.upwind;
    expect(u, isNotNull,
        reason: 'la bolina calcolata deve essere persistita, non solo servire '
            'a decidere se emettere lowUpwindVmg');
    expect(u!.pointCount, greaterThan(kMinUpwindPoints));
    expect(u.isReliable, isTrue);
    expect(u.avgAngleDeg, closeTo(45, 3));
    expect(u.avgSpeedMs, closeTo(8, 0.3));
    expect(u.vmgMs, closeTo(8 * cos(45 * pi / 180), 0.4));
    // e il blob se la porta dietro
    expect(SessionMetrics.fromJson(m.toJson()).upwind?.vmgMs,
        closeTo(u.vmgMs, 1e-9));
  });

  test('relabelWithWind scrive la bolina quando il vento arriva dopo '
      'l\'ingest (N223)', () {
    final ({SessionMetrics metrics, List<TrackPoint> cleanedTrack}) r =
        analyzeSession(_upwindPayload());
    // percorso reale dell'app: all'ingest lo spot non e ancora risolto
    expect(r.metrics.wind, isNull);
    expect(r.metrics.upwind, isNull);

    final SessionMetrics after = relabelWithWind(
      metrics: r.metrics,
      cleanedTrack: r.cleanedTrack,
      wind: _north,
    );

    final UpwindStats? u = after.upwind;
    expect(u, isNotNull,
        reason: 'SessionEnricher e il percorso normale: se relabelWithWind '
            'non scrive upwind, la metrica non esiste per nessuna sessione '
            'reale');
    expect(u!.pointCount, greaterThan(kMinUpwindPoints));
    expect(u.isReliable, isTrue);
    expect(u.avgAngleDeg, closeTo(45, 3));
    expect(u.avgSpeedMs, closeTo(8, 0.3));
    expect(u.vmgMs, closeTo(8 * cos(45 * pi / 180), 0.4));
  });

  test('bolina troppo corta: non persistita, esattamente come non e mostrata',
      () {
    // Un solo bordo da 20 s: sopra kMinUpwindRunPoints (e un tratto vero, non
    // rumore di heading) ma sotto kMinUpwindPoints (campione non presentabile).
    final List<TrackPoint> shortLeg =
        upwindTrack(legAngleDeg: 45, legSeconds: 20, legs: 1);
    final UpwindStats s = computeUpwindStats(track: shortLeg, wind: _north);
    expect(s.pointCount, greaterThanOrEqualTo(kMinUpwindRunPoints));
    expect(s.pointCount, lessThan(kMinUpwindPoints));
    expect(s.isReliable, isFalse);

    final SessionMetrics base = SessionMetrics(
      speed: analyzeSession(_upwindPayload()).metrics.speed,
      jumps: const <Jump>[],
      maneuvers: const <Maneuver>[],
      foil: null,
      issues: const <RidingIssue>[],
    );
    final SessionMetrics after = relabelWithWind(
      metrics: base,
      cleanedTrack: shortLeg,
      wind: _north,
    );
    expect(after.upwind, isNull,
        reason: 'gate di persistenza e gate di visualizzazione sono lo stesso: '
            'nel blob non finisce una VMG che la UI mostra come trattino');
  });

  test('SessionMetrics round-trip JSON con wind e kind assenti', () {
    final SessionMetrics m = analyzeSession(buildKiteSession().payload).metrics;
    expect(SessionMetrics.fromJson(m.toJson()).toJson(), m.toJson());
    expect(SessionMetrics.fromJson(m.toJson()).wind, isNull);
  });
}
