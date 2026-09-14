import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kite/core/kite_log.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/dev/dev_seed.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/platform/host_platform.dart';
import 'package:kite/ui/screens/history/history_screen.dart';
import 'package:kite/ui/screens/home/home_screen.dart';
import 'package:kite/ui/screens/session/jump_replay_screen.dart';
import 'package:kite/ui/screens/session/session_detail_screen.dart';
import 'package:kite/ui/shell/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

/// `kiteDbProvider` is now overridden too: S2 made `HomeScreen` (the tab
/// shell's initial route) real, and it reads `sessionsStreamProvider` (via
/// `profileStatsProvider`/`thirtyDayStatsProvider`), which throws unless
/// `kiteDbProvider` is wired — every other route these tests exercise is
/// still a DB-free stub. A fresh in-memory DB (no dev seed) is enough: these
/// tests only assert on chrome that's present regardless of session data.
Widget _appWith(KitePreferences prefs, KiteDb db) {
  return ProviderScope(
    overrides: [
      preferencesProvider.overrideWithValue(prefs),
      kiteDbProvider.overrideWithValue(db),
      // N209: nel binding di `flutter_test` `defaultTargetPlatform` è
      // Android, dove Home e History mostrano la copy "nessuna sorgente di
      // sessioni". Questi test asseriscono la shell del prodotto iOS.
      hostPlatformProvider.overrideWithValue(KiteHostPlatform.ios),
    ],
    child: Consumer(
      builder: (context, ref, _) => MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: ref.watch(routerProvider),
      ),
    ),
  );
}

/// Come [_appWith] ma con la locale che segue [localeProvider], esattamente
/// come `KiteApp` in `main.dart`: serve al test A47, che verifica che
/// l'override di lingua ribalti l'intera shell e non solo la riga "Lingua".
Widget _localizedAppWith(KitePreferences prefs, KiteDb db) {
  return ProviderScope(
    overrides: [
      preferencesProvider.overrideWithValue(prefs),
      kiteDbProvider.overrideWithValue(db),
      // N209: nel binding di `flutter_test` `defaultTargetPlatform` è
      // Android, dove Home e History mostrano la copy "nessuna sorgente di
      // sessioni". Questi test asseriscono la shell del prodotto iOS.
      hostPlatformProvider.overrideWithValue(KiteHostPlatform.ios),
    ],
    child: Consumer(
      builder: (context, ref, _) => MaterialApp.router(
        locale: ref.watch(localeProvider),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: ref.watch(routerProvider),
      ),
    ),
  );
}

/// `HomeScreen` holds a live `sessionsStreamProvider` subscription (Drift's
/// `.watch()` under the hood). Tearing that down triggers Drift's
/// `StreamQueryStore` to schedule a zero-duration `Timer` to mark the query
/// closed — fine in real usage, but `flutter_test`'s binding asserts *no*
/// pending `Timer` exists once a test body returns, and that teardown only
/// actually happens when the widget tree is disposed, which normally occurs
/// *after* the test callback already returned (too late to flush it). So
/// every test that reaches Home explicitly swaps in an empty tree and
/// `pumpAndSettle`s once more before returning, forcing that teardown (and
/// the timer it schedules) to happen — and fully flush — while still inside
/// the test body. A bare `pump()` isn't enough: with no explicit duration it
/// never advances the fake clock, so the zero-duration timer never actually
/// fires.
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

void main() {
  late KiteDb db;

  setUp(() {
    db = KiteDb(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets('redirects to onboarding when onboarding_done pref is unset', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(_appWith(KitePreferences(prefs), db));
    await tester.pumpAndSettle();

    // Onboarding is real now (ui-spec §3 1.1) — step 1's H1, not the old
    // stub's `MonoLabel('OnboardingFlow')` placeholder.
    expect(find.text(_en.onboardingSportTitle), findsOneWidget);
    expect(find.text(_en.homeGreetingCalm('Rider')), findsNothing);

    await _settle(tester);
  });

  testWidgets('goes straight to the tab shell when onboarding_done is true', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(_appWith(KitePreferences(prefs), db));
    await tester.pumpAndSettle();

    // Home is real now (ui-spec §3 2.1) — the greeting header, not the old
    // stub's `MonoLabel('HomeScreen')` placeholder.
    expect(find.text(_en.homeGreetingCalm('Rider')), findsOneWidget);
    // Tab bar (ui-spec §2): 5 items, mono labels uppercased.
    expect(
      find.text(lookupAppLocalizations(const Locale('en')).tabHomeCaption),
      findsOneWidget,
    );
    expect(find.text(_en.tabStatsCaption), findsOneWidget);
    expect(find.text(_en.tabFeedCaption), findsOneWidget);
    expect(find.text(_en.tabCoachCaption), findsOneWidget);
    expect(find.text(_en.tabYouCaption), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('tapping a tab navigates to that branch', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(_appWith(KitePreferences(prefs), db));
    await tester.pumpAndSettle();

    await tester.tap(find.text(_en.tabStatsCaption));
    await tester.pumpAndSettle();

    // History is real now (ui-spec §3 4.1) — the quiet empty-state copy
    // (fresh, unseeded db), not the old stub's `MonoLabel('HistoryScreen')`
    // placeholder.
    expect(
      find.text(_en.sessionsEmptyNone),
      findsOneWidget,
    );

    await _settle(tester);
  });

  testWidgets(
    'pushing Session Detail from History leaves History underneath — '
    'canPop is true (a `go` there would replace the stack instead)',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await seedDevDataIfEmpty(db);

      // A minimal, isolated router carrying just the two routes this test
      // actually exercises (same technique `feed_test.dart`'s
      // `_wrapWithRouter` uses for its own push assertion) — routing
      // through the full 5-tab `routerProvider` shell would also mount the
      // other 4 branches simultaneously (`StatefulShellRoute.indexedStack`
      // keeps every branch alive, even off-stage), which only adds
      // unrelated rendering surface area this test doesn't need.
      final GoRouter router = GoRouter(
        initialLocation: KiteRoutes.history,
        routes: [
          GoRoute(
            path: KiteRoutes.history,
            builder: (context, state) => const HistoryScreen(),
          ),
          GoRoute(
            path: '/session/:id',
            builder: (context, state) => SessionDetailScreen(
              sessionId: state.pathParameters['id']!,
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            kiteDbProvider.overrideWithValue(db),
            // E4.2: la sezione Condividi del dettaglio legge la privacy di
            // default dalle prefs.
            preferencesProvider.overrideWithValue(
              KitePreferences(await SharedPreferences.getInstance()),
            ),
          ],
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // La lista dell'archivio è pigra e da E10.5 sta sotto il blocco trend
      // (chip metrica, grafico, delta tile, upsell): la riga va portata a
      // schermo prima del tap.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('history-row-dev-seed-wing-pb')),
        120,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('history-row-dev-seed-wing-pb')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SessionDetailScreen), findsOneWidget);
      final BuildContext detailContext = tester.element(
        find.byType(SessionDetailScreen),
      );
      // The regression this guards: `context.go(...)` at the History row's
      // onTap replaces the stack up to Home, so back from Session Detail
      // would land on Home instead of returning to History. A genuine
      // `context.push` leaves History on the stack, so `canPop()` is true
      // here.
      expect(Navigator.of(detailContext).canPop(), isTrue);

      await _settle(tester);
    },
  );

  Future<GoRouter> pumpApp(WidgetTester tester, KiteDb db) async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(_appWith(KitePreferences(prefs), db));
    await tester.pumpAndSettle();
    return GoRouter.of(tester.element(find.byType(Scaffold).first));
  }

  testWidgets('A108: /session/:id/replay/abc non lancia — mostra "Jump not found."', (
    tester,
  ) async {
    await seedDevDataIfEmpty(db);
    final GoRouter router = await pumpApp(tester, db);

    router.go('/session/dev-seed-wing-pb/replay/abc');
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text(_en.jumpNotFound), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('A108: path sconosciuto → pagina errore con CTA Home che porta a /home', (
    tester,
  ) async {
    final GoRouter router = await pumpApp(tester, db);

    router.go('/nope');
    await tester.pumpAndSettle();

    expect(find.text(_en.routeNotFound), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'HOME'));
    await tester.pumpAndSettle();

    // `Hi, Rider` e non `Wind's up, Rider`: senza backend meteo la Home non
    // afferma nulla sul vento (N182).
    expect(find.text(_en.homeGreetingCalm('Rider')), findsOneWidget);

    await _settle(tester);
  });

  testWidgets(
    'A108: la rotta non risolta lascia un log strutturato, non solo la pagina',
    (tester) async {
      final List<KiteLogRecord> records = <KiteLogRecord>[];
      void sink(KiteLogRecord record) => records.add(record);
      KiteLog.addSink(sink);
      addTearDown(() => KiteLog.removeSink(sink));

      final GoRouter router = await pumpApp(tester, db);

      router.go('/nope');
      await tester.pumpAndSettle();

      final KiteLogRecord record = records.firstWhere(
        (KiteLogRecord r) => r.tag == 'router',
        orElse: () => throw StateError('nessun log dal router: $records'),
      );
      expect(record.level, KiteLogLevel.error);
      expect(record.message, contains('/nope'));
      expect(record.error, isNotNull);

      await _settle(tester);
    },
  );

  testWidgets('N16: /onboarding con onboarding_done=true reindirizza a Home', (
    tester,
  ) async {
    final GoRouter router = await pumpApp(tester, db);

    router.go(KiteRoutes.onboarding);
    await tester.pumpAndSettle();

    expect(find.text(_en.homeGreetingCalm('Rider')), findsOneWidget);
    expect(find.text(_en.onboardingSportTitle), findsNothing);

    await _settle(tester);
  });

  testWidgets('N16: la rotta replay reale monta JumpReplayScreen sul salto 0', (
    tester,
  ) async {
    await seedDevDataIfEmpty(db);
    final GoRouter router = await pumpApp(tester, db);

    router.go(KiteRoutes.jumpReplay('dev-seed-wing-pb', 0));
    await tester.pumpAndSettle();

    expect(find.byType(JumpReplayScreen), findsOneWidget);
    expect(find.textContaining('JUMP 1 OF'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('N294: l\'avatar della Home porta al profilo', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final prefs = await SharedPreferences.getInstance();

    final GoRouter router = GoRouter(
      initialLocation: KiteRoutes.home,
      routes: [
        GoRoute(path: KiteRoutes.home, builder: (context, state) => const HomeScreen()),
        GoRoute(
          path: KiteRoutes.profile,
          builder: (context, state) => const Scaffold(body: Center(child: Text('PROFILE STUB'))),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          preferencesProvider.overrideWithValue(KitePreferences(prefs)),
          kiteDbProvider.overrideWithValue(db),
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('home-profile-avatar')));
    await tester.pumpAndSettle();

    expect(find.text('PROFILE STUB'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('language override flips the whole shell to Italian (A47)', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'onboarding_done': true,
      'pref_locale': 'it',
    });
    final KitePreferences prefs = KitePreferences(
      await SharedPreferences.getInstance(),
    );
    final AppLocalizations it = lookupAppLocalizations(const Locale('it'));

    await tester.pumpWidget(_localizedAppWith(prefs, db));
    await tester.pumpAndSettle();

    // La tab bar e la Home parlano italiano: l'override non tocca solo la
    // riga "Lingua" del profilo, ribalta l'intera shell (A47).
    expect(find.text(it.tabYouCaption), findsOneWidget);
    expect(find.text(_en.tabYouCaption), findsNothing);
    expect(find.text(it.homeGreetingCalm('Rider')), findsOneWidget);
    expect(find.text(_en.homeGreetingCalm('Rider')), findsNothing);

    await _settle(tester);
  });
}
