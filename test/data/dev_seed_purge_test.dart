import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/dev/dev_seed.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/metrics/speed_stats.dart';

void main() {
  late KiteDb db;
  setUp(() => db = KiteDb(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> insert(String id) => db.sessionDao.insertFullSession(
    summary: SessionSummary(id: id, sport: Sport.wing, startedAt: DateTime(2026, 8, 1), durationS: 600),
    metrics: const SessionMetrics(
      speed: SpeedStats(maxSpeedMs: 1, avgMovingSpeedMs: 1, distanceM: 1, movingTimeS: 1),
      jumps: [], maneuvers: [], foil: null, issues: [],
    ),
    cleanedTrack: const [],
  );

  test('purgeDevSeedData rimuove solo sessioni, gear, link e outbox del seed', () async {
    // kDebugMode è true sotto `flutter test`: il seed reale popola il DB.
    await seedDevDataIfEmpty(db);
    await insert('real-session-1');
    await db.into(db.gearItems).insert(
      GearItemsCompanion.insert(id: 'real-gear', kind: 'kite', name: 'Mine', sizeLabel: '9'),
    );
    await db.into(db.syncOutbox).insert(
      SyncOutboxCompanion.insert(kind: 'publish_session', refId: 'dev-seed-wing-pb', createdAt: DateTime(2026, 8, 1)),
    );
    expect((await db.sessionDao.allSessions()).length, 5);

    final int removed = await purgeDevSeedData(db);

    expect(removed, 4);
    final rows = await db.sessionDao.allSessions();
    expect(rows.map((r) => r.id), ['real-session-1']);
    expect((await db.select(db.gearItems).get()).map((g) => g.id), ['real-gear']);
    expect(await db.select(db.sessionGear).get(), isEmpty);
    expect(await db.select(db.syncOutbox).get(), isEmpty);
  });

  test('purgeDevSeedData è idempotente su un DB pulito', () async {
    await insert('real-session-1');
    expect(await purgeDevSeedData(db), 0);
    expect(await purgeDevSeedData(db), 0);
  });
}
