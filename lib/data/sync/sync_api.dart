/// Pure, network-agnostic contract for the outbox → Supabase sync worker
/// (`sync_service.dart`). Deliberately has zero `supabase_flutter` import —
/// [SupabaseSyncApi] (`supabase_sync_api.dart`) is the one real
/// implementation, and tests inject a `FakeSyncApi` implementing this same
/// interface, hitting no network at all.
///
/// Every write here is idempotent by construction (spec §4.2 — sessions are
/// immutable after first publish; global-constraints.md — upsert
/// idempotenti). [publishSession] is a single security-definer RPC that
/// insert-or-ignores session, metrics, gear and the gear links inside one
/// server transaction — the four separate REST calls it replaces could
/// leave a public session without its metrics if the network dropped
/// halfway through (audit N150). The server still has **no** `update`
/// policy on `sessions`/`session_metrics`: the only path to change a
/// published session's metadata is [updateSessionMeta] (RPC
/// `update_session_meta`, LWW on `client_updated_at`). [SyncService] relies
/// on this: a retry always restarts a queued entry from its first step
/// (gzip the track) — never resumes from a checkpoint — because both steps
/// below are safe to repeat.
library;

/// Righe per pagina di [SyncApi.fetchOwnSessions] — allineato al `p_limit`
/// di `get_own_sessions` (che clampa comunque a 200 lato server).
const int kPullPageSize = 50;

abstract interface class SyncApi {
  /// Uploads the gzip-compressed track JSON to Storage bucket `tracks` at
  /// `<userId>/<sessionId>.json.gz` (upsert allowed by the bucket's own
  /// policy — a retried entry re-uploading the same bytes to the same path
  /// is a no-op, not a duplicate object). Returns the object path to store
  /// as `session_metrics.track_ref`.
  Future<String> uploadTrack(String sessionId, String userId, List<int> gzipBytes);

  /// RPC `publish_session` (security definer, una transazione): inserisce
  /// sessione + metriche + gear + link in un colpo solo, insert-or-ignore
  /// sulla sessione/metriche, verifica che l'id non appartenga a un altro
  /// utente (→ 42501 → [SyncPermanentException]). Idempotente: una seconda
  /// chiamata per lo stesso id risponde `exists` senza toccare nulla.
  Future<void> publishSession({
    required RemoteSession session,
    required RemoteMetrics metrics,
    required List<RemoteGear> gear,
    required List<String> gearIds,
  });

  /// RPC `update_session_meta` — the only way to touch a published
  /// session's `notes`/`feeling`/`visibility`/`spot_id`/`conditions` after
  /// the initial publish. Server applies last-write-wins on
  /// `client_updated_at` (clamped to `now() + 5 min`, E8.1) and **returns
  /// the number of rows it updated**: `1` = accepted, `0` = a newer
  /// `client_updated_at` is already stored, so this edit did *not* land.
  /// Callers must not treat `0` as success.
  ///
  /// Ogni chiamata manda lo **stato completo** della riga locale, non un
  /// patch: i campi passati `null` azzerano le colonne corrispondenti. Da
  /// qui passa anche la riparazione di una sessione pubblicata prima che
  /// `SessionEnricher` avesse finito (migration
  /// `20260906090000_session_meta_annotations.sql`): senza `spotId`/
  /// `conditions` su questa RPC quella riga remota restava senza spot e
  /// senza condizioni per sempre, perché `publishSession` è
  /// insert-or-ignore.
  Future<int> updateSessionMeta({
    required String sessionId,
    String? notes,
    int? feeling,
    required String visibility,
    String? spotId,
    Map<String, dynamic>? conditions,
    required DateTime clientUpdatedAt,
  });

  /// RPC `get_own_sessions` — una pagina di sessioni **proprie**, dalla più
  /// recente, con metriche e id del gear collegato. Cursore keyset esclusivo
  /// su `(started_at, id)`: `null` per la prima pagina. Serve al ripristino
  /// dello storico dopo un reinstall (N141); non tocca mai le sessioni di
  /// altri utenti (RLS `sessions_select_own`, la funzione è `security
  /// invoker`).
  Future<List<RemoteOwnSession>> fetchOwnSessions({
    DateTime? beforeStartedAt,
    String? beforeId,
    int limit,
  });

  /// `POST gear` con `on_conflict=id` e `Prefer: resolution=ignore-
  /// duplicates` — insert-or-ignore, come dentro `publish_session`. Serve al
  /// solo percorso di modifica post-publish ([SyncService] `_pushMeta`): il
  /// gear collegato a una sessione già pubblicata può essere stato creato
  /// *dopo* il publish, quindi la riga remota potrebbe non esistere ancora e
  /// il link fallirebbe la FK. No-op per una lista vuota.
  Future<void> upsertGear(List<RemoteGear> items);

  /// `DELETE session_gear where session_id=<sessionId>` seguita
  /// dall'insert degli attuali [gearIds] — il server ha una policy `delete`
  /// dedicata proprio per questo (`session_gear_own_delete`, migration
  /// `20260804121955_core_hardening.sql`). Idempotente per lo stesso
  /// insieme di id, quindi un retry è sempre sicuro. [SyncService] chiama
  /// sempre [upsertGear] subito prima, così ogni id esiste già lato server
  /// quando arrivano le righe di link.
  Future<void> replaceSessionGear(String sessionId, List<String> gearIds);

  /// Tutto il gear dell'utente (`gear` RLS `gear_own`) — il catalogo locale
  /// va ripopolato prima di ricollegarlo alle sessioni scaricate.
  Future<List<RemoteGear>> fetchOwnGear();

  /// Cancella la riga `gear` remota (review E4.4, rilievo 1). Senza questa
  /// scrittura una cancellazione dal quiver era solo locale: il gear era
  /// finito sul server al primo `publishSession` che lo linkava, e il
  /// `fetchOwnGear` del pull successivo lo reinseriva in locale — la
  /// cancellazione si annullava da sola al primo evento auth.
  ///
  /// RLS `gear_own` (`for all ... using (user_id = auth.uid())`, migration
  /// `20260804113544_core.sql`): nessuna migration nuova serve, e la riga di
  /// un altro utente non è raggiungibile. La FK
  /// `session_gear.gear_id references gear(id) on delete cascade` porta via
  /// anche i link, quindi le sessioni già pubblicate smettono davvero di
  /// mostrare l'attrezzo. Idempotente: una riga già assente non è un errore
  /// (delete su zero righe), quindi un retry è sempre sicuro.
  Future<void> deleteGear(String gearId);

  /// `DELETE sessions where id = <sessionId>` (policy `sessions_delete_own`;
  /// `session_metrics`/`session_gear`/`reactions`/`comments` cascano) +
  /// rimozione dell'oggetto Storage `tracks/<userId>/<sessionId>.json.gz`.
  /// Idempotente: una riga/oggetto già assente non è un errore.
  Future<void> deleteSession({required String sessionId, required String userId});

  /// Scarica dal bucket privato `tracks` l'oggetto a [trackRef] (il valore
  /// di `session_metrics.track_ref`, scritto da [uploadTrack] e finora mai
  /// riletto). Restituisce i byte gzip *non* scompattati: la decompressione
  /// avviene fuori dall'isolate UI.
  Future<List<int>> downloadTrack(String trackRef);

  /// `select` sui soli metadati della **propria** sessione [sessionId]
  /// (policy `sessions_select_own`, migration
  /// `20260804121955_core_hardening.sql`: nessuna funzione nuova serve).
  /// `SyncService` la invoca solo dopo aver già verificato che la sessione
  /// sia dell'utente loggato, quindi la riga che torna è la propria.
  ///
  /// Serve a una cosa sola: capire *perché* [updateSessionMeta] ha risposto
  /// `0`. Le due cause si curano in modi opposti — un `client_updated_at`
  /// remoto **nel futuro** può venire solo dal clamp a `now() + 5 min` di una
  /// nostra scrittura fatta con l'orologio avanti (si riprova e passa entro
  /// cinque minuti), uno **nel passato** è la modifica genuinamente più
  /// recente di un altro dispositivo (che vince, e a cui la copia locale deve
  /// allinearsi). Senza questa lettura le due erano indistinguibili e
  /// `SyncService` le trattava allo stesso modo.
  ///
  /// `null` anche quando la riga remota non esiste più (cancellata da un
  /// altro dispositivo): non c'è nessun metadato da riconciliare.
  Future<RemoteSessionMeta?> fetchSessionMeta(String sessionId);
}

/// [SyncErrorCode.notAuthenticated]: nobody is signed in on this device;
/// [SyncErrorCode.unauthorized]: the server refused the session we do have
/// (401). The UI maps either to copy via `AppLocalizations.syncError`
/// (E7.3); `data/` never carries prose.
enum SyncErrorCode { notAuthenticated, unauthorized }

/// Thrown by a [SyncApi] implementation when a request failed because the
/// user's session is invalid/expired (HTTP 401) — distinct from every other
/// failure. [SyncService] treats this specially: it pauses the *entire*
/// worker (no backoff bump on the entry that hit it, since the problem isn't
/// that entry) until a fresh sign-in calls `SyncService.resumeAfterAuth()`.
class SyncAuthException implements Exception {
  const SyncAuthException(this.code, [this.detail]);

  final SyncErrorCode code;

  /// Server-side text (Supabase `AuthException.message`) for logs only —
  /// never shown to the user.
  final String? detail;

  @override
  String toString() => 'SyncAuthException(${code.name}${detail == null ? '' : ': $detail'})';
}

/// Sollevata da `SyncService._pushMeta` quando `update_session_meta` ha
/// riferito `0` righe **e** la lettura di controllo
/// ([SyncApi.fetchSessionMeta]) ha trovato la riga remota con un
/// `client_updated_at` nullo: uno stato che la colonna (`not null`, scritta
/// solo dalle RPC) non dovrebbe permettere, e che rende la LWW del server
/// insoddisfacibile — nessuna scrittura potrà mai più passare.
///
/// Non è un problema di autenticazione né un guasto di trasporto: l'entry
/// consuma il backoff normale e finisce parcheggiata da `_deadLetter` con il
/// suo `last_error`, invece di sparire in silenzio.
///
/// Il rifiuto ordinario — quello con un `client_updated_at` remoto valido —
/// non passa di qui: è la modifica più recente di un altro dispositivo (le
/// nostre non possono essere rifiutate, vedi `SyncService._stampAfter`),
/// vince lei, e la riga locale si allinea invece di ritentare (vedi
/// `SyncService._adoptRemoteMeta`).
class SyncMetaStaleException implements Exception {
  const SyncMetaStaleException();

  @override
  String toString() => 'SyncMetaStaleException: update_session_meta ha aggiornato 0 righe';
}

/// I soli metadati della propria sessione remota che
/// [SyncApi.fetchSessionMeta] rilegge: quelli che `update_session_meta`
/// scrive e su cui la LWW decide. Niente metriche, niente traccia — la
/// lettura serve a risolvere un conflitto, non a ripopolare lo storico
/// (quello è `fetchOwnSessions`).
class RemoteSessionMeta {
  const RemoteSessionMeta({
    required this.id,
    required this.notes,
    required this.feeling,
    required this.visibility,
    required this.spotId,
    required this.conditions,
    required this.clientUpdatedAt,
  });

  factory RemoteSessionMeta.fromJson(Map<String, dynamic> row) => RemoteSessionMeta(
    id: row['id'] as String,
    notes: row['notes'] as String?,
    feeling: (row['feeling'] as num?)?.toInt(),
    visibility: row['visibility'] as String,
    spotId: row['spot_id'] as String?,
    conditions: (row['conditions'] as Map?)?.cast<String, dynamic>(),
    clientUpdatedAt: row['client_updated_at'] == null
        ? null
        : DateTime.parse(row['client_updated_at'] as String).toUtc(),
  );

  final String id;
  final String? notes;
  final int? feeling;
  final String visibility;
  final String? spotId;
  final Map<String, dynamic>? conditions;

  /// `null` solo su una riga anomala (la colonna è scritta da
  /// `publish_session` e da `update_session_meta`): con `null` la LWW della
  /// RPC non è mai soddisfatta, quindi nessuna scrittura può più passare.
  final DateTime? clientUpdatedAt;
}

/// Errore che nessun retry potrà mai risolvere (CHECK violato, RLS, id già
/// preso da un altro utente, payload rifiutato dal server): `SyncService`
/// porta l'entry in dead-letter subito, senza consumare i tentativi.
class SyncPermanentException implements Exception {
  const SyncPermanentException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'SyncPermanentException($code): $message';
}

/// Fields of `public.sessions` (T3) an outbox `publish_session` entry
/// upserts. `sport`/`visibility` are the server's own text values
/// (`'kite'|'wing'`, `'private'|'followers'|'public'`), not Dart enums —
/// [SyncService] is the one place that maps the local `Sport`/`SessionRow`
/// shapes into this wire format.
class RemoteSession {
  const RemoteSession({
    required this.id,
    required this.userId,
    required this.sport,
    required this.spotId,
    required this.startedAt,
    required this.durationS,
    required this.visibility,
    required this.notes,
    required this.feeling,
    required this.conditions,
    required this.publishedAt,
    required this.clientUpdatedAt,
  });

  final String id;
  final String userId;
  final String sport;
  final String? spotId;
  final DateTime startedAt;
  final int durationS;
  final String visibility;
  final String? notes;
  final int? feeling;

  /// Condizioni meteo osservate all'ingest (`sessions.conditions` jsonb).
  /// `null` finché E1.10 non le popola — mai un oggetto vuoto inventato.
  final Map<String, dynamic>? conditions;

  final DateTime publishedAt;
  final DateTime clientUpdatedAt;

  /// Every `DateTime` goes over the wire as `.toUtc().toIso8601String()` —
  /// never a raw `DateTime` (T2's drift quirk: rows come back local-flagged,
  /// not UTC-flagged, even though the underlying instant is correct —
  /// `.toUtc()` normalizes that before serialization regardless of which
  /// flag the source `DateTime` happened to carry).
  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'sport': sport,
    'spot_id': spotId,
    'started_at': startedAt.toUtc().toIso8601String(),
    'duration_s': durationS,
    'visibility': visibility,
    'notes': notes,
    'feeling': feeling,
    'conditions': conditions,
    'published_at': publishedAt.toUtc().toIso8601String(),
    'client_updated_at': clientUpdatedAt.toUtc().toIso8601String(),
  };
}

/// Fields of `public.session_metrics` (T3). [metrics] carries the full
/// versioned payload (`{'v': metricsVersion, ...SessionMetrics.toJson()}` —
/// T3's own "nota vincolante": the jsonb blob must self-describe its schema
/// version even though the denormalized columns below exist for feed/
/// leaderboard queries that never open it). [trackRef] is always non-null
/// here — [SyncService] only builds a [RemoteMetrics] after
/// [SyncApi.uploadTrack] has already succeeded (fixed step order).
class RemoteMetrics {
  const RemoteMetrics({
    required this.sessionId,
    required this.metricsVersion,
    required this.distanceM,
    required this.maxSpeedKn,
    required this.avgSpeedKn,
    required this.jumpCount,
    required this.maxJumpM,
    required this.totalAirtimeS,
    required this.foilTimeS,
    required this.metrics,
    required this.trackRef,
    required this.trackVersion,
  });

  final String sessionId;
  final int metricsVersion;
  final double distanceM;
  final double maxSpeedKn;
  final double avgSpeedKn;
  final int jumpCount;
  final double? maxJumpM;
  final double totalAirtimeS;

  /// `null` for a sport with no foil sensor data (kite) — a genuine absence,
  /// never a fabricated `0` (data-honesty rule).
  final double? foilTimeS;
  final Map<String, dynamic> metrics;
  final String trackRef;
  final int trackVersion;

  Map<String, dynamic> toJson() => {
    'session_id': sessionId,
    'metrics_version': metricsVersion,
    'distance_m': distanceM,
    'max_speed_kn': maxSpeedKn,
    'avg_speed_kn': avgSpeedKn,
    'jump_count': jumpCount,
    'max_jump_m': maxJumpM,
    'total_airtime_s': totalAirtimeS,
    'foil_time_s': foilTimeS,
    'metrics': metrics,
    'track_ref': trackRef,
    'track_version': trackVersion,
  };
}

/// Fields of `public.gear` (T3) — `id`/`kind`/`name`/`sizeLabel` are the
/// local `GearItems` row verbatim; `userId` isn't stored locally (the local
/// DB is single-user) so [SyncService] supplies the signed-in user's id at
/// sync time.
class RemoteGear {
  const RemoteGear({
    required this.id,
    required this.userId,
    required this.kind,
    required this.name,
    required this.sizeLabel,
  });

  final String id;
  final String userId;
  final String kind;
  final String name;
  final String sizeLabel;

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'kind': kind,
    'name': name,
    'size_label': sizeLabel,
  };
}

/// Una riga di `get_own_sessions`: la sessione, il suo blob metriche
/// versionato, il riferimento alla traccia e gli id del gear collegato.
class RemoteOwnSession {
  const RemoteOwnSession({
    required this.id,
    required this.sport,
    required this.spotId,
    required this.spotName,
    required this.startedAt,
    required this.durationS,
    required this.visibility,
    required this.notes,
    required this.feeling,
    required this.conditions,
    required this.publishedAt,
    required this.clientUpdatedAt,
    required this.metrics,
    required this.metricsVersion,
    required this.trackRef,
    required this.trackVersion,
    required this.gearIds,
  });

  factory RemoteOwnSession.fromJson(Map<String, dynamic> row) => RemoteOwnSession(
    id: row['id'] as String,
    sport: row['sport'] as String,
    spotId: row['spot_id'] as String?,
    spotName: row['spot_name'] as String?,
    startedAt: DateTime.parse(row['started_at'] as String).toUtc(),
    durationS: (row['duration_s'] as num).toInt(),
    visibility: row['visibility'] as String,
    notes: row['notes'] as String?,
    feeling: (row['feeling'] as num?)?.toInt(),
    conditions: (row['conditions'] as Map?)?.cast<String, dynamic>(),
    publishedAt: row['published_at'] == null
        ? null
        : DateTime.parse(row['published_at'] as String).toUtc(),
    clientUpdatedAt: row['client_updated_at'] == null
        ? null
        : DateTime.parse(row['client_updated_at'] as String).toUtc(),
    metrics: (row['metrics'] as Map?)?.cast<String, dynamic>(),
    metricsVersion: (row['metrics_version'] as num?)?.toInt() ?? 1,
    trackRef: row['track_ref'] as String?,
    trackVersion: (row['track_version'] as num?)?.toInt() ?? 1,
    gearIds: (row['gear_ids'] as List<dynamic>?)?.cast<String>() ?? const [],
  );

  final String id;
  final String sport;
  final String? spotId;

  /// Il nome dello spot, dal join su `public.spots` dentro la RPC. Senza
  /// questo il ripristino era a metà: `spot_id` da solo non è mostrabile e
  /// Home/Storico avrebbero scritto "—" / "Unnamed spot" per ogni sessione
  /// recuperata, pur avendo lo spot noto sul server (`spotName` è una
  /// colonna denormalizzata di `Sessions`, riempita finora solo
  /// dall'ingest dal watch).
  final String? spotName;
  final DateTime startedAt;
  final int durationS;
  final String visibility;
  final String? notes;
  final int? feeling;
  final Map<String, dynamic>? conditions;
  final DateTime? publishedAt;
  final DateTime? clientUpdatedAt;

  /// `null` se `session_metrics` non ha (ancora) una riga per la sessione —
  /// una pubblicazione interrotta prima della RPC atomica di `publish_session`.
  /// La sessione viene saltata invece di essere inserita con metriche finte.
  final Map<String, dynamic>? metrics;
  final int metricsVersion;
  final String? trackRef;
  final int trackVersion;
  final List<String> gearIds;
}
