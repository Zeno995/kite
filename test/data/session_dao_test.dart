import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/session_dao.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/metrics/metrics_engine.dart';
import '../fixtures/synth.dart';

void main() {
  late KiteDb db;

  setUp(() => db = KiteDb(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('insert e lettura sessione completa', () async {
    final s = buildKiteSession();
    final r = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
        summary: s.payload.summary,
        metrics: r.metrics,
        cleanedTrack: r.cleanedTrack,
        spotName: 'Talamone');

    final rows = await db.sessionDao.allSessions();
    expect(rows, hasLength(1));
    expect(rows.single.id, 'synth-kite-1');
    expect(rows.single.spotName, 'Talamone');

    final metrics = SessionMetrics.fromJson(
        (jsonDecode(rows.single.metricsJson) as Map).cast<String, dynamic>());
    expect(metrics.jumps, hasLength(2));
  });

  test('sessionById restituisce null per id inesistente', () async {
    expect(await db.sessionDao.sessionById('nope'), isNull);
  });

  test('allSessions ordina per data decrescente', () async {
    final kite = buildKiteSession();
    final wing = buildWingSession(); // startedAt successivo (2 ago vs 1 ago)
    for (final s in [kite, wing]) {
      final r = analyzeSession(s.payload);
      await db.sessionDao.insertFullSession(
          summary: s.payload.summary,
          metrics: r.metrics,
          cleanedTrack: r.cleanedTrack);
    }
    final rows = await db.sessionDao.allSessions();
    expect(rows.first.id, 'synth-wing-1');
  });

  test('watchSessions emette dopo insert', () async {
    final events = <int>[];
    final sub = db.sessionDao.watchSessions().listen((rows) => events.add(rows.length));
    final s = buildKiteSession();
    final r = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
        summary: s.payload.summary, metrics: r.metrics, cleanedTrack: r.cleanedTrack);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(events.last, 1);
    await sub.cancel();
  });

  test('watchSessionMetas non legge track_json e proietta le colonne di stato', () async {
    final s = buildKiteSession();
    final r = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
        summary: s.payload.summary, metrics: r.metrics, cleanedTrack: r.cleanedTrack, spotName: 'Talamone');

    final List<SessionMeta> metas = await db.sessionDao.watchSessionMetas().first;
    expect(metas.single.id, 'synth-kite-1');
    expect(metas.single.spotName, 'Talamone');
    expect(metas.single.syncStatus, 'local');
    expect(metas.single.syncError, isNull);
    expect(metas.single.metricsJson, contains('jumps'));
  });

  test('metaById e trackJsonById separano metadati e traccia', () async {
    final s = buildKiteSession();
    final r = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
        summary: s.payload.summary, metrics: r.metrics, cleanedTrack: r.cleanedTrack);

    final SessionMeta? meta = await db.sessionDao.metaById('synth-kite-1');
    expect(meta!.durationS, s.payload.summary.durationS);
    final String? track = await db.sessionDao.trackJsonById('synth-kite-1');
    expect(track, startsWith('['));
    expect(await db.sessionDao.metaById('nope'), isNull);
    expect(await db.sessionDao.trackJsonById('nope'), isNull);
  });
}
