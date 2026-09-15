/// Outbox → Supabase sync worker (T9). Plain Dart, no Riverpod/Flutter
/// dependency — `data/remote/supabase_providers.dart` is the one place that
/// wires a live instance to a real [SyncApi]; tests construct this directly
/// with a `FakeSyncApi`.
///
/// **Test seam**: no real `Timer`/`Future.delayed` anywhere in this class —
/// `now` is an injectable clock (defaults to [DateTime.now]) and the worker
/// itself is driven by explicitly calling [drainOnce] rather than a
/// self-scheduling loop. Production code drives it from fuori (app start e
/// `AppLifecycleState.resumed` via `main.dart`, ogni enqueue via [autoDrain],
/// i retry a tempo via `SyncScheduler`); tests construct the service with
/// `autoDrain: false` so [publishSession]/[updateMeta] never race a
/// background drain, then call [drainOnce] themselves and `await` it —
/// fully deterministic, no polling/sleeping required.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/kite_log.dart';
import '../../dev/dev_seed.dart' show kDevSeedIdPrefix;
import '../../domain/session_metrics.dart';
import '../../domain/sport.dart';
import '../../metrics/thresholds.dart';
import '../db.dart';
import '../session_dao.dart';
import 'outbox_dao.dart';
import 'publish_limits.dart';
import 'sync_api.dart';

const String _kKindPublishSession = 'publish_session';
const String _kKindUpdateSessionMeta = 'update_session_meta';

/// Cancellazione remota di una sessione, accodata da [SyncService.unpublishSession]
/// (A22): la riga locale è già tornata privata e mai pubblicata, questa entry
/// porta via la copia sul server (riga `sessions` + oggetto della traccia).
const String _kKindDeleteSessionRemote = 'delete_session_remote';

/// Sostituzione dei link `session_gear` di una sessione pubblicata, accodata
/// **solo** da un salvataggio del diario che passa una lista di gear
/// (review E4.5 round 1, rilievo 1).
///
/// Perché un kind a sé e non un pezzo di `update_session_meta`: quest'ultimo
/// lo accoda anche [saveEnrichment] (spot risolto e snapshot condizioni,
/// nessuna azione dell'utente). Con il replace dentro `_pushMeta` bastava un
/// `fetchOwnGear` fallito — caso esplicitamente ammesso da [pullOwnSessions],
/// che allora lascia "uno storico senza attrezzatura collegata" — perché il
/// primo arricchimento di una sessione ripescata mandasse un replace vuoto e
/// cancellasse in silenzio i link remoti. Separandoli, i link partono solo
/// quando l'utente ha davvero scelto il gear in Session Detail.
@visibleForTesting
const String kKindUpdateSessionGear = 'update_session_gear';

/// Cancellazione di un gear dal quiver, propagata al server (review E4.4,
/// rilievo 1). Visibile ai test: il pull deve poter riconoscere le
/// cancellazioni ancora in coda.
@visibleForTesting
const String kKindDeleteGear = 'delete_gear';

/// I `kind` che [SyncService._deadLetter] **non** butta via a tentativi
/// esauriti: restano in coda con il loro `last_error` e riprovano una volta
/// al giorno ([kRemoteDeleteParkDelay]). Il valore è la conseguenza da
/// scrivere nel log, cioè che cosa resta storto finché non passano.
///
/// Il criterio è lo stesso per tutti e tre: sono richieste **idempotenti**
/// (una DELETE per id, o un upsert dello stato locale corrente) il cui
/// payload nessuno schema può rendere definitivamente invalido, quindi le
/// condizioni che le fanno fallire a lungo sono deriva di schema o di
/// permessi (`42501`, `42703`, `PGRST204`) — cose che un nuovo login o un
/// aggiornamento server risolvono in ore o giorni. Rimuovere l'entry qui
/// butterebbe via l'intento dell'utente, non solo il tentativo.
///
/// `update_session_meta` è entrato in questa lista alla review E8.1 round 2
/// (rilievo 4): prima l'entry veniva rimossa e — a differenza di
/// `publish_session` — non marcava nulla sulla riga, quindi il `last_error`
/// spariva con lei e la modifica di note/feeling/visibilità restava diversa
/// da quella sul server senza che nessuno potesse più dirlo. Marcare la riga
/// `failed` non è l'alternativa: quella sessione **è** pubblicata davvero, e
/// Session Detail mostrerebbe "pubblicazione non riuscita" con l'azione
/// distruttiva RIPORTA A LOCALE — una bugia sullo stato della sessione. La
/// superficie utente dedicata ("questa modifica non è ancora arrivata")
/// resta il debito già a piano come **E4.18**, per tutti e tre i kind.
const Map<String, String> _parkedKindConsequence = <String, String>{
  kKindDeleteGear: 'il gear resta fuori dal quiver',
  _kKindDeleteSessionRemote:
      'la sessione resta privata in locale ma pubblicata sul server',
  _kKindUpdateSessionMeta:
      'i metadati locali restano diversi da quelli sul server',
};

/// Che cosa sta provando a fare ogni `kind`, in chiaro (E4.18). Il `kind`
/// grezzo è un identificatore di protocollo (`update_session_meta`), non una
/// frase: la superficie di sync mostra questa. Un kind sconosciuto —
/// migration andata storta, riga scritta a mano — resta sé stesso invece di
/// diventare una descrizione inventata.
const Map<String, String> _kindLabel = <String, String>{
  _kKindPublishSession: 'Pubblicazione di una sessione',
  _kKindUpdateSessionMeta: 'Modifica di una sessione pubblicata',
  kKindUpdateSessionGear: 'Attrezzatura di una sessione pubblicata',
  kKindDeleteGear: 'Rimozione di un gear dal quiver',
  _kKindDeleteSessionRemote: 'Rimozione di una sessione dalla community',
};

// ---------------------------------------------------------------------------
// Attese e limiti del worker (review E4.4 round 3, osservazione 5). Stanno
// tutte qui invece che inline nei rami che le usano: erano tre valori sparsi
// (un'ora per il mismatch di proprietario dentro `_processEntry`, il tetto del
// backoff dentro `_scheduleRetry`, il parcheggio della delete_gear accanto a
// `_deadLetter`) e leggerli insieme è l'unico modo di vedere se sono coerenti.
// ---------------------------------------------------------------------------

/// Oltre questo numero di fallimenti transitori l'entry va in dead-letter
/// (A44): otto tentativi con questo backoff coprono un quarto d'ora di rete
/// assente, ben oltre un buco di copertura; se dopo di quelli non è ancora
/// passata, non è un problema di rete e la UI deve poterlo dire.
const int kMaxSyncAttempts = 8;

/// Tetto del backoff esponenziale fra due tentativi (`5 · 2^n` secondi con
/// ±20% di jitter): oltre i cinque minuti il ritardo percepito supererebbe il
/// tempo che l'utente resta in app senza che questo aggiunga tolleranza utile.
const Duration kSyncMaxBackoff = Duration(seconds: 300);

/// Attesa di un'entry accodata da un altro account (N142). Non è un
/// fallimento: si sblocca da sola al ritorno di quell'utente
/// (`resumeAfterAuth` → `markDueNow`), quindi il timer è solo la rete di
/// sicurezza per il caso in cui quel sign-in non arrivi mai.
const Duration kSyncOwnerMismatchDelay = Duration(hours: 1);

/// Attesa di una cancellazione remota (`delete_gear`,
/// `delete_session_remote`) che ha esaurito i tentativi o ha preso un errore
/// permanente: non muore, resta in coda e riprova una volta al giorno (vedi
/// [SyncService._deadLetter]). È lunga di proposito — le condizioni che
/// possono renderla permanente sono deriva di schema o di permessi, che si
/// risolvono in ore o giorni, non in minuti.
///
/// Costo dichiarato: finché una di queste entry è parcheggiata l'outbox non è
/// mai vuoto, quindi `OutboxDao.nextDueAt` non torna mai `null` e il
/// `SyncScheduler` resta armato su un timer di 24 h mentre l'app è in
/// foreground. Un tick al giorno, non uno spin: `_armNext` esce subito su
/// `draining`/`authPaused` e il timer viene ricreato solo dopo un drain.
const Duration kRemoteDeleteParkDelay = Duration(hours: 24);

/// Quante compressioni ha eseguito *questo* isolate. L'isolate effimero di
/// `Isolate.run` riceve una copia propria delle variabili di libreria, così
/// la copia dell'isolate UI resta a zero finché il gzip è davvero fuori:
/// è l'unica differenza osservabile fra i due percorsi, ed è ciò che il
/// test di A93 verifica (un gzip rientrato in linea la porterebbe > 0).
int gzipOnThisIsolate = 0;

/// Compressione della traccia. Sta fuori dalla classe perché gira dentro
/// `Isolate.run` (A93) e la closure non deve catturare `this`: drift e
/// `SyncApi` non sono sendable.
List<int> gzipTrackJson(String trackJson) {
  gzipOnThisIsolate++;
  return gzip.encode(utf8.encode(trackJson));
}

/// L'entry è stata accodata da un utente diverso da quello ora loggato:
/// resta in coda (nessun tentativo consumato), riprovata fra un'ora o al
/// ritorno di quell'account. Non mette in pausa il worker.
class SyncOwnerMismatchException implements Exception {
  const SyncOwnerMismatchException(this.owner);

  final String owner;

  @override
  String toString() =>
      'SyncOwnerMismatchException: pubblicata con un altro account ($owner)';
}

/// Una operazione ancora in coda, letta per la superficie di sync (E4.18).
/// Niente di calcolato: sono i campi della riga di outbox più le due frasi
/// che il worker già conosce ([_kindLabel], [_parkedKindConsequence]).
class PendingSyncOp {
  const PendingSyncOp({
    required this.id,
    required this.kind,
    required this.refId,
    required this.label,
    required this.consequence,
    required this.attempts,
    required this.lastError,
    required this.nextRetryAt,
  });

  final int id;
  final String kind;
  final String refId;

  /// [kind] in chiaro.
  final String label;

  /// Che cosa resta storto finché questa non passa, `null` per i kind che
  /// non vengono parcheggiati: il loro fallimento definitivo marca la riga
  /// `failed` e finisce fra le [SyncQueueStatus.failedSessions].
  final String? consequence;

  final int attempts;

  /// Errore dell'ultimo tentativo, verbatim. `null` = mai tentata, che non è
  /// un fallimento e non va mostrato come tale.
  final String? lastError;

  /// Prossimo tentativo automatico. `null` = esigibile adesso.
  final DateTime? nextRetryAt;
}

/// Sessione la cui pubblicazione è finita in dead-letter (A44): non è più in
/// coda, è ferma sulla riga locale finché qualcuno non riprova.
class FailedPublish {
  const FailedPublish({
    required this.sessionId,
    required this.startedAt,
    required this.error,
  });

  final String sessionId;
  final DateTime startedAt;

  /// `sessions.sync_error` verbatim, `null` se la riga non lo porta.
  final String? error;
}

/// Tutto ciò che non è ancora arrivato al server, in un colpo solo (E4.18).
class SyncQueueStatus {
  const SyncQueueStatus({required this.pending, required this.failedSessions});

  static const SyncQueueStatus empty = SyncQueueStatus(
    pending: <PendingSyncOp>[],
    failedSessions: <FailedPublish>[],
  );

  final List<PendingSyncOp> pending;
  final List<FailedPublish> failedSessions;

  bool get isEmpty => pending.isEmpty && failedSessions.isEmpty;

  int get total => pending.length + failedSessions.length;
}

/// Esito di [SyncService.retryQueuedNow] (fix round 1, rilievo 2).
///
/// `drainOnce` esce senza segnale quando il worker è in pausa per un 401 o
/// quando un drain è già in volo: senza questo esito la sola azione della
/// superficie di sync poteva essere un no-op muto — il bottone passava a
/// "Riprovo…" e tornava com'era, proprio nel caso (sessione scaduta) che
/// produce la maggior parte delle entry ferme.
enum SyncRetryOutcome {
  /// Il giro di drain è partito ed è finito. Che poi le singole entry siano
  /// passate o no si legge dalla coda stessa, che la sheet rilegge da sola.
  drained,

  /// Nessun tentativo: il worker è in pausa dopo un 401 e lo sblocca solo un
  /// nuovo sign-in ([SyncService.resumeAfterAuth]). Vale anche quando la
  /// pausa scatta *durante* il giro: le entry rimaste non sono state provate.
  authPaused,

  /// Nessun tentativo da parte di questa chiamata: un drain era già in corso
  /// e [SyncService.drainOnce] è rientrante-guardato.
  busy,
}

class SyncService {
  SyncService({
    required this.db,
    required this.api,
    DateTime Function()? now,
    String? Function()? currentUserId,
    math.Random? random,
    this.autoDrain = true,
  }) : _outboxDao = OutboxDao(db),
       _now = now ?? DateTime.now,
       _currentUserId = currentUserId ?? (() => null),
       _random = random ?? math.Random();

  final KiteDb db;
  final SyncApi api;
  final OutboxDao _outboxDao;
  final DateTime Function() _now;

  /// Timestamp da scrivere in `sessions.clientUpdatedAt` per una riga che
  /// portava già [previous]: **mai** minore o uguale a quello, anche se
  /// l'orologio del telefono nel frattempo è tornato indietro (fuso
  /// cambiato a mano, NTP che corregge una deriva, ripristino da backup).
  ///
  /// È metà dell'invariante su cui `_pushMeta` risolve un rifiuto della LWW
  /// senza consultare l'orologio locale (review E8.1 round 2, rilievo 2).
  /// L'altra metà è server-side: `publish_session` e le due firme di
  /// `update_session_meta` memorizzano `least(valore, now() + 5 min)`, cioè
  /// un valore sempre **minore o uguale** a quello spedito. Messe insieme:
  ///
  /// - il valore memorizzato dal server è `<=` dell'ultimo che questo
  ///   dispositivo ha spedito (clamp) e `<=` di `now() + 5 min` (clamp);
  /// - il prossimo che spedisce è `>` dell'ultimo spedito (questo metodo:
  ///   la riga locale conserva il valore *spedito*, non quello clampato);
  ///
  /// quindi la LWW del server (`client_updated_at <= least(inviato,
  /// now() + 5 min)`) è sempre soddisfatta per le nostre stesse scritture.
  /// Un rifiuto vuol dire allora una cosa sola: **un altro dispositivo ha
  /// scritto dopo di noi**. Nessun confronto passato/futuro, nessun ribump,
  /// nessuna finestra in cui l'edit altrui venga scambiato per un artefatto
  /// del clamp e sovrascritto.
  ///
  /// Il passo è di un secondo perché la colonna drift è un epoch in secondi:
  /// sotto quella soglia il round-trip non distinguerebbe i due valori.
  DateTime _stampAfter(DateTime? previous) {
    final DateTime now = _now();
    if (previous == null) return now;
    final DateTime floor = previous.add(const Duration(seconds: 1));
    return now.isAfter(floor) ? now : floor;
  }

  /// Signed-in Supabase user id, or `null` when signed out/offline. Read
  /// live at drain time (not cached at construction) — the same
  /// [SyncService] instance lives across sign-in/sign-out transitions.
  final String? Function() _currentUserId;
  final math.Random _random;

  /// When `true` (production default), [publishSession]/[updateMeta] kick
  /// [drainOnce] themselves after enqueueing (fire-and-forget — callers get
  /// control back as soon as the *local* write+enqueue lands, per the
  /// offline-first outbox pattern; the network sync happens in the
  /// background). Tests set this `false` and call [drainOnce] explicitly.
  final bool autoDrain;

  bool _authPaused = false;
  bool _draining = false;

  /// Id dell'entry che [_processEntry] sta spingendo adesso, `null` fuori da
  /// un push. Serve alla deduplica di [updateMeta]: quell'entry ha già letto
  /// la riga e sta per essere rimossa, quindi non può farsi carico di una
  /// modifica arrivata nel frattempo.
  int? _inFlightEntryId;

  /// `true` mentre un [pullOwnSessions] è in corso: il ripristino post-
  /// reinstall è idempotente ma costoso (una RPC per pagina più un download
  /// per traccia), e il listener auth può innescarlo due volte di fila
  /// (`initialSession` seguito da `tokenRefreshed`).
  bool _pulling = false;

  /// Gear la cui DELETE remota è andata a buon fine **mentre un
  /// [pullOwnSessions] era in corso** (review E4.4 round 3, osservazione 2).
  ///
  /// Gli snapshot dell'outbox presi prima e dopo `fetchOwnGear` chiudono i
  /// casi in cui l'intento di cancellazione esiste prima o dopo la fetch, ma
  /// non quello in cui l'intero ciclo enqueue → drain → remove sta *dentro*
  /// la finestra della fetch: lì nessuno dei due snapshot vede il refId, e la
  /// lista — catturata dal server prima della DELETE — fa rientrare il gear.
  /// Questo set è il terzo termine dell'unione: registra la cancellazione
  /// nell'istante in cui il server la conferma, cioè esattamente quando la
  /// lista in volo diventa stale.
  ///
  /// Vive solo per la durata di un pull (svuotato all'inizio e nel `finally`),
  /// quindi non cresce e non sopravvive al processo. Regge perché drain e pull
  /// girano sulla stessa istanza di [SyncService]: una cancellazione fatta da
  /// un altro dispositivo resta il caso che solo un confronto per
  /// `updated_at`/tombstone lato server potrebbe coprire — ma quella non è
  /// mai nella lista, perché la riga remota è già sparita.
  final Set<String> _gearDeletedDuringPull = <String>{};

  /// Come [_gearDeletedDuringPull], per le sessioni: gli id la cui
  /// `delete_session_remote` è passata *mentre* una pagina di
  /// `fetchOwnSessions` era in volo (review finale, finding 2). La pagina
  /// già catturata li contiene ancora e nessuno dei due snapshot
  /// dell'outbox li vede — l'entry non esisteva più al secondo, e il ciclo
  /// enqueue → drain → remove può essersi chiuso tutto dentro la finestra.
  final Set<String> _sessionsDeletedDuringPull = <String>{};

  /// `true` quando l'ultimo tentativo di scaricare il catalogo gear è fallito
  /// e nessuno è riuscito da allora (review E4.5 round 1, rilievo 1).
  ///
  /// [pullOwnSessions] tratta `fetchOwnGear` come risorsa secondaria e
  /// prosegue: il prezzo dichiarato è "uno storico senza attrezzatura
  /// collegata". Finché quello stato dura, l'assenza di link locali non è un
  /// fatto ma un buco, e [_pushSessionGear] non deve trasformarlo in una
  /// cancellazione remota. Solo in memoria: al riavvio riparte da `false`,
  /// ma allora il pull successivo o riesce (e la verità c'è) o rimette il
  /// flag prima di qualsiasi drain scatenato dallo stesso evento auth.
  bool _gearCatalogStale = false;

  /// Invocata alla fine di ogni [drainOnce] (anche senza entry): il
  /// `SyncScheduler` la usa per riarmare il timer sul prossimo retry (N144).
  void Function()? onDrainFinished;

  /// Entry parcheggiate perché accodate da un altro account (N142), con il
  /// proprietario che le sbloccherà: id entry → user id. Il parcheggio
  /// durevole è il `nextRetryAt` a +1 h scritto sulla riga; questa mappa
  /// serve solo a rendere l'entry di nuovo esigibile *subito* se quell'
  /// account rientra prima. Vive in memoria: dopo un riavvio resta la sola
  /// attesa di un'ora. Un id rimasto qui per un'entry nel frattempo
  /// cancellata (`discardFailed`) sblocca un update a vuoto, mai una riga
  /// altrui.
  final Map<int, String> _parkedForOwner = {};

  /// Set by [_kick] when an enqueue happens *while [drainOnce] is already
  /// running* (fix round 1, Finding 2) — [drainOnce] checks this after each
  /// pass and loops again instead of losing the kick, so an entry queued
  /// mid-drain (e.g. from inside a [SyncApi] call, or a second screen
  /// publishing while the first is still uploading) is drained in the same
  /// [drainOnce] call rather than sitting at "In coda…" until the next
  /// external trigger.
  bool _kickPending = false;

  /// `true` once a [SyncAuthException] has paused the worker — [drainOnce]
  /// is a no-op while this holds. Exposed for tests/UI to observe.
  bool get authPaused => _authPaused;

  /// `true` mentre un [drainOnce] è in corso. Lo `SyncScheduler` lo legge
  /// per non riarmare un timer sopra un drain in volo (un riarmo lì
  /// cadrebbe a delay zero: l'entry in upload è ancora in outbox e già
  /// esigibile).
  bool get draining => _draining;

  /// Call after a fresh sign-in so a previously auth-paused worker resumes.
  /// Does not itself drain — callers still decide when (main.dart kicks on
  /// resume/start, or just let the next enqueue do it).
  void resumeAfterAuth() {
    _authPaused = false;
  }

  /// Ripopola il DB locale dalle sessioni già pubblicate sul server
  /// (N141 — reinstall o nuovo iPhone senza ripristino da backup: il watch
  /// cancella il payload dopo l'ack, `TransferOutbox.swift`, quindi il
  /// server è l'unica copia rimasta). Restituisce quante sessioni ha
  /// inserito.
  ///
  /// Regole: mai sovrascrivere una riga locale (le annotazioni locali
  /// vincono sempre — stessa first-write-wins di `insertFullSession`); una
  /// sessione senza blob metriche, o con un blob che il parser versionato
  /// rifiuta, viene saltata e loggata invece di essere inserita con numeri
  /// inventati; una traccia non scaricabile non impedisce il recupero della
  /// sessione (traccia vuota = "nessun tracciato", non un tracciato finto)
  /// ma lascia la riga marcata [kTrackPendingVersion], così che il pull
  /// successivo riprovi il download invece di darla per persa.
  Future<int> pullOwnSessions() async {
    final String? userId = _currentUserId();
    if (userId == null || _authPaused || _pulling) return 0;
    _pulling = true;
    _gearDeletedDuringPull.clear();
    _sessionsDeletedDuringPull.clear();
    var inserted = 0;
    try {
      // Il catalogo gear è una risorsa *secondaria* del ripristino: se la
      // select fallisce (rete lenta al primo avvio dopo il reinstall, che è
      // esattamente lo scenario di N141) il pull deve comunque proseguire —
      // `linkPulledGear` salta i gear id sconosciuti, quindi il peggio è uno
      // storico senza attrezzatura collegata invece di nessuno storico.
      // Un 401 però non riguarda il gear ma tutta la sessione: quello risale.
      try {
        // Un gear con una `delete_gear` ancora in coda è già stato tolto
        // dal quiver in locale: reinserirlo qui lo farebbe riapparire ogni
        // volta che il pull vince la corsa contro il drain (l'evento auth
        // lancia entrambi `unawaited`). Review E4.4, rilievo 1.
        //
        // Lo snapshot va preso **prima e dopo** la fetch, e usato in unione
        // (review E4.4 round 2, rilievo 1). Un solo snapshot lascia una
        // finestra stretta ma reale:
        //  - solo dopo → il drain completa la delete e rimuove l'entry
        //    mentre la fetch è in volo: `pendingDeletes` è vuoto ma la lista
        //    scaricata è stale e contiene ancora il gear, che rientra;
        //  - solo prima → una `deleteGear` accodata *durante* la fetch non
        //    sarebbe filtrata, e la lista (legittimamente) contiene il gear.
        // L'unione copre entrambe: basta che l'intento di cancellazione sia
        // esistito in un qualsiasi istante della fetch perché il gear non
        // rientri. Il costo è una SELECT in più sull'outbox per pull.
        //
        // Terzo termine, [_gearDeletedDuringPull] (round 3, osservazione 2):
        // il ciclo enqueue → drain → remove interamente *dentro* la finestra
        // della fetch non è in nessuno dei due snapshot — l'entry non esiste
        // ancora quando prendo il primo e non esiste più quando prendo il
        // secondo — ma la DELETE remota è passata, quindi la lista in volo è
        // stale e senza questo terzo insieme il gear rientrerebbe.
        final Set<String> pendingDeletes = await _outboxDao.refIdsOfKind(kKindDeleteGear);
        final List<RemoteGear> remoteGear = await api.fetchOwnGear();
        pendingDeletes.addAll(await _outboxDao.refIdsOfKind(kKindDeleteGear));
        pendingDeletes.addAll(_gearDeletedDuringPull);
        await db.sessionDao.upsertPulledGear([
          for (final RemoteGear g in remoteGear)
            if (!pendingDeletes.contains(g.id)) g,
        ]);
        _gearCatalogStale = false;
      } on SyncAuthException {
        rethrow;
      } catch (e, st) {
        // Da qui in poi "questa sessione non ha gear collegato" in locale non
        // è più un'informazione affidabile: vedi [_gearCatalogStale].
        _gearCatalogStale = true;
        KiteLog.w(
          'sync',
          'pull: catalogo gear non scaricato, proseguo con le sessioni',
          error: e,
          stackTrace: st,
        );
      }

      // Stesso filtro a tre termini del gear, e per lo stesso motivo
      // (review finale, finding 2): una sessione con una
      // `delete_session_remote` ancora in coda è già sparita dalla History —
      // `deleteSessionAction` cancella la riga locale subito dopo
      // [unpublishSession] e lascia l'intento solo in outbox. Reinserirla
      // qui la fa ricomparire ogni volta che il pull vince la corsa contro
      // il drain (`syncResumeProvider` lancia entrambi `unawaited` sullo
      // stesso evento auth), e per di più marcata `synced`/`publishedAt`
      // quando la delete poi passa davvero: la stessa divergenza permanente
      // che [_demoteToLocal] è stato scritto per evitare.
      //
      // Lo snapshot va preso prima e dopo ogni fetch, in unione, con
      // [_sessionsDeletedDuringPull] come terzo termine — vedi la stessa
      // dimostrazione sopra per il gear.
      final Set<String> pendingSessionDeletes = await _outboxDao.refIdsOfKind(
        _kKindDeleteSessionRemote,
      );
      DateTime? beforeStartedAt;
      String? beforeId;
      while (true) {
        final List<RemoteOwnSession> rows = await api.fetchOwnSessions(
          beforeStartedAt: beforeStartedAt,
          beforeId: beforeId,
          limit: kPullPageSize,
        );
        if (rows.isEmpty) break;
        pendingSessionDeletes
          ..addAll(await _outboxDao.refIdsOfKind(_kKindDeleteSessionRemote))
          ..addAll(_sessionsDeletedDuringPull);
        for (final RemoteOwnSession row in rows) {
          // Lo snapshot per pagina non basta: il ciclo qui sotto scarica una
          // traccia per riga, quindi dura secondi (o minuti su una pagina
          // piena) e la cancellazione può arrivare *nel mezzo*, dopo che
          // `pendingSessionDeletes` è stato calcolato e prima che il ciclo
          // raggiunga la riga cancellata — l'entry nasce e muore in quella
          // finestra, quindi nessuno snapshot la vede (review finale round 2,
          // rilievo 1). [_sessionsDeletedDuringPull] invece è vivo: lo si
          // rilegge a ogni riga, non lo si copia.
          if (pendingSessionDeletes.contains(row.id) ||
              _sessionsDeletedDuringPull.contains(row.id)) {
            KiteLog.w(
              'sync',
              'pull: sessione ${row.id} saltata, ha una cancellazione remota '
                  'ancora in coda',
            );
            continue;
          }
          if (await _insertPulled(row, userId)) inserted++;
        }
        beforeStartedAt = rows.last.startedAt;
        beforeId = rows.last.id;
        if (rows.length < kPullPageSize) break;
      }
    } on SyncAuthException catch (e, st) {
      _authPaused = true;
      KiteLog.w('sync', 'pullOwnSessions: sessione non valida', error: e, stackTrace: st);
    } catch (e, st) {
      // Best-effort: un pull fallito non deve impedire l'uso dell'app né
      // bloccare il worker di scrittura; riparte al prossimo sign-in.
      KiteLog.w('sync', 'pullOwnSessions fallito', error: e, stackTrace: st);
    } finally {
      _pulling = false;
      _gearDeletedDuringPull.clear();
      _sessionsDeletedDuringPull.clear();
    }
    return inserted;
  }

  /// `true` se la riga è stata davvero inserita.
  Future<bool> _insertPulled(RemoteOwnSession row, String userId) async {
    final SessionMeta? local = await db.sessionDao.metaById(row.id);
    if (local != null) {
      // La riga c'è già: non si sovrascrive mai (first-write-wins). L'unica
      // eccezione è la traccia che un pull precedente non era riuscito a
      // scaricare — marcata `kTrackPendingVersion`, mai un valore reale.
      await _completePendingTrack(row, local);
      return false;
    }

    final Map<String, dynamic>? blob = row.metrics;
    if (blob == null) {
      KiteLog.w('sync', 'pull: sessione ${row.id} senza session_metrics, saltata');
      return false;
    }
    final Map<String, dynamic> metricsJson = Map<String, dynamic>.of(blob)..remove('v');
    try {
      // Solo validazione: se il blob non è leggibile con la sua versione,
      // meglio nessuna sessione che una con metriche inventate.
      SessionMetrics.fromJson(metricsJson, version: row.metricsVersion);
    } catch (e, st) {
      KiteLog.w('sync', 'pull: metriche illeggibili per ${row.id}', error: e, stackTrace: st);
      return false;
    }

    String trackJson = '[]';
    int trackVersion = row.trackVersion;
    final String? trackRef = row.trackRef;
    if (trackRef != null) {
      final String? pulled = await _downloadTrackJson(trackRef);
      if (pulled == null) {
        // Download fallito: la sessione si recupera comunque (meglio uno
        // storico completo con una traccia in meno che nessuno storico), ma
        // la riga resta marcata così che il pull successivo riprovi. Senza
        // il marcatore la traccia sarebbe persa per sempre: il server era
        // l'unica copia rimasta e nessun altro percorso la riscarica.
        trackVersion = kTrackPendingVersion;
      } else {
        trackJson = pulled;
      }
    }

    await db.sessionDao.insertPulledSession(
      id: row.id,
      sport: Sport.fromName(row.sport),
      startedAt: row.startedAt,
      durationS: row.durationS,
      metricsJson: jsonEncode(metricsJson),
      trackJson: trackJson,
      metricsVersion: row.metricsVersion,
      trackVersion: trackVersion,
      visibility: row.visibility,
      ownerUserId: userId,
      spotId: row.spotId,
      spotName: row.spotName,
      notes: row.notes,
      feeling: row.feeling,
      conditionsJson: row.conditions == null ? null : jsonEncode(row.conditions),
      publishedAt: row.publishedAt,
      clientUpdatedAt: row.clientUpdatedAt,
    );
    await db.sessionDao.linkPulledGear(row.id, row.gearIds);
    return true;
  }

  /// Scarica e scompatta la traccia. `null` = download fallito: chi chiama
  /// marca la riga perché il pull successivo riprovi. Un [SyncAuthException]
  /// invece **risale**: con un token scaduto a metà pagina, inghiottirlo qui
  /// significherebbe proseguire a scaricare con lo stesso token invalido e
  /// inserire tutte le righe restanti con traccia vuota, mentre la pausa del
  /// worker arriverebbe solo dal `fetchOwnSessions` successivo.
  Future<String?> _downloadTrackJson(String trackRef) async {
    try {
      final List<int> gz = await api.downloadTrack(trackRef);
      return await Isolate.run(() => utf8.decode(gzip.decode(gz)));
    } on SyncAuthException {
      rethrow;
    } catch (e, st) {
      KiteLog.w(
        'sync',
        'pull: traccia $trackRef non scaricata, riprovo al prossimo pull',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }

  /// Riprova il download della traccia di una sessione già in locale ma
  /// marcata [kTrackPendingVersion] da un pull precedente.
  Future<void> _completePendingTrack(RemoteOwnSession row, SessionMeta local) async {
    final String? trackRef = row.trackRef;
    if (trackRef == null || local.trackVersion != kTrackPendingVersion) return;
    final String? pulled = await _downloadTrackJson(trackRef);
    if (pulled == null) return;
    await db.sessionDao.completePulledTrack(
      id: row.id,
      trackJson: pulled,
      trackVersion: row.trackVersion,
    );
  }

  /// Istante in cui varrà la pena ridrenare, `null` a coda vuota — il
  /// `SyncScheduler` ci arma sopra il suo timer.
  Future<DateTime?> nextDueAt() => _outboxDao.nextDueAt(_now());

  /// First publish of a session: flips it local `queued`, enqueues a
  /// `publish_session` outbox entry, kicks the worker. Idempotent — even
  /// against two genuinely concurrent calls for the same [id] (fix round 1,
  /// Finding 1: the read-check-write-enqueue sequence used to run
  /// unsynchronized, so two overlapping calls could both pass the "not
  /// already queued" check before either had written — two outbox entries,
  /// and whichever call's write landed last silently won the visibility).
  /// The whole sequence now runs inside a single [KiteDb.transaction]: drift
  /// serializes transactions on the same connection, so a second concurrent
  /// call's transaction body only starts once the first has committed — by
  /// then the row is already `queued`, and the second call's own read
  /// inside its transaction sees that and no-ops. "First call wins" holds
  /// unconditionally, not just for sequential (`await`ed one after another)
  /// callers.
  ///
  /// L'utente loggato al momento dell'accodamento diventa il proprietario
  /// della pubblicazione (`publishedByUserId` + `SyncOutbox.userId`, N142):
  /// se al drain è loggato un altro account l'entry resta in coda invece di
  /// finire sul suo profilo. Chiamarla da sloggati è un errore di
  /// programmazione, non uno stato d'uso — la UI passa sempre dal gate
  /// `ensureSignedIn` (session_detail_screen).
  Future<void> publishSession(String id, String visibility) async {
    // Difesa in profondità (N177): una sessione seed non deve mai raggiungere
    // feed/leaderboard, nemmeno in debug. Errore esplicito, non un no-op.
    if (id.startsWith(kDevSeedIdPrefix)) {
      throw StateError('Sessione seed di sviluppo, non pubblicabile: $id');
    }
    final String? userId = _currentUserId();
    if (userId == null) {
      throw StateError(
        'publishSession richiede un utente autenticato (gate ensureSignedIn)',
      );
    }
    var didEnqueue = false;
    await db.transaction(() async {
      final SessionMeta? row = await db.sessionDao.metaById(id);
      if (row == null) return;
      if (row.syncStatus == 'synced' || row.syncStatus == 'queued') {
        return;
      }

      final DateTime now = _now();
      // Monotono per sessione, non l'orologio nudo: vedi [_stampAfter].
      final DateTime stamp = _stampAfter(row.clientUpdatedAt);
      await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
        SessionsCompanion(
          visibility: Value(visibility),
          clientUpdatedAt: Value(stamp),
          publishedAt: Value(row.publishedAt ?? now),
          publishedByUserId: Value(userId),
          syncStatus: const Value('queued'),
          syncError: const Value(null),
        ),
      );

      // Una `delete_session_remote` ancora in coda per questa sessione —
      // un unpublish la cui delete ha preso un errore transitorio ed è in
      // backoff — porterebbe via, alla scadenza del backoff, proprio la
      // copia che stiamo ripubblicando (review round 1, rilievo 1: FIFO non
      // basta, `dueEntries` salta le entry in backoff e il drain prosegue
      // con le successive). L'intento di rimozione è superato da questa
      // ripubblicazione: via dalla coda. La guardia di [_deleteRemote] è la
      // seconda rete, per le entry accodate prima di questo fix.
      final bool cancelledDelete =
          await _outboxDao.pendingFor(
            kind: _kKindDeleteSessionRemote,
            refId: id,
          ) !=
          null;
      if (cancelledDelete) {
        await _outboxDao.removeByRef(
          kind: _kKindDeleteSessionRemote,
          refId: id,
        );
      }

      // No separate `pendingFor` de-dup check needed anymore — the
      // transaction above already guarantees only the winning call ever
      // observes `syncStatus` outside `queued`/`synced`, so this branch of
      // this transaction can only ever run once per session.
      await _outboxDao.enqueue(
        kind: _kKindPublishSession,
        refId: id,
        now: now,
        userId: userId,
      );
      if (cancelledDelete) {
        await _enqueueMetaResync(id: id, now: now, userId: userId);
      }
      didEnqueue = true;
    });
    if (didEnqueue) _kick();
  }

  /// Riallinea i metadati della copia remota sopravvissuta a un unpublish
  /// annullato da una ripubblicazione.
  ///
  /// Serve perché `publish_session` è insert-or-ignore (`on conflict (id) do
  /// nothing`, `20260905120000_publish_session_rpc.sql`): se la delete non è
  /// passata, la riga sul server è ancora quella di prima e la
  /// ripubblicazione non la tocca. Senza questo push la visibilità scelta
  /// nella ripubblicazione resterebbe solo locale — l'app direbbe "solo
  /// follower" mentre la community continua a vedere la sessione pubblica.
  /// `update_session_meta` è la via di riparazione già usata per spot e
  /// condizioni (vedi [_pushMeta]), con LWW su `client_updated_at`: se invece
  /// la delete era già passata, l'insert fresco porta i valori giusti e
  /// questo push diventa un reinvio identico, innocuo.
  Future<void> _enqueueMetaResync({
    required String id,
    required DateTime now,
    String? userId,
  }) async {
    final SyncOutboxData? pending = await _outboxDao.pendingFor(
      kind: _kKindUpdateSessionMeta,
      refId: id,
    );
    if (pending != null) return; // `_pushMeta` manda comunque lo stato corrente.
    await _outboxDao.enqueue(
      kind: _kKindUpdateSessionMeta,
      refId: id,
      now: now,
      userId: userId,
    );
  }

  /// Dead-letter → coda: azzera l'errore, rimette `queued`, riaccoda una
  /// sola entry (A44). Il proprietario resta quello della prima
  /// pubblicazione: un retry non cambia mai l'account di destinazione.
  Future<void> retryFailed(String id) async {
    final String? userId = _currentUserId();
    if (userId == null) {
      throw StateError('retryFailed richiede un utente autenticato');
    }
    await db.transaction(() async {
      final SessionMeta? row = await db.sessionDao.metaById(id);
      if (row == null || row.syncStatus != 'failed') return;
      final DateTime now = _now();
      final String owner = row.publishedByUserId ?? userId;
      await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
        SessionsCompanion(
          syncStatus: const Value('queued'),
          syncError: const Value(null),
          publishedByUserId: Value(owner),
          clientUpdatedAt: Value(_stampAfter(row.clientUpdatedAt)),
        ),
      );
      await _outboxDao.removeByRef(kind: _kKindPublishSession, refId: id);
      await _outboxDao.enqueue(
        kind: _kKindPublishSession,
        refId: id,
        now: now,
        userId: owner,
      );
    });
    _kick();
  }

  /// Dead-letter → locale: la sessione torna ripubblicabile (anche con
  /// un'altra visibilità). `publishedAt` resta: la riga remota, se esiste,
  /// è insert-or-ignore.
  Future<void> discardFailed(String id) async {
    await db.transaction(() async {
      final SessionMeta? row = await db.sessionDao.metaById(id);
      if (row == null ||
          (row.syncStatus != 'failed' && row.syncStatus != 'synced')) {
        return;
      }
      await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
        const SessionsCompanion(
          syncStatus: Value('local'),
          syncError: Value(null),
        ),
      );
      await _outboxDao.removeByRef(kind: _kKindPublishSession, refId: id);
    });
  }

  /// Che cosa non è ancora arrivato al server, adesso (E4.18): le entry
  /// ancora in coda — comprese quelle *parcheggiate* da [_deadLetter], che
  /// non scadono mai da sole — e le sessioni finite in dead-letter.
  ///
  /// Due letture locali, nessuna rete: è lo stato che il worker ha già
  /// scritto, non una verifica contro il server.
  Future<SyncQueueStatus> queueStatus() async {
    final List<SyncOutboxData> entries = await _outboxDao.allEntries();
    final List<SessionMeta> failed = await db.sessionDao.failedMetas();
    return SyncQueueStatus(
      pending: [
        for (final SyncOutboxData e in entries)
          PendingSyncOp(
            id: e.id,
            kind: e.kind,
            refId: e.refId,
            label: _kindLabel[e.kind] ?? e.kind,
            consequence: _parkedKindConsequence[e.kind],
            attempts: e.attempts,
            lastError: e.lastError,
            nextRetryAt: e.nextRetryAt,
          ),
      ],
      failedSessions: [
        for (final SessionMeta m in failed)
          FailedPublish(
            sessionId: m.id,
            startedAt: m.startedAt,
            error: m.syncError,
          ),
      ],
    );
  }

  /// [queueStatus] che si aggiorna da sé: la superficie di sync deve smettere
  /// di segnalare l'operazione nell'istante in cui il drain la porta a casa,
  /// non alla prossima apertura del Profilo.
  ///
  /// Le due tabelle sono quelle che [queueStatus] legge. `sessions` cambia
  /// spesso (ogni ingest dal watch), ma la rilettura è una `SELECT` locale su
  /// due tabelle piccole e lo stream vive solo mentre la superficie è
  /// montata.
  ///
  /// Perché un `Stream.multi` scritto a mano e non un `async*` con
  /// `await for`: `tableUpdates` parla solo dei cambiamenti *futuri* (serve
  /// quindi un primo tick per lo stato corrente) e la cancellazione di un
  /// generatore sospeso su quello stream non si completa mai — `cancel()`
  /// resta appeso, e con lui ogni test o `autoDispose` che lo attende.
  /// Tenendo noi la sottoscrizione, `onCancel` la chiude davvero.
  Stream<SyncQueueStatus> watchQueueStatus() {
    final Stream<void> ticks = Stream<void>.multi((
      MultiStreamController<void> controller,
    ) {
      controller.add(null);
      final StreamSubscription<Set<TableUpdate>> sub = db
          .tableUpdates(
            TableUpdateQuery.onAllTables([db.syncOutbox, db.sessions]),
          )
          .listen(
            (_) => controller.add(null),
            onError: controller.addError,
            onDone: controller.close,
          );
      controller.onCancel = sub.cancel;
    });
    return ticks.asyncMap((_) => queueStatus());
  }

  /// "Riprova adesso" della superficie di sync (E4.18): toglie l'attesa a
  /// ogni entry ancora in coda e fa un giro di drain.
  ///
  /// Nessun secondo percorso di scrittura — `markDueNow` + [drainOnce] sono
  /// gli stessi due passi con cui [_releaseOwnerParked] sblocca un'entry al
  /// ritorno del suo proprietario. Le sessioni in dead-letter non passano di
  /// qui: la loro entry non esiste più, e rimetterle in coda è [retryFailed],
  /// che esige un utente autenticato.
  ///
  /// Restituisce che cosa è successo davvero (fix round 1, rilievo 2):
  /// [drainOnce] esce in silenzio se il worker è in pausa per un 401 o se un
  /// drain è già in volo, e la superficie deve poter dire "non ho potuto
  /// provare" invece di fingere un tentativo. Le entry restano comunque
  /// marcate esigibili: il prossimo trigger (sign-in, resume, enqueue) le
  /// prende senza aspettare il backoff.
  Future<SyncRetryOutcome> retryQueuedNow() async {
    for (final SyncOutboxData e in await _outboxDao.allEntries()) {
      await _outboxDao.markDueNow(e.id);
    }
    if (_authPaused) return SyncRetryOutcome.authPaused;
    if (_draining) return SyncRetryOutcome.busy;
    await drainOnce();
    // La pausa può scattare *dentro* il giro (primo 401 della sessione
    // scaduta): quello che resta in coda non è stato provato, e dirlo è più
    // utile di un "fatto" che non spiega perché le righe sono ancora lì.
    return _authPaused ? SyncRetryOutcome.authPaused : SyncRetryOutcome.drained;
  }

  /// Rimuove la sessione dalla community: la riga locale torna
  /// `local`/`private`/mai pubblicata (metriche, traccia e diario intatti),
  /// le entry pendenti per quell'id vengono scartate e si accoda la delete
  /// remota.
  ///
  /// Ripubblicare dopo è legittimo, ma **non** perché "FIFO garantisce
  /// delete → publish" (review round 1, rilievo 1: era falso appena la
  /// delete falliva una volta — `OutboxDao.dueEntries` salta le entry in
  /// backoff e [drainOnce] prosegue con le successive, così la delete poteva
  /// arrivare *dopo* il publish e cancellare la copia appena pubblicata).
  /// L'ordine è irrilevante: [publishSession] toglie dalla coda la delete
  /// ancora pendente e [_deleteRemote] si rifiuta comunque di cancellare una
  /// sessione tornata pubblicata.
  ///
  /// Il proprietario della delete è catturato qui (N142, rilievo 3):
  /// `publishedByUserId` è chi ha pubblicato, ed è l'unico account per cui la
  /// DELETE non è un no-op di RLS e per cui il path Storage
  /// `<uid>/<id>.json.gz` è quello giusto. Con un altro account loggato al
  /// drain l'entry viene parcheggiata, non consumata.
  Future<void> unpublishSession(String id) async {
    var didEnqueue = false;
    await db.transaction(() async {
      // `metaById` come ogni altro percorso di sync: qui servono tre colonne,
      // e la riga intera porterebbe traccia e payload grezzo (qualche MB).
      final SessionMeta? row = await db.sessionDao.metaById(id);
      if (row == null || (row.publishedAt == null && row.syncStatus == 'local')) return;
      final String? owner = row.publishedByUserId ?? _currentUserId();
      final DateTime now = _now();
      await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
        SessionsCompanion(
          syncStatus: const Value('local'),
          publishedAt: const Value(null),
          visibility: const Value('private'),
          clientUpdatedAt: Value(_stampAfter(row.clientUpdatedAt)),
        ),
      );
      await _outboxDao.removeFor(refId: id);
      await _outboxDao.enqueue(
        kind: _kKindDeleteSessionRemote,
        refId: id,
        now: now,
        userId: owner,
      );
      didEnqueue = true;
    });
    if (didEnqueue) _kick();
  }

  /// Metadata edit (notes/feeling/visibility + link gear — il diario, A16).
  /// A never-published session only updates the local row — nothing to sync
  /// yet, [publishSession] is what queues the first publish. A published
  /// session additionally enqueues an `update_session_meta` entry (RPC, LWW
  /// on `clientUpdatedAt`).
  ///
  /// [gearIds] `null` lascia i link intatti; una lista (anche vuota) li
  /// sostituisce — la scrittura locale è una sola transazione
  /// ([SessionDao.updateMeta]).
  Future<void> updateMeta(
    String id, {
    String? notes,
    int? feeling,
    bool clearFeeling = false,
    String? visibility,
    List<String>? gearIds,
  }) async {
    final SessionMeta? row = await db.sessionDao.metaById(id);
    if (row == null) return;

    final DateTime now = _now();
    await db.sessionDao.updateMeta(
      id,
      notes: notes,
      feeling: feeling,
      clearFeeling: clearFeeling,
      visibility: visibility,
      gearIds: gearIds,
      // La marca della revisione è monotona per sessione ([_stampAfter]);
      // `now` resta l'orologio, ed è quello che l'outbox usa per decidere
      // quando l'entry è dovuta.
      now: _stampAfter(row.clientUpdatedAt),
    );

    if (row.publishedAt == null) return;

    // `_pushMeta` invia sempre lo stato locale corrente, quindi una seconda
    // entry per la stessa sessione sarebbe un resend identico: non
    // accodarla (A20). Il kick resta: il drain può essere già passato.
    //
    // Unica eccezione, l'entry in corso di push: ha già letto la riga
    // *prima* di questo salvataggio e verrà rimossa a fine push, quindi
    // riusarla vorrebbe dire perdere la modifica appena scritta.
    final SyncOutboxData? pending = await _outboxDao.pendingFor(
      kind: _kKindUpdateSessionMeta,
      refId: id,
    );
    if (pending == null || pending.id == _inFlightEntryId) {
      await _outboxDao.enqueue(
        kind: _kKindUpdateSessionMeta,
        refId: id,
        now: now,
        userId: row.publishedByUserId,
      );
    }
    // I link gear hanno la loro entry: solo un salvataggio che ha davvero
    // passato una lista li spinge (vedi [kKindUpdateSessionGear]).
    if (gearIds != null) {
      await _outboxDao.enqueue(
        kind: kKindUpdateSessionGear,
        refId: id,
        now: now,
        userId: row.publishedByUserId,
      );
    }
    _kick();
  }

  /// Annotazioni scritte **dall'app, non dall'utente**: lo spot risolto dal
  /// primo fix GPS e lo snapshot condizioni catturati da `SessionEnricher`
  /// dopo l'ingest. Passano di qui, e non dritte al DAO, per due ragioni che
  /// il percorso diretto non copriva (fix round 1, Rilievo 2):
  ///
  /// 1. bumpano `clientUpdatedAt`, altrimenti il LWW del server scarterebbe
  ///    la riparazione come stantia;
  /// 2. accodano un `update_session_meta` quando la sessione è già
  ///    pubblicata (o in coda di pubblicazione — `publishedAt` è scritto
  ///    all'accodamento). L'arricchimento dura due-tre chiamate di rete: se
  ///    l'utente tocca PUBBLICA nel frattempo, il drain legge la riga prima
  ///    che spot e condizioni ci siano, e `publishSession` è
  ///    insert-or-ignore — senza questo enqueue quel record remoto resterebbe
  ///    senza spot (fuori dalla classifica per spot) e senza condizioni per
  ///    sempre.
  ///
  /// Un parametro `null` significa "non toccare quella colonna": questo
  /// metodo non azzera mai nulla, e non sfiora né note né feeling né
  /// visibilità, che restano dell'utente.
  Future<void> saveEnrichment(
    String id, {
    String? spotId,
    String? spotName,
    String? conditionsJson,
  }) async {
    if (spotId == null && spotName == null && conditionsJson == null) return;
    final SessionMeta? row = await db.sessionDao.metaById(id);
    if (row == null) return;

    final DateTime now = _now();
    await db.sessionDao.updateAnnotations(
      id: id,
      spotId: spotId == null ? const Value.absent() : Value(spotId),
      spotName: spotName == null ? const Value.absent() : Value(spotName),
      conditionsJson: conditionsJson == null
          ? const Value.absent()
          : Value(conditionsJson),
      clientUpdatedAt: Value(_stampAfter(row.clientUpdatedAt)),
    );

    if (row.publishedAt == null) return;

    await _outboxDao.enqueue(
      kind: _kKindUpdateSessionMeta,
      refId: id,
      now: now,
      userId: row.publishedByUserId,
    );
    _kick();
  }

  /// Cancellazione di un gear dal quiver: riga locale + link locali via
  /// [GearDao.deleteGear], poi una entry `delete_gear` in outbox perché la
  /// riga remota vada via davvero (review E4.4, rilievo 1).
  ///
  /// Senza la parte remota la cancellazione si annullava da sola: il gear
  /// finisce su `public.gear` al primo [publishSession] che lo linka, e
  /// [pullOwnSessions] chiama `upsertPulledGear(await api.fetchOwnGear())` a
  /// ogni evento auth — bastava riaprire l'app per ritrovarselo nel quiver,
  /// e intanto le sessioni pubblicate continuavano a mostrarlo in community
  /// (la riga `gear` e il link `session_gear` remoti erano intatti).
  ///
  /// L'ordine è locale-prima, come ogni altra scrittura offline-first: la UI
  /// vede sparire l'item subito, la rete segue. `removeByRef` prima
  /// dell'enqueue evita due entry per lo stesso gear se l'utente ricrea e
  /// ricancella lo stesso id.
  ///
  /// Da sloggati l'entry resta in coda (il drain la incontra, non trova un
  /// utente e mette in pausa il worker fino al prossimo sign-in, esattamente
  /// come per `publish_session`): è la sola forma che copre "cancello, poi
  /// faccio login con l'account che l'aveva pubblicato".
  Future<void> deleteGear(String gearId) async {
    final String? userId = _currentUserId();
    await db.transaction(() async {
      await db.gearDao.deleteGear(gearId);
      await _outboxDao.removeByRef(kind: kKindDeleteGear, refId: gearId);
      await _outboxDao.enqueue(
        kind: kKindDeleteGear,
        refId: gearId,
        now: _now(),
        userId: userId,
      );
    });
    _kick();
  }

  /// If a drain is already running (however it was started — an explicit
  /// test/lifecycle call *or* a previous [_kick]), this enqueue must not be
  /// lost: [_draining] is checked *before* [autoDrain], so [_kickPending]
  /// gets set even when `autoDrain: false` — the already-running
  /// [drainOnce] call (which the caller, e.g. a test, is already awaiting)
  /// picks it up on its next pass, no *new* background work is started
  /// either way. Only when nothing is currently draining does [autoDrain]
  /// decide whether to kick off a new one.
  void _kick() {
    if (_draining) {
      _kickPending = true;
      return;
    }
    if (!autoDrain) return;
    unawaited(drainOnce());
  }

  /// Drains every currently-due outbox entry, in FIFO order, stopping early
  /// if a [SyncAuthException] pauses the worker mid-pass. Re-entrancy
  /// guarded (a kicked background drain and an explicit test/lifecycle call
  /// landing at the same time run one pass, not two overlapping ones) —
  /// but that one pass loops internally (fix round 1, Finding 2) as long as
  /// [_kickPending] keeps getting set by an enqueue landing *during* this
  /// call, so nothing queued while this is running has to wait for a
  /// separate external trigger.
  Future<void> drainOnce() async {
    if (_draining || _authPaused) {
      onDrainFinished?.call();
      return;
    }
    _draining = true;
    try {
      await _releaseOwnerParked();
      while (true) {
        final DateTime now = _now();
        final List<SyncOutboxData> entries = await _outboxDao.dueEntries(now);
        for (final SyncOutboxData entry in entries) {
          if (_authPaused) break;
          await _processEntry(entry);
        }
        if (_authPaused || !_kickPending) break;
        _kickPending = false;
      }
    } finally {
      _draining = false;
      _kickPending = false;
      onDrainFinished?.call();
    }
  }

  /// Entry parcheggiate per un altro proprietario che è appena tornato
  /// (N142): tornano esigibili subito, senza aspettare l'ora di attesa.
  Future<void> _releaseOwnerParked() async {
    if (_parkedForOwner.isEmpty) return;
    final String? userId = _currentUserId();
    if (userId == null) return;
    final List<int> mine = [
      for (final MapEntry<int, String> e in _parkedForOwner.entries)
        if (e.value == userId) e.key,
    ];
    for (final int id in mine) {
      _parkedForOwner.remove(id);
      await _outboxDao.markDueNow(id);
    }
  }

  Future<void> _processEntry(SyncOutboxData entry) async {
    _inFlightEntryId = entry.id;
    try {
      switch (entry.kind) {
        case _kKindPublishSession:
          await _publish(entry);
        case _kKindUpdateSessionMeta:
          await _pushMeta(entry);
        case kKindUpdateSessionGear:
          await _pushSessionGear(entry);
        case kKindDeleteGear:
          await _pushGearDelete(entry);
        case _kKindDeleteSessionRemote:
          await _deleteRemote(entry);
        default:
          // Unknown kind (shouldn't happen outside a bad migration/manual
          // DB edit) — drop it rather than retry forever.
          break;
      }
      await _outboxDao.remove(entry.id);
    } on SyncAuthException {
      _authPaused = true;
      // Entry is left exactly as-is (no attempts bump) — it's due again
      // immediately once resumeAfterAuth() + the next drain runs.
    } on SyncOwnerMismatchException catch (e) {
      // Nessun tentativo consumato: non è l'entry a essere sbagliata, è
      // l'account loggato adesso (N142).
      _parkedForOwner[entry.id] = e.owner;
      await _outboxDao.recordFailedAttempt(
        id: entry.id,
        attempts: entry.attempts,
        nextRetryAt: _now().add(kSyncOwnerMismatchDelay),
        lastError: e.toString(),
      );
    } on SyncPermanentException catch (e) {
      await _deadLetter(entry, e);
    } catch (error, stackTrace) {
      KiteLog.w(
        'sync',
        'entry ${entry.id} (${entry.kind}) fallita, tentativo ${entry.attempts + 1}',
        error: error,
        stackTrace: stackTrace,
      );
      await _scheduleRetry(entry, error);
    } finally {
      _inFlightEntryId = null;
    }
  }

  Future<void> _scheduleRetry(SyncOutboxData entry, Object error) async {
    final int attempts = entry.attempts + 1;
    if (attempts >= kMaxSyncAttempts) {
      await _deadLetter(entry, error, attempts: attempts);
      return;
    }
    final int exponent = attempts > 20 ? 20 : attempts;
    final int baseSeconds = math.min(
      kSyncMaxBackoff.inSeconds,
      (1 << exponent) * 5,
    );
    // ±20% jitter.
    final double jitter = 1 + (_random.nextDouble() * 0.4 - 0.2);
    final Duration delay = Duration(
      milliseconds: (baseSeconds * 1000 * jitter).round(),
    );
    await _outboxDao.recordFailedAttempt(
      id: entry.id,
      attempts: attempts,
      nextRetryAt: _now().add(delay),
      lastError: error.toString(),
    );
  }

  /// Rimuove l'entry e marca la riga `failed` con l'errore leggibile (A44):
  /// la sessione smette di consumare tentativi e la UI (E1.6) può offrire
  /// "riprova" o "annulla" invece di lasciarla per sempre a "In coda…".
  ///
  /// Eccezione: i kind di [_parkedKindConsequence] — le due cancellazioni
  /// remote (review E4.4 round 2, rilievo 2 per il gear; review E4.7 round 1,
  /// rilievo 2 per la sessione) e `update_session_meta` (review E8.1 round 2,
  /// rilievo 4). Rimuovere l'entry qui butta via l'intento, non solo la
  /// notifica: per il gear toglieva anche il filtro del pull e l'attrezzo
  /// rientrava nel quiver da solo; per la sessione la copia remota resta in
  /// feed/leaderboard/profilo mentre la riga locale è già `local`/`private`,
  /// e l'utente non può nemmeno riprovare ([unpublishSession] esce subito su
  /// una riga già `local` e mai pubblicata); per i metadati spariva con
  /// l'entry anche il `last_error`, unica traccia del fatto che la modifica
  /// non è arrivata. Per nessuno dei tre c'è una riga locale da marcare
  /// `failed` come per le pubblicazioni — la sessione dei metadati **è**
  /// pubblicata davvero, e marcarla `failed` sarebbe una bugia (vedi
  /// [_parkedKindConsequence]).
  ///
  /// L'entry viene quindi *parcheggiata* invece che rimossa: `attempts` non
  /// avanza (come per il mismatch di proprietario) e `nextRetryAt` va a
  /// [kRemoteDeleteParkDelay], così il tentativo si ripete al massimo una
  /// volta al giorno finché non passa. Il mismatch di proprietario ha già il
  /// suo parcheggio dedicato e non arriva qui, e una `delete_session_remote`
  /// superata da una ripubblicazione viene scartata da [_deleteRemote], non
  /// parcheggiata all'infinito.
  ///
  /// Resta vero che non esiste ancora una superficie utente per "non è
  /// passata": lo stato non è perso — l'intento resta in coda, il gear resta
  /// fuori dal quiver, la sessione resta privata in locale, i metadati
  /// restano quelli che l'utente vede, il log è `KiteLog.e` — ma l'utente non
  /// lo vede. È la stessa lacuna delle sessioni `failed`, che E1.6 ha reso
  /// visibili solo dentro il Session Detail. Debito a piano come **E4.18**
  /// (review E4.4 round 3, osservazione 4), ora con tre kind da coprire.
  Future<void> _deadLetter(
    SyncOutboxData entry,
    Object error, {
    int? attempts,
  }) async {
    final String reason = attempts == null
        ? error.toString()
        : 'Tentativi esauriti ($attempts): $error';
    final String? consequence = _parkedKindConsequence[entry.kind];
    if (consequence != null) {
      KiteLog.e(
        'sync',
        '${entry.kind}:${entry.refId} non passa — $reason; riprovo fra '
        '${kRemoteDeleteParkDelay.inHours}h, $consequence',
      );
      await _outboxDao.recordFailedAttempt(
        id: entry.id,
        attempts: entry.attempts,
        nextRetryAt: _now().add(kRemoteDeleteParkDelay),
        lastError: reason,
      );
      return;
    }
    KiteLog.e('sync', 'dead-letter ${entry.kind}:${entry.refId} — $reason');
    await db.transaction(() async {
      await _outboxDao.remove(entry.id);
      if (entry.kind == _kKindPublishSession) {
        await (db.update(db.sessions)..where((t) => t.id.equals(entry.refId)))
            .write(
              SessionsCompanion(
                syncStatus: const Value('failed'),
                syncError: Value(reason),
              ),
            );
      }
    });
  }

  /// `publish_session`: gzip the track → upload → una sola RPC
  /// `publishSession` (sessione + metriche con il `track_ref` appena
  /// ottenuto + gear + link, tutto in una transazione server) → mark synced.
  /// Ordine fisso (contratto T9); entrambi i passi sono idempotenti, così un
  /// retry riparte da qui dall'inizio invece che da un checkpoint.
  Future<void> _publish(SyncOutboxData entry) async {
    final SessionMeta? row = await db.sessionDao.metaById(entry.refId);
    if (row == null) return; // deleted locally in the meantime.
    if (row.syncStatus == 'synced') return; // already fully synced.

    final String? userId = _currentUserId();
    if (userId == null) {
      throw const SyncAuthException(SyncErrorCode.notAuthenticated);
    }
    // Proprietario catturato all'accodamento (N142): mai pubblicare la
    // sessione di un account sul profilo di un altro.
    final String? owner = row.publishedByUserId ?? entry.userId;
    if (owner != null && owner != userId) {
      throw SyncOwnerMismatchException(owner);
    }

    final SessionMetrics metrics = SessionMetrics.fromJson(
      (jsonDecode(row.metricsJson) as Map).cast<String, dynamic>(),
      version: row.metricsVersion,
    );
    final String? trackJson = await db.sessionDao.trackJsonById(row.id);
    if (trackJson == null) return;
    // gzip fuori dall'isolate UI (A93), sempre — anche per le tracce corte:
    // lo spawn costa pochi ms accanto all'upload che segue subito dopo, e
    // una soglia lascerebbe il percorso di default (sessioni brevi) a
    // bloccare comunque la UI.
    final List<int> gzipBytes = await Isolate.run(() => gzipTrackJson(trackJson));

    final String trackRef = await api.uploadTrack(row.id, userId, gzipBytes);

    final DateTime publishedAt = row.publishedAt ?? row.clientUpdatedAt ?? _now();
    final DateTime clientUpdatedAt = row.clientUpdatedAt ?? publishedAt;

    final PublishMetrics pm = sanitizeForPublish(metrics);
    if (pm.droppedJumps > 0) {
      KiteLog.w(
        'sync',
        'sessione ${row.id}: ${pm.droppedJumps} salti oltre ${kMaxPlausibleJumpM}m esclusi dalla pubblicazione',
      );
    }

    final List<String> gearIds = await _linkedGearIds(row.id);
    final List<GearRow> gearRows = gearIds.isEmpty
        ? const []
        : await (db.select(db.gearItems)..where((t) => t.id.isIn(gearIds))).get();

    await api.publishSession(
      session: RemoteSession(
        id: row.id,
        userId: userId,
        sport: row.sport.name,
        spotId: row.spotId,
        startedAt: row.startedAt,
        durationS: row.durationS,
        visibility: row.visibility,
        notes: row.notes,
        feeling: row.feeling,
        conditions: _decodeConditions(row),
        publishedAt: publishedAt,
        clientUpdatedAt: clientUpdatedAt,
      ),
      metrics: RemoteMetrics(
        sessionId: row.id,
        metricsVersion: row.metricsVersion,
        distanceM: pm.distanceM,
        maxSpeedKn: pm.maxSpeedKn,
        avgSpeedKn: pm.avgSpeedKn,
        jumpCount: pm.jumpCount,
        maxJumpM: pm.maxJumpM,
        totalAirtimeS: pm.totalAirtimeS,
        foilTimeS: pm.foilTimeS,
        metrics: {'v': row.metricsVersion, ...metrics.toJson()},
        trackRef: trackRef,
        trackVersion: row.trackVersion,
      ),
      gear: [
        for (final GearRow g in gearRows)
          RemoteGear(
            id: g.id,
            userId: userId,
            kind: g.kind,
            name: g.name,
            sizeLabel: g.sizeLabel,
          ),
      ],
      gearIds: gearIds,
    );

    // Condizionale su `queued`, non incondizionata (review finale, finding
    // 1): fra la lettura in testa a questo metodo e qui ci sono un gzip, un
    // upload e una RPC — abbastanza perché l'utente apra il ⋯ e scelga
    // «Rimuovi dalla community». [unpublishSession] ha allora già riportato
    // la riga a `local`/`private` e accodato la `delete_session_remote`;
    // riscrivere `synced` sopra quel lavoro faceva poi annullare la delete
    // dalla guardia di [_deleteRemote] ("la sessione è di nuovo
    // pubblicata"), e la sessione restava nel feed dopo che l'utente
    // l'aveva tolta. Chi è arrivato dopo vince: qui non si scrive nulla e
    // la delete fa il suo corso.
    final int marked = await (db.update(db.sessions)
          ..where((t) => t.id.equals(row.id) & t.syncStatus.equals('queued')))
        .write(const SessionsCompanion(syncStatus: Value('synced')));
    if (marked == 0) {
      KiteLog.w(
        'sync',
        'publish_session:${row.id} è passata ma la riga non è più in coda '
            '(unpublish o cancellazione locale durante il push): lo stato '
            'locale resta quello scritto dopo, la copia remota la porta via '
            'la delete già accodata',
      );
    }
  }

  Future<List<String>> _linkedGearIds(String sessionId) async {
    final List<SessionGearData> links = await (db.select(
      db.sessionGear,
    )..where((t) => t.sessionId.equals(sessionId))).get();
    return [for (final SessionGearData l in links) l.gearId];
  }

  /// `update_session_meta`: pushes the row's *current* notes/feeling/
  /// visibility/clientUpdatedAt — always the latest local state at drain
  /// time, so several queued entries for the same session collapse into
  /// resending the same final state (harmless: the server's LWW compares
  /// with `<=`, so a resend carrying the *same* `client_updated_at` is
  /// accepted, not refused).
  ///
  /// La RPC restituisce le righe che ha aggiornato (E8.1/N148): `0` vuol
  /// dire che il server ha un `client_updated_at` più recente e che questa
  /// modifica **non** è passata. Trattarlo come un successo — quello che
  /// faceva finora — cancellava l'entry e con lei la modifica dell'utente.
  Future<void> _pushMeta(SyncOutboxData entry) async {
    final SessionMeta? row = await db.sessionDao.metaById(entry.refId);
    if (row == null) return;
    if (row.publishedAt == null) return; // defensive — shouldn't happen.

    final String? userId = _currentUserId();
    if (userId == null) {
      throw const SyncAuthException(SyncErrorCode.notAuthenticated);
    }
    // Stesso controllo di [_publish] (N142): un `update_session_meta`
    // accodato da un account e drenato con un altro loggato verrebbe
    // rifiutato dalla RLS, cioè consumerebbe tentativi per un motivo che non
    // dipende dall'entry. Parcheggiata invece: nessun tentativo consumato,
    // riprovata al ritorno del proprietario.
    final String? owner = row.publishedByUserId ?? entry.userId;
    if (owner != null && owner != userId) {
      throw SyncOwnerMismatchException(owner);
    }

    final int updated = await api.updateSessionMeta(
      sessionId: row.id,
      notes: row.notes,
      feeling: row.feeling,
      visibility: row.visibility,
      // Spot e condizioni viaggiano qui, non solo nel publish: sono scritti
      // da `SessionEnricher` *dopo* l'ingest e spesso dopo che la
      // pubblicazione è già partita. Questa è la loro unica via di
      // riparazione — `publishSession` è insert-or-ignore.
      spotId: row.spotId,
      conditions: _decodeConditions(row),
      clientUpdatedAt: row.clientUpdatedAt ?? _now(),
    );
    if (updated > 0) return;

    // LWW rifiutato (N148): il server ha un `client_updated_at` più recente
    // di quello che abbiamo appena spedito, e finora questa RPC lo taceva —
    // la modifica spariva dalla coda come se fosse passata.
    //
    // Perché il rifiuto ha **una sola** causa possibile: le nostre stesse
    // scritture non possono produrlo. Il server clampa ogni
    // `client_updated_at` a `now() + 5 min` (`publish_session` da
    // 20260908100000, le due firme di `update_session_meta` da
    // 20260906150000), quindi il valore memorizzato è sempre `<=` di quello
    // che abbiamo spedito; e ogni nostro invio successivo è `>` del
    // precedente ([_stampAfter]). Vedi la dimostrazione lì. Resta quindi
    // solo: **un altro dispositivo ha scritto dopo di noi**.
    //
    // Il confronto passato/futuro che stava qui prima (review E8.1 round 1)
    // usava invece l'orologio locale, e con un clock indietro — o con un
    // peer avanti, il cui valore clampato cade fino a cinque minuti nel
    // futuro — leggeva l'edit genuino altrui come artefatto del clamp e lo
    // sovrascriveva (review E8.1 round 2, rilievo 2). Non c'è più nessun
    // ramo che sovrascrive: se il server ha qualcosa di più recente, quello
    // vince, punto.
    final RemoteSessionMeta? remote = await api.fetchSessionMeta(row.id);
    if (remote == null) {
      // "Non c'è riga remota" ha due storie molto diverse (review finale,
      // finding 0). Quella per cui [_demoteToLocal] è stato scritto è
      // «un altro dispositivo l'ha cancellata». L'altra è «non è ancora
      // stata creata»: `publishedAt` viene scritto già all'accodamento del
      // publish, quindi sia [updateMeta] sia [saveEnrichment] accodano un
      // `update_session_meta` mentre la pubblicazione è solo in coda — e
      // `dueEntries` salta le entry in backoff, quindi il meta scavalca
      // tranquillamente un `publish_session` che ha appena perso la rete.
      // Demotere lì significa annullare in silenzio la pubblicazione che
      // l'utente ha chiesto: `removeFor` porta via anche la sua entry.
      //
      // Questa entry non ha comunque più niente da fare: `_publish` manda
      // lo stato locale *corrente* — note, feeling, visibilità, spot e
      // condizioni comprese — quindi la pubblicazione porta con sé anche
      // la modifica che stava qui.
      final bool publishPending =
          row.syncStatus == 'queued' ||
          await _outboxDao.pendingFor(
                kind: _kKindPublishSession,
                refId: row.id,
              ) !=
              null;
      if (publishPending) {
        KiteLog.w(
          'sync',
          'update_session_meta: la sessione ${row.id} non è ancora sul '
              'server (pubblicazione in coda); la modifica parte con il '
              'publish invece di riportare la riga a non pubblicata',
        );
        return;
      }
      await _demoteToLocal(row);
      return;
    }
    if (remote.clientUpdatedAt == null) {
      // Riga remota anomala: la colonna è `not null` e la scrivono solo
      // `publish_session`/`update_session_meta`, quindi non dovrebbe
      // esistere. Se esistesse, la LWW della RPC non sarebbe mai
      // soddisfatta e nessuna scrittura potrebbe più passare. Non
      // inventiamo un timestamp per forzarla: l'entry consuma il backoff
      // normale e finisce in dead-letter (parcheggiata, vedi [_deadLetter])
      // con il suo `last_error`, invece di sparire in silenzio.
      throw const SyncMetaStaleException();
    }
    await _adoptRemoteMeta(row, remote);
  }

  /// La sessione non esiste più sul server (cancellata da un altro
  /// dispositivo mentre questa modifica dei metadati era in coda).
  ///
  /// Prima qui c'era solo un `KiteLog.w` e l'entry usciva dalla coda: la
  /// riga locale restava `publishedAt`/`synced`, cioè continuava a dire
  /// "pubblicata" per una sessione che sul server non c'è più, e nessun pull
  /// l'avrebbe mai riallineata (`insertPulledSession` è insert-or-ignore).
  /// Divergenza permanente e invisibile (review E8.1 round 2, rilievo 3).
  ///
  /// Ora la riga viene riportata allo stato che descrive la realtà — locale,
  /// non pubblicata, privata — esattamente come fa [unpublishSession], ma
  /// senza accodare la DELETE remota: non c'è più niente da cancellare.
  /// Nessun dato perso: traccia, metriche, note e feeling restano dove sono,
  /// e la sessione ricompare in Session Detail con il bottone PUBBLICA. Le
  /// altre entry in coda per questa sessione presuppongono tutte la riga
  /// remota che non c'è: vanno via con lei.
  Future<void> _demoteToLocal(SessionMeta row) async {
    await db.transaction(() async {
      await (db.update(db.sessions)..where((t) => t.id.equals(row.id))).write(
        SessionsCompanion(
          syncStatus: const Value('local'),
          publishedAt: const Value(null),
          visibility: const Value('private'),
          syncError: const Value(null),
          clientUpdatedAt: Value(_stampAfter(row.clientUpdatedAt)),
        ),
      );
      await _outboxDao.removeFor(refId: row.id);
    });
    KiteLog.w(
      'sync',
      'update_session_meta: la sessione ${row.id} non esiste più sul server '
          '(cancellata da un altro dispositivo); la copia locale torna non '
          'pubblicata invece di restare divergente',
    );
  }

  /// La copia locale cede alla versione del server (LWW): scrive sulla riga
  /// i metadati remoti — quelli che `update_session_meta` governa — e il
  /// `client_updated_at` remoto, così le due copie tornano a dire la stessa
  /// cosa e la prossima modifica dell'utente riparte da un timestamp che
  /// vince davvero.
  ///
  /// `spotId`/`conditions` fanno eccezione quando il remoto li ha `null` e
  /// noi no: non sono testo scritto dall'utente ma dati derivati dall'ingest
  /// (`SessionEnricher`, E1.10), e il server è proprio la copia che va
  /// riparata — cancellarli in locale butterebbe via l'unica sorgente che
  /// può ripararli. Mai il contrario: non inventiamo un valore che il
  /// remoto non ha.
  ///
  /// Non cede però a una modifica locale arrivata **mentre il push era in
  /// volo**: [updateMeta] in quel caso accoda una entry nuova (la corrente è
  /// già stata letta e sta per essere rimossa), quindi la riga è più recente
  /// di quella che abbiamo spedito e allinearla al server cancellerebbe
  /// quello che l'utente ha appena scritto. Quella entry ripartirà da capo,
  /// con un timestamp che la LWW accetta.
  Future<void> _adoptRemoteMeta(SessionMeta row, RemoteSessionMeta remote) async {
    final SessionMeta? fresh = await db.sessionDao.metaById(row.id);
    if (fresh == null) return;
    final DateTime? sent = row.clientUpdatedAt;
    final DateTime? current = fresh.clientUpdatedAt;
    if (sent != null && current != null && current.isAfter(sent)) {
      KiteLog.w(
        'sync',
        'update_session_meta: la sessione ${row.id} è cambiata in locale '
            'durante il push; nessun allineamento al server, la nuova entry '
            'la spingerà',
      );
      return;
    }
    final String? conditionsJson = remote.conditions == null
        ? null
        : jsonEncode(remote.conditions);
    await (db.update(db.sessions)..where((t) => t.id.equals(row.id))).write(
      SessionsCompanion(
        notes: Value(remote.notes),
        feeling: Value(remote.feeling),
        visibility: Value(remote.visibility),
        clientUpdatedAt: Value(remote.clientUpdatedAt),
        spotId: remote.spotId == null ? const Value.absent() : Value(remote.spotId),
        conditionsJson: conditionsJson == null
            ? const Value.absent()
            : Value(conditionsJson),
      ),
    );
    KiteLog.w(
      'sync',
      'update_session_meta: la sessione ${row.id} è stata modificata più '
          'tardi da un altro dispositivo (${remote.clientUpdatedAt}); la copia '
          'locale si allinea al server e la modifica locale non passa',
    );
  }

  /// `update_session_gear`: i link gear fanno parte dei metadati modificabili
  /// dopo la pubblicazione (il diario, A16) e l'RPC `update_session_meta` non
  /// li tocca — senza questa entry una sessione pubblicata resterebbe per
  /// sempre con l'attrezzatura del momento del publish.
  ///
  /// Sequenza idempotente identica a `_publish`: prima le righe `gear` (un
  /// attrezzo creato dopo il publish non esiste ancora lato server e il link
  /// fallirebbe la FK), poi il replace dei link con lo stato locale corrente.
  ///
  /// L'entry esiste solo dove l'utente ha scelto il gear (vedi
  /// [kKindUpdateSessionGear]); resta però un caso in cui anche quella scelta
  /// è cieca: se `fetchOwnGear` è fallito nel pull, il quiver locale è vuoto,
  /// la schermata non ha un solo chip da mostrare (mostra l'empty state) e un
  /// salvataggio di sole note manderebbe comunque un replace vuoto sopra link
  /// remoti buoni. In quella finestra ([_gearCatalogStale]) il replace vuoto
  /// viene saltato e loggato: con un quiver che non si è potuto scaricare
  /// "nessun gear collegato" non è una scelta dell'utente, è un'informazione
  /// che non abbiamo. Nulla va perso — i link remoti restano quelli di prima
  /// e il salvataggio successivo, a catalogo scaricato, dice la verità.
  Future<void> _pushSessionGear(SyncOutboxData entry) async {
    final SessionMeta? row = await db.sessionDao.metaById(entry.refId);
    if (row == null) return;
    if (row.publishedAt == null) return; // defensive — shouldn't happen.

    final String? userId = _currentUserId();
    if (userId == null) {
      throw const SyncAuthException(SyncErrorCode.notAuthenticated);
    }
    final String? owner = row.publishedByUserId ?? entry.userId;
    if (owner != null && owner != userId) {
      throw SyncOwnerMismatchException(owner);
    }

    final List<String> gearIds = await _linkedGearIds(row.id);
    if (gearIds.isEmpty && _gearCatalogStale) {
      KiteLog.w(
        'sync',
        'update_session_gear:${row.id} saltata: catalogo gear non scaricato, '
        'un replace vuoto cancellerebbe link remoti che non ho mai visto',
      );
      return;
    }
    if (gearIds.isNotEmpty) {
      final List<GearRow> gearRows = await (db.select(
        db.gearItems,
      )..where((t) => t.id.isIn(gearIds))).get();
      await api.upsertGear([
        for (final GearRow g in gearRows)
          RemoteGear(
            id: g.id,
            userId: userId,
            kind: g.kind,
            name: g.name,
            sizeLabel: g.sizeLabel,
          ),
      ]);
    }
    await api.replaceSessionGear(row.id, gearIds);
  }

  /// `delete_gear`: toglie la riga `gear` remota. La riga locale e i suoi
  /// link sono già spariti all'accodamento ([deleteGear]) — qui resta solo
  /// la parte di rete, e la FK `on delete cascade` su `session_gear` fa
  /// cadere anche i link remoti, così le sessioni pubblicate smettono di
  /// mostrare l'attrezzo.
  ///
  /// Stessa disciplina di proprietario delle altre entry (N142): una
  /// cancellazione accodata dall'account A non parte mentre è loggato B (la
  /// RLS la renderebbe comunque un no-op, ma l'entry sarebbe consumata e la
  /// riga di A resterebbe lì per sempre). `entry.userId` null = accodata da
  /// sloggati: la prima sessione valida che arriva è quella giusta.
  Future<void> _pushGearDelete(SyncOutboxData entry) async {
    final String? userId = _currentUserId();
    if (userId == null) {
      throw const SyncAuthException(SyncErrorCode.notAuthenticated);
    }
    final String? owner = entry.userId;
    if (owner != null && owner != userId) {
      throw SyncOwnerMismatchException(owner);
    }
    await api.deleteGear(entry.refId);
    // Da qui in poi la riga remota non c'è più: una `fetchOwnGear` partita
    // prima di questo istante sta portando indietro una lista stale. Se un
    // pull è in corso glielo dico, altrimenti il gear rientrerebbe nel quiver
    // (round 3, osservazione 2 — vedi [_gearDeletedDuringPull]).
    if (_pulling) _gearDeletedDuringPull.add(entry.refId);
  }

  /// `delete_session_remote`: toglie la copia remota della sessione (riga
  /// `sessions` + oggetto della traccia).
  ///
  /// Due guardie prima di una cancellazione irreversibile:
  ///
  /// 1. **La sessione è di nuovo pubblicata** (review round 1, rilievo 1).
  ///    Unpublish → la delete prende un errore transitorio e va in backoff →
  ///    l'utente ripubblica → alla scadenza del backoff questa entry
  ///    cancellerebbe la copia appena pubblicata, lasciando la riga locale
  ///    `synced`/`publishedAt` valorizzato: schermata "Pubblicata" per una
  ///    sessione assente dalla community. [publishSession] toglie già l'entry
  ///    dalla coda; qui la riconosciamo anche se ci è arrivata lo stesso (una
  ///    entry accodata prima di questo fix, o un'altra strada futura).
  ///    Riga locale assente = E4.8 l'ha cancellata prima del drain: la delete
  ///    remota resta l'intento giusto e parte.
  /// 2. **Proprietario** (N142, rilievo 3), come [_pushGearDelete]: la DELETE
  ///    passa dalla RLS e il path Storage è `<uid>/<id>.json.gz`, quindi con
  ///    un altro account loggato sarebbe un no-op su una riga altrui e un
  ///    `remove` su un path che non è suo, con l'entry consumata come
  ///    riuscita e la sessione del proprietario pubblicata per sempre.
  ///    `entry.userId` null = entry accodata prima del fix: si ricade
  ///    sull'utente loggato, come faceva prima.
  Future<void> _deleteRemote(SyncOutboxData entry) async {
    final SessionMeta? row = await db.sessionDao.metaById(entry.refId);
    if (row != null && (row.publishedAt != null || row.syncStatus != 'local')) {
      KiteLog.w(
        'sync',
        'delete_session_remote:${entry.refId} annullata: la sessione è di '
        'nuovo pubblicata (${row.syncStatus})',
      );
      // La copia remota non è mai stata cancellata, quindi la
      // ripubblicazione (insert-or-ignore) non ha aggiornato niente: i
      // metadati del server vanno riallineati a quelli locali.
      await _enqueueMetaResync(
        id: entry.refId,
        now: _now(),
        userId: row.publishedByUserId ?? entry.userId,
      );
      _kick();
      return;
    }
    final String? userId = _currentUserId();
    if (userId == null) throw const SyncAuthException(SyncErrorCode.notAuthenticated);
    final String? owner = entry.userId;
    if (owner != null && owner != userId) {
      throw SyncOwnerMismatchException(owner);
    }
    await api.deleteSession(sessionId: entry.refId, userId: owner ?? userId);
    // Da qui in poi la riga remota non c'è più: una `fetchOwnSessions`
    // partita prima di questo istante sta portando indietro una pagina
    // stale, e senza questo la sessione rientrerebbe nello storico (vedi
    // [_sessionsDeletedDuringPull]).
    if (_pulling) _sessionsDeletedDuringPull.add(entry.refId);
  }

  /// Blob condizioni della riga, o `null` se assente **o illeggibile**: un
  /// `conditions_json` corrotto non deve far fallire (e quindi mandare in
  /// dead-letter) una pubblicazione che per il resto è valida. Loggato, mai
  /// inghiottito in silenzio.
  Map<String, dynamic>? _decodeConditions(SessionMeta row) {
    final String? raw = row.conditionsJson;
    if (raw == null) return null;
    try {
      return (jsonDecode(raw) as Map).cast<String, dynamic>();
    } catch (e, st) {
      KiteLog.w(
        'sync',
        'sessione ${row.id}: conditions_json illeggibile, pubblicata senza condizioni',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }
}
