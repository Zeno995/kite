import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/data/session_providers.dart';
import 'package:kite/data/sync/outbox_dao.dart';
import 'package:kite/data/sync/sync_api.dart';
import 'package:kite/data/sync/sync_service.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/metrics/speed_stats.dart';
import 'package:kite/ui/screens/gear/gear_screen.dart';

import '../fixtures/fake_sync_api.dart';
import '../support/pump_localized.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

/// Same rationale as `test/ui/history_test.dart` — `GearScreen` reads
/// `gearRollupProvider`/`profileStatsProvider`, both layered on Drift's
/// `.watch()`, so only `kiteDbProvider` needs overriding, and every test
/// explicitly tears the widget tree down + settles once more so the
/// `StreamQueryStore` teardown timer fires inside the test body (see
/// `history_test.dart`'s identical doc comment for why).
Widget _appWith(KiteDb db) {
  return ProviderScope(
    overrides: [kiteDbProvider.overrideWithValue(db)],
    child: localizedHome(home: const GearScreen()),
  );
}

/// Come [_appWith] ma con un [SyncService] vero montato su
/// `syncServiceProvider`: è la configurazione reale dell'app a backend
/// configurato, cioè il ramo che `GearEditSheet._delete` prende in
/// produzione. Senza questo override il provider vale `null` e il test di
/// cancellazione esercitava solo il ramo DAO offline-only (review E4.4
/// round 2, rilievo 3).
Widget _appWithSync(KiteDb db, SyncService sync) {
  return ProviderScope(
    overrides: [
      kiteDbProvider.overrideWithValue(db),
      syncServiceProvider.overrideWithValue(sync),
    ],
    child: localizedHome(home: const GearScreen()),
  );
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

Future<void> _insertSession(
  KiteDb db, {
  required String id,
  required Sport sport,
  required DateTime startedAt,
  required int durationS,
  List<Jump> jumps = const [],
}) {
  return db.sessionDao.insertFullSession(
    summary: SessionSummary(
      id: id,
      sport: sport,
      startedAt: startedAt,
      durationS: durationS,
    ),
    metrics: SessionMetrics(
      speed: const SpeedStats(
        maxSpeedMs: 8,
        avgMovingSpeedMs: 5,
        distanceM: 1000,
        movingTimeS: 0,
      ),
      jumps: jumps,
      maneuvers: const [],
      foil: null,
      issues: const [],
    ),
    cleanedTrack: const [],
    spotName: 'Lo Stagnone',
  );
}

Future<void> _insertGear(
  KiteDb db, {
  required String id,
  required String kind,
  required String name,
  required String sizeLabel,
}) {
  return db
      .into(db.gearItems)
      .insert(
        GearItemsCompanion.insert(
          id: id,
          kind: kind,
          name: name,
          sizeLabel: sizeLabel,
        ),
      );
}

Future<void> _linkGear(KiteDb db, String sessionId, String gearId) {
  return db
      .into(db.sessionGear)
      .insert(SessionGearCompanion.insert(sessionId: sessionId, gearId: gearId));
}

void main() {
  late KiteDb db;
  late DateTime now;

  setUp(() {
    db = KiteDb(NativeDatabase.memory());
    now = DateTime.now();
  });

  tearDown(() async {
    await db.close();
  });

  /// A small real quiver, same shape as `lib/dev/dev_seed.dart`'s own S10
  /// gear seed: `Duotone Slick 6.0` (wing) is linked to both wing sessions
  /// — the all-time-PB one and a second, smaller one — so it comes out as
  /// the real most-used-by-hours item with a genuine PB. `Duotone Slick
  /// 4.5` is deliberately left unlinked (a real "0 sessions" under-used
  /// item). `North Reach 9.0` (kite) is linked to the one kite session.
  Future<void> seedQuiver() async {
    await _insertSession(
      db,
      id: 'wing-pb',
      sport: Sport.wing,
      startedAt: now.subtract(const Duration(days: 1)),
      durationS: 8460,
      jumps: const [
        Jump(tTakeoffMs: 1000, airtimeMs: 2940, heightM: 8.42, landingPeakG: 1.8),
      ],
    );
    await _insertSession(
      db,
      id: 'wing-2',
      sport: Sport.wing,
      startedAt: now.subtract(const Duration(days: 6)),
      durationS: 10920,
      jumps: const [
        Jump(tTakeoffMs: 1000, airtimeMs: 2600, heightM: 7.82, landingPeakG: 1.6),
      ],
    );
    await _insertSession(
      db,
      id: 'kite-1',
      sport: Sport.kite,
      startedAt: now.subtract(const Duration(days: 3)),
      durationS: 6480,
      jumps: const [
        Jump(tTakeoffMs: 1000, airtimeMs: 2200, heightM: 6.10, landingPeakG: 2.6),
      ],
    );

    await _insertGear(
      db,
      id: 'g-wing-60',
      kind: 'wing',
      name: 'Duotone Slick 6.0',
      sizeLabel: '6.0',
    );
    await _insertGear(
      db,
      id: 'g-wing-45',
      kind: 'wing',
      name: 'Duotone Slick 4.5',
      sizeLabel: '4.5',
    );
    await _insertGear(
      db,
      id: 'g-kite-90',
      kind: 'kite',
      name: 'North Reach 9.0',
      sizeLabel: '9.0',
    );

    await _linkGear(db, 'wing-pb', 'g-wing-60');
    await _linkGear(db, 'wing-2', 'g-wing-60');
    await _linkGear(db, 'kite-1', 'g-kite-90');
  }

  testWidgets(
    'featured card shows the most-used item with a PB chip',
    (tester) async {
      await seedQuiver();
      await tester.pumpWidget(_appWith(db));
      await tester.pumpAndSettle();

      // "Duotone Slick 6.0" is linked to both wing sessions (5h01 total)
      // vs "North Reach 9.0"'s single kite session (1h48) — it must be the
      // one featured, tagged as the most-used wing, with a real PB chip
      // (8.42 is the all-time max across every seeded session).
      expect(find.byKey(const ValueKey('gear-featured-card')), findsOneWidget);
      expect(find.text('Duotone Slick 6.0'), findsOneWidget);
      expect(find.text('MOST USED WING'), findsOneWidget);
      expect(find.text('PB 8.42'), findsOneWidget);

      await _settle(tester);
    },
  );

  testWidgets(
    'plain row captions show SESSIONS · H and never a wind/KT string',
    (tester) async {
      await seedQuiver();
      await tester.pumpWidget(_appWith(db));
      await tester.pumpAndSettle();

      // "North Reach 9.0" is the one item that lands as a plain row (not
      // featured) in this fixture — 1 session, ~1h48 ≈ 2h rounded.
      expect(find.byKey(const ValueKey('gear-row-g-kite-90')), findsOneWidget);
      expect(find.text(_en.gearRowCaption(1, '1.8 H')), findsOneWidget);

      // No wind data exists anywhere in this schema (BINDING CONTROLLER
      // DECISION, gear_screen.dart's file doc comment) — assert the
      // absence of any "KT" fragment across the whole screen, not just the
      // one row above.
      expect(find.textContaining('KT'), findsNothing);

      await _settle(tester);
    },
  );

  testWidgets('chip filter narrows the list to the selected category', (
    tester,
  ) async {
    await seedQuiver();
    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    // Unfiltered (ALL): both wing items are present (one featured, one
    // plain row) alongside the kite item.
    expect(find.text('Duotone Slick 6.0'), findsOneWidget);
    expect(find.text('Duotone Slick 4.5'), findsOneWidget);
    expect(find.byKey(const ValueKey('gear-row-g-kite-90')), findsOneWidget);

    await tester.tap(find.text('KITES'));
    await tester.pumpAndSettle();

    // KITES: only "North Reach 9.0" remains — now promoted to the featured
    // card since it's the only item left in the filtered set — the two
    // wing items disappear entirely.
    expect(find.text('Duotone Slick 6.0'), findsNothing);
    expect(find.text('Duotone Slick 4.5'), findsNothing);
    expect(find.text('North Reach 9.0'), findsOneWidget);
    expect(find.text('MOST USED KITE'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets(
    'header "N H TRACKED" counts only sessions with a gear link, not the '
    'profile-wide total',
    (tester) async {
      await seedQuiver();
      // A 4th session, deliberately left unlinked to any gear item (unlike
      // every session `seedQuiver()` inserts). Profile-wide total hours
      // would be (8460+10920+6480+3600)/3600 = 8.18h → rounds to 8; the
      // gear-linked figure must exclude this session's hour and still read
      // 7 ((8460+10920+6480)/3600 = 7.18h → rounds to 7) — the pre-fix
      // header used `profileStatsProvider.hoursOnWater` (the profile-wide
      // total) and would have shown 8 here.
      await _insertSession(
        db,
        id: 'unlinked-session',
        sport: Sport.wing,
        startedAt: now.subtract(const Duration(days: 10)),
        durationS: 3600,
      );

      await tester.pumpWidget(_appWith(db));
      await tester.pumpAndSettle();

      expect(find.text('3 ITEMS · 7.2 H TRACKED'), findsOneWidget);
      expect(find.text('3 ITEMS · 8.2 H TRACKED'), findsNothing);

      await _settle(tester);
    },
  );

  testWidgets('empty state renders when there is no gear at all', (
    tester,
  ) async {
    // A genuinely empty DB — no sessions, no gear.
    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    expect(find.text('No gear yet — add your quiver'), findsOneWidget);
    expect(find.text(_en.gearAddCta.toUpperCase()), findsOneWidget);
    expect(find.byKey(const ValueKey('gear-featured-card')), findsNothing);

    await _settle(tester);
  });

  testWidgets('+ ADD GEAR opens the editor and saving inserts a real quiver item', (tester) async {
    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    await tester.tap(find.text(_en.gearAddCta.toUpperCase()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('gear-name-field')), findsOneWidget);

    await tester.tap(find.text(_en.sportKite));
    await tester.enterText(find.byKey(const ValueKey('gear-name-field')), 'North Reach');
    await tester.enterText(find.byKey(const ValueKey('gear-size-field')), '9.0');
    await tester.tap(find.byKey(const ValueKey('gear-save-button')));
    await tester.pumpAndSettle();

    final List<GearRow> rows = await db.select(db.gearItems).get();
    expect(rows, hasLength(1));
    expect(rows.single.kind, 'kite');
    expect(rows.single.name, 'North Reach');
    expect(find.text('North Reach'), findsOneWidget);
    expect(find.text('No gear yet — add your quiver'), findsNothing);

    await _settle(tester);
  });

  testWidgets('the header + is a real button too; tapping a row opens the editor and Delete removes it', (
    tester,
  ) async {
    await _insertGear(db, id: 'g1', kind: 'wing', name: 'Duotone Slick 4.5', sizeLabel: '4.5');
    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    // `hasFlag` is deprecated on this Flutter (3.41) — `flagsCollection` is
    // the analyze-clean spelling, same as `profile_paywall_test.dart`.
    final SemanticsHandle handle = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.byKey(const ValueKey('gear-add-button'))).flagsCollection.isButton,
      isTrue,
    );
    handle.dispose();

    await tester.tap(find.byKey(const ValueKey('gear-featured-card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('gear-delete-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(await db.select(db.gearItems).get(), isEmpty);
    expect(find.text('No gear yet — add your quiver'), findsOneWidget);
    await _settle(tester);
  });

  testWidgets(
    'a kind outside kGearKinds survives a save that only touched the name',
    (tester) async {
      // `GearItems.kind` è testo libero e `SessionDao.upsertPulledGear`
      // scrive verbatim ciò che arriva dal server: un valore fuori dai
      // quattro chip può esistere in locale. Review E4.4, rilievo 2: il
      // vecchio `indexOf(...).clamp(0, …)` lo portava a `wing` e il Save lo
      // persisteva — mutazione silenziosa di un dato dell'utente.
      await _insertGear(
        db,
        id: 'g1',
        kind: 'windsurf',
        name: 'Severne Blade',
        sizeLabel: '4.7',
      );
      await tester.pumpWidget(_appWith(db));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('gear-featured-card')));
      await tester.pumpAndSettle();

      // Il kind sconosciuto è un chip in più, già selezionato.
      expect(find.text('WINDSURF'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('gear-name-field')),
        'Severne Blade 4.7',
      );
      await tester.tap(find.byKey(const ValueKey('gear-save-button')));
      await tester.pumpAndSettle();

      final GearRow row = await (db.select(
        db.gearItems,
      )..where((t) => t.id.equals('g1'))).getSingle();
      expect(row.name, 'Severne Blade 4.7');
      expect(row.kind, 'windsurf');

      await _settle(tester);
    },
  );

  testWidgets(
    'con il backend configurato la Delete della sheet passa da SyncService: '
    'locale via subito, riga remota al drain',
    (tester) async {
      // Review E4.4 round 2, rilievo 3: gli altri test di questo file non
      // sovrascrivono `syncServiceProvider`, quindi il tap su Delete
      // percorreva il ramo `sync == null` (DAO diretto, offline-only).
      // L'integrazione sheet → SyncService.deleteGear → outbox → API era
      // verificata solo leggendo il codice. Qui c'è un SyncService vero.
      final FakeSyncApi api = FakeSyncApi()
        ..ownGear.add(
          const RemoteGear(
            id: 'g1',
            userId: 'me',
            kind: 'wing',
            name: 'Duotone Slick 4.5',
            sizeLabel: '4.5',
          ),
        );
      // `autoDrain: false`: il drain lo fa il test, così l'assert
      // "locale sparito, remoto ancora lì" non corre contro un timer.
      final SyncService sync = SyncService(
        db: db,
        api: api,
        autoDrain: false,
        currentUserId: () => 'me',
      );
      await _insertGear(
        db,
        id: 'g1',
        kind: 'wing',
        name: 'Duotone Slick 4.5',
        sizeLabel: '4.5',
      );

      await tester.pumpWidget(_appWithSync(db, sync));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('gear-featured-card')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('gear-delete-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      // La sheet si è chiusa e il quiver è vuoto: la UI non aspetta la rete.
      expect(find.byKey(const ValueKey('gear-name-field')), findsNothing);
      expect(await db.select(db.gearItems).get(), isEmpty);
      expect(find.text('No gear yet — add your quiver'), findsOneWidget);

      // La differenza col ramo DAO: la cancellazione remota è in coda.
      expect(await OutboxDao(db).refIdsOfKind(kKindDeleteGear), {'g1'});
      expect(api.deletedGearIds, isEmpty);

      await sync.drainOnce();
      expect(api.deletedGearIds, ['g1']);
      expect(await OutboxDao(db).refIdsOfKind(kKindDeleteGear), isEmpty);

      await _settle(tester);
    },
  );

  testWidgets('insight footnote states the PB fact and calls under-used only a ≤20% item (N187)', (tester) async {
    await seedQuiver();
    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    // 4.5: 0 sessioni su 3 con gear → davvero sottoutilizzata.
    expect(find.textContaining('Your PB (8.42 m) came on the Duotone Slick 6.0.'), findsOneWidget);
    expect(find.textContaining('The Duotone Slick 4.5 is under-used — 0 sessions of 3.'), findsOneWidget);
    expect(find.textContaining('all come'), findsNothing);
    await _settle(tester);
  });

  testWidgets('no "under-used" when the least-used item still has >20% of sessions', (tester) async {
    // 6.0: 1 sessione (il PB); 4.5: 12 sessioni → nessun item sottoutilizzato.
    await _insertSession(db, id: 'pb', sport: Sport.wing, startedAt: now.subtract(const Duration(days: 1)),
      durationS: 3600, jumps: const [Jump(tTakeoffMs: 1000, airtimeMs: 2900, heightM: 8.42, landingPeakG: 1.8)]);
    await _insertGear(db, id: 'g60', kind: 'wing', name: 'Duotone Slick 6.0', sizeLabel: '6.0');
    await _insertGear(db, id: 'g45', kind: 'wing', name: 'Duotone Slick 4.5', sizeLabel: '4.5');
    await _linkGear(db, 'pb', 'g60');
    for (int i = 0; i < 12; i++) {
      await _insertSession(db, id: 's$i', sport: Sport.wing, startedAt: now.subtract(Duration(days: 2 + i)), durationS: 3600);
      await _linkGear(db, 's$i', 'g45');
    }

    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    expect(find.textContaining('Your PB (8.42 m) came on the Duotone Slick 6.0.'), findsOneWidget);
    expect(find.textContaining('under-used'), findsNothing);
    await _settle(tester);
  });

  testWidgets(
    'N311: finché gli stream non hanno emesso, niente empty state né "0 ITEMS"',
    (tester) async {
      // `sessionsStreamProvider` guidato a mano: gli altri due stream drift
      // emettono da soli, ma il rollup resta in caricamento finché manca
      // questo — esattamente il primo frame reale.
      final controller = StreamController<List<SessionListItem>>();
      addTearDown(controller.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            kiteDbProvider.overrideWithValue(db),
            sessionsStreamProvider.overrideWith((ref) => controller.stream),
          ],
          child: localizedHome(home: const GearScreen()),
        ),
      );
      await tester.pump();

      expect(find.text('No gear yet — add your quiver'), findsNothing);
      expect(find.textContaining('0 ITEMS'), findsNothing);
      expect(find.text('— ITEMS · — H TRACKED'), findsOneWidget);

      controller.add(const []);
      await tester.pumpAndSettle();

      expect(find.text('No gear yet — add your quiver'), findsOneWidget);
      expect(find.text('0 ITEMS · 0 H TRACKED'), findsOneWidget);

      await _settle(tester);
    },
  );

  testWidgets(
    'Review round 1 (Important): il ramo error di gearRollupAsyncProvider '
    'ha un vero retry, non solo testo statico',
    (tester) async {
      // Fa fallire `sessionsStreamProvider` una volta sola: il secondo
      // build (dopo il tap su RIPROVA, che invalida i tre stream tramite
      // `retryGearRollup`) restituisce dati validi — verifica che il retry
      // rilanci davvero gli stream, non solo un provider derivato che
      // rileggerebbe lo stesso errore.
      int attempt = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            kiteDbProvider.overrideWithValue(db),
            sessionsStreamProvider.overrideWith((ref) {
              attempt++;
              if (attempt == 1) throw Exception('boom');
              return Stream<List<SessionListItem>>.value(const []);
            }),
          ],
          child: localizedHome(home: const GearScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.gearErrorUnavailable), findsOneWidget);
      expect(find.text(_en.commonRetry.toUpperCase()), findsOneWidget);
      expect(find.text(_en.gearAddCta.toUpperCase()), findsNothing);

      await tester.tap(find.text(_en.commonRetry.toUpperCase()));
      await tester.pumpAndSettle();

      expect(attempt, 2);
      expect(find.text(_en.gearErrorUnavailable), findsNothing);
      expect(find.text('No gear yet — add your quiver'), findsOneWidget);

      await _settle(tester);
    },
  );
}
