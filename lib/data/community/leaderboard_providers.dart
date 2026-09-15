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
  week('week'),
  month('month'),
  all('all');

  const LeaderboardPeriod(this.wire);

  /// `p_period` wire value. La caption del segmento vive nell'ARB
  /// (`LeaderboardPeriodL10n.label`, `ui/foundation/l10n_ext.dart`): il nome
  /// dell'enum è contratto col server, non copy (E7.5).
  final String wire;
}

/// The 5 server metrics (`leaderboard_mv`, T5) the metric chip row maps
/// onto. `DISTANCE` replaces the mockup's decorative `PUMP` chip — no
/// pump-rate column exists server-side (same reasoning
/// `feed_repository.dart`'s `pumpPerMin` staying always-null documents).
enum LeaderboardMetric {
  height('max_jump_m'),
  airtime('total_airtime_s'),
  speed('max_speed_kn'),
  distance('distance_m'),
  foilTime('foil_time_s');

  const LeaderboardMetric(this.wire);

  /// `p_metric` wire value. La copy del chip non vive qui: la legge
  /// `LeaderboardMetricL10n.label(l10n)` dall'ARB (N29).
  final String wire;
}

/// Valore grezzo della RPC (metri per `max_jump_m`/`distance_m`, secondi per
/// `*_s`, nodi per `max_speed_kn`) → coppia numero/unità già pronta per la
/// UI (N314). Nessuna conversione inventata: `distance_m` è documentato in
/// metri lato server e `*_s` in secondi, quindi km e mm:ss sono riscritture
/// esatte dello stesso dato, non stime.
({String value, String unit}) formatLeaderboardValue(LeaderboardMetric metric, double raw) {
  switch (metric) {
    case LeaderboardMetric.height:
      return (value: raw.toStringAsFixed(2), unit: 'M');
    case LeaderboardMetric.speed:
      return (value: raw.toStringAsFixed(1), unit: 'KT');
    case LeaderboardMetric.distance:
      return (value: (raw / 1000).toStringAsFixed(1), unit: 'KM');
    case LeaderboardMetric.airtime:
    case LeaderboardMetric.foilTime:
      final int total = raw.round();
      final int h = total ~/ 3600;
      final int m = (total % 3600) ~/ 60;
      final int s = total % 60;
      return h > 0
          ? (value: '${h}H${m.toString().padLeft(2, '0')}', unit: 'ORE')
          : (value: '$m:${s.toString().padLeft(2, '0')}', unit: 'MIN');
  }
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
  /// way. Anche `null` quando `get_my_rank` torna una riga inutilizzabile
  /// (`value` non finito, `rank` non numerico): meglio nessuna card che una
  /// posizione inventata (A25).
  final LeaderboardEntry? you;
}

/// `value`/`rank` che arrivano dal server come qualcosa che non è un numero
/// finito → `null`, e la riga viene scartata (A25).
///
/// Un `double precision` NaN non è rappresentabile in JSON: PostgREST lo
/// serializza come la stringa `"NaN"`, quindi il vecchio
/// `(row['value'] as num).toDouble()` non lanciava un errore "leggibile" ma
/// un `TypeError` che faceva fallire l'intero provider — e la Classifica
/// diventava vuota per tutti gli utenti, non solo per chi aveva la riga
/// avvelenata. Da E8.4 il server filtra già i non finiti; questa resta la
/// difesa del client, che è l'unica a valere anche su una risposta
/// cacheata o su un backend più vecchio.
double? finiteLeaderboardValue(Object? raw) {
  final double? parsed = switch (raw) {
    final num n => n.toDouble(),
    final String s => double.tryParse(s),
    _ => null,
  };
  if (parsed == null || !parsed.isFinite) return null;
  return parsed;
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

    // Righe malformate scartate una a una: una sola riga rotta non deve mai
    // svuotare la classifica di tutti (A25).
    final List<LeaderboardEntry> entries = <LeaderboardEntry>[];
    for (final Map<String, dynamic> row in rows) {
      if (currentUserId != null && row['user_id'] == currentUserId) continue;
      final LeaderboardEntry? entry = _parseEntry(row, sport);
      if (entry != null) entries.add(entry);
    }
    entries.sort((a, b) => a.rank.compareTo(b.rank));

    LeaderboardEntry? you;
    if (myRow != null) {
      final double? value = finiteLeaderboardValue(myRow['value']);
      final Object? rank = myRow['rank'];
      if (value != null && rank is num) {
        you = LeaderboardEntry(
          rank: rank.toInt(),
          name: 'You',
          sport: sport,
          // `get_my_rank` non restituisce `user_id` (è sempre `auth.uid()`)
          // e la riga You non apre un mini profilo di sé stessi.
          userId: null,
          jumpsCount: null,
          valueM: value,
          isYou: true,
        );
      }
    }
    return LeaderboardPage(entries: entries, you: you);
  }

  /// `null` quando la riga non è utilizzabile (`value` non finito, `rank`
  /// non numerico): la riga viene saltata, la pagina resta valida.
  LeaderboardEntry? _parseEntry(Map<String, dynamic> row, Sport sport) {
    final double? value = finiteLeaderboardValue(row['value']);
    final Object? rank = row['rank'];
    if (value == null || rank is! num) return null;

    final String? displayName = row['display_name'] as String?;
    final String? username = row['username'] as String?;
    final String name = (displayName != null && displayName.trim().isNotEmpty)
        ? displayName
        : ((username != null && username.trim().isNotEmpty) ? username : 'Rider');
    return LeaderboardEntry(
      rank: rank.toInt(),
      name: name,
      sport: sport,
      userId: row['user_id'] as String?,
      // No jump count column in `leaderboard_mv` (T5) — never fabricated,
      // see `community_models.dart`'s doc comment on this field.
      jumpsCount: null,
      valueM: value,
      avatarUrl: row['avatar_url'] as String?,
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

/// [leaderboardProvider]'s family key. Contiene *tutti* i parametri della
/// query (A36/N259): prima sport e spot venivano letti dentro il provider,
/// quindi due sport diversi condividevano la stessa entry di cache e lo
/// sport non era selezionabile affatto.
class LeaderboardQuery {
  const LeaderboardQuery({
    required this.period,
    required this.metric,
    required this.sport,
    required this.spotId,
  });

  final LeaderboardPeriod period;
  final LeaderboardMetric metric;
  final Sport sport;

  /// `null` = classifica globale (`p_spot: null`).
  final String? spotId;

  @override
  bool operator ==(Object other) =>
      other is LeaderboardQuery &&
      other.period == period &&
      other.metric == metric &&
      other.sport == sport &&
      other.spotId == spotId;

  @override
  int get hashCode => Object.hash(period, metric, sport, spotId);
}

/// Sport della classifica — scrivibile dal segmented KITE/WING dello schermo
/// e persistito in `KitePreferences.leaderboardSport`.
///
/// `get_leaderboard`/`get_my_rank` accettano un solo `'kite'|'wing'` (il
/// CHECK di `sessions.sport` non ha `'both'`), quindi il default per chi ha
/// dichiarato `'both'` (o niente) resta `wing` come l'onboarding — ma ora è
/// solo un default, non una gabbia (A36). Il default non viene derivato
/// dalle sessioni locali perché questo provider vive anche dove
/// `kiteDbProvider` non è sovrascritto (widget test della sola leaderboard):
/// una scelta esplicita e ricordata è più onesta di un'euristica.
class LeaderboardSportNotifier extends Notifier<Sport> {
  @override
  Sport build() {
    final KitePreferences prefs = ref.watch(preferencesProvider);
    final String? chosen = prefs.leaderboardSport;
    if (chosen == 'kite') return Sport.kite;
    if (chosen == 'wing') return Sport.wing;
    return prefs.sport == 'kite' ? Sport.kite : Sport.wing;
  }

  Future<void> select(Sport sport) async {
    await ref.read(preferencesProvider).setLeaderboardSport(sport.name);
    state = sport;
  }
}

final leaderboardSportProvider = NotifierProvider<LeaderboardSportNotifier, Sport>(
  LeaderboardSportNotifier.new,
);

/// `null` — offline/not configured — resolves to an empty page (never an
/// error state); [LeaderboardScreen] tells "offline" apart from "genuinely
/// empty" the same way `feed_providers.dart` documents (check
/// [supabaseClientProvider] directly).
///
/// `autoDispose` (N259): la matview lato server viene rinfrescata ogni ora
/// (`cron.schedule('refresh-leaderboard', '17 * * * *')`,
/// `20260804115519_leaderboard.sql:111`) e lo schermo dichiara "aggiornata
/// ogni ora"; senza autoDispose ogni combinazione già visitata restava
/// congelata al primo fetch per tutta la vita del processo.
final leaderboardProvider = FutureProvider.autoDispose.family<LeaderboardPage, LeaderboardQuery>((
  ref,
  query,
) async {
  final LeaderboardRepository? repo = ref.watch(leaderboardRepositoryProvider);
  if (repo == null) return const LeaderboardPage(entries: [], you: null);
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  return repo.fetch(
    period: query.period,
    metric: query.metric,
    sport: query.sport,
    spotId: query.spotId,
    currentUserId: userId,
  );
});

/// Nome dello spot in vigore per la riga di scope. `null` = classifica
/// globale (o spot non risolvibile): la copy "tutti gli spot" è della UI e
/// vive nell'ARB, non qui (E7.5 — il data layer non produce testo visibile).
final leaderboardSpotNameProvider = FutureProvider.autoDispose.family<String?, String?>((
  ref,
  spotId,
) async {
  if (spotId == null) return null;
  final SpotRepository? repo = ref.watch(spotRepositoryProvider);
  if (repo == null) return null;
  final SpotInfo? spot = await repo.fetchById(spotId);
  return spot?.name;
});
