import 'package:kite/data/sync/sync_api.dart';

/// Fake fedele al contratto server (N14): `publishSession` è insert-or-
/// ignore (una seconda chiamata per lo stesso id NON sovrascrive) e rifiuta
/// con [SyncPermanentException] sia un id di sessione sia un id gear già
/// registrati da un altro utente, come fa la RPC `publish_session`
/// (migration `20260905140000_publish_session_gear_owner.sql`: gear altrui
/// → `P0001`, mai un link scartato in silenzio).
class FakeSyncApi implements SyncApi {
  final Map<String, RemoteSession> sessions = {};
  final Map<String, RemoteMetrics> metrics = {};
  final Map<String, RemoteGear> gear = {};
  final Map<String, List<String>> sessionGearLinks = {};
  final Map<String, List<int>> uploadedTracks = {};
  final List<String> uploadTrackCalls = [];
  final List<UpdateMetaCall> updateSessionMetaCalls = [];
  final List<String> callLog = [];
  final Map<String, Object> _failNext = {};

  /// Chiamata all'inizio di [uploadTrack], prima di ogni altra cosa — lascia
  /// a un test la possibilità di eseguire codice arbitrario (per esempio
  /// accodare una *seconda* pubblicazione) da dentro un `drainOnce()` già in
  /// corso, senza timer né trigger esterni.
  Future<void> Function(String sessionId)? onUploadTrack;

  /// La prossima chiamata a [method] lancia [error] invece di riuscire; ogni
  /// chiamata successiva (retry compreso) si comporta normalmente.
  void failNextCall(String method, Object error) => _failNext[method] = error;

  void _maybeThrow(String method) {
    final Object? error = _failNext.remove(method);
    if (error != null) throw error;
  }

  @override
  Future<String> uploadTrack(String sessionId, String userId, List<int> gzipBytes) async {
    uploadTrackCalls.add(sessionId);
    if (onUploadTrack != null) await onUploadTrack!(sessionId);
    _maybeThrow('uploadTrack');
    final String path = '$userId/$sessionId.json.gz';
    uploadedTracks[path] = gzipBytes;
    callLog.add('uploadTrack:$sessionId');
    return path;
  }

  @override
  Future<void> publishSession({
    required RemoteSession session,
    required RemoteMetrics metrics,
    required List<RemoteGear> gear,
    required List<String> gearIds,
  }) async {
    _maybeThrow('publishSession');
    final RemoteSession? existing = sessions[session.id];
    if (existing != null && existing.userId != session.userId) {
      throw const SyncPermanentException('42501', 'session owned by another user');
    }
    for (final String id in {...gearIds, for (final RemoteGear g in gear) g.id}) {
      final RemoteGear? owned = this.gear[id];
      if (owned != null && owned.userId != session.userId) {
        throw const SyncPermanentException('P0001', 'gear already owned by another user');
      }
    }
    sessions.putIfAbsent(session.id, () => session);
    this.metrics.putIfAbsent(session.id, () => metrics);
    for (final RemoteGear g in gear) {
      this.gear.putIfAbsent(g.id, () => g);
    }
    sessionGearLinks[session.id] = List.of(gearIds);
    callLog.add('publishSession:${session.id}');
  }

  @override
  Future<void> updateSessionMeta({
    required String sessionId,
    String? notes,
    int? feeling,
    required String visibility,
    required DateTime clientUpdatedAt,
  }) async {
    _maybeThrow('updateSessionMeta');
    updateSessionMetaCalls.add(UpdateMetaCall(
      sessionId: sessionId,
      notes: notes,
      feeling: feeling,
      visibility: visibility,
      clientUpdatedAt: clientUpdatedAt,
    ));
    callLog.add('updateSessionMeta:$sessionId');
  }
}

class UpdateMetaCall {
  const UpdateMetaCall({
    required this.sessionId,
    required this.notes,
    required this.feeling,
    required this.visibility,
    required this.clientUpdatedAt,
  });

  final String sessionId;
  final String? notes;
  final int? feeling;
  final String visibility;
  final DateTime clientUpdatedAt;
}
