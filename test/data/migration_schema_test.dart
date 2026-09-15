// Verifica generata da drift_dev (N8): ogni versione di schema ha uno
// snapshot in drift_schemas/ e la migrazione da ognuna a quella corrente
// produce esattamente lo schema che onCreate produrrebbe da zero.
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';

import '../drift/generated/schema.dart';

void main() {
  late SchemaVerifier verifier;

  setUpAll(() => verifier = SchemaVerifier(GeneratedHelper()));

  for (final int from in const [1, 2, 3, 4]) {
    test('migrazione v$from → v5 coincide con lo schema atteso', () async {
      final connection = await verifier.startAt(from);
      final KiteDb db = KiteDb(connection);
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, 5);
    });
  }

  test('un DB creato da zero è già v5', () async {
    final connection = await verifier.startAt(5);
    final KiteDb db = KiteDb(connection);
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 5);
  });
}
