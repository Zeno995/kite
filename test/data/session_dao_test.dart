import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/session_dao.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_summary.dart';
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

  test('deleteSession rimuove riga e link gear, lascia le altre sessioni', () async {
    for (final s in [buildKiteSession(), buildWingSession()]) {
      final r = analyzeSession(s.payload);
      await db.sessionDao.insertFullSession(
          summary: s.payload.summary, metrics: r.metrics, cleanedTrack: r.cleanedTrack);
    }
    await db.into(db.gearItems).insert(
        GearItemsCompanion.insert(id: 'g', kind: 'kite', name: 'K', sizeLabel: '9'));
    await db.into(db.sessionGear).insert(
        SessionGearCompanion.insert(sessionId: 'synth-kite-1', gearId: 'g'));

    await db.sessionDao.deleteSession('synth-kite-1');

    expect(await db.sessionDao.sessionById('synth-kite-1'), isNull);
    expect((await db.sessionDao.allSessions()).single.id, 'synth-wing-1');
    expect(await db.select(db.sessionGear).get(), isEmpty);
    expect(await db.select(db.gearItems).get(), hasLength(1)); // il gear resta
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

  test('updateAnnotations scrive spot/note/feeling/condizioni senza toccare metriche e traccia (A13)', () async {
    final SynthSession s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
    );
    final String id = s.payload.summary.id;
    final SessionRow before = (await db.sessionDao.sessionById(id))!;

    await db.sessionDao.updateAnnotations(
      id: id,
      spotId: const Value('550e8400-e29b-41d4-a716-446655440000'),
      spotName: const Value('Lo Stagnone'),
      notes: const Value('gybe pulito'),
      feeling: const Value(4),
      conditionsJson: const Value('{"windKn":18}'),
      clientUpdatedAt: Value(DateTime.utc(2026, 9, 5, 12)),
    );

    final SessionRow after = (await db.sessionDao.sessionById(id))!;
    expect(after.spotId, '550e8400-e29b-41d4-a716-446655440000');
    expect(after.spotName, 'Lo Stagnone');
    expect(after.notes, 'gybe pulito');
    expect(after.feeling, 4);
    expect(after.conditionsJson, '{"windKn":18}');
    expect(after.metricsJson, before.metricsJson);
    expect(after.trackJson, before.trackJson);
  });

  test('updateAnnotations lascia intatto ciò che non passi (Value.absent)', () async {
    final SynthSession s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
      spotName: 'Talamone',
    );
    final String id = s.payload.summary.id;

    await db.sessionDao.updateAnnotations(id: id, notes: const Value('solo note'));

    final SessionRow after = (await db.sessionDao.sessionById(id))!;
    expect(after.notes, 'solo note');
    expect(after.spotName, 'Talamone');
  });

  test('deviceModel del summary viene persistito e riletto', () async {
    final s = buildKiteSession();
    final r = analyzeSession(s.payload);
    final withModel = SessionSummary(
      id: s.payload.summary.id,
      sport: s.payload.summary.sport,
      startedAt: s.payload.summary.startedAt,
      durationS: s.payload.summary.durationS,
      deviceModel: 'Apple Watch Series 9',
    );
    await db.sessionDao.insertFullSession(
        summary: withModel, metrics: r.metrics, cleanedTrack: r.cleanedTrack);

    final row = await db.sessionDao.sessionById('synth-kite-1');
    expect(row!.deviceModel, 'Apple Watch Series 9');
    expect(SessionSummary.fromJson(withModel.toJson()).deviceModel, 'Apple Watch Series 9');
    // Payload senza il campo (watch app precedente) -> null, non errore.
    expect(SessionSummary.fromJson(s.payload.summary.toJson()..remove('deviceModel')).deviceModel, isNull);
  });
}
