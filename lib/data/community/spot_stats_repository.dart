/// Spot intelligence (E10.6) — le due RPC `spot_stats`/`spot_sessions_today`
/// della migration 20260911090000. Stessa divisione di
/// `spot_repository.dart`: [SpotStatsApi] è un contratto agnostico dalla
/// rete (solo `Map`/`List`), [SupabaseSpotStatsApi] è l'unica
/// implementazione vera, [SpotStatsRepository] trasforma le righe in
/// modelli.
///
/// Data honesty: ogni campo numerico è nullable e nasce `null` se il server
/// non lo manda. `SpotStats.suppressed` significa "il server si è rifiutato
/// di rispondere per privacy", ed è diverso da "zero".
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';
import '../../domain/sport.dart';
import '../remote/supabase_providers.dart';

const List<String> _kMonthNamesIt = [
  'GENNAIO',
  'FEBBRAIO',
  'MARZO',
  'APRILE',
  'MAGGIO',
  'GIUGNO',
  'LUGLIO',
  'AGOSTO',
  'SETTEMBRE',
  'OTTOBRE',
  'NOVEMBRE',
  'DICEMBRE',
];

class SpotStats {
  const SpotStats({
    required this.suppressed,
    required this.ridersCount,
    required this.sessionsCount,
    required this.sessions30d,
    required this.bestHourStart,
    required this.bestHourEnd,
    required this.bestMonth,
    required this.recordJumpM,
    required this.recordSpeedKn,
  });

  factory SpotStats.fromRow(Map<String, dynamic> row) => SpotStats(
    suppressed: (row['suppressed'] as bool?) ?? true,
    ridersCount: (row['riders_count'] as num?)?.toInt(),
    sessionsCount: (row['sessions_count'] as num?)?.toInt(),
    sessions30d: (row['sessions_30d'] as num?)?.toInt(),
    bestHourStart: (row['best_hour_start'] as num?)?.toInt(),
    bestHourEnd: (row['best_hour_end'] as num?)?.toInt(),
    bestMonth: (row['best_month'] as num?)?.toInt(),
    recordJumpM: (row['record_jump_m'] as num?)?.toDouble(),
    recordSpeedKn: (row['record_speed_kn'] as num?)?.toDouble(),
  );

  /// `true` = sotto la soglia di privacy del server (meno di 5 rider
  /// pubblici): tutti i campi sotto sono `null` e la UI lo dice.
  final bool suppressed;

  final int? ridersCount;
  final int? sessionsCount;
  final int? sessions30d;
  final int? bestHourStart;
  final int? bestHourEnd;
  final int? bestMonth;
  final double? recordJumpM;
  final double? recordSpeedKn;

  /// `15:00–18:00` — `null` se manca uno dei due estremi.
  String? get bestWindowLabel {
    final int? from = bestHourStart;
    final int? to = bestHourEnd;
    if (from == null || to == null) return null;
    String hh(int h) => '${h.toString().padLeft(2, '0')}:00';
    return '${hh(from)}–${hh(to)}';
  }

  String? get bestMonthLabel {
    final int? m = bestMonth;
    if (m == null || m < 1 || m > 12) return null;
    return _kMonthNamesIt[m - 1];
  }
}

class SpotTodaySession {
  const SpotTodaySession({
    required this.sessionId,
    required this.userId,
    required this.riderName,
    required this.sport,
    required this.startedAt,
    required this.durationS,
    required this.maxJumpM,
    required this.foilTimeS,
  });

  factory SpotTodaySession.fromRow(Map<String, dynamic> row) {
    final String? display = (row['display_name'] as String?)?.trim();
    final String? username = (row['username'] as String?)?.trim();
    return SpotTodaySession(
      sessionId: row['session_id'] as String,
      userId: row['user_id'] as String,
      riderName: (display != null && display.isNotEmpty)
          ? display
          : ((username != null && username.isNotEmpty) ? username : 'Rider'),
      sport: Sport.values.byName(row['sport'] as String),
      startedAt: DateTime.parse(row['started_at'] as String).toLocal(),
      durationS: (row['duration_s'] as num).toInt(),
      maxJumpM: (row['max_jump_m'] as num?)?.toDouble(),
      foilTimeS: (row['foil_time_s'] as num?)?.toDouble(),
    );
  }

  final String sessionId;
  final String userId;

  /// `display_name`, altrimenti `username`, altrimenti `Rider` — mai un nome
  /// inventato: `Rider` è un'etichetta, non un nome.
  final String riderName;
  final Sport sport;
  final DateTime startedAt;
  final int durationS;
  final double? maxJumpM;
  final double? foilTimeS;

  /// `31:02` — `null` se lo spezzone foil non esiste.
  String? get foilTimeLabel {
    final double? s = foilTimeS;
    if (s == null) return null;
    final int total = s.round();
    final int m = total ~/ 60;
    return '$m:${(total % 60).toString().padLeft(2, '0')}';
  }
}

abstract interface class SpotStatsApi {
  /// Riga singola della RPC `spot_stats` — `null` se la RPC non risponde
  /// con una riga.
  Future<Map<String, dynamic>?> fetchStats(String spotId, {int? utcOffsetSeconds});

  Future<List<Map<String, dynamic>>> fetchTodaySessions(String spotId, DateTime since);
}

class SupabaseSpotStatsApi implements SpotStatsApi {
  SupabaseSpotStatsApi(this._client);

  final SupabaseClient _client;

  @override
  Future<Map<String, dynamic>?> fetchStats(String spotId, {int? utcOffsetSeconds}) async {
    final dynamic result = await _client.rpc<dynamic>(
      'spot_stats',
      params: {'p_spot': spotId, 'p_utc_offset_seconds': utcOffsetSeconds},
    );
    if (result is List && result.isNotEmpty) {
      return (result.first as Map).cast<String, dynamic>();
    }
    if (result is Map) return result.cast<String, dynamic>();
    return null;
  }

  @override
  Future<List<Map<String, dynamic>>> fetchTodaySessions(String spotId, DateTime since) async {
    final dynamic result = await _client.rpc<dynamic>(
      'spot_sessions_today',
      params: {'p_spot': spotId, 'p_since': since.toUtc().toIso8601String()},
    );
    if (result is! List) return const [];
    return [for (final dynamic row in result) (row as Map).cast<String, dynamic>()];
  }
}

class SpotStatsRepository {
  SpotStatsRepository(this._api);

  final SpotStatsApi _api;

  Future<SpotStats?> stats(String spotId, {int? utcOffsetSeconds}) async {
    final Map<String, dynamic>? row = await _api.fetchStats(spotId, utcOffsetSeconds: utcOffsetSeconds);
    return row == null ? null : SpotStats.fromRow(row);
  }

  /// `since` = mezzanotte locale del *lettore*: è il "oggi" che l'utente
  /// vede sul proprio orologio. Il server la clampa comunque a 48 ore.
  Future<List<SpotTodaySession>> todaySessions(String spotId, {DateTime? now}) async {
    final DateTime n = now ?? DateTime.now();
    final DateTime since = DateTime(n.year, n.month, n.day);
    final List<Map<String, dynamic>> rows = await _api.fetchTodaySessions(spotId, since);
    return [for (final Map<String, dynamic> row in rows) SpotTodaySession.fromRow(row)];
  }
}

final spotStatsApiProvider = Provider<SpotStatsApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseSpotStatsApi(client);
});

final spotStatsRepositoryProvider = Provider<SpotStatsRepository?>((ref) {
  final SpotStatsApi? api = ref.watch(spotStatsApiProvider);
  return api == null ? null : SpotStatsRepository(api);
});

/// `null` = offline o richiesta fallita; la sezione Intelligence sparisce.
/// Mai un `SpotStats` con zeri al posto dei dati.
final spotStatsProvider = FutureProvider.family<SpotStats?, String>((ref, spotId) async {
  final SpotStatsRepository? repo = ref.watch(spotStatsRepositoryProvider);
  if (repo == null) return null;
  try {
    return await repo.stats(spotId);
  } catch (e, st) {
    KiteLog.w('spot.stats', 'spot_stats fallita per $spotId', error: e, stackTrace: st);
    return null;
  }
});

final spotTodaySessionsProvider = FutureProvider.family<List<SpotTodaySession>, String>((ref, spotId) async {
  final SpotStatsRepository? repo = ref.watch(spotStatsRepositoryProvider);
  if (repo == null) return const [];
  try {
    return await repo.todaySessions(spotId);
  } catch (e, st) {
    KiteLog.w('spot.today', 'spot_sessions_today fallita per $spotId', error: e, stackTrace: st);
    return const [];
  }
});
