import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/spot_repository.dart';
import 'package:kite/data/community/spot_stats_repository.dart';
import 'package:kite/data/community/weather_providers.dart';
import 'package:kite/data/iap/iap_providers.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/ui/foundation/widgets/forecast_bars.dart';
import 'package:kite/ui/screens/spot/spot_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../support/pump_localized.dart';

const String _kSpotUuid = '550e8400-e29b-41d4-a716-446655440000';

/// Le asserzioni leggono la stessa tabella della UI: i test montano `en`
/// (default di `localizedApp`), quindi mai copy letterale.
final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

/// Fake [SpotApi]/[WeatherApi] — no network, same technique
/// `test/data/spot_repository_test.dart`/`test/data/weather_providers_test.
/// dart`'s own fakes use.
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

/// Fallisce la prima `fetchById` e poi risponde — replica la rete che torna
/// dopo un RIPROVA (A9).
class _FlakySpotApiForScreen implements SpotApi {
  _FlakySpotApiForScreen(this.row);

  final Map<String, dynamic> row;
  bool failNext = true;

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async {
    if (failNext) throw StateError('rete assente');
    return row['id'] == id ? row : null;
  }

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
  _FakeWeatherApi(this.hourly, {this.stale = false, this.fetchedAt});

  final List<Map<String, dynamic>> hourly;

  /// Payload servito dalla cache della Edge Function, con l'istante in cui il
  /// forecast è stato preso da Open-Meteo (A79).
  final bool stale;
  final DateTime? fetchedAt;

  @override
  Future<WeatherPayload> fetchHourly({required double lat, required double lon}) async => WeatherPayload(
    hourly: hourly,
    utcOffsetSeconds: _kSpotOffsetSeconds,
    timezone: 'Europe/Rome',
    stale: stale,
    fetchedAt: fetchedAt,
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

/// Fake [SpotGroupApi] — no network, same technique
/// `test/data/spot_repository_test.dart`'s own fake uses for
/// [SpotGroupRepository]'s unit tests.
class _FakeSpotGroupApi implements SpotGroupApi {
  final Map<String, String> groupsBySpot = {};
  final Map<String, Set<String>> members = {};
  int _nextId = 1;

  /// Fix round 1, Important 3 coverage — forces [joinGroup]/[leaveGroup] to
  /// fail so a widget test can prove `_GroupRowState`'s handlers now catch
  /// it (SnackBar) instead of leaving the tap silently do nothing.
  bool throwOnMutate = false;

  /// A27: forza il fallimento della *lettura* del gruppo, per provare che
  /// la card mostra un errore con RIPROVA invece di "0 MEMBRI / JOIN" come
  /// se il gruppo non esistesse.
  bool throwOnFetch = false;

  @override
  Future<Map<String, dynamic>?> fetchGroupBySpot(String spotId) async {
    if (throwOnFetch) throw Exception('406: multiple rows returned');
    final String? groupId = groupsBySpot[spotId];
    return groupId == null ? null : {'id': groupId};
  }

  @override
  Future<int> countMembers(String groupId) async => members[groupId]?.length ?? 0;

  @override
  Future<bool> isMember({required String groupId, required String userId}) async {
    return members[groupId]?.contains(userId) ?? false;
  }

  @override
  Future<String> joinGroup(String spotId) async {
    if (throwOnMutate) throw Exception('network down');
    final String groupId = groupsBySpot[spotId] ?? 'group-${_nextId++}';
    groupsBySpot[spotId] = groupId;
    (members[groupId] ??= {}).add('me');
    return groupId;
  }

  @override
  Future<void> leaveGroup({required String groupId, required String userId}) async {
    if (throwOnMutate) throw Exception('network down');
    members[groupId]?.remove(userId);
  }
}

/// [SpotGroupRepository] che sospende la prima `fetch` finché il test non
/// completa il future: serve a osservare il frame di caricamento della card
/// gruppo, quello in cui il conteggio non è ancora noto.
class _SlowSpotGroupRepository extends SpotGroupRepository {
  _SlowSpotGroupRepository(super.api, this._gate);

  final Future<void> _gate;

  @override
  Future<SpotGroupInfo?> fetch(String spotId, {String? userId}) async {
    await _gate;
    return super.fetch(spotId, userId: userId);
  }
}

/// Signed-in [AuthClient] fixture — same technique `test/ui/feed_test.dart`'s
/// own `_FakeAuthClient`/`_signedInOverrides` use.
class _FakeAuthClient implements AuthClient {
  _FakeAuthClient(this._user);

  final User _user;

  @override
  User? get currentUser => _user;

  @override
  Stream<AuthState> get onAuthStateChange => Stream.value(
    AuthState(
      AuthChangeEvent.signedIn,
      Session(accessToken: 'test-access-token', tokenType: 'bearer', user: _user),
    ),
  );

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? accessToken,
    String? nonce,
  }) => throw UnimplementedError('not exercised by these tests');

  @override
  Future<void> signOut() async {}
}

User _fakeUser(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-08-04T00:00:00.000Z',
);

List<Override> _signedInOverrides(String userId) => [
  authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient(_fakeUser(userId)))),
];

/// Fake [SpotStatsApi] — le due RPC di E10.6 senza rete, stessa tecnica
/// delle altre fake di questo file.
class _FakeSpotStatsApi implements SpotStatsApi {
  _FakeSpotStatsApi({this.stats, this.sessions = const []});

  final Map<String, dynamic>? stats;
  final List<Map<String, dynamic>> sessions;

  /// Quante volte la RPC premium è stata chiamata: per un utente gratis
  /// deve restare 0 (il payload venduto non deve nemmeno partire).
  int statsCalls = 0;

  @override
  Future<Map<String, dynamic>?> fetchStats(String spotId, {int? utcOffsetSeconds}) async {
    statsCalls++;
    return stats;
  }

  @override
  Future<List<Map<String, dynamic>>> fetchTodaySessions(String spotId, DateTime since) async => sessions;
}

Map<String, dynamic> _statsRow() => {
  'riders_count': 12,
  'sessions_count': 88,
  'sessions_30d': 9,
  'best_hour_start': 15,
  'best_hour_end': 18,
  'best_month': 7,
  'record_jump_m': 9.5,
  'record_speed_kn': 31.2,
  'suppressed': false,
};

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

Future<KitePreferences> _freshPrefs({String? homeSpot}) async {
  SharedPreferences.setMockInitialValues(homeSpot == null ? {} : {'pref_home_spot': homeSpot});
  return KitePreferences(await SharedPreferences.getInstance());
}

Widget _wrap(String spotId, KitePreferences prefs, {List<Override> overrides = const []}) {
  return localizedApp(
    overrides: [preferencesProvider.overrideWithValue(prefs), ...overrides],
    home: SpotScreen(spotId: spotId),
  );
}

void main() {
  group('SpotScreen (ui-spec §3 7.1) — offline/not-found', () {
    testWidgets('spotRepositoryProvider null: shows the offline note, no crash', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_wrap(_kSpotUuid, prefs));
      await tester.pumpAndSettle();

      expect(find.text(_en.spotOffline), findsOneWidget);
    });

    testWidgets('unknown spot id: shows the not-found status message', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotApi spotApi = _FakeSpotApi(null);

      await tester.pumpWidget(
        _wrap(
          'does-not-exist',
          prefs,
          overrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.spotNotFound), findsOneWidget);
    });

    testWidgets('errore di rete sullo spot: messaggio dedicato + RIPROVA che ricarica (A9)', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FlakySpotApiForScreen api = _FlakySpotApiForScreen({
        'id': _kSpotUuid,
        'name': 'Lo Stagnone',
        'lat': 37.86,
        'lon': 12.46,
        'country': 'IT',
      });
      await tester.pumpWidget(
        _wrap(_kSpotUuid, prefs, overrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(api))]),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.spotLoadError), findsOneWidget);
      expect(find.text(_en.spotNotFound), findsNothing);

      api.failNext = false;
      await tester.tap(find.text(_en.commonRetryCaption));
      await tester.pumpAndSettle();

      expect(find.text('Lo Stagnone'), findsWidgets);
    });

    testWidgets('spot inesistente: resta "Spot non trovato." (nessun falso errore di rete)', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(_FakeSpotApi(null)))],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.spotNotFound), findsOneWidget);
    });
  });

  group('SpotScreen (ui-spec §3 7.1) — real spot + real weather', () {
    List<Override> onlineOverrides({
      required Map<String, dynamic> spotRow,
      required List<Map<String, dynamic>> hourly,
      DateTime? now,
      bool stale = false,
      DateTime? fetchedAt,
    }) {
      final _FakeSpotApi spotApi = _FakeSpotApi(spotRow);
      return [
        spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi)),
        weatherRepositoryProvider.overrideWithValue(
          WeatherRepository(
            _FakeWeatherApi(hourly, stale: stale, fetchedAt: fetchedAt),
            SpotRepository(spotApi),
            now: now == null ? null : () => now,
          ),
        ),
      ];
    }

    Map<String, dynamic> spotRow({String id = _kSpotUuid, String name = 'Lo Stagnone', String? country = 'IT'}) => {
      'id': id,
      'name': name,
      'lat': 37.86,
      'lon': 12.46,
      'country': country,
    };

    testWidgets('renders the real NOW hero numeral + gust/direction caption', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = _utcOf(DateTime.utc(2026, 8, 4, 12));

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [_hourAtSpot(DateTime.utc(2026, 8, 4, 12), windKn: 22, gustKn: 27, dirDeg: 157)],
            now: fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Lo Stagnone'), findsOneWidget);
      expect(find.text('22'), findsOneWidget);
      expect(find.textContaining('GUST 27'), findsOneWidget);
      expect(find.textContaining('SSE'), findsOneWidget);
    });

    testWidgets('renders the real "BEST WINDOW HH–HH" pill under the forecast bars', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = _utcOf(DateTime.utc(2026, 8, 4, 8));

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [
              _hourAtSpot(DateTime.utc(2026, 8, 4, 8), windKn: 10),
              _hourAtSpot(DateTime.utc(2026, 8, 4, 9), windKn: 12),
              _hourAtSpot(DateTime.utc(2026, 8, 4, 17), windKn: 22),
              _hourAtSpot(DateTime.utc(2026, 8, 4, 18), windKn: 26),
            ],
            now: fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.homeBestWindowCaption('17:00', '18:00')), findsOneWidget);
    });

    testWidgets('un dato servito dalla cache stantia lo dichiara nella caption (A79)', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = _utcOf(DateTime.utc(2026, 8, 4, 12));

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [_hourAtSpot(DateTime.utc(2026, 8, 4, 12))],
            now: fixedNow,
            stale: true,
            fetchedAt: fixedNow.subtract(const Duration(minutes: 42)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining(_en.weatherStaleMinutesCaption(42)), findsOneWidget);
      expect(find.text(_en.homeWeatherUnavailable), findsNothing);
    });

    testWidgets('marks HOME SPOT when the spot id matches the saved home spot pref', (tester) async {
      final KitePreferences prefs = await _freshPrefs(homeSpot: _kSpotUuid);
      final DateTime fixedNow = _utcOf(DateTime.utc(2026, 8, 4, 12));

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [_hourAtSpot(DateTime.utc(2026, 8, 4, 12))],
            now: fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.homeSpotCaption), findsOneWidget);
      expect(find.text('SPOT'), findsNothing);
    });

    testWidgets('a different spot than the saved home spot shows the plain SPOT eyebrow', (tester) async {
      final KitePreferences prefs = await _freshPrefs(homeSpot: 'a1a1a1a1-a1a1-a1a1-a1a1-a1a1a1a1a1a1');
      final DateTime fixedNow = _utcOf(DateTime.utc(2026, 8, 4, 12));

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [_hourAtSpot(DateTime.utc(2026, 8, 4, 12))],
            now: fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SPOT'), findsOneWidget);
      expect(find.text(_en.homeSpotCaption), findsNothing);
    });

    testWidgets('no country on the spot row: caption falls back to the honest "—", never fabricated', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = _utcOf(DateTime.utc(2026, 8, 4, 12));

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(country: null),
            hourly: [_hourAtSpot(DateTime.utc(2026, 8, 4, 12))],
            now: fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('—'), findsWidgets);
    });

    testWidgets('weather unavailable: hero shows "—" + "Meteo non disponibile", never a fabricated number', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotApi spotApi = _FakeSpotApi(spotRow());

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: [
            spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi)),
            weatherRepositoryProvider.overrideWithValue(
              WeatherRepository(_FakeWeatherApi(const []), SpotRepository(spotApi)),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Lo Stagnone'), findsOneWidget);
      expect(find.text(_en.homeWeatherUnavailable), findsWidgets);
      expect(find.text('22'), findsNothing);
    });

    testWidgets('N71: meteo in caricamento → "Caricamento…" nella hero e nel grafico', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotApi spotApi = _FakeSpotApi(spotRow());
      final _HangingWeatherApi weatherApi = _HangingWeatherApi();
      addTearDown(() {
        if (!weatherApi.gate.isCompleted) weatherApi.gate.complete(WeatherPayload.empty);
      });

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: [
            spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi)),
            weatherRepositoryProvider.overrideWithValue(
              WeatherRepository(weatherApi, SpotRepository(spotApi)),
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Lo Stagnone'), findsOneWidget);
      expect(find.text(_en.homeWeatherLoading), findsNWidgets(2)); // hero + card previsioni
      expect(find.text(_en.homeWeatherUnavailable), findsNothing);

      weatherApi.gate.complete(WeatherPayload.empty);
      await tester.pumpAndSettle();

      expect(find.text(_en.homeWeatherLoading), findsNothing);
      expect(find.text(_en.homeWeatherUnavailable), findsNWidgets(2));
    });

    testWidgets('switching the TOMORROW day tab swaps the forecast bar data to the real bucketed hours', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = _utcOf(DateTime.utc(2026, 8, 7, 8));

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [
              _hourAtSpot(DateTime.utc(2026, 8, 7, 8), windKn: 12),
              _hourAtSpot(DateTime.utc(2026, 8, 7, 9), windKn: 14),
              _hourAtSpot(DateTime.utc(2026, 8, 8, 8), windKn: 25),
            ],
            now: fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('TODAY'), findsOneWidget);
      expect(find.text('SUN'), findsOneWidget);
      expect(find.text('TUE'), findsNothing);
      expect(find.text('WED'), findsNothing);

      final ForecastBars before = tester.widget<ForecastBars>(find.byType(ForecastBars));

      await tester.tap(find.text('TOMORROW'));
      await tester.pump();

      final ForecastBars after = tester.widget<ForecastBars>(find.byType(ForecastBars));
      expect(after.values, isNot(equals(before.values)));
      expect(find.text(_en.spotDayKtCaption(_en.spotDayTomorrow)), findsOneWidget);
    });

    testWidgets('renders the verbatim OSM attribution footer', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = _utcOf(DateTime.utc(2026, 8, 4, 12));

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [_hourAtSpot(DateTime.utc(2026, 8, 4, 12))],
            now: fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Spot data © OpenStreetMap contributors (ODbL)'), findsOneWidget);
    });

    testWidgets('no ANTEPRIMA mock-preview banner — this screen graduated to real data', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = _utcOf(DateTime.utc(2026, 8, 4, 12));

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [_hourAtSpot(DateTime.utc(2026, 8, 4, 12))],
            now: fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('ANTEPRIMA'), findsNothing);
    });

    testWidgets('hero is labelled as a forecast, never "NOW" (N183)', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = _utcOf(DateTime.utc(2026, 8, 4, 12));

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [_hourAtSpot(DateTime.utc(2026, 8, 4, 12))],
            now: fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.spotForecastNowCaption), findsOneWidget);
      expect(find.text('NOW'), findsNothing);
      expect(find.text(_en.spotForecastProvenance), findsOneWidget);
    });

    testWidgets(
      'spotGroupRepositoryProvider not overridden (offline): group row hidden, '
      'same as "oggi a questo spot" (nessun repository stats: lista vuota)',
      (tester) async {
        final KitePreferences prefs = await _freshPrefs();
        final DateTime fixedNow = _utcOf(DateTime.utc(2026, 8, 4, 12));

        await tester.pumpWidget(
          _wrap(
            _kSpotUuid,
            prefs,
            overrides: onlineOverrides(
              spotRow: spotRow(),
              hourly: [_hourAtSpot(DateTime.utc(2026, 8, 4, 12))],
              now: fixedNow,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(_en.spotJoinCaption), findsNothing);
        expect(find.text(_en.spotTodayCaption), findsNothing);
      },
    );

    testWidgets('lista "Oggi a questo spot" dalle sessioni pubbliche reali', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = _utcOf(DateTime.utc(2026, 8, 4, 12));

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: [
            ...onlineOverrides(
              spotRow: spotRow(),
              hourly: [_hourAtSpot(DateTime.utc(2026, 8, 4, 12))],
              now: fixedNow,
            ),
            spotStatsRepositoryProvider.overrideWithValue(
              SpotStatsRepository(
                _FakeSpotStatsApi(
                  sessions: [
                    {
                      'session_id': 's1',
                      'user_id': 'u1',
                      'display_name': 'Marco Fadda',
                      'username': 'marco',
                      'avatar_url': null,
                      'sport': 'wing',
                      'started_at': DateTime.now().toUtc().toIso8601String(),
                      'duration_s': 5400,
                      'max_jump_m': 7.9,
                      'foil_time_s': 1862.0,
                    },
                  ],
                ),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.spotTodayCaption), findsOneWidget);
      expect(find.text('Marco Fadda'), findsOneWidget);
      expect(find.text('7.90'), findsOneWidget);
    });

    testWidgets("Intelligence: utente gratis vede l'upsell, non i numeri", (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = _utcOf(DateTime.utc(2026, 8, 4, 12));
      final _FakeSpotStatsApi api = _FakeSpotStatsApi(stats: _statsRow());

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: [
            ...onlineOverrides(
              spotRow: spotRow(),
              hourly: [_hourAtSpot(DateTime.utc(2026, 8, 4, 12))],
              now: fixedNow,
            ),
            spotStatsRepositoryProvider.overrideWithValue(SpotStatsRepository(api)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.spotIntelligenceUpsellTitle), findsOneWidget);
      expect(find.text('15:00–18:00'), findsNothing);
      expect(find.text('9.50'), findsNothing);
      // Il gate sta PRIMA della fetch: senza entitlement la RPC premium non
      // parte, così il payload non arriva sul device (né a un proxy).
      expect(api.statsCalls, 0);
    });

    testWidgets('Intelligence: utente Pro vede fascia, mese e record reali', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = _utcOf(DateTime.utc(2026, 8, 4, 12));

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: [
            ...onlineOverrides(
              spotRow: spotRow(),
              hourly: [_hourAtSpot(DateTime.utc(2026, 8, 4, 12))],
              now: fixedNow,
            ),
            premiumEntitlementProvider.overrideWith((ref) async => true),
            spotStatsRepositoryProvider.overrideWithValue(
              SpotStatsRepository(_FakeSpotStatsApi(stats: _statsRow())),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.spotIntelligenceWhenCaption), findsOneWidget);
      expect(find.text('15:00–18:00'), findsOneWidget);
      // Il test gira in locale `en`: il mese deve uscire in inglese, non
      // il `LUGLIO` di una tabella italiana nel repository (N29/A47).
      expect(find.text('JULY'), findsOneWidget);
      expect(find.text('LUGLIO'), findsNothing);
      expect(find.text('9.50'), findsOneWidget);
      expect(find.text(_en.spotIntelligenceSummary(12, 88, 9)), findsOneWidget);
    });

    testWidgets('Intelligence soppressa: dice perché, non mostra zeri', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = _utcOf(DateTime.utc(2026, 8, 4, 12));

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: [
            ...onlineOverrides(
              spotRow: spotRow(),
              hourly: [_hourAtSpot(DateTime.utc(2026, 8, 4, 12))],
              now: fixedNow,
            ),
            premiumEntitlementProvider.overrideWith((ref) async => true),
            spotStatsRepositoryProvider.overrideWithValue(
              SpotStatsRepository(
                _FakeSpotStatsApi(
                  stats: {
                    'riders_count': null,
                    'sessions_count': null,
                    'sessions_30d': null,
                    'best_hour_start': null,
                    'best_hour_end': null,
                    'best_month': null,
                    'record_jump_m': null,
                    'record_speed_kn': null,
                    'suppressed': true,
                  },
                ),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.spotIntelligenceSuppressed), findsOneWidget);
      expect(find.text('0'), findsNothing);
    });
  });

  group('SpotScreen (ui-spec §3 7.1) — spot group (T12, real)', () {
    List<Override> groupOverrides(
      _FakeSpotGroupApi groupApi, {
      required Map<String, dynamic> spotRow,
      List<Override> extra = const [],
    }) {
      final _FakeSpotApi spotApi = _FakeSpotApi(spotRow);
      return [
        spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi)),
        weatherRepositoryProvider.overrideWithValue(
          WeatherRepository(_FakeWeatherApi(const []), SpotRepository(spotApi)),
        ),
        spotGroupRepositoryProvider.overrideWithValue(SpotGroupRepository(groupApi)),
        ...extra,
      ];
    }

    Map<String, dynamic> spotRow({String id = _kSpotUuid, String name = 'Lo Stagnone'}) =>
        {'id': id, 'name': name, 'lat': 37.86, 'lon': 12.46, 'country': 'IT'};

    testWidgets('card gruppo in caricamento: unknown-count label, mai "0" (N52)', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotGroupApi groupApi = _FakeSpotGroupApi();
      final Completer<void> hold = Completer<void>();
      addTearDown(() {
        if (!hold.isCompleted) hold.complete();
      });
      final _FakeSpotApi spotApi = _FakeSpotApi(spotRow());

      // Repository che non risponde finché il test non lo sblocca: è il
      // frame di caricamento, quello in cui prima si leggeva "0 MEMBRI".
      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: [
            spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi)),
            weatherRepositoryProvider.overrideWithValue(
              WeatherRepository(_FakeWeatherApi(const []), SpotRepository(spotApi)),
            ),
            spotGroupRepositoryProvider.overrideWithValue(_SlowSpotGroupRepository(groupApi, hold.future)),
            ..._signedInOverrides('me'),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text(_en.spotMembersUnknown), findsOneWidget);
      expect(find.text(_en.spotMembers(0)), findsNothing);

      hold.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('un solo membro: singolare, e nessuna fila di avatar (N52)', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotGroupApi groupApi = _FakeSpotGroupApi();
      await groupApi.joinGroup(_kSpotUuid); // seeds 'me' as the sole member

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: groupOverrides(groupApi, spotRow: spotRow(), extra: _signedInOverrides('me')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.spotMembers(1)), findsOneWidget);
      expect(find.text(_en.spotMembers(0)), findsNothing);
      // N52: nessuna promessa di avatar — la card ha solo nome, conteggio e
      // bottone. Gli avatar dei membri restano un rinvio deciso (vedi
      // docs/notes/2026-09-05-gruppi-spot-scope.md).
      expect(find.byType(CircleAvatar), findsNothing);
    });

    testWidgets('no group yet: card shows the spot name as title + JOIN', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotGroupApi groupApi = _FakeSpotGroupApi();

      await tester.pumpWidget(
        _wrap(_kSpotUuid, prefs, overrides: groupOverrides(groupApi, spotRow: spotRow())),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.spotJoinCaption), findsOneWidget);
      expect(find.text(_en.spotMembers(0)), findsOneWidget);
      // "Lo Stagnone" is both the header title and the group card title —
      // exactly 2 (contract: "nome = nome spot").
      expect(find.text('Lo Stagnone'), findsNWidgets(2));
    });

    testWidgets('signed out: tapping JOIN opens the sign-in sheet instead of joining', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotGroupApi groupApi = _FakeSpotGroupApi();

      await tester.pumpWidget(
        _wrap(_kSpotUuid, prefs, overrides: groupOverrides(groupApi, spotRow: spotRow())),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(_en.spotJoinCaption));
      await tester.pumpAndSettle();

      expect(
        find.text(_en.loginTitle),
        findsOneWidget,
      );
      expect(groupApi.groupsBySpot, isEmpty);
    });

    testWidgets('signed in: tapping JOIN creates the group and flips to LEAVE + 1 MEMBER', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotGroupApi groupApi = _FakeSpotGroupApi();

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: groupOverrides(groupApi, spotRow: spotRow(), extra: _signedInOverrides('me')),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(_en.spotJoinCaption));
      await tester.pumpAndSettle();

      expect(find.text(_en.spotLeaveCaption), findsOneWidget);
      expect(find.text(_en.spotMembers(1)), findsOneWidget);
      expect(groupApi.groupsBySpot[_kSpotUuid], isNotNull);
    });

    testWidgets(
      'fix round 1, Important 3: a failed JOIN shows an error SnackBar, no unhandled '
      'exception, stays JOIN',
      (tester) async {
        final KitePreferences prefs = await _freshPrefs();
        final _FakeSpotGroupApi groupApi = _FakeSpotGroupApi()..throwOnMutate = true;

        await tester.pumpWidget(
          _wrap(
            _kSpotUuid,
            prefs,
            overrides: groupOverrides(groupApi, spotRow: spotRow(), extra: _signedInOverrides('me')),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text(_en.spotJoinCaption));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text(_en.spotJoinFailed), findsOneWidget);
        expect(find.text(_en.spotJoinCaption), findsOneWidget);
        expect(groupApi.groupsBySpot[_kSpotUuid], isNull);
      },
    );

    testWidgets('already a member: shows LEAVE + real member count, tapping LEAVE removes the membership', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotGroupApi groupApi = _FakeSpotGroupApi();
      final String groupId = await groupApi.joinGroup(_kSpotUuid); // seeds 'me' as a member
      groupApi.members[groupId]!.add('other-rider');

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: groupOverrides(groupApi, spotRow: spotRow(), extra: _signedInOverrides('me')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.spotLeaveCaption), findsOneWidget);
      expect(find.text(_en.spotMembers(2)), findsOneWidget);

      await tester.tap(find.text(_en.spotLeaveCaption));
      await tester.pumpAndSettle();

      expect(find.text(_en.spotJoinCaption), findsOneWidget);
      expect(find.text(_en.spotMembers(1)), findsOneWidget);
    });

    testWidgets(
      'fix round 1, Important 3: a failed LEAVE shows an error SnackBar, no unhandled '
      'exception, stays a member',
      (tester) async {
        final KitePreferences prefs = await _freshPrefs();
        final _FakeSpotGroupApi groupApi = _FakeSpotGroupApi();
        await groupApi.joinGroup(_kSpotUuid); // seeds 'me' as a member
        groupApi.throwOnMutate = true;

        await tester.pumpWidget(
          _wrap(
            _kSpotUuid,
            prefs,
            overrides: groupOverrides(groupApi, spotRow: spotRow(), extra: _signedInOverrides('me')),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(_en.spotLeaveCaption), findsOneWidget);
        await tester.tap(find.text(_en.spotLeaveCaption));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text(_en.spotLeaveFailed), findsOneWidget);
        expect(find.text(_en.spotLeaveCaption), findsOneWidget);
        expect(find.text(_en.spotMembers(1)), findsOneWidget);
      },
    );

    testWidgets('lettura del gruppo fallita: errore + RIPROVA, mai "0 MEMBRI" finto (A27)', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotGroupApi groupApi = _FakeSpotGroupApi()..throwOnFetch = true;

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: groupOverrides(groupApi, spotRow: spotRow(), extra: _signedInOverrides('me')),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text(_en.spotMembers(0)), findsNothing);
      expect(find.text(_en.spotMembersUnknown), findsNothing);
      expect(find.text(_en.spotJoinCaption), findsNothing);
      expect(find.text(_en.spotLeaveCaption), findsNothing);
      // Fix round 1: non un buco muto — l'utente vede l'errore e ha RIPROVA.
      expect(find.text(_en.spotGroupLoadError), findsOneWidget);
      expect(find.text(_en.commonRetryCaption), findsOneWidget);
      // Il resto della schermata resta: solo la card gruppo cambia stato.
      expect(find.text('Lo Stagnone'), findsOneWidget);
    });

    testWidgets('fix round 1: RIPROVA dopo un errore di lettura rilegge il gruppo (A27)', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotGroupApi groupApi = _FakeSpotGroupApi();
      final String groupId = await groupApi.joinGroup(_kSpotUuid); // 'me' è membro
      groupApi.members[groupId]!.add('other-rider');
      groupApi.throwOnFetch = true;

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: groupOverrides(groupApi, spotRow: spotRow(), extra: _signedInOverrides('me')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.spotGroupLoadError), findsOneWidget);

      // La rete torna: il RIPROVA rifà davvero la query.
      groupApi.throwOnFetch = false;
      await tester.tap(find.text(_en.commonRetryCaption));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text(_en.spotGroupLoadError), findsNothing);
      expect(find.text(_en.spotLeaveCaption), findsOneWidget);
      expect(find.text(_en.spotMembers(2)), findsOneWidget);
    });
  });
}
