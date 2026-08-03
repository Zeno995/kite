import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/session_providers.dart';
import 'package:kite/dev/dev_seed.dart';

void main() {
  late KiteDb db;
  late ProviderContainer container;

  setUp(() {
    db = KiteDb(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [kiteDbProvider.overrideWithValue(db)],
    );
  });
  tearDown(() {
    container.dispose();
    db.close();
  });

  test('sessionsStreamProvider emits the 4 seeded dev sessions', () async {
    await seedDevDataIfEmpty(db);

    final sessions = await container.read(sessionsStreamProvider.future);
    expect(sessions, hasLength(4));
    expect(
      sessions.map((s) => s.id),
      containsAll(<String>[
        'dev-seed-wing-pb',
        'dev-seed-kite-1',
        'dev-seed-wing-2',
        'dev-seed-no-jump',
      ]),
    );

    final pb = sessions.firstWhere((s) => s.id == 'dev-seed-wing-pb');
    expect(pb.spotName, 'Lo Stagnone');
    expect(pb.metrics.jumps, hasLength(1));
    expect(pb.metrics.jumps.single.heightM, closeTo(8.42, 0.001));

    final noJump = sessions.firstWhere((s) => s.id == 'dev-seed-no-jump');
    expect(noJump.metrics.jumps, isEmpty);
  });

  test(
    'sessionDetailProvider decodes the track for a seeded session',
    () async {
      await seedDevDataIfEmpty(db);
      await container.read(sessionsStreamProvider.future);

      final detail = await container.read(
        sessionDetailProvider('dev-seed-wing-pb').future,
      );
      expect(detail, isNotNull);
      expect(detail!.track, isNotEmpty);
      expect(detail.metrics.jumps.single.heightM, closeTo(8.42, 0.001));
    },
  );

  test('sessionDetailProvider returns null for an unknown id', () async {
    final detail = await container.read(sessionDetailProvider('nope').future);
    expect(detail, isNull);
  });

  test('profileStatsProvider aggregates PBs across seeded sessions', () async {
    await seedDevDataIfEmpty(db);
    await container.read(sessionsStreamProvider.future);
    // profileStatsProvider è derivato in modo sincrono da
    // sessionsStreamProvider: dopo che quest'ultimo ha emesso, un read
    // sincrono lo vede già aggiornato.
    final stats = container.read(profileStatsProvider);
    expect(stats.bestHeightM, closeTo(8.42, 0.001));
    expect(stats.hoursOnWater, greaterThan(0));
  });

  test(
    'gearRollupProvider returns an empty list with no GearItems seeded',
    () async {
      await seedDevDataIfEmpty(db);
      // Provider sincrono e reattivo (vedi doc comment in session_providers.dart
      // sul perché non è un FutureProvider) — nessun .future da attendere.
      final rollup = container.read(gearRollupProvider);
      expect(rollup, isEmpty);
    },
  );

  test('gearRollupProvider joins GearItems + SessionGear + Sessions', () async {
    await seedDevDataIfEmpty(db);
    await db
        .into(db.gearItems)
        .insert(
          GearItemsCompanion.insert(
            id: 'gear-1',
            kind: 'wing',
            name: 'Duotone Slick 6.0',
            sizeLabel: '6.0',
          ),
        );
    await db
        .into(db.sessionGear)
        .insert(
          SessionGearCompanion.insert(
            sessionId: 'dev-seed-wing-pb',
            gearId: 'gear-1',
          ),
        );
    // Priming: gearRollupProvider è derivato da 3 StreamProvider interni che
    // partono solo quando qualcosa lo legge/ascolta per la prima volta —
    // .listen() innesca quella creazione, poi pumpEventQueue() lascia
    // arrivare la loro prima emissione prima del read sincrono finale.
    container.listen(gearRollupProvider, (_, _) {});
    await pumpEventQueue();

    final rollup = container.read(gearRollupProvider);
    final gearOne = rollup.firstWhere((r) => r.gear.id == 'gear-1');
    expect(gearOne.sessionCount, 1);
    expect(gearOne.bestHeightM, closeTo(8.42, 0.001));
  });

  test('sessionDetailProvider includes gear linked via SessionGear', () async {
    await seedDevDataIfEmpty(db);
    await db
        .into(db.gearItems)
        .insert(
          GearItemsCompanion.insert(
            id: 'gear-1',
            kind: 'wing',
            name: 'Duotone Slick 6.0',
            sizeLabel: '6.0',
          ),
        );
    await db
        .into(db.sessionGear)
        .insert(
          SessionGearCompanion.insert(
            sessionId: 'dev-seed-wing-pb',
            gearId: 'gear-1',
          ),
        );

    final detail = await container.read(
      sessionDetailProvider('dev-seed-wing-pb').future,
    );
    expect(detail!.gear, hasLength(1));
    expect(detail.gear.single.name, 'Duotone Slick 6.0');
  });
}
