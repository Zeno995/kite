import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/session_providers.dart';
import 'package:kite/dev/dev_seed.dart';
import 'package:kite/domain/track_point.dart';

/// Altezza del salto "hero" di `dev-seed-wing-pb` come la restituisce il
/// motore metriche. Il seed passa 8,42 m di stima barometrica (il campione
/// di ui-spec §3 3.1/3.2); `jump_refiner.dart` la fonde con la stima
/// balistica dei 2940 ms di volo, quindi il numero che arriva ai provider —
/// e alla UI — è leggermente più alto della stima seminata.
const double _seedPbHeightM = 8.9639;

void main() {
  late KiteDb db;
  late ProviderContainer container;

  setUp(() {
    db = KiteDb(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [kiteDbProvider.overrideWithValue(db)],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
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
    expect(pb.metrics.jumps.single.heightM, closeTo(_seedPbHeightM, 0.001));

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
      expect(detail.metrics.jumps.single.heightM, closeTo(_seedPbHeightM, 0.001));
    },
  );

  test(
    'SessionDetail.hasRaw segue la colonna del payload grezzo (E4.10)',
    () async {
      await seedDevDataIfEmpty(db);

      // Il seed scrive metriche e traccia ma nessun payload grezzo: per
      // queste righe il crop non è disponibile.
      final before = await container.read(
        sessionDetailProvider('dev-seed-wing-pb').future,
      );
      expect(before!.hasRaw, isFalse);

      // Il contenuto del payload qui non conta: `hasRaw` è la proiezione
      // `raw_payload_json IS NOT NULL`, e la colonna non viene mai letta per
      // rispondere (è il blob più grande della tabella).
      await (db.update(db.sessions)
            ..where((t) => t.id.equals('dev-seed-wing-pb')))
          .write(const SessionsCompanion(rawPayloadJson: Value('{"track":[]}')));
      container.invalidate(sessionDetailProvider('dev-seed-wing-pb'));

      final after = await container.read(
        sessionDetailProvider('dev-seed-wing-pb').future,
      );
      expect(after!.hasRaw, isTrue);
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
    expect(stats.bestHeightM, closeTo(_seedPbHeightM, 0.001));
    expect(stats.hoursOnWater, greaterThan(0));
  });

  test(
    'gearRollupProvider returns an empty list before the dev gear seed runs',
    () async {
      // No seedDevDataIfEmpty call at all — a genuinely empty DB.
      container.listen(gearRollupProvider, (_, _) {});
      await pumpEventQueue();
      final rollup = container.read(gearRollupProvider);
      expect(rollup, isEmpty);
    },
  );

  test(
    'gearRollupProvider includes the S10 dev-seed quiver after seeding',
    () async {
      await seedDevDataIfEmpty(db);
      // Priming — see the identical comment on the "joins GearItems +
      // SessionGear + Sessions" test below for why this is needed.
      container.listen(gearRollupProvider, (_, _) {});
      await pumpEventQueue();

      final rollup = container.read(gearRollupProvider);
      expect(rollup, hasLength(4));

      // Linked to both seeded wing sessions — most-used-by-hours, and its
      // best height is the real all-time PB.
      final wing60 = rollup.firstWhere(
        (r) => r.gear.name == 'Duotone Slick 6.0',
      );
      expect(wing60.sessionCount, 2);
      expect(wing60.bestHeightM, closeTo(_seedPbHeightM, 0.001));
      expect(
        wing60.hoursTracked,
        greaterThan(
          rollup.firstWhere((r) => r.gear.name == 'Armstrong HA 1120').hoursTracked,
        ),
      );

      // Deliberately unlinked — the real "under-used" example.
      final wing45 = rollup.firstWhere(
        (r) => r.gear.name == 'Duotone Slick 4.5',
      );
      expect(wing45.sessionCount, 0);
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
    expect(gearOne.bestHeightM, closeTo(_seedPbHeightM, 0.001));
  });

  test('sessionDetailProvider includes gear linked via SessionGear', () async {
    // seedDevDataIfEmpty already links its own 'dev-seed-gear-wing-60' item
    // to 'dev-seed-wing-pb' (see dev_seed.dart's `_seedDevGear`) — this test
    // adds one more custom link on top of that real one to prove
    // sessionDetailProvider surfaces *every* linked item, not just the seed's.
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
    expect(detail!.gear, hasLength(2));
    expect(
      detail.gear.firstWhere((g) => g.id == 'gear-1').name,
      'Duotone Slick 6.0',
    );
  });

  test('sessionsStreamProvider riusa gli item non cambiati fra due emissioni (N261)', () async {
    await seedDevDataIfEmpty(db);
    final List<SessionListItem> first = await container.read(sessionsStreamProvider.future);
    final SessionListItem pbBefore = first.firstWhere((s) => s.id == 'dev-seed-wing-pb');

    // Scrittura su un'altra riga: lo stream riemette tutto, ma l'item della
    // PB deve essere la stessa istanza (nessuna ridecodifica).
    await (db.update(db.sessions)..where((t) => t.id.equals('dev-seed-kite-1')))
        .write(const SessionsCompanion(syncStatus: Value('queued')));
    final List<SessionListItem> second = await container
        // riverpod 2.6.1 depreca `.stream` ma non offre ancora un modo di
        // attendere la *seconda* emissione di uno StreamProvider.
        // ignore: deprecated_member_use
        .read(sessionsStreamProvider.stream)
        .firstWhere((l) => l.any((s) => s.id == 'dev-seed-kite-1' && s.syncStatus == 'queued'));
    final SessionListItem pbAfter = second.firstWhere((s) => s.id == 'dev-seed-wing-pb');
    expect(identical(pbBefore, pbAfter), isTrue);
  });

  test('thirtyDayStatsProvider segue appClockProvider (A41)', () async {
    await seedDevDataIfEmpty(db);
    await container.read(sessionsStreamProvider.future);
    final ThirtyDayStats now = container.read(thirtyDayStatsProvider);
    expect(now.sessionCount, 4);

    final ProviderContainer later = ProviderContainer(
      overrides: [
        kiteDbProvider.overrideWithValue(db),
        appClockProvider.overrideWithValue(DateTime.now().add(const Duration(days: 45))),
      ],
    );
    addTearDown(later.dispose);
    await later.read(sessionsStreamProvider.future);
    expect(later.read(thirtyDayStatsProvider).sessionCount, 0);
  });

  test(
    'sessionDetailProvider è autoDispose con keepAlive di 2 minuti (A40)',
    () async {
      await seedDevDataIfEmpty(db);
      final detail = sessionDetailProvider('dev-seed-wing-pb');
      final ProviderSubscription<AsyncValue<SessionDetail?>> sub = container
          .listen(detail, (_, _) {});
      await container.read(detail.future);
      expect(container.exists(detail), isTrue);

      // `fakeAsync` guida il timer del keepAlive: la lettura dal DB è già
      // completata qui sopra, dentro la zona non resta async reale.
      fakeAsync((FakeAsync time) {
        sub.close();
        // Il back Jump Replay -> Session Detail non deve ripagare la
        // decodifica: entro i 2 minuti lo stato è ancora lì.
        time.elapse(const Duration(minutes: 1, seconds: 59));
        expect(
          container.exists(detail),
          isTrue,
          reason: 'il keepAlive di 2 minuti deve tenere in vita lo stato',
        );

        // Scaduto il keepAlive l'autoDispose libera la sessione: prima di
        // A40 era un `FutureProvider.family` non-autoDispose e questa
        // asserzione falliva (lo stato restava per sempre nel container).
        time.elapse(const Duration(seconds: 2));
        expect(
          container.exists(detail),
          isFalse,
          reason: 'dopo il keepAlive la sessione va rilasciata',
        );
      });
    },
  );

  test('lastSessionTrackProvider sottocampiona la traccia a \u2264 240 punti', () async {
    await seedDevDataIfEmpty(db);
    final List<TrackPoint> track =
        await container.read(lastSessionTrackProvider('dev-seed-wing-pb').future);
    expect(track, isNotEmpty);
    expect(track.length, lessThanOrEqualTo(240));
  });
}
