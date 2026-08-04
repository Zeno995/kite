import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/spot_repository.dart';
import 'package:kite/data/community/weather_providers.dart';

/// Fake [WeatherApi] — no network, returns the `weather` Edge Function's
/// `hourly` array verbatim (`time`/`windKn`/`gustKn`/`dirDeg`).
class FakeWeatherApi implements WeatherApi {
  FakeWeatherApi(this.hourly);

  final List<Map<String, dynamic>> hourly;
  int callCount = 0;

  @override
  Future<List<Map<String, dynamic>>> fetchHourly({required double lat, required double lon}) async {
    callCount++;
    return hourly;
  }
}

class FakeSpotApiForWeather implements SpotApi {
  FakeSpotApiForWeather({this.lat = 37.86, this.lon = 12.46, this.exists = true});

  final double lat;
  final double lon;
  final bool exists;

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async {
    if (!exists) return null;
    return {'id': id, 'name': 'Lo Stagnone', 'lat': lat, 'lon': lon, 'country': 'IT'};
  }

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async => const [];
}

/// [local] is a *local* wall-clock `DateTime` (e.g. `DateTime(2026, 8, 4,
/// 17)`) — converted to the UTC ISO string the real Edge Function would
/// send, exactly mirroring what `WeatherRepository._map`'s own
/// `.toUtc().toLocal()` round-trip does. Building fixtures this way (rather
/// than a hardcoded UTC string) keeps every assertion on local hour labels
/// deterministic regardless of the machine running the test.
Map<String, dynamic> _hourAtLocal(
  DateTime local, {
  double windKn = 15,
  double gustKn = 20,
  double dirDeg = 180,
}) => {
  'time': local.toUtc().toIso8601String(),
  'windKn': windKn,
  'gustKn': gustKn,
  'dirDeg': dirDeg,
};

void main() {
  group('WeatherRepository.fetch', () {
    test('null when the spot has no known coordinates', () async {
      final WeatherRepository repo = WeatherRepository(
        FakeWeatherApi(const []),
        SpotRepository(FakeSpotApiForWeather(exists: false)),
      );

      expect(await repo.fetch('unknown'), isNull);
    });

    test('null when the upstream response has no hourly data', () async {
      final WeatherRepository repo = WeatherRepository(
        FakeWeatherApi(const []),
        SpotRepository(FakeSpotApiForWeather()),
      );

      expect(await repo.fetch('spot-1'), isNull);
    });

    test('maps the closest-past hour into WindNow (speed/gust rounded, dirLabel from dirDeg)', () async {
      final DateTime fixedNow = DateTime(2026, 8, 4, 12, 30);
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtLocal(DateTime(2026, 8, 4, 11), windKn: 14.4, gustKn: 18.6, dirDeg: 150),
        _hourAtLocal(DateTime(2026, 8, 4, 12), windKn: 22.4, gustKn: 27.6, dirDeg: 157),
        _hourAtLocal(DateTime(2026, 8, 4, 13), windKn: 24, gustKn: 29, dirDeg: 160),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => fixedNow,
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      expect(snapshot, isNotNull);
      expect(snapshot!.now.speedKt, 22); // 22.4 rounds to 22
      expect(snapshot.now.gustKt, 28); // 27.6 rounds to 28
      expect(snapshot.now.dirLabel, 'SSE'); // 157° nearest to 157.5 (SSE)
      expect(snapshot.now.dirDeg, 157);
    });

    test('caches within the 15-minute TTL — a second fetch inside the window skips the network', () async {
      DateTime clock = DateTime(2026, 8, 4, 12);
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtLocal(DateTime(2026, 8, 4, 12)),
        _hourAtLocal(DateTime(2026, 8, 4, 13)),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => clock,
      );

      await repo.fetch('spot-1');
      expect(api.callCount, 1);

      clock = clock.add(const Duration(minutes: 10));
      await repo.fetch('spot-1');
      expect(api.callCount, 1, reason: 'still within the 15-minute TTL');

      clock = clock.add(const Duration(minutes: 6));
      await repo.fetch('spot-1');
      expect(api.callCount, 2, reason: 'TTL expired — refetches');
    });

    test('caches per-spot independently', () async {
      final DateTime fixedNow = DateTime(2026, 8, 4, 12);
      final FakeWeatherApi api = FakeWeatherApi([_hourAtLocal(DateTime(2026, 8, 4, 12))]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => fixedNow,
      );

      await repo.fetch('spot-1');
      await repo.fetch('spot-2');
      expect(api.callCount, 2);
    });

    test('buckets hourly entries into today/tomorrow/day-after local calendar days', () async {
      final DateTime fixedNow = DateTime(2026, 8, 4, 8);
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtLocal(DateTime(2026, 8, 4, 8), windKn: 12),
        _hourAtLocal(DateTime(2026, 8, 4, 9), windKn: 14),
        _hourAtLocal(DateTime(2026, 8, 5, 8), windKn: 20),
        _hourAtLocal(DateTime(2026, 8, 6, 8), windKn: 8),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => fixedNow,
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      expect(snapshot, isNotNull);
      expect(snapshot!.hourly, hasLength(2));
      expect(snapshot.hourlyTue, hasLength(1));
      expect(snapshot.hourlyWed, hasLength(1));
      expect(snapshot.hourlyTue.single.windKt, 20);
    });

    test('flags the real best-window hours via domain/weather_utils.dart bestWindow', () async {
      final DateTime fixedNow = DateTime(2026, 8, 4, 8);
      final FakeWeatherApi api = FakeWeatherApi([
        _hourAtLocal(DateTime(2026, 8, 4, 8), windKn: 10),
        _hourAtLocal(DateTime(2026, 8, 4, 9), windKn: 12),
        _hourAtLocal(DateTime(2026, 8, 4, 17), windKn: 22),
        _hourAtLocal(DateTime(2026, 8, 4, 18), windKn: 26),
        _hourAtLocal(DateTime(2026, 8, 4, 19), windKn: 18),
      ]);
      final WeatherRepository repo = WeatherRepository(
        api,
        SpotRepository(FakeSpotApiForWeather()),
        now: () => fixedNow,
      );

      final WeatherSnapshot? snapshot = await repo.fetch('spot-1');

      final Set<String> bestHours = {
        for (final h in snapshot!.hourly)
          if (h.isBestWindow) h.hourLabel,
      };
      expect(bestHours, {'17:00', '18:00'});
    });
  });
}
