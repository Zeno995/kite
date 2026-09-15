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
  final List<String> fetchSessionMetaCalls = [];
  final List<String> callLog = [];
  final Map<String, Object> _failNext = {};

  /// Chiamata all'inizio di [uploadTrack], prima di ogni altra cosa — lascia
  /// a un test la possibilità di eseguire codice arbitrario (per esempio
  /// accodare una *seconda* pubblicazione) da dentro un `drainOnce()` già in
  /// corso, senza timer né trigger esterni.
  Future<void> Function(String sessionId)? onUploadTrack;

  /// Come [onUploadTrack], ma all'inizio di [updateSessionMeta]: serve a
  /// far arrivare un secondo salvataggio dei metadati *mentre* il push del
  /// primo è ancora in volo.
  Future<void> Function(String sessionId)? onUpdateSessionMeta;

  /// Forza il valore che [updateSessionMeta] restituisce (le righe aggiornate
  /// lato server: `1` = scrittura accettata, `0` = LWW rifiutato perché il
  /// server ha già un `client_updated_at` più recente). `null` — il default —
  /// lascia rispondere la LWW della fake stessa, che è fedele a quella della
  /// RPC.
  int? updateMetaResult;

  /// La prossima chiamata a [method] lancia [error] invece di riuscire; ogni
  /// chiamata successiva (retry compreso) si comporta normalmente.
  void failNextCall(String method, Object error) => _failNext[method] = error;

  void _maybeThrow(String method) {
    final Object? error = _failNext.remove(method);
    if (error != null) throw error;
  }

  /// Lettura (N141): il "server" da cui `pullOwnSessions` ripesca lo
  /// storico. `ownSessions` è la tabella `sessions` remota vista dalla RPC
  /// `get_own_sessions`, `storedTracks` è il bucket `tracks` indicizzato per
  /// path.
  final List<RemoteOwnSession> ownSessions = [];
  final List<RemoteGear> ownGear = [];
  final Map<String, List<int>> storedTracks = {};
  final List<String> downloadedTrackRefs = [];
  int fetchOwnSessionsCalls = 0;

  /// Come [onFetchOwnGear], ma dentro [fetchOwnSessions]: la pagina è già
  /// stata catturata e non è ancora tornata al chiamante, così un test può
  /// far succedere qualcosa (tipicamente un `drainOnce()` che porta a
  /// termine una `delete_session_remote`) mentre la fetch è "in volo" e la
  /// lista in mano al pull è quindi stale.
  Future<void> Function()? onFetchOwnSessions;

  @override
  Future<List<RemoteOwnSession>> fetchOwnSessions({
    DateTime? beforeStartedAt,
    String? beforeId,
    int limit = kPullPageSize,
  }) async {
    fetchOwnSessionsCalls++;
    _maybeThrow('fetchOwnSessions');
    final List<RemoteOwnSession> sorted = List.of(ownSessions)
      ..sort((a, b) {
        final int byDate = b.startedAt.compareTo(a.startedAt);
        return byDate != 0 ? byDate : b.id.compareTo(a.id);
      });
    final Iterable<RemoteOwnSession> after = beforeStartedAt == null
        ? sorted
        : sorted.where(
            (s) =>
                s.startedAt.isBefore(beforeStartedAt) ||
                (s.startedAt.isAtSameMomentAs(beforeStartedAt) && s.id.compareTo(beforeId ?? '') < 0),
          );
    final List<RemoteOwnSession> page = after.take(limit).toList();
    await onFetchOwnSessions?.call();
    return page;
  }

  /// Chiamata da [fetchOwnGear] **dopo** che la lista è stata catturata e
  /// prima che venga restituita, così un test può far succedere qualcosa
  /// (tipicamente un `drainOnce()`) mentre la fetch è "in volo" e la lista
  /// già in mano al chiamante è quindi stale — la finestra del rilievo 1
  /// del round 2 di E4.4.
  Future<void> Function()? onFetchOwnGear;

  /// Come [onUploadTrack], ma dentro [deleteGear]: un test può tenere la
  /// chiamata remota appesa e osservare che cosa succede *mentre* un
  /// `drainOnce()` è ancora in volo.
  Future<void> Function(String gearId)? onDeleteGear;

  @override
  Future<List<RemoteGear>> fetchOwnGear() async {
    _maybeThrow('fetchOwnGear');
    final List<RemoteGear> snapshot = List.of(ownGear);
    await onFetchOwnGear?.call();
    return snapshot;
  }

  @override
  Future<void> upsertGear(List<RemoteGear> items) async {
    if (items.isEmpty) return;
    _maybeThrow('upsertGear');
    for (final RemoteGear g in items) {
      // Fedele all'insert-or-ignore del server: un gear già registrato da un
      // altro utente non viene sovrascritto.
      gear.putIfAbsent(g.id, () => g);
      callLog.add('upsertGear:${g.id}');
    }
  }

  @override
  Future<void> replaceSessionGear(String sessionId, List<String> gearIds) async {
    _maybeThrow('replaceSessionGear');
    sessionGearLinks[sessionId] = List.of(gearIds);
    callLog.add('replaceSessionGear:$sessionId');
  }

  /// Id passati a [deleteGear], in ordine.
  final List<String> deletedGearIds = [];

  @override
  Future<void> deleteGear(String gearId) async {
    _maybeThrow('deleteGear');
    if (onDeleteGear != null) await onDeleteGear!(gearId);
    deletedGearIds.add(gearId);
    // Fedele al server: la riga sparisce da `gear` e la FK
    // `on delete cascade` porta via anche i link `session_gear`, quindi le
    // sessioni pubblicate smettono di mostrare l'attrezzo.
    gear.remove(gearId);
    ownGear.removeWhere((RemoteGear g) => g.id == gearId);
    for (final List<String> links in sessionGearLinks.values) {
      links.remove(gearId);
    }
    callLog.add('deleteGear:$gearId');
  }

  /// Id passati a [deleteSession], in ordine.
  final List<String> deletedSessions = [];

  @override
  Future<void> deleteSession({required String sessionId, required String userId}) async {
    _maybeThrow('deleteSession');
    deletedSessions.add(sessionId);
    // Fedele al server: la riga sparisce da `sessions` e le FK
    // `on delete cascade` portano via metriche e link gear; l'oggetto della
    // traccia esce dal bucket `tracks`.
    sessions.remove(sessionId);
    ownSessions.removeWhere((RemoteOwnSession s) => s.id == sessionId);
    metrics.remove(sessionId);
    sessionGearLinks.remove(sessionId);
    uploadedTracks.remove('$userId/$sessionId.json.gz');
    callLog.add('deleteSession:$sessionId');
  }

  /// Come [onFetchOwnSessions], ma *dentro* il ciclo per riga di
  /// `pullOwnSessions`: il download della traccia è l'unica attesa lunga fra
  /// una riga e la successiva, quindi è il punto in cui un test può far
  /// arrivare una cancellazione mentre la pagina è già in mano al pull e il
  /// ciclo non è ancora arrivato alla riga cancellata.
  Future<void> Function(String trackRef)? onDownloadTrack;

  @override
  Future<List<int>> downloadTrack(String trackRef) async {
    downloadedTrackRefs.add(trackRef);
    if (onDownloadTrack != null) await onDownloadTrack!(trackRef);
    _maybeThrow('downloadTrack');
    final List<int>? bytes = storedTracks[trackRef];
    if (bytes == null) throw const SyncPermanentException('404', 'track assente');
    return bytes;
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
  Future<int> updateSessionMeta({
    required String sessionId,
    String? notes,
    int? feeling,
    required String visibility,
    String? spotId,
    Map<String, dynamic>? conditions,
    required DateTime clientUpdatedAt,
  }) async {
    await onUpdateSessionMeta?.call(sessionId);
    _maybeThrow('updateSessionMeta');
    updateSessionMetaCalls.add(UpdateMetaCall(
      sessionId: sessionId,
      notes: notes,
      feeling: feeling,
      visibility: visibility,
      spotId: spotId,
      conditions: conditions,
      clientUpdatedAt: clientUpdatedAt,
    ));
    // Come la RPC: stato completo, LWW sul server. Qui la riga "remota" viene
    // aggiornata solo se esiste — un `update_session_meta` drenato per una
    // sessione mai pubblicata è un no-op, non un errore.
    final RemoteSession? existing = sessions[sessionId];
    final bool refused =
        existing != null && existing.clientUpdatedAt.isAfter(clientUpdatedAt);
    if (existing != null && !refused) {
      sessions[sessionId] = RemoteSession(
        id: existing.id,
        userId: existing.userId,
        sport: existing.sport,
        spotId: spotId,
        startedAt: existing.startedAt,
        durationS: existing.durationS,
        visibility: visibility,
        notes: notes,
        feeling: feeling,
        conditions: conditions,
        publishedAt: existing.publishedAt,
        clientUpdatedAt: clientUpdatedAt,
      );
    }
    callLog.add('updateSessionMeta:$sessionId');
    // Righe aggiornate, come `get diagnostics row_count` nella RPC (E8.1).
    // `0` **solo** quando la LWW rifiuta davvero: una sessione assente da
    // [sessions] è una che questa fake non ha visto pubblicare (tipicamente
    // arrivata dal pull, che vive in [ownSessions]), e sul server vero quella
    // riga c'è — rispondere 0 lì significherebbe "il server ha un timestamp
    // più recente", che non è il caso.
    return updateMetaResult ?? (refused ? 0 : 1);
  }

  /// Rilettura dei metadati remoti (E8.1, review round 1): la stessa riga di
  /// [sessions] che `updateSessionMeta` ha appena rifiutato. `null` quando la
  /// sessione non è (più) sul "server", come il `maybeSingle` reale.
  @override
  Future<RemoteSessionMeta?> fetchSessionMeta(String sessionId) async {
    _maybeThrow('fetchSessionMeta');
    fetchSessionMetaCalls.add(sessionId);
    callLog.add('fetchSessionMeta:$sessionId');
    final RemoteSession? existing = sessions[sessionId];
    if (existing == null) return null;
    return RemoteSessionMeta(
      id: existing.id,
      notes: existing.notes,
      feeling: existing.feeling,
      visibility: existing.visibility,
      spotId: existing.spotId,
      conditions: existing.conditions,
      clientUpdatedAt: existing.clientUpdatedAt,
    );
  }

}

class UpdateMetaCall {
  const UpdateMetaCall({
    required this.sessionId,
    required this.notes,
    required this.feeling,
    required this.visibility,
    required this.spotId,
    required this.conditions,
    required this.clientUpdatedAt,
  });

  final String sessionId;
  final String? notes;
  final int? feeling;
  final String visibility;
  final String? spotId;
  final Map<String, dynamic>? conditions;
  final DateTime clientUpdatedAt;
}
