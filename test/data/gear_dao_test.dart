import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/metrics/metrics_engine.dart';

import '../fixtures/synth.dart';

void main() {
  late KiteDb db;

  setUp(() => db = KiteDb(NativeDatabase.memory()));
  tearDown(() => db.close());

  test(
    'insert, update, delete gear; delete also drops session_gear links',
    () async {
      final s = buildKiteSession();
      final r = analyzeSession(s.payload);
      await db.sessionDao.insertFullSession(
        summary: s.payload.summary,
        metrics: r.metrics,
        cleanedTrack: r.cleanedTrack,
      );

      await db.gearDao.insertGear(
        id: 'g1',
        kind: 'wing',
        name: 'Duotone Slick',
        sizeLabel: '5.0',
      );
      await db
          .into(db.sessionGear)
          .insert(
            SessionGearCompanion.insert(
              sessionId: 'synth-kite-1',
              gearId: 'g1',
            ),
          );

      await db.gearDao.updateGear(
        id: 'g1',
        kind: 'wing',
        name: 'Duotone Slick',
        sizeLabel: '6.0',
      );
      final GearRow updated = await (db.select(
        db.gearItems,
      )..where((t) => t.id.equals('g1'))).getSingle();
      expect(updated.sizeLabel, '6.0');

      await db.gearDao.deleteGear('g1');
      expect(await db.select(db.gearItems).get(), isEmpty);
      // PRAGMA foreign_keys = ON: senza la delete preventiva dei link la
      // cancellazione del gear fallirebbe con FK violation.
      expect(await db.select(db.sessionGear).get(), isEmpty);
    },
  );
}
