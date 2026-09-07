import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/session_repository.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/watch_payload.dart';
import 'package:kite/metrics/metrics_engine.dart';
import '../fixtures/synth.dart';

void main() {
  late KiteDb db;
  late SessionRepository repo;

  setUp(() {
    db = KiteDb(NativeDatabase.memory());
    repo = SessionRepository(db);
  });
  tearDown(() => db.close());

  test('ingest end-to-end: JSON watch → sessione persistita con metriche', () async {
    final s = buildKiteSession();
    final id = await repo.ingestWatchPayload(s.payload.toJson());
    expect(id, 'synth-kite-1');
    final row = await db.sessionDao.sessionById(id);
    expect(row, isNotNull);
    expect(row!.metricsJson, contains('jumps'));
  });

  test('ingest idempotente: stesso payload due volte → una sessione', () async {
    final s = buildKiteSession();
    await repo.ingestWatchPayload(s.payload.toJson());
    await repo.ingestWatchPayload(s.payload.toJson());
    expect(await db.sessionDao.allSessions(), hasLength(1));
  });

  test('ingest idempotente: il re-ingest non sovrascrive le annotazioni utente', () async {
    final s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    // prima scrittura: come farebbe la UI dopo che l'utente ha annotato la
    // sessione (spot e note manuali)
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
      spotName: 'Talamone',
      notes: 'super sessione',
    );

    // re-ingest dello stesso payload dal watch (es. rilancio della sync)
    await repo.ingestWatchPayload(s.payload.toJson());

    final rows = await db.sessionDao.allSessions();
    expect(rows, hasLength(1));
    expect(rows.single.spotName, 'Talamone');
    expect(rows.single.notes, 'super sessione');
  });

  test('schema futuro → UnsupportedSchemaError, niente scritture', () async {
    final j = buildKiteSession().payload.toJson()..['schemaVersion'] = 99;
    await expectLater(repo.ingestWatchPayload(j), throwsA(isA<UnsupportedSchemaError>()));
    expect(await db.sessionDao.allSessions(), isEmpty);
  });

  test('ingest salva la traccia compatta e chiama onIngested (A42/N262)', () async {
    final s = buildKiteSession();
    String? ingested;
    repo.onIngested = (String id) => ingested = id;
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    expect(ingested, id);
    final String? track = await db.sessionDao.trackJsonById(id);
    expect(track, isNot(contains('"accuracyM":null')));
  });

  test('payload malformato dentro l\'isolate riemerge come MalformedPayloadError, mai RemoteError', () async {
    final Map<String, dynamic> j = buildKiteSession().payload.toJson();
    (j['track'] as List)[0] = {'tMs': 'x'};
    await expectLater(
        repo.ingestWatchPayload(j), throwsA(isA<MalformedPayloadError>()));
    expect(await db.sessionDao.allSessions(), isEmpty);
  });

  test('A32: JSON valido ma senza `summary` → MalformedPayloadError, niente scritture', () async {
    // È il caso centrale della quarantena: il file si decodifica ma non è un
    // WatchPayload, e nessun drain futuro di questo binario lo salverà.
    final Map<String, dynamic> j = buildKiteSession().payload.toJson()
      ..remove('summary');
    await expectLater(
        repo.ingestWatchPayload(j), throwsA(isA<MalformedPayloadError>()));
    expect(await db.sessionDao.allSessions(), isEmpty);
  });

  test('payload senza campioni: ack (id) ma nessuna riga scritta', () async {
    final json = buildKiteSession().payload.toJson()
      ..['track'] = <Map<String, dynamic>>[]
      ..['imu'] = <Map<String, dynamic>>[]
      ..['jumpsOnDevice'] = <Map<String, dynamic>>[];

    expect(await repo.ingestWatchPayload(json), 'synth-kite-1');
    expect(await db.sessionDao.allSessions(), isEmpty);
  });

  test('ingest conserva il payload grezzo; reanalyze su [0, 60 s] tiene 1 salto e riallinea tMs', () async {
    final s = buildKiteSession(); // 2 salti: takeoff a 30 s e a 100 s
    final String id = await repo.ingestWatchPayload(s.payload.toJson());

    final RawSession? before = await repo.rawSession(id);
    expect(before, isNotNull);
    expect(before!.payload.track.length, s.payload.track.length);
    expect(before.cropFromMs, isNull);

    await repo.reanalyze(id, fromMs: 0, toMs: 60000);

    final SessionRow row = (await db.sessionDao.sessionById(id))!;
    expect(row.durationS, 60);
    expect(row.cropFromMs, 0);
    expect(row.cropToMs, 60000);
    // `metricsVersion` è la versione di FORMATO del blob (la legge
    // `SessionMetrics.fromJson`), non un contatore di revisioni: resta a
    // `currentVersion`. La revisione la marca `clientUpdatedAt`.
    expect(row.metricsVersion, SessionMetrics.currentVersion);
    expect(row.clientUpdatedAt, isNotNull);
    final SessionMetrics m = SessionMetrics.fromJson(
      (jsonDecode(row.metricsJson) as Map).cast<String, dynamic>(),
      version: row.metricsVersion,
    );
    expect(m.jumps, hasLength(1));
    final List<dynamic> track = jsonDecode(row.trackJson) as List<dynamic>;
    expect((track.last as Map)['tMs'], lessThanOrEqualTo(60000));
    // Il raw resta integro: un secondo crop riparte sempre dall'intera registrazione.
    expect((await repo.rawSession(id))!.payload.track.length, s.payload.track.length);
  });

  test('reanalyze con fromMs > 0 riallinea startedAt e i tMs a zero', () async {
    final s = buildKiteSession();
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    await repo.reanalyze(id, fromMs: 62000, toMs: 124000);
    final SessionRow row = (await db.sessionDao.sessionById(id))!;
    expect(row.startedAt.toUtc(),
        s.payload.summary.startedAt.toUtc().add(const Duration(seconds: 62)));
    final List<dynamic> track = jsonDecode(row.trackJson) as List<dynamic>;
    expect((track.first as Map)['tMs'], 0);
    expect(row.cropFromMs, 62000);
    // La finestra contiene il secondo salto (takeoff a 100 s), riallineato.
    final SessionMetrics m = SessionMetrics.fromJson(
      (jsonDecode(row.metricsJson) as Map).cast<String, dynamic>(),
      version: row.metricsVersion,
    );
    expect(m.jumps, hasLength(1));
    expect(m.jumps.single.tTakeoffMs, lessThan(62000));
  });

  test('reanalyze rifiuta sessioni pubblicate (immutabilità §4.2) e senza raw', () async {
    final s = buildKiteSession();
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    await (db.update(db.sessions)..where((t) => t.id.equals(id)))
        .write(SessionsCompanion(publishedAt: Value(DateTime.now())));
    expect(() => repo.reanalyze(id, fromMs: 0, toMs: 1000), throwsStateError);

    await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
        const SessionsCompanion(
            publishedAt: Value(null), rawPayloadJson: Value(null)));
    expect(() => repo.reanalyze(id, fromMs: 0, toMs: 1000), throwsStateError);
  });

  test('reanalyze rifiuta una finestra vuota o invertita', () async {
    final s = buildKiteSession();
    final String id = await repo.ingestWatchPayload(s.payload.toJson());
    expect(() => repo.reanalyze(id, fromMs: 10000, toMs: 10000),
        throwsA(isA<ArgumentError>()));
    expect(() => repo.reanalyze(id, fromMs: 10000, toMs: 5000),
        throwsA(isA<ArgumentError>()));
  });

  test('sessione importata prima dello schema v4: nessun raw, nessun crop', () async {
    final s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
    );
    expect(await repo.rawSession(s.payload.summary.id), isNull);
  });

  test('rawSession di una sessione inesistente è null', () async {
    expect(await repo.rawSession('mai-vista'), isNull);
  });
}
