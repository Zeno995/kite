import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/spot_repository.dart';
import 'package:kite/data/community/weather_providers.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/foundation/widgets/forecast_bars.dart';
import 'package:kite/ui/screens/spot/spot_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _kSpotUuid = '550e8400-e29b-41d4-a716-446655440000';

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
}

class _FakeWeatherApi implements WeatherApi {
  _FakeWeatherApi(this.hourly);

  final List<Map<String, dynamic>> hourly;

  @override
  Future<List<Map<String, dynamic>>> fetchHourly({required double lat, required double lon}) async => hourly;
}

Map<String, dynamic> _hourAtLocal(DateTime local, {double windKn = 22, double gustKn = 27, double dirDeg = 157}) => {
  'time': local.toUtc().toIso8601String(),
  'windKn': windKn,
  'gustKn': gustKn,
  'dirDeg': dirDeg,
};

Future<KitePreferences> _freshPrefs({String? homeSpot}) async {
  SharedPreferences.setMockInitialValues(homeSpot == null ? {} : {'pref_home_spot': homeSpot});
  return KitePreferences(await SharedPreferences.getInstance());
}

Widget _wrap(String spotId, KitePreferences prefs, {List<Override> overrides = const []}) {
  return ProviderScope(
    overrides: [preferencesProvider.overrideWithValue(prefs), ...overrides],
    child: MaterialApp(theme: kiteDarkTheme, home: SpotScreen(spotId: spotId)),
  );
}

void main() {
  group('SpotScreen (ui-spec §3 7.1) — offline/not-found', () {
    testWidgets('spotRepositoryProvider null: shows the offline note, no crash', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_wrap(_kSpotUuid, prefs));
      await tester.pumpAndSettle();

      expect(find.textContaining('Serve una connessione per questo spot'), findsOneWidget);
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

      expect(find.text('Spot non trovato.'), findsOneWidget);
    });
  });

  group('SpotScreen (ui-spec §3 7.1) — real spot + real weather', () {
    List<Override> onlineOverrides({
      required Map<String, dynamic> spotRow,
      required List<Map<String, dynamic>> hourly,
      DateTime? now,
    }) {
      final _FakeSpotApi spotApi = _FakeSpotApi(spotRow);
      return [
        spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi)),
        weatherRepositoryProvider.overrideWithValue(
          WeatherRepository(
            _FakeWeatherApi(hourly),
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
      final DateTime fixedNow = DateTime(2026, 8, 4, 12);

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [_hourAtLocal(DateTime(2026, 8, 4, 12), windKn: 22, gustKn: 27, dirDeg: 157)],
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
      final DateTime fixedNow = DateTime(2026, 8, 4, 8);

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [
              _hourAtLocal(DateTime(2026, 8, 4, 8), windKn: 10),
              _hourAtLocal(DateTime(2026, 8, 4, 9), windKn: 12),
              _hourAtLocal(DateTime(2026, 8, 4, 17), windKn: 22),
              _hourAtLocal(DateTime(2026, 8, 4, 18), windKn: 26),
            ],
            now: fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('BEST WINDOW 17:00–18:00'), findsOneWidget);
    });

    testWidgets('marks HOME SPOT when the spot id matches the saved home spot pref', (tester) async {
      final KitePreferences prefs = await _freshPrefs(homeSpot: _kSpotUuid);
      final DateTime fixedNow = DateTime(2026, 8, 4, 12);

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [_hourAtLocal(DateTime(2026, 8, 4, 12))],
            now: fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('HOME SPOT'), findsOneWidget);
      expect(find.text('SPOT'), findsNothing);
    });

    testWidgets('a different spot than the saved home spot shows the plain SPOT eyebrow', (tester) async {
      final KitePreferences prefs = await _freshPrefs(homeSpot: 'a1a1a1a1-a1a1-a1a1-a1a1-a1a1a1a1a1a1');
      final DateTime fixedNow = DateTime(2026, 8, 4, 12);

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [_hourAtLocal(DateTime(2026, 8, 4, 12))],
            now: fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SPOT'), findsOneWidget);
      expect(find.text('HOME SPOT'), findsNothing);
    });

    testWidgets('no country on the spot row: caption falls back to the honest "—", never fabricated', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = DateTime(2026, 8, 4, 12);

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(country: null),
            hourly: [_hourAtLocal(DateTime(2026, 8, 4, 12))],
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
      expect(find.textContaining('Meteo non disponibile'), findsWidgets);
      expect(find.text('22'), findsNothing);
    });

    testWidgets('switching the TUE day tab swaps the forecast bar data to the real bucketed hours', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = DateTime(2026, 8, 4, 8);

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [
              _hourAtLocal(DateTime(2026, 8, 4, 8), windKn: 12),
              _hourAtLocal(DateTime(2026, 8, 4, 9), windKn: 14),
              _hourAtLocal(DateTime(2026, 8, 5, 8), windKn: 25),
            ],
            now: fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final ForecastBars before = tester.widget<ForecastBars>(find.byType(ForecastBars));

      await tester.tap(find.text('TUE'));
      await tester.pump();

      final ForecastBars after = tester.widget<ForecastBars>(find.byType(ForecastBars));
      expect(after.values, isNot(equals(before.values)));
    });

    testWidgets('renders the verbatim OSM attribution footer', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = DateTime(2026, 8, 4, 12);

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [_hourAtLocal(DateTime(2026, 8, 4, 12))],
            now: fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Spot data © OpenStreetMap contributors (ODbL)'), findsOneWidget);
    });

    testWidgets('no ANTEPRIMA mock-preview banner — this screen graduated to real data', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = DateTime(2026, 8, 4, 12);

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [_hourAtLocal(DateTime(2026, 8, 4, 12))],
            now: fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('ANTEPRIMA'), findsNothing);
    });

    testWidgets('no community backend yet: local group row and "today at this spot" both stay hidden', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      final DateTime fixedNow = DateTime(2026, 8, 4, 12);

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: onlineOverrides(
            spotRow: spotRow(),
            hourly: [_hourAtLocal(DateTime(2026, 8, 4, 12))],
            now: fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('JOIN'), findsNothing);
      expect(find.text('Today at this spot'), findsNothing);
    });
  });
}
