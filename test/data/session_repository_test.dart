import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/session_repository.dart';
import 'package:kite/domain/watch_payload.dart';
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

  test('schema futuro → UnsupportedSchemaError, niente scritture', () async {
    final j = buildKiteSession().payload.toJson()..['schemaVersion'] = 99;
    await expectLater(repo.ingestWatchPayload(j), throwsA(isA<UnsupportedSchemaError>()));
    expect(await db.sessionDao.allSessions(), isEmpty);
  });
}
