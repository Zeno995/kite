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

import 'dart:math' as math;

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
  /// RPC `spots_search` — non più un `name=ilike.*q*` via PostgREST.
  /// La RPC centralizza tre cose che il client non poteva fare:
  /// normalizzazione degli accenti (`frejus` non trovava `Fréjus`), ranking
  /// prefix-first (con `order by name limit 20`, "kite" faceva 131 match e
  /// tagliava fuori 13 righe italiane su 16) e i filtri di visibilità e
  /// `kind`. [query] è già trimmata/non vuota: lo garantisce il chiamante.
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20});

  /// Single spot row by id — `null` if it doesn't exist.
  Future<Map<String, dynamic>?> fetchById(String id);

  /// Spot dentro un riquadro di ±[deltaDeg] attorno a (lat, lon). PostgREST
  /// non ha PostGIS abilitato su questo progetto: il riquadro è il filtro più
  /// stretto esprimibile con `gte`/`lte`, la distanza vera si calcola in Dart
  /// su poche righe.
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    double deltaDeg = 0.25,
    int limit = 20,
  });
}

// `admin_area`/`status`/`rejected_reason` servono a `fetchById` e `nearby`
// qui sotto, che restano select dirette (non passano dalla RPC
// `spots_search`): senza queste colonne quei due percorsi tornerebbero
// `status` nullo e `admin_area` assente. `kind` serve al filtro anti-negozio
// di `nearby()` sotto e alla rete di sicurezza in `SpotRepository.nearest()`
// (review finale I1): senza, un `kind='school'` può agganciarsi a una
// sessione come se fosse uno spot.
const String _kSpotSelect = 'id,name,lat,lon,country,admin_area,status,rejected_reason,kind';

class SupabaseSpotApi implements SpotApi {
  SupabaseSpotApi(this._client);

  final SupabaseClient _client;

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async {
    final List<dynamic> rows = await _client.rpc<List<dynamic>>(
      'spots_search',
      params: {'p_q': query, 'p_limit': limit},
    );
    return [for (final row in rows) row as Map<String, dynamic>];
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

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    double deltaDeg = 0.25,
    int limit = 20,
  }) async {
    final List<Map<String, dynamic>> rows = await _client
        .from('spots')
        .select(_kSpotSelect)
        .eq('kind', 'spot')
        // Stesso filtro di `nearby_spots` (RPC usata dall'anti-duplicato):
        // senza, una scuola/negozio più vicina di uno spot vero si aggancia
        // alla sessione (review finale I1) — l'import allargato ha portato
        // le righe `kind='school'` da 0 a 109.
        .gte('lat', lat - deltaDeg)
        .lte('lat', lat + deltaDeg)
        .gte('lon', lon - deltaDeg)
        .lte('lon', lon + deltaDeg)
        .limit(limit);
    return rows;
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

/// Uno spot noto e quanto dista dal punto interrogato.
class SpotMatch {
  const SpotMatch({required this.info, required this.distanceKm, required this.lat, required this.lon});

  final SpotInfo info;
  final double distanceKm;
  final double lat;
  final double lon;
}

class _RowCacheEntry {
  const _RowCacheEntry(this.row, this.readAt);

  final Map<String, dynamic>? row;
  final DateTime readAt;
}

class SpotRepository {
  SpotRepository(this._api, {Duration rowTtl = const Duration(seconds: 60), DateTime Function()? now})
    : _rowTtl = rowTtl,
      _now = now ?? DateTime.now;

  final SpotApi _api;
  final Duration _rowTtl;
  final DateTime Function() _now;

  /// Una riga `spots` viene chiesta 2-3 volte per schermata dai tre
  /// consumatori indipendenti che la vogliono (`spotInfoRealProvider`,
  /// `WeatherRepository.coordinatesFor`, `leaderboardSpotNameProvider`) —
  /// N265. Sono la *stessa* SELECT: qui vengono collassate in una, con un TTL
  /// corto perché una riga spot è di fatto immutabile. In cache finiscono solo
  /// gli esiti (riga o "non esiste"), mai gli errori: un fallimento di rete non
  /// deve diventare uno "Spot non trovato" permanente (audit 9).
  final Map<String, _RowCacheEntry> _rowCache = {};

  Future<Map<String, dynamic>?> _row(String id) async {
    final DateTime now = _now();
    final _RowCacheEntry? cached = _rowCache[id];
    if (cached != null && now.difference(cached.readAt) < _rowTtl) return cached.row;
    final Map<String, dynamic>? row = await _api.fetchById(id);
    _rowCache[id] = _RowCacheEntry(row, now);
    return row;
  }

  /// Forza la rilettura della prossima [fetchById]/[coordinatesFor] per [id] —
  /// usata dai bottoni "Riprova" e dal pull-to-refresh, che invalidano il
  /// provider ma troverebbero comunque la riga in cache.
  void invalidateSpot(String id) => _rowCache.remove(id);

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

  /// `null` if [id] doesn't exist server-side. Un errore di rete **si
  /// propaga** (non diventa `null`): il chiamante deve poter distinguere.
  Future<SpotInfo?> fetchById(String id, {String? homeSpotId}) async {
    final Map<String, dynamic>? row = await _row(id);
    if (row == null) return null;
    return _parse(row, homeSpotId: homeSpotId);
  }

  Future<SpotCoordinates?> coordinatesFor(String id) async {
    final Map<String, dynamic>? row = await _row(id);
    if (row == null) return null;
    final Object? lat = row['lat'];
    final Object? lon = row['lon'];
    if (lat is! num || lon is! num) return null;
    return SpotCoordinates(lat: lat.toDouble(), lon: lon.toDouble());
  }

  /// Spot noto più vicino a (lat, lon) entro [maxKm] — `null` se nessuno è
  /// abbastanza vicino: meglio nessuno spot che quello sbagliato (data
  /// honesty). 5 km è il raggio scelto perché una sessione di kite/wing sta
  /// dentro pochi km dal punto di partenza, e gli spot in `spots` sono
  /// distanti fra loro molto di più.
  Future<SpotMatch?> nearest({required double lat, required double lon, double maxKm = 5}) async {
    // ~0.05° di latitudine ≈ 5.5 km; il riquadro è volutamente più largo del
    // raggio così il filtro fine in Dart non taglia un candidato di bordo.
    final List<Map<String, dynamic>> rows = await _api.nearby(lat: lat, lon: lon, deltaDeg: 0.1);
    SpotMatch? best;
    for (final Map<String, dynamic> row in rows) {
      // Rete di sicurezza oltre al filtro server-side (review finale I1):
      // un `SpotApi.nearby` che tornasse anche scuole/negozi (regressione
      // futura, o un fake di test disallineato) non deve poter agganciare
      // una sessione a un negozio. `kind` assente = riga pre-T9/legacy,
      // trattata come spot per compatibilità.
      final Object? kind = row['kind'];
      if (kind is String && kind != 'spot') continue;
      final Object? rowLat = row['lat'];
      final Object? rowLon = row['lon'];
      if (rowLat is! num || rowLon is! num) continue;
      final double km = _distanceKm(lat, lon, rowLat.toDouble(), rowLon.toDouble());
      if (km > maxKm) continue;
      if (best == null || km < best.distanceKm) {
        best = SpotMatch(
          info: _parse(row),
          distanceKm: km,
          lat: rowLat.toDouble(),
          lon: rowLon.toDouble(),
        );
      }
    }
    return best;
  }

  /// Haversine, raggio medio terrestre 6371 km — sufficiente a distinguere
  /// spot distanti chilometri, senza tirare dentro una dipendenza geo.
  static double _distanceKm(double lat1, double lon1, double lat2, double lon2) {
    const double r = 6371;
    double rad(double d) => d * math.pi / 180;
    final double dLat = rad(lat2 - lat1);
    final double dLon = rad(lon2 - lon1);
    final double a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.sin(dLon / 2) * math.sin(dLon / 2);
    return 2 * r * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  SpotInfo _parse(Map<String, dynamic> row, {String? homeSpotId}) {
    final String id = row['id'] as String;
    final String? country = row['country'] as String?;
    final String? adminArea = row['admin_area'] as String?;
    // `admin_area` vince: "Sicilia" disambigua in lista molto più di "IT",
    // e `country` da solo lasciava un trattino su 278 righe su 290.
    final String region = (adminArea != null && adminArea.trim().isNotEmpty)
        ? adminArea
        : (country != null && country.trim().isNotEmpty ? country : '—');
    return SpotInfo(
      id: id,
      name: row['name'] as String,
      cityRegion: region,
      adminArea: adminArea,
      status: (row['status'] as String?) ?? 'public',
      rejectedReason: row['rejected_reason'] as String?,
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

/// Lettura reale di uno spot per id. `null` = l'id non esiste; un errore
/// **resta un errore** (audit 9: prima rete assente e spot inesistente
/// finivano entrambi su "Spot non trovato", per sempre, perché la family non
/// era autoDispose e nulla la invalidava — audit 89).
final spotInfoRealProvider = FutureProvider.autoDispose.family<SpotInfo?, String>((ref, spotId) async {
  final SpotRepository? repo = ref.watch(spotRepositoryProvider);
  if (repo == null) return null;
  final String? homeSpotId = ref.watch(homeSpotIdProvider);
  return repo.fetchById(spotId, homeSpotId: homeSpotId);
});

/// Ricerca per nome (onboarding step 3), debounce 300 ms nel campo.
/// `autoDispose`: la family è keyed sulla query, quindi ogni prefisso digitato
/// creava un'istanza trattenuta per sempre (audit 89). Un errore di rete
/// **si propaga** — non diventa più una lista vuota, altrimenti la UI non
/// può distinguerlo da "nessun risultato" (audit 9).
final spotSearchProvider = FutureProvider.autoDispose.family<List<SpotInfo>, String>((ref, query) async {
  final SpotRepository? repo = ref.watch(spotRepositoryProvider);
  if (repo == null) return const [];
  try {
    return await repo.searchByName(query);
  } catch (e, st) {
    // L'errore continua a propagarsi (la UI lo distingue da "nessun
    // risultato"): qui si aggiunge solo la traccia, che prima mancava del
    // tutto — un fallimento di ricerca era invisibile fuori dallo schermo.
    KiteLog.w('spot', 'ricerca spot fallita per "$query"', error: e, stackTrace: st);
    rethrow;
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
    // `groupId` serve a entrambe, ma fra loro sono indipendenti (N264).
    final (int memberCount, bool member) = await (
      _api.countMembers(groupId),
      userId == null
          ? Future<bool>.value(false)
          : _api.isMember(groupId: groupId, userId: userId),
    ).wait;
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

/// `null` = nessun gruppo esiste ancora per questo spot (o backend non
/// configurato). Un **errore** di lettura non viene travestito da `null`
/// (A27): il provider lo propaga e `_GroupRow` nasconde la card, invece di
/// mostrare "0 MEMBRI / JOIN" come se il gruppo non esistesse (audit 9).
final spotGroupProvider = FutureProvider.autoDispose.family<SpotGroupInfo?, String>((ref, spotId) async {
  final SpotGroupRepository? repo = ref.watch(spotGroupRepositoryProvider);
  if (repo == null) return null;
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  return repo.fetch(spotId, userId: userId);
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
