import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/session_repository.dart';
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
}
