/// Real leaderboard data (T11) — `rpc('get_leaderboard', ...)` /
/// `rpc('get_my_rank', ...)` (T5, already deployed and verified:
/// `get_leaderboard(p_period, p_sport, p_metric, p_spot, p_limit)` ->
/// `(rank, user_id, username, display_name, avatar_url, value)`;
/// `get_my_rank(p_period, p_sport, p_metric, p_spot)` -> `(rank, value)`,
/// 0 rows when signed out). Same split as `feed_repository.dart`:
/// [LeaderboardApi] is a thin, network-agnostic contract; [SupabaseLeaderboardApi]
/// is the one real implementation; [LeaderboardRepository] turns raw rows
/// into [LeaderboardEntry] and owns the You-row/dedup business rules. Every
/// Riverpod provider lives in this same file (no separate `*_repository.dart`
/// for leaderboard, unlike feed/spot — T11's own file list only names this
/// one file).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/community_models.dart';
import '../../domain/sport.dart';
import '../providers.dart';
import '../remote/supabase_providers.dart';
import 'spot_repository.dart';

/// The 3 server periods `get_leaderboard`/`get_my_rank` accept (T5) — the
/// period segmented control maps onto these. `all` replaces the mockup's
/// decorative `SEASON` label (no `'season'` value exists server-side).
enum LeaderboardPeriod {
  week('week', 'WEEK'),
  month('month', 'MONTH'),
  all('all', 'ALL');

  const LeaderboardPeriod(this.wire, this.label);

  /// `p_period` wire value.
  final String wire;
  final String label;
}

/// The 5 server metrics (`leaderboard_mv`, T5) the metric chip row maps
/// onto. `DISTANCE` replaces the mockup's decorative `PUMP` chip — no
/// pump-rate column exists server-side (same reasoning
/// `feed_repository.dart`'s `pumpPerMin` staying always-null documents).
enum LeaderboardMetric {
  height('max_jump_m', 'HEIGHT', 'M'),
  airtime('total_airtime_s', 'AIRTIME', 'S'),
  speed('max_speed_kn', 'SPEED', 'KT'),
  distance('distance_m', 'DISTANCE', 'M'),
  foilTime('foil_time_s', 'FOIL TIME', 'S');

  const LeaderboardMetric(this.wire, this.label, this.unitLabel);

  /// `p_metric` wire value.
  final String wire;
  final String label;

  /// Unit suffix for this metric's raw value (`M`/`KT`/`S`) — the mockup's
  /// You-card hardcoded a single `M` regardless of metric; real switching
  /// needs the correct one per metric.
  final String unitLabel;
}

/// Thin, network-agnostic contract for the two RPCs.
abstract interface class LeaderboardApi {
  Future<List<Map<String, dynamic>>> fetchLeaderboard({
    required String period,
    required String sport,
    required String metric,
    String? spotId,
    int limit = 50,
  });

  /// `null` — signed out (0 rows per the RPC's own `auth.uid()` contract) or
  /// the signed-in user has no qualifying value for this period/sport/
  /// metric/spot combination.
  Future<Map<String, dynamic>?> fetchMyRank({
    required String period,
    required String sport,
    required String metric,
    String? spotId,
  });
}

class SupabaseLeaderboardApi implements LeaderboardApi {
  SupabaseLeaderboardApi(this._client);

  final SupabaseClient _client;

  @override
  Future<List<Map<String, dynamic>>> fetchLeaderboard({
    required String period,
    required String sport,
    required String metric,
    String? spotId,
    int limit = 50,
  }) async {
    final dynamic result = await _client.rpc<dynamic>(
      'get_leaderboard',
      params: {
        'p_period': period,
        'p_sport': sport,
        'p_metric': metric,
        'p_spot': spotId,
        'p_limit': limit,
      },
    );
    return (result as List).cast<Map<String, dynamic>>();
  }

  @override
  Future<Map<String, dynamic>?> fetchMyRank({
    required String period,
    required String sport,
    required String metric,
    String? spotId,
  }) async {
    final dynamic result = await _client.rpc<dynamic>(
      'get_my_rank',
      params: {'p_period': period, 'p_sport': sport, 'p_metric': metric, 'p_spot': spotId},
    );
    final List<Map<String, dynamic>> rows = (result as List).cast<Map<String, dynamic>>();
    return rows.isEmpty ? null : rows.first;
  }
}

/// One resolved leaderboard page (T11): ranked entries (rank 1..N, current
/// user's own row filtered out — see [LeaderboardRepository.fetch]'s doc
/// comment) plus the signed-in user's own promoted row, if any.
class LeaderboardPage {
  const LeaderboardPage({required this.entries, required this.you});

  final List<LeaderboardEntry> entries;

  /// `null` when signed out (the screen shows a sign-in CTA instead, never
  /// fabricated numbers) or when signed in but not ranked for this query —
  /// same as the mock's own `youEntry == null` case, no card shown either
  /// way.
  final LeaderboardEntry? you;
}

class LeaderboardRepository {
  LeaderboardRepository(this._api);

  final LeaderboardApi _api;

  /// [currentUserId] `null` -> [LeaderboardPage.you] is always `null` (no
  /// `get_my_rank` call at all — signed out, per contract). When it's
  /// present and the RPC returns a row, that row is synthesized into a
  /// `name: 'You'` [LeaderboardEntry] and the *same user's* row is filtered
  /// out of [LeaderboardPage.entries] (by raw `user_id`, before mapping) so
  /// the signed-in rider never appears twice — once as their real name in
  /// the ranked list, once again as the promoted "You" card.
  Future<LeaderboardPage> fetch({
    required LeaderboardPeriod period,
    required LeaderboardMetric metric,
    required Sport sport,
    String? spotId,
    String? currentUserId,
    int limit = 50,
  }) async {
    final (List<Map<String, dynamic>> rows, Map<String, dynamic>? myRow) = await (
      _api.fetchLeaderboard(
        period: period.wire,
        sport: sport.name,
        metric: metric.wire,
        spotId: spotId,
        limit: limit,
      ),
      currentUserId == null
          ? Future<Map<String, dynamic>?>.value()
          : _api.fetchMyRank(
              period: period.wire,
              sport: sport.name,
              metric: metric.wire,
              spotId: spotId,
            ),
    ).wait;

    final List<LeaderboardEntry> entries = [
      for (final Map<String, dynamic> row in rows)
        if (currentUserId == null || row['user_id'] != currentUserId) _parseEntry(row, sport),
    ]..sort((a, b) => a.rank.compareTo(b.rank));

    LeaderboardEntry? you;
    if (myRow != null) {
      you = LeaderboardEntry(
        rank: (myRow['rank'] as num).toInt(),
        name: 'You',
        sport: sport,
        jumpsCount: null,
        valueM: (myRow['value'] as num).toDouble(),
        isYou: true,
      );
    }
    return LeaderboardPage(entries: entries, you: you);
  }

  LeaderboardEntry _parseEntry(Map<String, dynamic> row, Sport sport) {
    final String? displayName = row['display_name'] as String?;
    final String? username = row['username'] as String?;
    final String name = (displayName != null && displayName.trim().isNotEmpty)
        ? displayName
        : ((username != null && username.trim().isNotEmpty) ? username : 'Rider');
    return LeaderboardEntry(
      rank: (row['rank'] as num).toInt(),
      name: name,
      sport: sport,
      // No jump count column in `leaderboard_mv` (T5) — never fabricated,
      // see `community_models.dart`'s doc comment on this field.
      jumpsCount: null,
      valueM: (row['value'] as num).toDouble(),
    );
  }
}

// ── Riverpod wiring ─────────────────────────────────────────────────────

final leaderboardApiProvider = Provider<LeaderboardApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseLeaderboardApi(client);
});

final leaderboardRepositoryProvider = Provider<LeaderboardRepository?>((ref) {
  final LeaderboardApi? api = ref.watch(leaderboardApiProvider);
  return api == null ? null : LeaderboardRepository(api);
});

/// [leaderboardProvider]'s family key — period + metric together (the two
/// selectors the leaderboard screen exposes).
class LeaderboardQuery {
  const LeaderboardQuery({required this.period, required this.metric});

  final LeaderboardPeriod period;
  final LeaderboardMetric metric;

  @override
  bool operator ==(Object other) =>
      other is LeaderboardQuery && other.period == period && other.metric == metric;

  @override
  int get hashCode => Object.hash(period, metric);
}

/// The declared sport (`KitePreferences.sport`) resolved to a real server
/// `Sport` — `get_leaderboard`/`get_my_rank` require a single `'kite'`/
/// `'wing'` (sessions' own check constraint has no `'both'` value), so
/// `'both'`/unset both fall back to `'wing'` (onboarding's own default
/// selection, `onboarding_flow.dart`'s `_sport = 'wing'`). This screen has
/// no sport selector of its own in ui-spec §3 6.1 — a deliberate T11 scope
/// choice, not an oversight.
final leaderboardSportProvider = Provider<Sport>((ref) {
  final String? declared = ref.watch(preferencesProvider).sport;
  return declared == 'kite' ? Sport.kite : Sport.wing;
});

/// `null` — offline/not configured — resolves to an empty page (never an
/// error state); [LeaderboardScreen] tells "offline" apart from "genuinely
/// empty" the same way `feed_providers.dart` documents (check
/// [supabaseClientProvider] directly).
final leaderboardProvider = FutureProvider.family<LeaderboardPage, LeaderboardQuery>((
  ref,
  query,
) async {
  final LeaderboardRepository? repo = ref.watch(leaderboardRepositoryProvider);
  if (repo == null) return const LeaderboardPage(entries: [], you: null);
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  final Sport sport = ref.watch(leaderboardSportProvider);
  final String? homeSpotId = ref.watch(homeSpotIdProvider);
  return repo.fetch(
    period: query.period,
    metric: query.metric,
    sport: sport,
    spotId: homeSpotId,
    currentUserId: userId,
  );
});

/// Display name for the leaderboard's spot-scope row (`_SpotSelectorRow`) —
/// the real home spot's name, or `'Tutti gli spot'` when none is set
/// (global leaderboard, `p_spot: null`).
final leaderboardSpotNameProvider = FutureProvider<String>((ref) async {
  final String? homeSpotId = ref.watch(homeSpotIdProvider);
  if (homeSpotId == null) return 'Tutti gli spot';
  final SpotRepository? repo = ref.watch(spotRepositoryProvider);
  if (repo == null) return 'Tutti gli spot';
  final SpotInfo? spot = await repo.fetchById(homeSpotId);
  return spot?.name ?? 'Tutti gli spot';
});
