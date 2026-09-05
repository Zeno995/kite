/// Real wind/forecast data (T11) — `functions.invoke('weather', ...)` (the
/// already-deployed Edge Function, T7/T8: `GET /functions/v1/weather?lat=..
/// &lon=..` -> `{fetchedAt, source, cached, hourly:[{time, windKn, gustKn,
/// dirDeg}]}`, 48-72h). Same split as `feed_repository.dart`: [WeatherApi]
/// is a thin, network-agnostic contract (plain `Map`/`List`, no
/// `supabase_flutter` type in its public surface); [SupabaseWeatherApi] is
/// the one real implementation; [WeatherRepository] maps the raw hourly
/// rows into [WindNow]/[HourlyForecast] and owns the 15-minute in-memory
/// cache (T11 contract: "Cache meteo in-memory 15 min per spot").
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';
import '../../domain/community_models.dart';
import '../../domain/weather_utils.dart';
import '../remote/supabase_providers.dart';
import 'spot_repository.dart';

/// Thin, network-agnostic contract for the raw `weather` Edge Function
/// call — returns the decoded `hourly` array verbatim (`time`/`windKn`/
/// `gustKn`/`dirDeg` per entry), same shape [SupabaseWeatherApi] decodes the
/// Edge Function's JSON response into.
abstract interface class WeatherApi {
  Future<List<Map<String, dynamic>>> fetchHourly({required double lat, required double lon});
}

class SupabaseWeatherApi implements WeatherApi {
  SupabaseWeatherApi(this._client);

  final SupabaseClient _client;

  @override
  Future<List<Map<String, dynamic>>> fetchHourly({required double lat, required double lon}) async {
    final FunctionResponse response = await _client.functions.invoke(
      'weather',
      method: HttpMethod.get,
      queryParameters: {'lat': '$lat', 'lon': '$lon'},
    );
    final dynamic data = response.data;
    if (data is! Map) return const [];
    final dynamic hourly = data['hourly'];
    if (hourly is! List) return const [];
    return hourly.cast<Map<String, dynamic>>();
  }
}

/// Current wind + hourly forecast for one spot, bucketed into up to 3 local
/// calendar days (today/+1/+2) so `spot_screen.dart`'s existing TODAY/TUE/
/// WED day-tab switcher keeps working unchanged with real data — only
/// [hourly] (today) drives the Home hero, which has no day tabs.
class WeatherSnapshot {
  const WeatherSnapshot({
    required this.now,
    required this.hourly,
    this.hourlyTue = const [],
    this.hourlyWed = const [],
  });

  final WindNow now;
  final List<HourlyForecast> hourly;
  final List<HourlyForecast> hourlyTue;
  final List<HourlyForecast> hourlyWed;
}

class _CacheEntry {
  const _CacheEntry(this.snapshot, this.fetchedAt);

  final WeatherSnapshot snapshot;
  final DateTime fetchedAt;
}

class _LocalHour {
  const _LocalHour({
    required this.local,
    required this.windKn,
    required this.gustKn,
    required this.dirDeg,
  });

  final DateTime local;
  final double windKn;
  final double gustKn;
  final double dirDeg;
}

class WeatherRepository {
  WeatherRepository(this._api, this._spotRepo, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final WeatherApi _api;
  final SpotRepository _spotRepo;
  final DateTime Function() _now;

  static const Duration _ttl = Duration(minutes: 15);
  final Map<String, _CacheEntry> _cache = {};

  /// `null` when the spot has no known coordinates (offline, unknown id) or
  /// the upstream response carries no hourly data — never a fabricated
  /// snapshot.
  Future<WeatherSnapshot?> fetch(String spotId) async {
    final _CacheEntry? cached = _cache[spotId];
    final DateTime now = _now();
    if (cached != null && now.difference(cached.fetchedAt) < _ttl) {
      return cached.snapshot;
    }
    final SpotCoordinates? coords = await _spotRepo.coordinatesFor(spotId);
    if (coords == null) return null;
    final List<Map<String, dynamic>> rows = await _api.fetchHourly(
      lat: coords.lat,
      lon: coords.lon,
    );
    if (rows.isEmpty) return null;
    final WeatherSnapshot snapshot = _map(rows, now);
    _cache[spotId] = _CacheEntry(snapshot, now);
    return snapshot;
  }

  WeatherSnapshot _map(List<Map<String, dynamic>> rows, DateTime nowLocal) {
    final List<_LocalHour> local =
        [
          for (final row in rows)
            _LocalHour(
              local: DateTime.parse(row['time'] as String).toUtc().toLocal(),
              windKn: (row['windKn'] as num).toDouble(),
              gustKn: (row['gustKn'] as num).toDouble(),
              dirDeg: (row['dirDeg'] as num).toDouble(),
            ),
        ]..sort((a, b) => a.local.compareTo(b.local));

    // "Now" = the last entry at or before the current instant, falling back
    // to the very first entry if every one of them is still in the future
    // (e.g. the upstream forecast starts at the next full hour).
    _LocalHour nowHour = local.first;
    for (final _LocalHour h in local) {
      if (!h.local.isAfter(nowLocal)) {
        nowHour = h;
      } else {
        break;
      }
    }
    final WindNow windNow = WindNow(
      speedKt: nowHour.windKn.round(),
      gustKt: nowHour.gustKn.round(),
      dirLabel: compassLabelFor(nowHour.dirDeg),
      dirDeg: nowHour.dirDeg.round(),
    );

    final DateTime today = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
    final List<List<_LocalHour>> buckets = [[], [], []];
    for (final _LocalHour h in local) {
      final DateTime day = DateTime(h.local.year, h.local.month, h.local.day);
      final int offset = day.difference(today).inDays;
      if (offset >= 0 && offset < buckets.length) buckets[offset].add(h);
    }

    return WeatherSnapshot(
      now: windNow,
      hourly: _toForecast(buckets[0]),
      hourlyTue: _toForecast(buckets[1]),
      hourlyWed: _toForecast(buckets[2]),
    );
  }

  static List<HourlyForecast> _toForecast(List<_LocalHour> hours) {
    final List<HourlyForecast> plain = [
      for (final _LocalHour h in hours)
        HourlyForecast(hourLabel: _hourLabel(h.local), windKt: h.windKn.round(), isBestWindow: false),
    ];
    final BestWindowResult? best = bestWindow(plain);
    if (best == null) return plain;
    return [
      for (final HourlyForecast f in plain)
        (f.hourLabel == best.startHourLabel || f.hourLabel == best.endHourLabel)
            ? HourlyForecast(hourLabel: f.hourLabel, windKt: f.windKt, isBestWindow: true)
            : f,
    ];
  }

  static String _hourLabel(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

// ── Riverpod wiring ─────────────────────────────────────────────────────

final weatherApiProvider = Provider<WeatherApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseWeatherApi(client);
});

final weatherRepositoryProvider = Provider<WeatherRepository?>((ref) {
  final WeatherApi? api = ref.watch(weatherApiProvider);
  final SpotRepository? spotRepo = ref.watch(spotRepositoryProvider);
  if (api == null || spotRepo == null) return null;
  return WeatherRepository(api, spotRepo);
});

/// One spot's current wind + forecast — `null` when offline, the spot has
/// no coordinates, or the request failed (upstream error, no network).
/// [HomeScreen]/[SpotScreen] both render the same "Meteo non disponibile"
/// honesty fallback either way (T11 contract: never a fabricated number).
final weatherProvider = FutureProvider.family<WeatherSnapshot?, String>((ref, spotId) async {
  final WeatherRepository? repo = ref.watch(weatherRepositoryProvider);
  if (repo == null) return null;
  try {
    return await repo.fetch(spotId);
  } catch (e, st) {
    KiteLog.w('weather', 'fetch meteo fallito per spot $spotId', error: e, stackTrace: st);
    return null;
  }
});
