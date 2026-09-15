/// Alert vento (E10.8) — CRUD sulla tabella `wind_alerts`. Il client scrive
/// solo i campi che gli appartengono (soglia, direzioni, silenzio, on/off):
/// `last_notified_at` è del job server e non viene mai mandato indietro.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';
import '../remote/supabase_providers.dart';

/// Valori di partenza dello sheet: 18 kt è la soglia sotto la quale né kite
/// né wing stanno davvero in piedi per un rider intermedio, e nessun filtro
/// di direzione (chi non sceglie non vuole un filtro).
const int kWindAlertDefaultMinKn = 18;
const int kWindAlertMinKn = 5;
const int kWindAlertMaxKn = 60;

class WindAlert {
  const WindAlert({
    required this.id,
    required this.userId,
    required this.spotId,
    required this.spotName,
    required this.minKn,
    required this.maxKn,
    required this.dirs,
    required this.quietFrom,
    required this.quietTo,
    required this.enabled,
    required this.lastNotifiedAt,
  });

  /// `null` = non ancora salvato sul server.
  final String? id;
  final String userId;
  final String spotId;

  /// Dal join su `spots` — `'—'` se il server non lo manda, mai un nome
  /// inventato.
  final String spotName;
  final int minKn;
  final int? maxKn;
  final List<String> dirs;
  final int quietFrom;
  final int quietTo;
  final bool enabled;
  final DateTime? lastNotifiedAt;

  WindAlert copyWith({int? minKn, int? maxKn, List<String>? dirs, bool? enabled}) => WindAlert(
    id: id,
    userId: userId,
    spotId: spotId,
    spotName: spotName,
    minKn: minKn ?? this.minKn,
    maxKn: maxKn ?? this.maxKn,
    dirs: dirs ?? this.dirs,
    quietFrom: quietFrom,
    quietTo: quietTo,
    enabled: enabled ?? this.enabled,
    lastNotifiedAt: lastNotifiedAt,
  );

  /// Solo i campi scrivibili dal client (RLS a parte, il server ignora il
  /// resto).
  Map<String, dynamic> toWriteRow() => {
    if (id != null) 'id': id,
    'user_id': userId,
    'spot_id': spotId,
    'min_kn': minKn,
    'max_kn': maxKn,
    'dirs': dirs,
    'quiet_from': quietFrom,
    'quiet_to': quietTo,
    'enabled': enabled,
  };

  factory WindAlert.fromRow(Map<String, dynamic> row) {
    final Object? spot = row['spots'];
    final String? name = spot is Map ? spot['name'] as String? : null;
    final Object? rawDirs = row['dirs'];
    final String? notified = row['last_notified_at'] as String?;
    return WindAlert(
      id: row['id'] as String?,
      userId: row['user_id'] as String,
      spotId: row['spot_id'] as String,
      spotName: (name != null && name.trim().isNotEmpty) ? name : '—',
      minKn: (row['min_kn'] as num).toInt(),
      maxKn: (row['max_kn'] as num?)?.toInt(),
      dirs: rawDirs is List ? [for (final Object? d in rawDirs) d as String] : const [],
      quietFrom: (row['quiet_from'] as num?)?.toInt() ?? 22,
      quietTo: (row['quiet_to'] as num?)?.toInt() ?? 7,
      enabled: (row['enabled'] as bool?) ?? true,
      lastNotifiedAt: notified == null ? null : DateTime.parse(notified).toLocal(),
    );
  }
}

abstract interface class WindAlertApi {
  Future<List<Map<String, dynamic>>> fetchAll(String userId);

  Future<Map<String, dynamic>> upsert(Map<String, dynamic> row);

  Future<void> delete(String id);
}

class SupabaseWindAlertApi implements WindAlertApi {
  SupabaseWindAlertApi(this._client);

  final SupabaseClient _client;

  static const String _select =
      'id,user_id,spot_id,min_kn,max_kn,dirs,quiet_from,quiet_to,enabled,last_notified_at,spots(name)';

  @override
  Future<List<Map<String, dynamic>>> fetchAll(String userId) async {
    final List<Map<String, dynamic>> rows = await _client
        .from('wind_alerts')
        .select(_select)
        .eq('user_id', userId)
        .order('created_at');
    return rows;
  }

  @override
  Future<Map<String, dynamic>> upsert(Map<String, dynamic> row) async {
    return await _client
        .from('wind_alerts')
        .upsert(row, onConflict: 'user_id,spot_id')
        .select(_select)
        .single();
  }

  @override
  Future<void> delete(String id) async {
    await _client.from('wind_alerts').delete().eq('id', id);
  }
}

class WindAlertRepository {
  WindAlertRepository(this._api);

  final WindAlertApi _api;

  Future<List<WindAlert>> all(String userId) async {
    final List<Map<String, dynamic>> rows = await _api.fetchAll(userId);
    return [for (final Map<String, dynamic> row in rows) WindAlert.fromRow(row)];
  }

  Future<WindAlert?> forSpot(String userId, String spotId) async {
    final List<WindAlert> alerts = await all(userId);
    for (final WindAlert a in alerts) {
      if (a.spotId == spotId) return a;
    }
    return null;
  }

  Future<WindAlert> save(WindAlert alert) async {
    final Map<String, dynamic> row = await _api.upsert(alert.toWriteRow());
    return WindAlert.fromRow(row);
  }

  Future<void> delete(String id) => _api.delete(id);
}

final windAlertApiProvider = Provider<WindAlertApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseWindAlertApi(client);
});

final windAlertRepositoryProvider = Provider<WindAlertRepository?>((ref) {
  final WindAlertApi? api = ref.watch(windAlertApiProvider);
  return api == null ? null : WindAlertRepository(api);
});

/// Lista vuota anche da sloggati/offline: la schermata mostra il proprio
/// empty state, non un errore.
final windAlertsProvider = FutureProvider.autoDispose<List<WindAlert>>((ref) async {
  final WindAlertRepository? repo = ref.watch(windAlertRepositoryProvider);
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  if (repo == null || userId == null) return const [];
  try {
    return await repo.all(userId);
  } catch (e, st) {
    KiteLog.w('alerts', 'lettura wind_alerts fallita', error: e, stackTrace: st);
    return const [];
  }
});

final windAlertForSpotProvider = FutureProvider.autoDispose.family<WindAlert?, String>((
  ref,
  spotId,
) async {
  final List<WindAlert> alerts = await ref.watch(windAlertsProvider.future);
  for (final WindAlert a in alerts) {
    if (a.spotId == spotId) return a;
  }
  return null;
});

Future<WindAlert?> saveWindAlertAction(WidgetRef ref, WindAlert alert) async {
  final WindAlertRepository? repo = ref.read(windAlertRepositoryProvider);
  if (repo == null) return null;
  final WindAlert saved = await repo.save(alert);
  ref.invalidate(windAlertsProvider);
  return saved;
}

Future<void> deleteWindAlertAction(WidgetRef ref, String alertId) async {
  final WindAlertRepository? repo = ref.read(windAlertRepositoryProvider);
  if (repo == null) return;
  await repo.delete(alertId);
  ref.invalidate(windAlertsProvider);
}
