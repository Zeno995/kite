/// The one real [SyncApi] implementation — every method is a thin wrapper
/// around a `supabase_flutter` REST/RPC/Storage call plus [_guarded], which
/// runs [classifySyncError] on whatever comes out so `SyncService` can tell
/// "pause and wait for sign-in" ([SyncAuthException]) from "give up, this
/// will never work" ([SyncPermanentException]) from "retry with backoff"
/// (everything else, rethrown as-is).
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'sync_api.dart';

/// Codici PostgREST/GoTrue che significano "il token non vale più".
const Set<String> kSyncAuthCodes = {'401', 'PGRST301', 'PGRST303'};

/// Codici Postgres/PostgREST che nessun retry cambierà.
const Set<String> kSyncPermanentCodes = {
  '22003', '22P02', // valore fuori range / testo non convertibile
  '23502', '23503', '23505', '23514', // not null, FK, unique, check
  '42501', '42703', '42883', // RLS/permessi, colonna o funzione inesistente
  'P0001', // raise exception nelle RPC (owner mismatch)
  'PGRST100', 'PGRST102', 'PGRST200', 'PGRST202', 'PGRST204', // query/payload malformati
};

/// Mappa un'eccezione di `supabase_flutter` nella classe che `SyncService`
/// capisce: [SyncAuthException] (pausa fino al prossimo sign-in),
/// [SyncPermanentException] (dead-letter), oppure l'eccezione stessa
/// (transitoria → backoff). Pura, testata in isolamento (A43).
@visibleForTesting
Object classifySyncError(Object error) {
  // Rete assente durante il refresh del token: gotrue la modella come
  // sottotipo di AuthException, ma è un problema di rete, non di sessione
  // (N143).
  if (error is AuthRetryableFetchException) return error;
  if (error is AuthException) {
    return SyncAuthException(SyncErrorCode.unauthorized, error.message);
  }
  if (error is PostgrestException) {
    final String? code = error.code;
    if (code != null && kSyncAuthCodes.contains(code)) {
      return SyncAuthException(SyncErrorCode.unauthorized, error.message);
    }
    if (code != null && kSyncPermanentCodes.contains(code)) {
      return SyncPermanentException(code, error.message);
    }
    return error;
  }
  if (error is StorageException) {
    final String? status = error.statusCode;
    if (status == '401') return SyncAuthException(SyncErrorCode.unauthorized, error.message);
    if (status == '400' || status == '403' || status == '413' || status == '415') {
      return SyncPermanentException('storage_$status', error.message);
    }
    return error;
  }
  // SocketException, http.ClientException, TimeoutException, FunctionException…
  if (error is SocketException || error is http.ClientException) return error;
  return error;
}

class SupabaseSyncApi implements SyncApi {
  SupabaseSyncApi(this._client);

  final SupabaseClient _client;

  @override
  Future<void> publishSession({
    required RemoteSession session,
    required RemoteMetrics metrics,
    required List<RemoteGear> gear,
    required List<String> gearIds,
  }) => _guarded(() async {
    final dynamic result = await _client.rpc<dynamic>(
      'publish_session',
      params: {
        'p_session': session.toJson(),
        'p_metrics': metrics.toJson(),
        'p_gear': [for (final RemoteGear g in gear) g.toJson()],
        'p_gear_ids': gearIds,
      },
    );
    // Verifica dell'esito (N149): la RPC risponde 'inserted' o 'exists'.
    // Qualunque altra cosa (null da una funzione sostituita, un errore
    // silenziato da un proxy) non è una pubblicazione riuscita e non deve
    // far marcare la riga locale `synced`.
    if (result != 'inserted' && result != 'exists') {
      throw SyncPermanentException('bad_rpc_result', 'publish_session ha risposto: $result');
    }
  });

  @override
  Future<String> uploadTrack(
    String sessionId,
    String userId,
    List<int> gzipBytes,
  ) async {
    final String path = '$userId/$sessionId.json.gz';
    await _guarded(() async {
      await _client.storage
          .from('tracks')
          .uploadBinary(
            path,
            Uint8List.fromList(gzipBytes),
            fileOptions: const FileOptions(
              contentType: 'application/gzip',
              upsert: true,
            ),
          );
    });
    return path;
  }

  @override
  Future<int> updateSessionMeta({
    required String sessionId,
    String? notes,
    int? feeling,
    required String visibility,
    String? spotId,
    Map<String, dynamic>? conditions,
    required DateTime clientUpdatedAt,
  }) => _guarded(() async {
    final dynamic result = await _client.rpc<dynamic>(
      'update_session_meta',
      params: {
        'p_session_id': sessionId,
        'p_notes': notes,
        'p_feeling': feeling,
        'p_visibility': visibility,
        'p_spot_id': spotId,
        'p_conditions': conditions,
        'p_client_updated_at': clientUpdatedAt.toUtc().toIso8601String(),
      },
    );
    // La RPC restituisce `integer` (E8.1): PostgREST lo serializza come
    // numero JSON. Un `null` inatteso (versione vecchia della funzione, non
    // ancora pushata, che restituisce `void`) vale 0 — meglio un retry di
    // una falsa conferma.
    return result is num ? result.toInt() : 0;
  });

  @override
  Future<List<RemoteOwnSession>> fetchOwnSessions({
    DateTime? beforeStartedAt,
    String? beforeId,
    int limit = kPullPageSize,
  }) => _guarded(() async {
    final dynamic result = await _client.rpc<dynamic>(
      'get_own_sessions',
      params: {
        'p_before_started_at': beforeStartedAt?.toUtc().toIso8601String(),
        'p_before_id': beforeId,
        'p_limit': limit,
      },
    );
    return [
      for (final Map<String, dynamic> row in (result as List).cast<Map<String, dynamic>>())
        RemoteOwnSession.fromJson(row),
    ];
  });

  @override
  Future<List<RemoteGear>> fetchOwnGear() => _guarded(() async {
    final List<Map<String, dynamic>> rows = await _client
        .from('gear')
        .select('id,user_id,kind,name,size_label');
    return [
      for (final Map<String, dynamic> row in rows)
        RemoteGear(
          id: row['id'] as String,
          userId: row['user_id'] as String,
          kind: row['kind'] as String,
          name: row['name'] as String,
          sizeLabel: (row['size_label'] as String?) ?? '',
        ),
    ];
  });

  @override
  Future<void> upsertGear(List<RemoteGear> items) {
    if (items.isEmpty) return Future<void>.value();
    return _guarded(() async {
      await _client.from('gear').upsert(
        [for (final RemoteGear g in items) g.toJson()],
        onConflict: 'id',
        ignoreDuplicates: true,
      );
    });
  }

  @override
  Future<void> replaceSessionGear(String sessionId, List<String> gearIds) =>
      _guarded(() async {
        await _client.from('session_gear').delete().eq('session_id', sessionId);
        if (gearIds.isNotEmpty) {
          await _client.from('session_gear').insert([
            for (final String gearId in gearIds)
              {'session_id': sessionId, 'gear_id': gearId},
          ]);
        }
      });

  @override
  Future<void> deleteGear(String gearId) => _guarded(() async {
    // Nessun `.eq('user_id', …)`: la RLS `gear_own` è già il filtro di
    // proprietà, e una riga altrui semplicemente non fa parte del set
    // cancellabile (delete su zero righe, non un errore).
    await _client.from('gear').delete().eq('id', gearId);
  });

  @override
  Future<void> deleteSession({required String sessionId, required String userId}) => _guarded(() async {
    await _client.from('sessions').delete().eq('id', sessionId);
    await _client.storage.from('tracks').remove(['$userId/$sessionId.json.gz']);
  });

  @override
  Future<RemoteSessionMeta?> fetchSessionMeta(String sessionId) => _guarded(() async {
    // Nessun `.eq('user_id', …)`: la policy `sessions_select_own` è già il
    // filtro di proprietà. `maybeSingle` perché la riga può non esserci
    // (cancellata altrove) e quello non è un errore.
    final Map<String, dynamic>? row = await _client
        .from('sessions')
        .select('id,notes,feeling,visibility,spot_id,conditions,client_updated_at')
        .eq('id', sessionId)
        .maybeSingle();
    if (row == null) return null;
    return RemoteSessionMeta.fromJson(row);
  });

  @override
  Future<List<int>> downloadTrack(String trackRef) => _guarded(() async {
    final Uint8List bytes = await _client.storage.from('tracks').download(trackRef);
    return bytes;
  });

  /// Runs [action], passing whatever it throws through [classifySyncError].
  /// Se la classificazione restituisce la stessa istanza (errore
  /// transitorio) l'eccezione risale intatta con il suo stack; altrimenti
  /// risale quella mappata, con lo stack originale.
  Future<T> _guarded<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (error, stackTrace) {
      final Object mapped = classifySyncError(error);
      if (identical(mapped, error)) rethrow;
      Error.throwWithStackTrace(mapped, stackTrace);
    }
  }
}
