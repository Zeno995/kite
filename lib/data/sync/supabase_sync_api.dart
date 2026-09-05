/// The one real [SyncApi] implementation — every method is a thin wrapper
/// around a `supabase_flutter` REST/RPC/Storage call plus [_guarded], which
/// reclassifies an auth failure as [SyncAuthException] so `SyncService` can
/// tell "pause and wait for sign-in" apart from "retry with backoff".
library;

import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'sync_api.dart';

class SupabaseSyncApi implements SyncApi {
  SupabaseSyncApi(this._client);

  final SupabaseClient _client;

  @override
  Future<void> upsertSession(RemoteSession s) => _guarded(() async {
    await _client
        .from('sessions')
        .upsert(s.toJson(), onConflict: 'id', ignoreDuplicates: true);
  });

  @override
  Future<void> upsertMetrics(RemoteMetrics m) => _guarded(() async {
    await _client
        .from('session_metrics')
        .upsert(m.toJson(), onConflict: 'session_id', ignoreDuplicates: true);
  });

  @override
  Future<void> upsertGear(List<RemoteGear> items) {
    if (items.isEmpty) return Future<void>.value();
    return _guarded(() async {
      await _client
          .from('gear')
          .upsert(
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
  Future<void> updateSessionMeta({
    required String sessionId,
    String? notes,
    int? feeling,
    required String visibility,
    required DateTime clientUpdatedAt,
  }) => _guarded(() async {
    await _client.rpc<dynamic>(
      'update_session_meta',
      params: {
        'p_session_id': sessionId,
        'p_notes': notes,
        'p_feeling': feeling,
        'p_visibility': visibility,
        'p_client_updated_at': clientUpdatedAt.toUtc().toIso8601String(),
      },
    );
  });

  /// Runs [action], reclassifying an auth-shaped failure as
  /// [SyncAuthException]. Every other exception passes through unchanged
  /// (`SyncService` treats it as a transient failure — backoff + retry).
  ///
  /// **Known heuristic, not a guarantee**: `postgrest` (2.8.0)'s
  /// `PostgrestException.code` is the *Postgrest/Postgres* error code
  /// (`PGRST301`, `42501`, ...) whenever the error response body parses as
  /// JSON with its own `code` field — it only falls back to the literal
  /// HTTP status string when the body doesn't have one. There's no separate
  /// "give me the HTTP status" field on that exception type. An expired/
  /// invalid JWT is detected here by either that fallback (`code == '401'`)
  /// or the error message mentioning "jwt" (case-insensitive) — every
  /// Supabase/PostgREST JWT-related rejection this was checked against
  /// includes that word. `StorageException`/`AuthException` both expose a
  /// real HTTP status, so those two checks are exact, not heuristic. Flagged
  /// for review since it can't be exercised against a live expired session
  /// without the field test this task is blocked on.
  Future<T> _guarded<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (e) {
      if (e.code == '401' || (e.message.toLowerCase().contains('jwt'))) {
        throw SyncAuthException(e.message);
      }
      rethrow;
    } on StorageException catch (e) {
      if (e.statusCode == '401') throw SyncAuthException(e.message);
      rethrow;
    } on AuthException catch (e) {
      throw SyncAuthException(e.message);
    }
  }
}
