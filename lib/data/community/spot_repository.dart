/// Real spot lookup/search (T11) — `spots` table only (`spots_select`
/// policy: `for select to authenticated, anon using (true)`, T3 core
/// migration), never `nearby_spots` (geolocation is explicitly out of scope
/// for this task — "NO nuova dipendenza di posizione", backlog item for the
/// field test phase). Same split as `feed_repository.dart`/`sync_api.dart`:
/// [SpotApi] is a thin, network-agnostic contract (plain `Map`/`List`, no
/// `supabase_flutter` type in its public surface) so a test fake needs no
/// network; [SupabaseSpotApi] is the one real implementation;
/// [SpotRepository] turns raw rows into [SpotInfo].
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/community_models.dart';
import '../providers.dart';
import '../remote/supabase_providers.dart';

/// `spots.id` is a real `uuid` (T3 core migration) — a pre-T11 install's
/// `KitePreferences.homeSpot` may still hold a legacy mock id (e.g.
/// `'lo-stagnone'`, onboarding's old pre-selected default). Every real
/// lookup treats a non-uuid value as "not set" rather than querying the
/// server with it (T11 contract: "gestisci il caso pref legacy con id mock
/// non-uuid, trattalo come non impostato").
final RegExp _kUuidRe = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// `null` when [rawHomeSpotId] is `null`/empty/a legacy non-uuid mock id —
/// the one shared gate every real T11 provider (spot/weather/leaderboard)
/// runs a saved home-spot preference through before treating it as real.
String? validHomeSpotId(String? rawHomeSpotId) {
  if (rawHomeSpotId == null) return null;
  return _kUuidRe.hasMatch(rawHomeSpotId) ? rawHomeSpotId : null;
}

/// Thin, network-agnostic contract for the raw `spots` queries.
abstract interface class SpotApi {
  /// `spots?name=ilike.*q*&order=name&limit=<limit>` — [query] is assumed
  /// already trimmed/non-empty (callers gate that, same as
  /// `FeedRepository.addComment`'s own client-side pre-check).
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20});

  /// Single spot row by id — `null` if it doesn't exist.
  Future<Map<String, dynamic>?> fetchById(String id);
}

const String _kSpotSelect = 'id,name,lat,lon,country';

class SupabaseSpotApi implements SpotApi {
  SupabaseSpotApi(this._client);

  final SupabaseClient _client;

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async {
    final List<Map<String, dynamic>> rows = await _client
        .from('spots')
        .select(_kSpotSelect)
        .ilike('name', '%$query%')
        .order('name')
        .limit(limit);
    return rows;
  }

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async {
    final Map<String, dynamic>? row = await _client
        .from('spots')
        .select(_kSpotSelect)
        .eq('id', id)
        .maybeSingle();
    return row;
  }
}

/// Lat/lon for one spot — `WeatherRepository`'s own lookup need. Kept
/// separate from [SpotInfo] (whose shape is frozen, promoted unchanged from
/// the mock model per the T11 contract) since that class has no lat/lon
/// fields at all.
class SpotCoordinates {
  const SpotCoordinates({required this.lat, required this.lon});

  final double lat;
  final double lon;
}

class SpotRepository {
  SpotRepository(this._api);

  final SpotApi _api;

  /// Empty query -> empty list (never "browse everything") — the caller
  /// (onboarding step 3's debounced search field) never calls this with an
  /// empty string in practice, but this stays a defensive, honest no-op
  /// rather than an unbounded fetch.
  Future<List<SpotInfo>> searchByName(String query, {String? homeSpotId}) async {
    final String trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final List<Map<String, dynamic>> rows = await _api.searchByName(trimmed);
    return [for (final row in rows) _parse(row, homeSpotId: homeSpotId)];
  }

  /// `null` if [id] doesn't exist server-side.
  Future<SpotInfo?> fetchById(String id, {String? homeSpotId}) async {
    final Map<String, dynamic>? row = await _api.fetchById(id);
    if (row == null) return null;
    return _parse(row, homeSpotId: homeSpotId);
  }

  Future<SpotCoordinates?> coordinatesFor(String id) async {
    final Map<String, dynamic>? row = await _api.fetchById(id);
    if (row == null) return null;
    return SpotCoordinates(
      lat: (row['lat'] as num).toDouble(),
      lon: (row['lon'] as num).toDouble(),
    );
  }

  SpotInfo _parse(Map<String, dynamic> row, {String? homeSpotId}) {
    final String id = row['id'] as String;
    final String? country = row['country'] as String?;
    return SpotInfo(
      id: id,
      name: row['name'] as String,
      // `spots.country` has no separate city column — the real value is
      // just the country (or `—` if even that's absent), never a fabricated
      // "City, Country" string like the mock's `'Marsala, IT'`.
      cityRegion: (country != null && country.trim().isNotEmpty) ? country : '—',
      isHomeSpot: homeSpotId != null && homeSpotId == id,
    );
  }
}

// ── Riverpod wiring ─────────────────────────────────────────────────────

/// `null` when [supabaseClientProvider] is `null` — same offline-first
/// contract as `feed_providers.dart`'s `feedApiProvider`.
final spotApiProvider = Provider<SpotApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseSpotApi(client);
});

final spotRepositoryProvider = Provider<SpotRepository?>((ref) {
  final SpotApi? api = ref.watch(spotApiProvider);
  return api == null ? null : SpotRepository(api);
});

/// The current, uuid-validated `KitePreferences.homeSpot` — `null` if unset
/// or a legacy non-uuid mock id.
final homeSpotIdProvider = Provider<String?>((ref) {
  return validHomeSpotId(ref.watch(preferencesProvider).homeSpot);
});

/// Real spot lookup by id — `null` when offline, the id doesn't exist, or
/// the request fails. [SpotScreen]/`leaderboard_providers.dart`'s spot-name
/// row both key off this rather than duplicating a `spots` fetch.
final spotInfoRealProvider = FutureProvider.family<SpotInfo?, String>((ref, spotId) async {
  final SpotRepository? repo = ref.watch(spotRepositoryProvider);
  if (repo == null) return null;
  final String? homeSpotId = ref.watch(homeSpotIdProvider);
  try {
    return await repo.fetchById(spotId, homeSpotId: homeSpotId);
  } catch (_) {
    return null;
  }
});

/// Spot-name search for onboarding step 3 (T11) — `ilike` on `spots.name`,
/// debounced 300ms by the search field itself (`step3_home_spot.dart`).
/// Empty query or offline both resolve to an empty list rather than an
/// error — the screen tells the two apart via [supabaseClientProvider]
/// directly, same convention `feed_providers.dart` documents.
final spotSearchProvider = FutureProvider.family<List<SpotInfo>, String>((ref, query) async {
  final SpotRepository? repo = ref.watch(spotRepositoryProvider);
  if (repo == null) return const [];
  try {
    return await repo.searchByName(query);
  } catch (_) {
    return const [];
  }
});
