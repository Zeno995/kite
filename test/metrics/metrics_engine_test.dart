import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/maneuver.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_wind.dart';
import 'package:kite/domain/track_codec.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/domain/watch_payload.dart';
import 'package:kite/metrics/error_detector.dart';
import 'package:kite/metrics/maneuver_detector.dart';
import 'package:kite/metrics/metrics_engine.dart';
import 'package:kite/metrics/upwind.dart';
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

  test('SessionMetrics round-trip JSON con wind e kind assenti', () {
    final SessionMetrics m = analyzeSession(buildKiteSession().payload).metrics;
    expect(SessionMetrics.fromJson(m.toJson()).toJson(), m.toJson());
    expect(SessionMetrics.fromJson(m.toJson()).wind, isNull);
  });
}
