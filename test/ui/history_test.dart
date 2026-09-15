import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/iap/iap_providers.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/session_providers.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/metrics/foil_metrics.dart';
import 'package:kite/platform/host_platform.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/metrics/speed_stats.dart';
import 'package:kite/ui/foundation/format.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/foundation/tokens.dart';
import 'package:kite/ui/foundation/widgets/spark_arc.dart';
import 'package:kite/ui/screens/history/history_screen.dart';
import 'package:kite/ui/shell/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/pump_localized.dart';
import 'harness/phone.dart';

/// Le asserzioni leggono la stessa tabella della UI: i test montano `en`.
final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

/// Same rationale as `test/ui/home_test.dart`/`session_detail_test.dart` —
/// `kiteDbProvider` and `preferencesProvider` need overriding (`_SessionRow`
/// now reads `unitsProvider`, which watches `preferencesProvider`; without
/// an override that throws), and every test explicitly tears the widget
/// tree down + settles once more so Drift's `.watch()` teardown timer fires
/// inside the test body (see those files' identical doc comments for why
/// `flutter_test`'s "no pending Timer" assertion requires this).
/// `hostPlatform`: stesso pin di `test/ui/home_test.dart` — nel binding di
/// `flutter_test` `defaultTargetPlatform` è Android, e senza questo default
/// l'archivio mostrerebbe ovunque la copy N209 "nessuna sorgente di
/// sessioni".
Future<Widget> _appWith(
  KiteDb db, {
  List<Override> extraOverrides = const [],
  Locale locale = const Locale('en'),
  bool premium = false,
  KiteHostPlatform hostPlatform = KiteHostPlatform.ios,
}) async {
  SharedPreferences.setMockInitialValues(const {});
  final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
  return localizedApp(
    home: const HistoryScreen(),
    locale: locale,
    theme: kiteDarkTheme,
    overrides: [
      kiteDbProvider.overrideWithValue(db),
      preferencesProvider.overrideWithValue(prefs),
      premiumEntitlementProvider.overrideWith((ref) async => premium),
      hostPlatformProvider.overrideWithValue(hostPlatform),
      ...extraOverrides,
    ],
  );
}

/// Variante con router per il solo test della chip bloccata: `context.push`
/// richiede un `GoRouter` nell'albero (stessa ragione documentata da
/// `_wrapWithRouter` in `coach_test.dart`). La rotta del paywall monta un
/// segnaposto: qui conta che il tap navighi, non che cosa disegni il
/// paywall.
Future<Widget> _appWithRouter(KiteDb db) async {
  SharedPreferences.setMockInitialValues(const {});
  final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
  final GoRouter router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (BuildContext context, GoRouterState state) =>
            const HistoryScreen(),
      ),
      GoRoute(
        path: KiteRoutes.paywall,
        builder: (BuildContext context, GoRouterState state) =>
            const Scaffold(body: Center(child: Text('PAYWALL'))),
      ),
    ],
  );
  addTearDown(router.dispose);
  return localizedRouterApp(
    routerConfig: router,
    theme: kiteDarkTheme,
    overrides: [
      kiteDbProvider.overrideWithValue(db),
      preferencesProvider.overrideWithValue(prefs),
      premiumEntitlementProvider.overrideWith((ref) async => false),
    ],
  );
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

/// La lista dell'archivio è pigra (A65): una riga fuori dal viewport non è
/// costruita affatto, quindi un test che la cerca deve prima scorrere fino a
/// lei. Va chiamata nell'ordine in cui le righe compaiono (dalla più recente
/// alla più vecchia): scorre solo verso il basso e si ferma appena la trova.
Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(target, 120);
  await tester.pumpAndSettle();
}

/// Inserts a session directly via the DAO (no need to run the full
/// watch-payload → metrics-engine pipeline, same shortcut
/// `session_detail_test.dart`'s "no-track-session" fixture uses) — lets each
/// fixture below pin exact heights/foil/pump numbers instead of reverse
/// -engineering them from a synthetic GPS walk.
Future<void> _insertSession(
  KiteDb db, {
  required String id,
  required Sport sport,
  required DateTime startedAt,
  required String spotName,
  required int durationS,
  List<Jump> jumps = const [],
  FoilMetrics? foil,
  int movingTimeS = 0,
}) {
  return db.sessionDao.insertFullSession(
    summary: SessionSummary(
      id: id,
      sport: sport,
      startedAt: startedAt,
      durationS: durationS,
    ),
    metrics: SessionMetrics(
      speed: SpeedStats(
        maxSpeedMs: 8,
        avgMovingSpeedMs: 5,
        distanceM: 1000,
        movingTimeS: movingTimeS,
      ),
      jumps: jumps,
      maneuvers: const [],
      foil: foil,
      issues: const [],
    ),
    cleanedTrack: const [],
    spotName: spotName,
  );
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

  /// Seeds 4 sessions across 2 calendar months:
  /// - `pb-session` (2 days ago, current month) — the all-time PB, 8.42 M.
  /// - `no-jump-session` (5 days ago, current month) — no jumps.
  /// - `second-wing-session` (10 days ago, current month) — a smaller jump.
  /// - `old-session` (45 days ago — always a different calendar month than
  ///   "now", since 45 > any single month's length) — outside the MONTH
  ///   window (>30 days) but inside SEASON/ALL TIME.
  Future<void> seedFixtures() async {
    await _insertSession(
      db,
      id: 'pb-session',
      sport: Sport.wing,
      startedAt: now.subtract(const Duration(days: 2)),
      spotName: 'Lo Stagnone',
      durationS: 8460,
      jumps: const [
        Jump(tTakeoffMs: 1000, airtimeMs: 2940, heightM: 8.42, landingPeakG: 1.8),
      ],
      foil: const FoilMetrics(foilTimeS: 1200, foilRatio: 0.68, pumpCount: 40),
      movingTimeS: 3600,
    );
    await _insertSession(
      db,
      id: 'no-jump-session',
      sport: Sport.kite,
      startedAt: now.subtract(const Duration(days: 5)),
      spotName: 'Lo Stagnone',
      durationS: 2520,
    );
    await _insertSession(
      db,
      id: 'second-wing-session',
      sport: Sport.wing,
      startedAt: now.subtract(const Duration(days: 10)),
      spotName: 'Lo Stagnone',
      durationS: 6000,
      jumps: const [
        Jump(tTakeoffMs: 1000, airtimeMs: 2000, heightM: 5.5, landingPeakG: 1.6),
      ],
      foil: const FoilMetrics(foilTimeS: 900, foilRatio: 0.5, pumpCount: 30),
      movingTimeS: 3000,
    );
    await _insertSession(
      db,
      id: 'old-session',
      sport: Sport.wing,
      startedAt: now.subtract(const Duration(days: 45)),
      spotName: 'Punta S. Teodoro',
      durationS: 6480,
      jumps: const [
        Jump(tTakeoffMs: 1000, airtimeMs: 2200, heightM: 6.10, landingPeakG: 2.6),
      ],
    );
  }

  testWidgets('renders month section headers + every row under ALL TIME', (
    tester,
  ) async {
    await seedFixtures();
    await tester.pumpWidget(await _appWith(db));
    await tester.pumpAndSettle();

    await tester.tap(find.text('ALL TIME'));
    await tester.pumpAndSettle();

    // Ordine della lista: intestazione del mese corrente, le sue 3 sessioni
    // (dalla più recente), poi l'intestazione del mese di 45 giorni fa e la
    // sua unica sessione. Si scorre riga per riga perché sotto la lista
    // pigra le righe in fondo non esistono finché non entrano in viewport —
    // e da E10.5 la prima riga sta già sotto il blocco trend (chip metrica,
    // grafico, delta tile, upsell), quindi anche lei va raggiunta.
    await _scrollTo(tester, find.text(KiteFormat.monthYear(const Locale('en'), now)));
    expect(find.text(KiteFormat.monthYear(const Locale('en'), now)), findsOneWidget);
    await _scrollTo(tester, find.byKey(const ValueKey('history-row-pb-session')));
    expect(find.byKey(const ValueKey('history-row-pb-session')), findsOneWidget);
    await _scrollTo(
      tester,
      find.byKey(const ValueKey('history-row-no-jump-session')),
    );
    await _scrollTo(
      tester,
      find.byKey(const ValueKey('history-row-second-wing-session')),
    );
    await _scrollTo(
      tester,
      find.text(KiteFormat.monthYear(const Locale('en'), now.subtract(const Duration(days: 45)))),
    );
    await _scrollTo(
      tester,
      find.byKey(const ValueKey('history-row-old-session')),
    );
    expect(find.byKey(const ValueKey('history-row-old-session')), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('group header follows the locale (it)', (tester) async {
    await seedFixtures();
    await tester.pumpWidget(await _appWith(db, locale: const Locale('it')));
    await tester.pumpAndSettle();

    // Il nome del mese italiano differisce da quello inglese per tutti e 12
    // i mesi, quindi la presenza dell'uno e l'assenza dell'altro provano che
    // l'intestazione segue davvero la lingua e non una lista fissa in EN.
    await _scrollTo(tester, find.text(KiteFormat.monthYear(const Locale('it'), now)));
    expect(find.text(KiteFormat.monthYear(const Locale('it'), now)), findsOneWidget);
    expect(find.text(KiteFormat.monthYear(const Locale('en'), now)), findsNothing);

    await _settle(tester);
  });

  testWidgets('PB row shows the amber value + "M · PB" tag', (tester) async {
    await seedFixtures();
    await tester.pumpWidget(await _appWith(db));
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.byKey(const ValueKey('history-row-pb-session')));
    expect(find.text('8.42'), findsOneWidget);
    expect(find.text('M · PB'), findsOneWidget);

    final Text heightText = tester.widget<Text>(find.text('8.42'));
    expect(heightText.style?.color, KiteColors.dark.signal);

    await _settle(tester);
  });

  testWidgets('row sparkline apex scales with the jump height vs PB (N180)', (tester) async {
    await seedFixtures();
    await tester.pumpWidget(await _appWith(db));
    await tester.pumpAndSettle();

    SparkArc arcIn(String rowId) => tester.widget<SparkArc>(
      find.descendant(of: find.byKey(ValueKey('history-row-$rowId')), matching: find.byType(SparkArc)),
    );
    // Lista pigra: si legge una riga alla volta, scorrendo nell'ordine in cui
    // compaiono (pb → no-jump → second-wing).
    await _scrollTo(tester, find.byKey(const ValueKey('history-row-pb-session')));
    expect(arcIn('pb-session').apexScale, 1.0);
    await _scrollTo(
      tester,
      find.byKey(const ValueKey('history-row-no-jump-session')),
    );
    expect(arcIn('no-jump-session').apexScale, 0.0);
    await _scrollTo(
      tester,
      find.byKey(const ValueKey('history-row-second-wing-session')),
    );
    expect(arcIn('second-wing-session').apexScale, closeTo(5.5 / 8.42, 1e-9));

    await _settle(tester);
  });

  testWidgets(
    'N288: la riga senza salti attenua solo lo sparkline — data, meta e '
    '"NO JUMPS" restano a piena opacità',
    (tester) async {
      await seedFixtures();
      await tester.pumpWidget(await _appWith(db));
      await tester.pumpAndSettle();

      final Finder rowFinder = find.byKey(
        const ValueKey('history-row-no-jump-session'),
      );
      await _scrollTo(tester, rowFinder);
      expect(find.text('NO JUMPS'), findsOneWidget);
      expect(rowFinder, findsOneWidget);

      // Nessun Opacity avvolge più l'intera riga…
      expect(
        find.ancestor(of: rowFinder, matching: find.byType(Opacity)),
        findsNothing,
      );
      // …e nessuno avvolge i testi.
      expect(
        find.ancestor(of: find.text('NO JUMPS'), matching: find.byType(Opacity)),
        findsNothing,
      );
      // L'unico Opacity rimasto dentro la riga è quello dello sparkline.
      final Finder sparkOpacity = find.descendant(
        of: rowFinder,
        matching: find.byType(Opacity),
      );
      expect(sparkOpacity, findsOneWidget);
      expect(tester.widget<Opacity>(sparkOpacity).opacity, 0.55);

      // La riga con salti non attenua nulla.
      final Finder pbRow = find.byKey(const ValueKey('history-row-pb-session'));
      final Finder pbOpacity = find.descendant(
        of: pbRow,
        matching: find.byType(Opacity),
      );
      expect(tester.widget<Opacity>(pbOpacity).opacity, 1.0);

      await _settle(tester);
    },
  );

  testWidgets(
    'segmented switch changes the visible range — old session appears '
    'only outside MONTH',
    (tester) async {
      await seedFixtures();
      await tester.pumpWidget(await _appWith(db));
      await tester.pumpAndSettle();

      // Default segment is MONTH — 45-days-ago session is outside the
      // trailing-30-day window.
      expect(
        find.byKey(const ValueKey('history-row-old-session')),
        findsNothing,
      );

      await tester.tap(find.text('ALL TIME'));
      await tester.pumpAndSettle();

      final Finder oldRow = find.byKey(
        const ValueKey('history-row-old-session'),
      );
      await _scrollTo(tester, oldRow);
      expect(oldRow, findsOneWidget);

      await _settle(tester);
    },
  );

  testWidgets('la card trend mostra titolo, variazione e PB reali', (tester) async {
    await seedFixtures();
    await tester.pumpWidget(await _appWith(db));
    await tester.pumpAndSettle();

    // pb-session (8.42 M) e second-wing-session (5.5 M) sono entrambe nella
    // finestra MONTH: la serie va da 5.5 a 8.42 (+53%) e il PB è quello
    // reale di sempre.
    expect(
      find.text(_en.trendChartCaption(_en.trendMetricHeightTitle, 2)),
      findsOneWidget,
    );
    expect(
      find.text(_en.historyPbBadgeWithDelta('+53%', '8.42')),
      findsOneWidget,
    );

    await _settle(tester);
  });

  testWidgets(
    'SEASON segment shows a trailing-6-month session and hides an older one',
    (tester) async {
      // 60 days ago is well inside SEASON's trailing-6-calendar-month
      // window; 200 days ago comfortably clears it (6 calendar months is
      // ~182-184 days), with enough margin to be robust regardless of which
      // months the window spans.
      await _insertSession(
        db,
        id: 'season-recent-session',
        sport: Sport.wing,
        startedAt: now.subtract(const Duration(days: 60)),
        spotName: 'Lo Stagnone',
        durationS: 3600,
      );
      await _insertSession(
        db,
        id: 'season-old-session',
        sport: Sport.wing,
        startedAt: now.subtract(const Duration(days: 200)),
        spotName: 'Lo Stagnone',
        durationS: 3600,
      );
      await tester.pumpWidget(await _appWith(db));
      await tester.pumpAndSettle();

      await tester.tap(find.text('SEASON'));
      await tester.pumpAndSettle();

      await _scrollTo(
        tester,
        find.byKey(const ValueKey('history-row-season-recent-session')),
      );
      expect(
        find.byKey(const ValueKey('history-row-season-recent-session')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('history-row-season-old-session')),
        findsNothing,
      );

      // Same 200-day-old session reappears once the window widens to ALL
      // TIME — proves it's genuinely filtered by SEASON's cutoff, not
      // missing from the DB/list entirely. Lo scroll precedente ha portato
      // il segmentato fuori dal viewport: va riportato a schermo prima del
      // tap.
      await tester.ensureVisible(find.text('ALL TIME'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ALL TIME'));
      await tester.pumpAndSettle();
      await _scrollTo(
        tester,
        find.byKey(const ValueKey('history-row-season-old-session')),
      );
      expect(
        find.byKey(const ValueKey('history-row-season-old-session')),
        findsOneWidget,
      );

      await _settle(tester);
    },
  );

  testWidgets(
    'groups December + January sessions into separate cross-year month '
    'headers, not merged by month name alone',
    (tester) async {
      // Fixed calendar dates (not relative to `now`) so this test is
      // independent of when it runs — both land under ALL TIME regardless.
      // `_groupByMonth`'s label includes the year (`KiteFormat.monthYear`), so a
      // December/January pair a year apart must never collapse into one
      // group even though a sequential same-month-name bug could plausibly
      // merge adjacent December-only or January-only runs.
      await _insertSession(
        db,
        id: 'december-session',
        sport: Sport.wing,
        startedAt: DateTime(2024, 12, 20),
        spotName: 'Lo Stagnone',
        durationS: 3600,
      );
      await _insertSession(
        db,
        id: 'january-session',
        sport: Sport.wing,
        startedAt: DateTime(2025, 1, 5),
        spotName: 'Lo Stagnone',
        durationS: 3600,
      );
      await tester.pumpWidget(await _appWith(db));
      await tester.pumpAndSettle();

      await tester.tap(find.text('ALL TIME'));
      await tester.pumpAndSettle();

      await _scrollTo(tester, find.text('JANUARY 2025'));
      expect(find.text('JANUARY 2025'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('history-row-january-session')),
        findsOneWidget,
      );
      await _scrollTo(tester, find.text('DECEMBER 2024'));
      expect(find.text('DECEMBER 2024'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('history-row-december-session')),
        findsOneWidget,
      );

      await _settle(tester);
    },
  );

  testWidgets('shows the quiet empty-state placeholder with no sessions', (
    tester,
  ) async {
    await tester.pumpWidget(await _appWith(db));
    await tester.pumpAndSettle();

    expect(
      find.text(_en.sessionsEmptyNone),
      findsOneWidget,
    );
    expect(find.text(_en.historyCaption(0, '0 H')), findsOneWidget);

    await _settle(tester);
  });

  testWidgets(
    'le sessioni con copertura IMU insufficiente non entrano nella media '
    'foil (A50)',
    (tester) async {
      await _insertSession(
        db,
        id: 'w-good',
        sport: Sport.wing,
        startedAt: now.subtract(const Duration(days: 2)),
        spotName: 'Lo Stagnone',
        durationS: 1800,
        foil: const FoilMetrics(
          foilTimeS: 1200,
          foilRatio: 0.68,
          pumpCount: 40,
          measuredMovingS: 1765,
          unknownMovingS: 0,
        ),
        movingTimeS: 1765,
      );
      await _insertSession(
        db,
        id: 'w-blind',
        sport: Sport.wing,
        startedAt: now.subtract(const Duration(days: 3)),
        spotName: 'Lo Stagnone',
        durationS: 1800,
        foil: const FoilMetrics(
          foilTimeS: 10,
          foilRatio: 0.02,
          pumpCount: 1,
          measuredMovingS: 60,
          unknownMovingS: 1700,
        ),
        movingTimeS: 1760,
      );

      await tester.pumpWidget(await _appWith(db));
      await tester.pumpAndSettle();

      // 68%, non la media 35% falsata dalla sessione senza IMU. Il periodo
      // precedente è vuoto, quindi il tile è quello senza delta e il valore
      // include l'unità ('68%', cfr. `_foilTile`).
      expect(find.text('68%'), findsOneWidget);
      expect(find.text('35%'), findsNothing);
      await _settle(tester);
    },
  );

  testWidgets('swipe-to-delete on a history row removes the session after confirmation', (tester) async {
    await _insertSession(db, id: 'a', sport: Sport.wing, startedAt: DateTime.now(), spotName: 'Lo Stagnone', durationS: 3600);
    await tester.pumpWidget(await _appWith(db));
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.byKey(const ValueKey('history-dismiss-a')));
    await tester.drag(find.byKey(const ValueKey('history-dismiss-a')), const Offset(-500, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.commonDelete));
    await tester.pumpAndSettle();

    expect(await db.sessionDao.sessionById('a'), isNull);
    // `a` was the only session: deleting it empties `allSessions`, so the
    // screen falls to the top-level empty state (not the per-period one —
    // that only shows with other sessions outside the selected window).
    expect(
      find.text(_en.sessionsEmptyNone),
      findsOneWidget,
    );
    await _settle(tester);
  });

  testWidgets('History: no empty state and no "0 SESSIONS" while the stream is loading', (tester) async {
    final controller = StreamController<List<SessionListItem>>();
    addTearDown(controller.close);

    await tester.pumpWidget(
      localizedApp(
        home: const HistoryScreen(),
        theme: kiteDarkTheme,
        overrides: [
          kiteDbProvider.overrideWithValue(db),
          sessionsStreamProvider.overrideWith((ref) => controller.stream),
          hostPlatformProvider.overrideWithValue(KiteHostPlatform.ios),
        ],
      ),
    );
    await tester.pump();

    expect(find.text(_en.sessionsEmptyNone), findsNothing);
    expect(find.textContaining('0 SESSIONS'), findsNothing);
    expect(find.text(_en.historyCaptionUnknown), findsOneWidget);

    controller.add(const []);
    await tester.pump();
    await tester.pump();
    expect(find.text(_en.sessionsEmptyNone), findsOneWidget);
    expect(find.text(_en.historyCaption(0, '0 H')), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('N278: 375×667 a 1.6× — header e lista senza overflow', (tester) async {
    usePhoneSurface(tester, logical: kSmallPhoneLogicalSize, dpr: 2.0);
    useTextScale(tester, 1.6);
    await seedFixtures();
    await tester.pumpWidget(await _appWith(db));
    await tester.pumpAndSettle();

    expectNoOverflow(tester);
    expect(find.text(_en.historyTitle), findsOneWidget);

    await _settle(tester);
  });

  testWidgets(
    'A65: con 300 sessioni la lista costruisce solo le righe visibili',
    (tester) async {
      usePhoneSurface(tester);
      // 300 sessioni una ogni 2 ore all'indietro = ~25 giorni: stanno tutte
      // dentro la finestra MONTH di default, quindi la lista è davvero
      // lunga senza dover cambiare segmento.
      for (var i = 0; i < 300; i++) {
        await _insertSession(
          db,
          id: 's-${i.toString().padLeft(3, '0')}',
          sport: Sport.wing,
          startedAt: now.subtract(Duration(hours: 2 * i)),
          spotName: 'Lo Stagnone',
          durationS: 3600,
          jumps: [
            Jump(
              tTakeoffMs: 1000,
              airtimeMs: 2000,
              heightM: 4 + (i % 5) * 0.1,
              landingPeakG: 1.5,
            ),
          ],
        );
      }

      await tester.pumpWidget(await _appWith(db));
      await tester.pumpAndSettle();

      // La prima riga è a schermo…
      expect(find.byKey(const ValueKey('history-row-s-000')), findsOneWidget);
      // …l'ultima (la più vecchia) non è mai stata costruita: prima del fix
      // la Column dentro il SingleChildScrollView le istanziava tutte e 300,
      // ognuna con il suo CustomPaint.
      expect(find.byKey(const ValueKey('history-row-s-299')), findsNothing);

      await _settle(tester);
    },
  );

  testWidgets(
    'A99: il 31 agosto SEASON include ancora le sessioni di inizio marzo',
    (tester) async {
      // monthsAgo(2026-08-31, 6) senza clamp calcola DateTime(2026, 2, 31),
      // che Dart normalizza in 2026-03-03: la finestra partiva DOPO questa
      // sessione, che spariva da grafico, gruppi e medie.
      final DateTime fixedNow = DateTime(2026, 8, 31, 10);
      await _insertSession(
        db,
        id: 'edge-session',
        sport: Sport.wing,
        startedAt: DateTime(2026, 3, 1, 9),
        spotName: 'Lo Stagnone',
        durationS: 3600,
      );

      await tester.pumpWidget(
        await _appWith(
          db,
          extraOverrides: [clockProvider.overrideWithValue(() => fixedNow)],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('SEASON'));
      await tester.pumpAndSettle();

      await _scrollTo(
        tester,
        find.byKey(const ValueKey('history-row-edge-session')),
      );
      expect(
        find.byKey(const ValueKey('history-row-edge-session')),
        findsOneWidget,
      );

      await _settle(tester);
    },
  );

  testWidgets('utente gratis: chip premium bloccate e card di upsell', (tester) async {
    await seedFixtures();
    await tester.pumpWidget(await _appWith(db));
    await tester.pumpAndSettle();

    // La chip dell'altezza è libera; le altre cinque portano il marcatore.
    expect(find.text(_en.trendMetricHeightChip), findsOneWidget);
    expect(
      find.text(_en.trendLockedChip(_en.trendMetricSpeedChip)),
      findsOneWidget,
    );
    expect(find.text(_en.trendMetricSpeedChip), findsNothing);
    expect(find.text(_en.trendUpsellTitle), findsOneWidget);
    expect(find.text(_en.trendSpotBreakdownTitle), findsNothing);
    expect(find.text(_en.trendPbTimelineTitle), findsNothing);
    expect(
      find.text(_en.trendChartCaption(_en.trendMetricHeightTitle, 2)),
      findsOneWidget,
    );

    await _settle(tester);
  });

  testWidgets('utente gratis: la chip bloccata apre il paywall', (tester) async {
    await seedFixtures();
    await tester.pumpWidget(await _appWithRouter(db));
    await tester.pumpAndSettle();

    final Finder lockedChip =
        find.text(_en.trendLockedChip(_en.trendMetricSpeedChip));
    await tester.ensureVisible(lockedChip);
    await tester.tap(lockedChip);
    await tester.pumpAndSettle();

    // Il router finto monta un segnaposto sulla route del paywall: qui conta
    // che il tap navighi invece di cambiare metrica.
    expect(find.text('PAYWALL'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets(
    'utente Pro: cambia metrica, vede breakdown per spot e timeline PB',
    (tester) async {
      await seedFixtures();
      await tester.pumpWidget(await _appWith(db, premium: true));
      await tester.pumpAndSettle();

      expect(find.text(_en.trendUpsellTitle), findsNothing);
      expect(find.text(_en.trendSpotBreakdownTitle), findsOneWidget);
      expect(find.text(_en.trendPbTimelineTitle), findsOneWidget);

      await tester.tap(find.text(_en.trendMetricSpeedChip));
      await tester.pumpAndSettle();
      expect(
        find.text(_en.trendChartCaption(_en.trendMetricSpeedTitle, 3)),
        findsOneWidget,
      );

      await _settle(tester);
    },
  );

  testWidgets(
    'timeline PB: record di sempre anche sotto MONTH, non massimi di finestra',
    (tester) async {
      await seedFixtures();
      await tester.pumpWidget(await _appWith(db, premium: true));
      await tester.pumpAndSettle();

      // Periodo di default MONTH: `old-session` (45 giorni fa, 6.10 M) sta
      // fuori dalla finestra, `second-wing-session` (10 giorni fa, 5.50 M)
      // dentro. Se la timeline girasse sul periodo, la prima tappa sarebbe
      // 5.50 M chiamato record — mentre il badge della card sopra dice che
      // il PB è 8.42. Gira su tutte le sessioni: 6.10 → 8.42, e 5.50 non è
      // mai stato un record.
      expect(find.text(_en.trendPbTimelineCaption), findsOneWidget);
      expect(find.text('6.10 M'), findsOneWidget);
      expect(find.text('8.42 M'), findsOneWidget);
      expect(find.text('5.50 M'), findsNothing);

      await _settle(tester);
    },
  );

  testWidgets(
    'metrica senza dati: il grafico dice che non ce ne sono, non disegna zeri',
    (tester) async {
      await seedFixtures();
      await tester.pumpWidget(await _appWith(db, premium: true));
      await tester.pumpAndSettle();

      await tester.tap(find.text(_en.trendMetricGybeChip));
      await tester.pumpAndSettle();

      expect(find.text(_en.trendNoDataForMetric), findsOneWidget);

      await _settle(tester);
    },
  );

  group('Empty state onesto per piattaforma (N209)', () {
    testWidgets(
      'Android: History dice che il tracking richiede Apple Watch',
      (tester) async {
        await tester.pumpWidget(
          await _appWith(db, hostPlatform: KiteHostPlatform.android),
        );
        await tester.pumpAndSettle();

        expect(find.text(_en.historyEmptyNoSessionSource), findsOneWidget);
        expect(find.text(_en.sessionsEmptyNone), findsNothing);

        await _settle(tester);
      },
    );

    testWidgets(
      'iOS: History mantiene la copy della prima uscita',
      (tester) async {
        await tester.pumpWidget(
          await _appWith(db, hostPlatform: KiteHostPlatform.ios),
        );
        await tester.pumpAndSettle();

        expect(find.text(_en.sessionsEmptyNone), findsOneWidget);

        await _settle(tester);
      },
    );
  });
}
