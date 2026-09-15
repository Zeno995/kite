import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/spot_repository.dart';
import 'package:kite/data/community/weather_providers.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/session_providers.dart';
import 'package:kite/dev/dev_seed.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/metrics/speed_stats.dart';
import 'package:kite/platform/host_platform.dart';
import 'package:kite/platform/watch_status.dart';
import 'package:kite/ui/foundation/widgets/wind_rose.dart';
import 'package:kite/ui/screens/home/home_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/pump_localized.dart';
import 'harness/phone.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

const String _kHomeSpotUuid = '550e8400-e29b-41d4-a716-446655440000';

/// Fake [SpotApi]/[WeatherApi] — no network, same technique
/// `test/data/spot_repository_test.dart`/`test/data/weather_providers_test.
/// dart`'s own fakes use for [SpotRepository]/[WeatherRepository].
class _FakeSpotApi implements SpotApi {
  _FakeSpotApi(this.row);

  final Map<String, dynamic>? row;

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async => id == row?['id'] ? row : null;

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async => const [];

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    double deltaDeg = 0.25,
    int limit = 20,
  }) async => const [];
}

class _FakeWeatherApi implements WeatherApi {
  _FakeWeatherApi(this.hourly);

  final List<Map<String, dynamic>> hourly;

  @override
  Future<WeatherPayload> fetchHourly({required double lat, required double lon}) async => WeatherPayload(
    hourly: hourly,
    utcOffsetSeconds: _kSpotOffsetSeconds,
    timezone: 'Europe/Rome',
  );
}

/// Meteo che non risolve finché il test non apre il cancello — serve a
/// osservare lo stato di caricamento, che prima era indistinguibile
/// dall'errore.
class _HangingWeatherApi implements WeatherApi {
  final Completer<WeatherPayload> gate = Completer<WeatherPayload>();

  @override
  Future<WeatherPayload> fetchHourly({required double lat, required double lon}) => gate.future;
}

/// Fuso dello spot delle fixture: UTC+2 (Lo Stagnone, agosto). Le ore sono
/// costruite come orologio *dello spot* (`DateTime.utc(...)`) e convertite in
/// istante UTC qui, così le etichette attese non dipendono dal fuso della
/// macchina che esegue i test.
const int _kSpotOffsetSeconds = 2 * 3600;

DateTime _utcOf(DateTime atSpot) => atSpot.subtract(const Duration(seconds: _kSpotOffsetSeconds));

String _naive(DateTime atSpot) =>
    '${atSpot.year.toString().padLeft(4, '0')}-${atSpot.month.toString().padLeft(2, '0')}-'
    '${atSpot.day.toString().padLeft(2, '0')}T${atSpot.hour.toString().padLeft(2, '0')}:'
    '${atSpot.minute.toString().padLeft(2, '0')}';

Map<String, dynamic> _hourAtSpot(
  DateTime atSpot, {
  double windKn = 22,
  double gustKn = 27,
  double dirDeg = 157,
  double tempC = 26,
}) => {
  'time': _utcOf(atSpot).toIso8601String(),
  'localTime': _naive(atSpot),
  'windKn': windKn,
  'gustKn': gustKn,
  'dirDeg': dirDeg,
  'tempC': tempC,
};

/// Only `kiteDbProvider`/`preferencesProvider` need overriding by default —
/// Home has no dependency on `sessionRepositoryProvider` (that's the
/// watch-ingest path, not read). No `go_router` ancestor either: none of
/// these tests tap a nav link/card, and `context.go(...)`/`context.push(...)`
/// calls only run inside `onTap` closures, never during build.
/// `hostPlatform` è fissata a iOS per default (N209): nel binding di
/// `flutter_test` `defaultTargetPlatform` è Android, quindi senza questo
/// pin ogni test di questo file leggerebbe la copy "nessuna sorgente di
/// sessioni" invece di quella del prodotto che spedisce. I test che
/// vogliono davvero Android la passano esplicitamente.
Widget _appWith(
  KiteDb db,
  KitePreferences prefs, {
  List<Override> extraOverrides = const [],
  KiteHostPlatform hostPlatform = KiteHostPlatform.ios,
}) {
  return localizedApp(
    overrides: [
      kiteDbProvider.overrideWithValue(db),
      preferencesProvider.overrideWithValue(prefs),
      hostPlatformProvider.overrideWithValue(hostPlatform),
      ...extraOverrides,
    ],
    home: const HomeScreen(),
  );
}

/// `homeSpot: null` (default) — the hero's own no-data honesty path; pass a
/// real uuid to exercise the "home spot configured" paths.
Future<KitePreferences> _freshPrefs({String? homeSpot}) async {
  SharedPreferences.setMockInitialValues(homeSpot == null ? {} : {'pref_home_spot': homeSpot});
  return KitePreferences(await SharedPreferences.getInstance());
}

/// `HomeScreen` holds a live `sessionsStreamProvider` subscription (Drift's
/// `.watch()` under the hood). Tearing that down triggers Drift's
/// `StreamQueryStore` to schedule a zero-duration `Timer` to mark the query
/// closed — fine in real usage, but `flutter_test`'s binding asserts *no*
/// pending `Timer` exists once a test body returns. `ProviderScope`/the
/// stream only actually gets disposed when the widget tree is torn down,
/// which normally happens *after* the test callback has already returned
/// (too late to `pump()` again) — so every test here explicitly swaps in an
/// empty tree and pumps once more, forcing that teardown (and the timer it
/// schedules) to happen, and flush, while still inside the test body.
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  // A bare `pump()` (no duration) never advances the fake clock, so a
  // zero-duration `Timer` scheduled synchronously by the swap above (see
  // this function's doc comment) never actually fires — `pumpAndSettle`
  // repeatedly elapses time until no frames/timers remain pending, which
  // does.
  await tester.pumpAndSettle();
}

void main() {
  late KiteDb db;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = KiteDb(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  group('Home spot hero (ui-spec §3 2.1) — real data as of T11', () {
    testWidgets('N275: hero a 375pt e 2.0× con "Meteo non disponibile" — nessun overflow', (tester) async {
      usePhoneSurface(tester, logical: kSmallPhoneLogicalSize, dpr: 2.0);
      useTextScale(tester, 2.0);
      final KitePreferences prefs = await _freshPrefs(homeSpot: _kHomeSpotUuid);
      await tester.pumpWidget(
        _appWith(
          db,
          prefs,
          extraOverrides: [
            spotRepositoryProvider.overrideWithValue(
              SpotRepository(_FakeSpotApi({'id': _kHomeSpotUuid, 'name': 'Lo Stagnone', 'lat': 37.86, 'lon': 12.46, 'country': 'IT'})),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expectNoOverflow(tester);
      expect(find.text(_en.homeWeatherUnavailable), findsOneWidget);

      await _settle(tester);
    });

    testWidgets('no home spot set: the whole spot band is absent, not a row of placeholders', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_appWith(db, prefs));
      await tester.pumpAndSettle();

      // Nothing about a spot renders: no label, no fallback caption, and no
      // dashed add tile — the first screen goes straight to the sessions.
      expect(find.text(_en.homeSpotCaption), findsNothing);
      expect(find.text('HOME SPOT · DEMO'), findsNothing);
      expect(find.text(_en.homeWeatherUnavailable), findsNothing);
      expect(find.text('+'), findsNothing);
      // And still never a fabricated number.
      expect(find.text('22'), findsNothing);
      // The section that follows it is what the user lands on
      // (MonoLabel uppercases the header copy).
      expect(find.text(_en.homeLastSessionCaption), findsOneWidget);

      // Senza home spot la fascia collassa, ma resta UNA affordance per
      // impostarlo (A17): un outline button, mai la tile '+' finta.
      expect(find.byKey(const ValueKey('home-set-spot-cta')), findsOneWidget);
      expect(find.text(_en.homeSetSpotCta.toUpperCase()), findsOneWidget);

      await _settle(tester);
    });

    testWidgets('home spot set but weather unavailable (offline): same honest fallback', (tester) async {
      final KitePreferences prefs = await _freshPrefs(homeSpot: _kHomeSpotUuid);
      await tester.pumpWidget(_appWith(db, prefs));
      await tester.pumpAndSettle();

      expect(find.text(_en.homeSpotCaption), findsOneWidget);
      expect(find.text(_en.homeWeatherUnavailable), findsOneWidget);

      await _settle(tester);
    });

    testWidgets('a legacy non-uuid homeSpot pref is treated as unset, not queried', (tester) async {
      final KitePreferences prefs = await _freshPrefs(homeSpot: 'lo-stagnone');
      await tester.pumpWidget(_appWith(db, prefs));
      await tester.pumpAndSettle();

      // Same outcome as an unset pref: the band collapses instead of
      // querying a family provider keyed on garbage input.
      expect(find.text(_en.homeSpotCaption), findsNothing);
      expect(find.text(_en.homeWeatherUnavailable), findsNothing);

      await _settle(tester);
    });

    testWidgets('real home spot + real weather: renders live numbers, no DEMO label, no anteprima note', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs(homeSpot: _kHomeSpotUuid);
      final DateTime fixedNow = _utcOf(DateTime.utc(2026, 8, 4, 12));
      final _FakeSpotApi spotApi = _FakeSpotApi({
        'id': _kHomeSpotUuid,
        'name': 'Lo Stagnone',
        'lat': 37.86,
        'lon': 12.46,
        'country': 'IT',
      });
      final _FakeWeatherApi weatherApi = _FakeWeatherApi([
        _hourAtSpot(DateTime.utc(2026, 8, 4, 11), windKn: 20, gustKn: 25, dirDeg: 150),
        _hourAtSpot(DateTime.utc(2026, 8, 4, 12), windKn: 22, gustKn: 27, dirDeg: 157),
      ]);

      await tester.pumpWidget(
        _appWith(
          db,
          prefs,
          extraOverrides: [
            spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi)),
            weatherRepositoryProvider.overrideWithValue(
              WeatherRepository(weatherApi, SpotRepository(spotApi), now: () => fixedNow),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Lo Stagnone'), findsOneWidget);
      expect(find.text('22'), findsOneWidget);
      expect(find.text(_en.homeGustCaption(27, 'SSE')), findsOneWidget);
      expect(find.text(_en.homeSpotCaption), findsOneWidget);
      expect(find.text('HOME SPOT · DEMO'), findsNothing);
      expect(find.textContaining('dati demo, non live'), findsNothing);
      expect(find.text(_en.homeWeatherUnavailable), findsNothing);
      expect(find.text(_en.homeForecastSourceCaption), findsOneWidget);

      await _settle(tester);
    });
  });

  testWidgets('N12: la data dell\'header legge clockProvider (orologio iniettabile)', (
    tester,
  ) async {
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(
      _appWith(
        db,
        prefs,
        extraOverrides: [
          clockProvider.overrideWithValue(() => DateTime(2026, 8, 31, 12)),
        ],
      ),
    );
    await tester.pumpAndSettle();

    // 31 agosto 2026 è un lunedì — `_Header` formatta con `KiteFormat
    // .dateHeader` sul locale dell'albero (`en` in questo harness).
    expect(find.text('MONDAY, AUGUST 31'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets(
    'N312: sotto la hero non resta nessuna affordance morta — il tile "+" '
    'tratteggiato è stato rimosso insieme ai vecchi tile mock',
    (tester) async {
      final KitePreferences prefs = await _freshPrefs(homeSpot: _kHomeSpotUuid);
      await tester.pumpWidget(_appWith(db, prefs));
      await tester.pumpAndSettle();

      expect(find.text('Punta S. Teodoro'), findsNothing);
      expect(find.text('Torre Sibiliana'), findsNothing);
      // Il riquadro tratteggiato non aveva né onTap né rotta: via.
      expect(find.text('+'), findsNothing);

      await _settle(tester);
    },
  );

  testWidgets('renders last session hero 8.96 with a PB tag from seeded data', (tester) async {
    // dev-seed-wing-pb (lib/dev/dev_seed.dart) is the most recent seeded
    // session (1 day ago) *and* the all-time-best height across all 4
    // seeded sessions — ui-spec §3 2.1's sample last-session card, so no
    // ad-hoc fixture is needed to exercise the PB path. The hero reads 8.96
    // and not the seeded 8.42: `jump_refiner.dart` fonde la stima
    // barometrica del seed con la balistica dei 2940 ms di volo.
    await seedDevDataIfEmpty(db);
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(_appWith(db, prefs));
    await tester.pumpAndSettle();

    expect(find.text('8.96'), findsOneWidget);
    expect(find.text('M · PB'), findsOneWidget);
    expect(find.textContaining('LO STAGNONE'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('renders the 30-day tile row', (tester) async {
    await seedDevDataIfEmpty(db);
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(_appWith(db, prefs));
    await tester.pumpAndSettle();

    // All 4 seed sessions land within the last ~8 days, so the tile row is
    // populated (non-empty-state numbers) — exact values aren't sample'd by
    // the spec for the dev seed, only the tile labels are asserted here.
    expect(find.text(_en.metricSessionsCaption), findsOneWidget);
    expect(find.text(_en.metricOnWaterCaption), findsOneWidget);
    expect(find.text(_en.metricFoilTime), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('shows the quiet empty-state placeholder with no sessions', (tester) async {
    // No seed call — fresh, empty in-memory DB.
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(_appWith(db, prefs));
    await tester.pumpAndSettle();

    expect(find.text(_en.sessionsEmptyNone), findsOneWidget);
    expect(find.text(_en.homeAllSessionsLink(0)), findsOneWidget);
    // 30-day tiles still render (all zeros), not hidden alongside the
    // last-session empty state.
    expect(find.text('0'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets(
    'hides the "ALL N ›" link until sessionsStreamProvider has actually '
    'emitted — no "ALL 0" flash before the real count is known',
    (tester) async {
      // A real in-memory Drift DB resolves its first `.watch()` emission
      // fast enough that a plain `pump()` can't reliably observe the
      // pre-emission frame — so `sessionsStreamProvider` is overridden here
      // with a `StreamController` this test drives by hand, giving full
      // control over exactly when (if ever) the first emission lands.
      final controller = StreamController<List<SessionListItem>>();
      addTearDown(controller.close);
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(
        _appWith(db, prefs, extraOverrides: [sessionsStreamProvider.overrideWith((ref) => controller.stream)]),
      );
      await tester.pump();

      // Still loading — no emission yet. Before the fix, `sessions.length`
      // defaulted to 0 here and rendered a briefly-wrong "ALL 0 ›".
      expect(find.text(_en.homeAllSessionsLink(0)), findsNothing);
      expect(find.textContaining('ALL '), findsNothing);

      // First (genuinely empty) emission lands — the link must now appear
      // showing the confirmed count. Two pumps: one to let the
      // `StreamController` event reach the provider via a microtask, one to
      // rebuild the widget tree off the now-updated `AsyncValue`.
      controller.add(const []);
      await tester.pump();
      await tester.pump();
      expect(find.text(_en.homeAllSessionsLink(0)), findsOneWidget);

      await _settle(tester);
    },
  );

  group('Empty state e stato Watch (C1)', () {
    Widget appWithPairing(KiteDb db, KitePreferences prefs, WatchStatus? status) => _appWith(
      db,
      prefs,
      extraOverrides: <Override>[
        watchStatusSourceProvider.overrideWithValue(FakeWatchStatusSource(status)),
      ],
    );

    testWidgets('nessun Watch abbinato: l\'empty state dice perché non arriva nulla', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(appWithPairing(db, prefs, const WatchStatus(
        supported: true, isPaired: false, isWatchAppInstalled: false, activationState: 'activated',
      )));
      await tester.pumpAndSettle();

      expect(find.textContaining('Apple Watch'), findsOneWidget);
      expect(find.text(_en.sessionsEmptyNone), findsNothing);

      await _settle(tester);
    });

    testWidgets('Watch abbinato ma app non installata: istruzione, non silenzio', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(appWithPairing(db, prefs, const WatchStatus(
        supported: true, isPaired: true, isWatchAppInstalled: false, activationState: 'activated',
      )));
      await tester.pumpAndSettle();

      expect(find.textContaining('Watch app on your iPhone'), findsOneWidget);

      await _settle(tester);
    });

    testWidgets('stato sconosciuto (nessun bridge nativo): copy neutro, nessuna diagnosi inventata', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(appWithPairing(db, prefs, null));
      await tester.pumpAndSettle();

      expect(find.text(_en.sessionsEmptyNone), findsOneWidget);
      expect(find.textContaining('Apple Watch'), findsNothing);

      await _settle(tester);
    });

    testWidgets('sessione WCSession non ancora attivata: nessuna diagnosi, copy neutro', (
      tester,
    ) async {
      // Finestra di avvio reale: `installWatchStatusChannel` gira subito dopo
      // `activate()`, che è asincrona. `isPaired: false` qui non significa
      // "nessun Watch": significa "non ancora saputo".
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(appWithPairing(db, prefs, const WatchStatus(
        supported: true,
        isPaired: false,
        isWatchAppInstalled: false,
        activationState: 'notActivated',
      )));
      await tester.pumpAndSettle();

      expect(find.text(_en.sessionsEmptyNone), findsOneWidget);
      expect(find.textContaining('pair one to start tracking'), findsNothing);

      await _settle(tester);
    });

    testWidgets('device che non può abbinare un Watch (iPad): nessuna istruzione inattuabile', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(appWithPairing(db, prefs, const WatchStatus(
        supported: false,
        isPaired: false,
        isWatchAppInstalled: false,
        activationState: 'notActivated',
      )));
      await tester.pumpAndSettle();

      expect(
        find.text("Kite records from an Apple Watch — this device can't pair with one"),
        findsOneWidget,
      );
      expect(find.textContaining('pair one to start tracking'), findsNothing);

      await _settle(tester);
    });
  });

  group('E5.2 — data honesty on Home', () {
    Future<void> insertKiteSession(KiteDb db) {
      return db.sessionDao.insertFullSession(
        summary: SessionSummary(
          id: 'kite-only',
          sport: Sport.kite,
          startedAt: DateTime.now().subtract(const Duration(hours: 3)),
          durationS: 5400,
        ),
        metrics: const SessionMetrics(
          speed: SpeedStats(maxSpeedMs: 14, avgMovingSpeedMs: 8, distanceM: 12000, movingTimeS: 3000),
          jumps: [Jump(tTakeoffMs: 1000, airtimeMs: 2350, heightM: 4.2, landingPeakG: 1.9)],
          maneuvers: [],
          foil: null,
          issues: [],
        ),
        cleanedTrack: const [],
        spotName: 'Talamone',
      );
    }

    testWidgets('kite session: no "0:00 FOIL" mini-stat, airtime shown instead', (tester) async {
      await insertKiteSession(db);
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_appWith(db, prefs));
      await tester.pumpAndSettle();

      expect(find.text('0:00'), findsNothing);
      expect(find.text('FOIL'), findsNothing);
      expect(find.text(_en.metricAirtimeSecondsCaption), findsOneWidget);
      expect(find.text('2.35'), findsOneWidget);

      await _settle(tester);
    });

    testWidgets('greeting uses the onboarding display name', (tester) async {
      SharedPreferences.setMockInitialValues({'pref_display_name': 'Enzo'});
      final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
      await tester.pumpWidget(_appWith(db, prefs));
      await tester.pumpAndSettle();

      expect(find.text(_en.homeGreetingCalm('Enzo')), findsOneWidget);
      expect(find.textContaining('Rider'), findsNothing);
      expect(find.text('E'), findsOneWidget); // avatar initial

      await _settle(tester);
    });

    testWidgets('greeting says "Wind\'s up" only with a real forecast ≥ 12 kt', (tester) async {
      final KitePreferences prefs = await _freshPrefs(homeSpot: _kHomeSpotUuid);
      final DateTime fixedNow = _utcOf(DateTime.utc(2026, 8, 4, 12));
      final _FakeSpotApi spotApi = _FakeSpotApi({
        'id': _kHomeSpotUuid,
        'name': 'Lo Stagnone',
        'lat': 37.86,
        'lon': 12.46,
        'country': 'IT',
      });
      Widget appWithWind(double windKn) => _appWith(
        db,
        prefs,
        extraOverrides: [
          spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi)),
          weatherRepositoryProvider.overrideWithValue(
            WeatherRepository(
              _FakeWeatherApi([
                _hourAtSpot(DateTime.utc(2026, 8, 4, 12), windKn: windKn, gustKn: windKn + 4),
              ]),
              SpotRepository(spotApi),
              now: () => fixedNow,
            ),
          ),
        ],
      );

      await tester.pumpWidget(appWithWind(22));
      await tester.pumpAndSettle();
      expect(find.text("Wind's up, Rider"), findsOneWidget);
      await _settle(tester);

      await tester.pumpWidget(appWithWind(5));
      await tester.pumpAndSettle();
      expect(find.text("Wind's up, Rider"), findsNothing);
      expect(find.text(_en.homeGreetingCalm('Rider')), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('no "No sessions yet" while the sessions stream is still loading', (tester) async {
      final controller = StreamController<List<SessionListItem>>();
      addTearDown(controller.close);
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(
        _appWith(db, prefs, extraOverrides: [sessionsStreamProvider.overrideWith((ref) => controller.stream)]),
      );
      await tester.pump();

      expect(find.text(_en.sessionsEmptyNone), findsNothing);

      controller.add(const []);
      await tester.pump();
      await tester.pump();
      expect(find.text(_en.sessionsEmptyNone), findsOneWidget);

      await _settle(tester);
    });
  });

  testWidgets(
    'N71: mentre il meteo è in volo la hero dice "Caricamento…", non '
    '"Meteo non disponibile", e non disegna una rosa a Nord',
    (tester) async {
      final KitePreferences prefs = await _freshPrefs(homeSpot: _kHomeSpotUuid);
      final _FakeSpotApi spotApi = _FakeSpotApi({
        'id': _kHomeSpotUuid,
        'name': 'Lo Stagnone',
        'lat': 37.86,
        'lon': 12.46,
        'country': 'IT',
      });
      final _HangingWeatherApi weatherApi = _HangingWeatherApi();
      addTearDown(() {
        if (!weatherApi.gate.isCompleted) weatherApi.gate.complete(WeatherPayload.empty);
      });

      await tester.pumpWidget(
        _appWith(
          db,
          prefs,
          extraOverrides: [
            spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi)),
            weatherRepositoryProvider.overrideWithValue(
              WeatherRepository(weatherApi, SpotRepository(spotApi)),
            ),
          ],
        ),
      );
      // Lo spot si risolve, il meteo no.
      await tester.pump();
      await tester.pump();

      expect(find.text('Lo Stagnone'), findsOneWidget);
      expect(find.text(_en.homeWeatherLoading), findsOneWidget);
      expect(find.text(_en.homeWeatherUnavailable), findsNothing);
      expect(find.byType(WindRose), findsNothing);

      // Risposta vuota = nessun dato: ora (e solo ora) la caption onesta.
      weatherApi.gate.complete(WeatherPayload.empty);
      await tester.pumpAndSettle();

      expect(find.text(_en.homeWeatherLoading), findsNothing);
      expect(find.text(_en.homeWeatherUnavailable), findsOneWidget);

      await _settle(tester);
    },
  );

  testWidgets(
    'N294: l\'avatar della Home è un bottone reale, non solo un\'etichetta',
    (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(_appWith(db, prefs));
      await tester.pumpAndSettle();

      final SemanticsNode node = tester.getSemantics(
        find.byKey(const ValueKey('home-profile-avatar')),
      );
      // `hasFlag`/`SemanticsFlag` are deprecated as of Flutter 3.32 and no
      // longer match `flags`' bitmask (`flag.index` is now a plain enum
      // position, not the bit `_toBitMask` sets) — `flagsCollection` is the
      // supported replacement.
      expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(node.label, 'Profile');

      handle.dispose();
      await _settle(tester);
    },
  );

  testWidgets(
    'N189: una sessione di 25 minuti non diventa "0 H" nella riga 30 giorni',
    (tester) async {
      await db.sessionDao.insertFullSession(
        summary: SessionSummary(
          id: 'short-session',
          sport: Sport.wing,
          startedAt: DateTime.now().subtract(const Duration(hours: 2)),
          durationS: 1500, // 25 minuti
        ),
        metrics: const SessionMetrics(
          speed: SpeedStats(maxSpeedMs: 9, avgMovingSpeedMs: 6, distanceM: 4000, movingTimeS: 1200),
          jumps: [],
          maneuvers: [],
          foil: null,
          issues: [],
        ),
        cleanedTrack: const [],
        spotName: 'Lo Stagnone',
      );
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_appWith(db, prefs));
      await tester.pumpAndSettle();

      expect(find.text('25 MIN'), findsOneWidget);
      expect(find.text('0 H'), findsNothing);

      await _settle(tester);
    },
  );

  group('Empty state onesto per piattaforma (N209)', () {
    testWidgets(
      'iOS senza sessioni: la copy promette la prima uscita',
      (tester) async {
        final KitePreferences prefs = await _freshPrefs();
        await tester.pumpWidget(
          _appWith(db, prefs, hostPlatform: KiteHostPlatform.ios),
        );
        await tester.pumpAndSettle();

        expect(find.text(_en.sessionsEmptyNone), findsOneWidget);
        expect(find.text(_en.homeEmptyNoSessionSource), findsNothing);

        await _settle(tester);
      },
    );

    testWidgets(
      'Android senza sessioni: dice che il tracking richiede Apple Watch, '
      'non "la tua prima uscita"',
      (tester) async {
        final KitePreferences prefs = await _freshPrefs();
        await tester.pumpWidget(
          _appWith(db, prefs, hostPlatform: KiteHostPlatform.android),
        );
        await tester.pumpAndSettle();

        expect(find.text(_en.homeEmptyNoSessionSource), findsOneWidget);
        expect(find.text(_en.sessionsEmptyNone), findsNothing);

        await _settle(tester);
      },
    );
  });
}
