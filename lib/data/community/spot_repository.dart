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

import '../../core/kite_log.dart';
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
  } catch (e, st) {
    KiteLog.w('spot', 'fetch spot $spotId fallito', error: e, stackTrace: st);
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
  } catch (e, st) {
    KiteLog.w('spot', 'ricerca spot "$query" fallita', error: e, stackTrace: st);
    return const [];
  }
});

// ── Spot groups (T12) — `spot_groups`/`group_members`. Joining a spot with
// no existing group creates one via the `join_spot_group` RPC (security
// definer; a direct client insert is locked to `role = 'member'` by the
// social-hardening migration, so there's no way to become the creator/admin
// through a plain insert any more — see
// `supabase/migrations/<ts>_spot_groups_rpc.sql`'s own doc comment for the
// full story). Every subsequent join is a plain insert (`members_join`
// policy, `with check (user_id = auth.uid() and role = 'member')`), and
// leaving is a plain delete (`members_leave`, `using (user_id = auth.uid())`).
// ───────────────────────────────────────────────────────────────────────────

/// One spot's group state for the signed-in viewer — `null` (from
/// [SpotGroupRepository.fetch]) means no group exists for this spot *yet*;
/// the first join creates it.
class SpotGroupInfo {
  const SpotGroupInfo({required this.groupId, required this.memberCount, required this.isMember});

  final String groupId;
  final int memberCount;

  /// `false` when signed out — a guest can see the member count but can't
  /// already be a member of anything.
  final bool isMember;
}

/// Thin, network-agnostic contract for the raw group queries.
abstract interface class SpotGroupApi {
  /// `null` when no group exists yet for this spot (nobody has joined).
  Future<Map<String, dynamic>?> fetchGroupBySpot(String spotId);

  Future<int> countMembers(String groupId);

  Future<bool> isMember({required String groupId, required String userId});

  /// `join_spot_group` RPC — returns the group id (existing or newly
  /// created). Throws whatever the RPC itself throws (`auth required` when
  /// called with no session — in practice unreachable from the app since
  /// `authenticated`-only `EXECUTE` already blocks an anon call at the DB
  /// level before the function body ever runs).
  Future<String> joinGroup(String spotId);

  Future<void> leaveGroup({required String groupId, required String userId});
}

class SupabaseSpotGroupApi implements SpotGroupApi {
  SupabaseSpotGroupApi(this._client);

  final SupabaseClient _client;

  @override
  Future<Map<String, dynamic>?> fetchGroupBySpot(String spotId) async {
    return _client.from('spot_groups').select('id').eq('spot_id', spotId).maybeSingle();
  }

  @override
  Future<int> countMembers(String groupId) {
    return _client.from('group_members').count(CountOption.exact).eq('group_id', groupId);
  }

  @override
  Future<bool> isMember({required String groupId, required String userId}) async {
    final Map<String, dynamic>? row = await _client
        .from('group_members')
        .select('user_id')
        .eq('group_id', groupId)
        .eq('user_id', userId)
        .maybeSingle();
    return row != null;
  }

  @override
  Future<String> joinGroup(String spotId) async {
    final dynamic result = await _client.rpc<dynamic>('join_spot_group', params: {'p_spot_id': spotId});
    return result as String;
  }

  @override
  Future<void> leaveGroup({required String groupId, required String userId}) async {
    await _client.from('group_members').delete().eq('group_id', groupId).eq('user_id', userId);
  }
}

class SpotGroupRepository {
  SpotGroupRepository(this._api);

  final SpotGroupApi _api;

  /// `null` — no group exists for [spotId] yet. [userId] `null` (signed
  /// out/offline) always yields `isMember: false` without a membership
  /// lookup.
  Future<SpotGroupInfo?> fetch(String spotId, {String? userId}) async {
    final Map<String, dynamic>? row = await _api.fetchGroupBySpot(spotId);
    if (row == null) return null;
    final String groupId = row['id'] as String;
    final int memberCount = await _api.countMembers(groupId);
    final bool member = userId == null ? false : await _api.isMember(groupId: groupId, userId: userId);
    return SpotGroupInfo(groupId: groupId, memberCount: memberCount, isMember: member);
  }

  /// Creates the group (first join) or joins the existing one — returns the
  /// group id either way.
  Future<String> join(String spotId) => _api.joinGroup(spotId);

  Future<void> leave({required String groupId, required String userId}) =>
      _api.leaveGroup(groupId: groupId, userId: userId);
}

final spotGroupApiProvider = Provider<SpotGroupApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseSpotGroupApi(client);
});

final spotGroupRepositoryProvider = Provider<SpotGroupRepository?>((ref) {
  final SpotGroupApi? api = ref.watch(spotGroupApiProvider);
  return api == null ? null : SpotGroupRepository(api);
});

/// `null` — offline, no group yet, or the request failed (never surfaced as
/// an error state; [SpotScreen] just hides the group card, same "offline
/// hides the section" convention `spotInfoRealProvider`'s own sibling
/// providers use).
final spotGroupProvider = FutureProvider.family<SpotGroupInfo?, String>((ref, spotId) async {
  final SpotGroupRepository? repo = ref.watch(spotGroupRepositoryProvider);
  if (repo == null) return null;
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  try {
    return await repo.fetch(spotId, userId: userId);
  } catch (e, st) {
    KiteLog.w('spot_group', 'fetch gruppo spot $spotId fallito', error: e, stackTrace: st);
    return null;
  }
});

/// Joins (or creates + joins) [spotId]'s group, then refreshes
/// [spotGroupProvider]. Caller must already have gated this behind
/// `ensureSignedIn` (same convention every other community mutation in
/// this codebase follows) — a `null` current user here is a defensive
/// no-op.
Future<void> joinSpotGroupAction(WidgetRef ref, String spotId) async {
  final SpotGroupRepository? repo = ref.read(spotGroupRepositoryProvider);
  final String? userId = ref.read(authUserProvider).valueOrNull?.id;
  if (repo == null || userId == null) return;
  await repo.join(spotId);
  ref.invalidate(spotGroupProvider(spotId));
}

Future<void> leaveSpotGroupAction(WidgetRef ref, String spotId, {required String groupId}) async {
  final SpotGroupRepository? repo = ref.read(spotGroupRepositoryProvider);
  final String? userId = ref.read(authUserProvider).valueOrNull?.id;
  if (repo == null || userId == null) return;
  await repo.leave(groupId: groupId, userId: userId);
  ref.invalidate(spotGroupProvider(spotId));
}
