import 'dart:convert';

import 'package:drift/drift.dart';

import '../core/kite_log.dart';
import '../domain/session_metrics.dart';
import '../domain/session_summary.dart';
import '../domain/sport.dart';
import '../domain/track_codec.dart';
import '../domain/track_point.dart';
import 'db.dart';
import 'sync/sync_api.dart' show RemoteGear;

part 'session_dao.g.dart';

/// Marcatore di "traccia ripescata ma non ancora scaricata" (N141, fix
/// round 1). Una sessione ripristinata dal server il cui `track_ref` esiste
/// ma il cui download è fallito viene inserita lo stesso — lo storico si
/// ripopola — con `trackVersion = 0` e `trackJson = '[]'`: 0 non è mai un
/// valore reale (il server parte da 1, l'ingest dal watch usa il default 1),
/// quindi il pull successivo riconosce la riga e riprova il download.
/// Senza il marcatore la traccia sarebbe persa per sempre al primo errore
/// di rete: `insertPulledSession` è insert-or-ignore e nessun altro
/// percorso la riscarica.
const int kTrackPendingVersion = 0;

/// Riga `Sessions` senza i due blob grossi (`trackJson` e `rawPayloadJson`):
/// tutto ciò che lista, Home, sync dei metadati e dettaglio (prima di aprire
/// la traccia) leggono. La traccia (~1,3 MB per 3 h) viaggia solo via
/// [SessionDao.trackJsonById], il payload grezzo (più grande ancora) solo via
/// [SessionDao.rawPayloadById].
class SessionMeta {
  const SessionMeta({
    required this.id,
    required this.sport,
    required this.startedAt,
    required this.durationS,
    required this.spotName,
    required this.spotId,
    required this.notes,
    required this.feeling,
    required this.metricsJson,
    required this.metricsVersion,
    required this.trackVersion,
    required this.visibility,
    required this.publishedAt,
    required this.clientUpdatedAt,
    required this.syncStatus,
    required this.syncError,
    required this.publishedByUserId,
    required this.conditionsJson,
    required this.hasRaw,
    required this.deviceModel,
  });

  final String id;
  final Sport sport;
  final DateTime startedAt;
  final int durationS;
  final String? spotName;
  final String? spotId;
  final String? notes;
  final int? feeling;
  final String metricsJson;
  final int metricsVersion;
  final int trackVersion;
  final String visibility;
  final DateTime? publishedAt;
  final DateTime? clientUpdatedAt;
  final String syncStatus;
  final String? syncError;
  final String? publishedByUserId;
  final String? conditionsJson;

  /// Modello del Watch che ha registrato la sessione (E5.8). `null` quando
  /// non è noto (righe pre-v5, sessioni scaricate dal server, seed di
  /// debug): il dettaglio mostra `—`, mai un modello inventato.
  final String? deviceModel;

  /// `true` se la riga porta ancora il payload grezzo del watch, cioè se di
  /// questa sessione esiste una registrazione da ritagliare (editor di crop,
  /// E4.10). Proiettato come `raw_payload_json IS NOT NULL`: la risposta
  /// arriva dal DB come un booleano, il blob (qualche MB) resta dov'è —
  /// leggerlo per poi guardare solo se è nullo vanificherebbe il motivo per
  /// cui questa classe esclude i due blob.
  final bool hasRaw;
}

@DriftAccessor(tables: [Sessions, GearItems, SessionGear])
class SessionDao extends DatabaseAccessor<KiteDb> with _$SessionDaoMixin {
  SessionDao(super.db);

  /// Inserisce la sessione. First-write-wins: se l'id esiste già l'insert
  /// viene ignorato (a parità di payload dal watch le metriche ricalcolate
  /// sono identiche, ma le annotazioni utente su una riga già esistente
  /// -spotName/notes- non devono mai essere sovrascritte da un re-ingest).
  Future<void> insertFullSession({
    required SessionSummary summary,
    required SessionMetrics metrics,
    required List<TrackPoint> cleanedTrack,
    String? spotName,
    String? notes,
    String? rawPayloadJson,
  }) => insertFullSessionEncoded(
    summary: summary,
    metricsJson: jsonEncode(metrics.toJson()),
    trackJson: encodeTrackCompact(cleanedTrack),
    spotName: spotName,
    notes: notes,
    rawPayloadJson: rawPayloadJson,
  );

  /// Variante con blob già serializzati (da un `Isolate.run`): l'isolate UI
  /// non paga né l'encode né la copia degli oggetti.
  ///
  /// [rawPayloadJson] è il `WatchPayload` originale serializzato: si conserva
  /// per poter rifare le metriche su un intervallo (crop, E4.9). `null` solo
  /// per i percorsi che un payload non ce l'hanno (seed di debug, test).
  Future<void> insertFullSessionEncoded({
    required SessionSummary summary,
    required String metricsJson,
    required String trackJson,
    String? spotName,
    String? notes,
    String? rawPayloadJson,
  }) {
    return into(sessions).insert(
      SessionsCompanion.insert(
        id: summary.id,
        sport: summary.sport,
        startedAt: summary.startedAt,
        durationS: summary.durationS,
        spotName: Value(spotName),
        notes: Value(notes),
        metricsJson: metricsJson,
        trackJson: trackJson,
        metricsVersion: const Value(SessionMetrics.currentVersion),
        rawPayloadJson: Value(rawPayloadJson),
        deviceModel: Value(summary.deviceModel),
      ),
      mode: InsertMode.insertOrIgnore,
    );
  }

  /// Inserimento di una sessione **scaricata dal server** (N141). Come
  /// [insertFullSessionEncoded] è `insertOrIgnore` (first-write-wins: una
  /// riga locale con le sue annotazioni non viene mai sovrascritta), ma
  /// scrive anche le colonne di pubblicazione, che l'ingest dal watch non
  /// conosce: `visibility`, `publishedAt`, `clientUpdatedAt`,
  /// `syncStatus = 'synced'`, `publishedByUserId`, `conditionsJson`, e il
  /// nome dello spot (`spotName`, dal join della RPC): senza quello Home e
  /// Storico mostrerebbero "—" per ogni sessione recuperata.
  Future<void> insertPulledSession({
    required String id,
    required Sport sport,
    required DateTime startedAt,
    required int durationS,
    required String metricsJson,
    required String trackJson,
    required int metricsVersion,
    required int trackVersion,
    required String visibility,
    required String ownerUserId,
    String? spotId,
    String? spotName,
    String? notes,
    int? feeling,
    String? conditionsJson,
    DateTime? publishedAt,
    DateTime? clientUpdatedAt,
  }) {
    return into(sessions).insert(
      SessionsCompanion.insert(
        id: id,
        sport: sport,
        startedAt: startedAt,
        durationS: durationS,
        metricsJson: metricsJson,
        trackJson: trackJson,
        metricsVersion: Value(metricsVersion),
        trackVersion: Value(trackVersion),
        visibility: Value(visibility),
        publishedAt: Value(publishedAt),
        clientUpdatedAt: Value(clientUpdatedAt),
        syncStatus: const Value('synced'),
        publishedByUserId: Value(ownerUserId),
        spotId: Value(spotId),
        spotName: Value(spotName),
        notes: Value(notes),
        feeling: Value(feeling),
        conditionsJson: Value(conditionsJson),
      ),
      mode: InsertMode.insertOrIgnore,
    );
  }

  /// Secondo tempo del pull (N141, fix round 1): scrive la traccia di una
  /// sessione inserita con [kTrackPendingVersion] perché al primo giro il
  /// download era fallito. La `where` sul marcatore è la garanzia che non si
  /// sovrascriva mai una traccia già buona (né quella di una sessione locale,
  /// che ha sempre `trackVersion >= 1`). Restituisce le righe scritte.
  Future<int> completePulledTrack({
    required String id,
    required String trackJson,
    required int trackVersion,
  }) {
    return (update(sessions)
          ..where((t) => t.id.equals(id) & t.trackVersion.equals(kTrackPendingVersion)))
        .write(
          SessionsCompanion(trackJson: Value(trackJson), trackVersion: Value(trackVersion)),
        );
  }

  /// Catalogo gear scaricato dal server (N141): insert-or-ignore, così un
  /// gear già presente in locale conserva nome e taglia dell'utente.
  Future<void> upsertPulledGear(List<RemoteGear> items) async {
    for (final RemoteGear g in items) {
      await into(gearItems).insert(
        GearItemsCompanion.insert(id: g.id, kind: g.kind, name: g.name, sizeLabel: g.sizeLabel),
        mode: InsertMode.insertOrIgnore,
      );
    }
  }

  /// Link sessione ↔ gear ripristinati dopo il pull (N141). `insertOrIgnore`
  /// copre il link già presente, **non** la FK: in sqlite le clausole di
  /// conflitto non si applicano alle foreign key (e `PRAGMA foreign_keys` è
  /// ON, `KiteDb.beforeOpen`), quindi un gear id sconosciuto al catalogo
  /// locale farebbe fallire l'intero recupero della sessione. Viene invece
  /// saltato e loggato: meglio una sessione senza il suo gear che nessuna
  /// sessione.
  Future<void> linkPulledGear(String sessionId, List<String> gearIds) async {
    if (gearIds.isEmpty) return;
    final List<GearRow> known =
        await (select(gearItems)..where((t) => t.id.isIn(gearIds))).get();
    final Set<String> knownIds = {for (final GearRow g in known) g.id};
    for (final String gearId in gearIds) {
      if (!knownIds.contains(gearId)) {
        KiteLog.w('sync', 'pull: gear $gearId assente dal catalogo, link a $sessionId saltato');
        continue;
      }
      await into(sessionGear).insert(
        SessionGearCompanion.insert(sessionId: sessionId, gearId: gearId),
        mode: InsertMode.insertOrIgnore,
      );
    }
  }

  /// `SELECT *` su tutte le righe, blob compresi: test e diagnostica. In
  /// produzione la lista passa da [watchSessionMetas].
  Future<List<SessionRow>> allSessions() => (select(sessions)
        ..orderBy([(t) => OrderingTerm.desc(t.startedAt)]))
      .get();

  /// Solo gli id, dal più recente: una colonna per riga, nessun blob. Serve a
  /// chi deve scorrere **tutto** lo storico una sessione alla volta — l'export
  /// GPX/JSON — senza il picco di RAM di [allSessions], che di ogni riga si
  /// tira dietro `track_json` e `raw_payload_json` e le tiene tutte insieme.
  /// Il chiamante poi legge per id con [metaById] + [trackJsonById].
  Future<List<String>> allSessionIds() async {
    final List<TypedResult> rows = await (selectOnly(sessions)
          ..addColumns([sessions.id])
          ..orderBy([OrderingTerm.desc(sessions.startedAt)]))
        .get();
    return [for (final TypedResult r in rows) r.read(sessions.id)!];
  }

  /// C'è almeno una sessione? Una colonna, una riga: il seed di debug faceva
  /// questa domanda con [allSessions], cioè materializzando tracce e payload
  /// grezzi dell'intero storico a ogni avvio.
  Future<bool> hasAnySession() async =>
      await (selectOnly(sessions)
            ..addColumns([sessions.id])
            ..limit(1))
          .getSingleOrNull() !=
      null;

  /// `SELECT *`: si tira dietro **entrambi** i blob grossi (`track_json` e
  /// `raw_payload_json`, qualche MB per una sessione lunga). Nessun percorso
  /// di produzione la usa — Session Detail, il sync e la cancellazione
  /// leggono [metaById] + [trackJsonById], il crop [rawPayloadById]. Resta
  /// per i test e la diagnostica, dove la riga intera è proprio ciò che si
  /// vuole ispezionare.
  Future<SessionRow?> sessionById(String id) =>
      (select(sessions)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// Cancella la sessione e i suoi link gear. NON tocca `SyncOutbox`: una
  /// eventuale `delete_session_remote` accodata da `unpublishSession` deve
  /// sopravvivere alla riga (il drain non ne ha bisogno).
  Future<void> deleteSession(String id) => transaction(() async {
    await (delete(sessionGear)..where((t) => t.sessionId.equals(id))).go();
    await (delete(sessions)..where((t) => t.id.equals(id))).go();
  });

  /// Riscrive il solo blob metriche di una sessione **non pubblicata** (le
  /// pubblicate sono immutabili, spec §4.2). Restituisce il numero di righe
  /// scritte: 0 significa "sessione già pubblicata", non "errore".
  ///
  /// `metricsVersion` viene riportato a [SessionMetrics.currentVersion] e
  /// non incrementato: è la versione **di formato** che
  /// `SessionMetrics.fromJson(version:)` usa per decidere come leggere il
  /// blob, non un contatore di revisioni — incrementarla renderebbe la riga
  /// illeggibile a questa stessa build (`UnsupportedMetricsVersion`). La
  /// revisione, per il last-write-wins del sync, la marca `clientUpdatedAt`.
  Future<int> replaceMetrics({
    required String id,
    required SessionMetrics metrics,
  }) =>
      (update(sessions)..where((t) => t.id.equals(id) & t.publishedAt.isNull()))
          .write(
        SessionsCompanion(
          metricsJson: Value(jsonEncode(metrics.toJson())),
          metricsVersion: const Value(SessionMetrics.currentVersion),
          clientUpdatedAt: Value(DateTime.now()),
        ),
      );

  /// Sostituisce traccia pulita + metriche dopo un crop, e memorizza la
  /// finestra applicata. La `where` esclude le sessioni pubblicate come fa
  /// [replaceMetrics] — sono immutabili nei dati misurati (spec §4.2) — e
  /// zero righe scritte diventa un errore invece di un no-op silenzioso: il
  /// chiamante ha già rifiutato quel caso, se ci arriva è un bug.
  ///
  /// Come in [replaceMetrics], `metricsVersion` viene riportato a
  /// [SessionMetrics.currentVersion] e NON incrementato: è la versione di
  /// *formato* del blob, quella che `SessionMetrics.fromJson(version:)` usa
  /// per decidere come leggerlo — un valore più alto di `currentVersion`
  /// farebbe sparire la sessione da Home e Storico
  /// (`UnsupportedMetricsVersion`). Vale lo stesso per `trackVersion`, che
  /// db.dart documenta come versione di formato del blob traccia. La
  /// revisione la marca `clientUpdatedAt`.
  ///
  /// Come [insertFullSessionEncoded], prende i blob **già serializzati**:
  /// il ricalcolo di un crop gira in `Isolate.run`, e l'isolate UI non paga
  /// né l'encode né la copia di metriche e traccia.
  Future<void> replaceTrackAndMetricsEncoded({
    required String id,
    required DateTime startedAt,
    required int durationS,
    required String metricsJson,
    required String trackJson,
    required int cropFromMs,
    required int cropToMs,
  }) async {
    final int written =
        await (update(sessions)
              ..where((t) => t.id.equals(id) & t.publishedAt.isNull()))
            .write(
              SessionsCompanion(
                startedAt: Value(startedAt),
                durationS: Value(durationS),
                metricsJson: Value(metricsJson),
                metricsVersion: const Value(SessionMetrics.currentVersion),
                trackJson: Value(trackJson),
                cropFromMs: Value(cropFromMs),
                cropToMs: Value(cropToMs),
                clientUpdatedAt: Value(DateTime.now()),
              ),
            );
    if (written == 0) {
      throw StateError('sessione $id inesistente o già pubblicata');
    }
  }

  /// Unico writer delle annotazioni di una sessione già registrata: spot
  /// (risolto all'ingest da `SessionEnricher` o scelto a mano dall'editor di
  /// Session Detail), note, feeling e snapshot condizioni. Prima di questo
  /// metodo l'unico writer di `spotId`/`spotName`/`notes` era il seed di
  /// debug, quindi `sessions.spot_id` restava sempre `NULL` e la classifica
  /// per spot era strutturalmente vuota (audit 13).
  ///
  /// Ogni parametro è un `Value<T>`: omesso = colonna intatta, `Value(null)` =
  /// colonna azzerata. Metriche e traccia non sono raggiungibili da qui — una
  /// sessione resta immutabile nei dati misurati (spec §4.2).
  Future<int> updateAnnotations({
    required String id,
    Value<String?> spotId = const Value.absent(),
    Value<String?> spotName = const Value.absent(),
    Value<String?> notes = const Value.absent(),
    Value<int?> feeling = const Value.absent(),
    Value<String?> conditionsJson = const Value.absent(),
    Value<DateTime?> clientUpdatedAt = const Value.absent(),
  }) {
    return (update(sessions)..where((t) => t.id.equals(id))).write(
      SessionsCompanion(
        spotId: spotId,
        spotName: spotName,
        notes: notes,
        feeling: feeling,
        conditionsJson: conditionsJson,
        clientUpdatedAt: clientUpdatedAt,
      ),
    );
  }

  /// Unico punto di scrittura dei metadati del **diario** (notes/feeling/
  /// visibility + link gear). `gearIds == null` lascia i link intatti; una
  /// lista (anche vuota) li sostituisce. Transazione: mezzo salvataggio —
  /// note scritte e gear ancora quello vecchio — non è uno stato ammesso.
  ///
  /// `feeling: null` significa "non toccare la colonna"; per **azzerare** la
  /// sensazione serve `clearFeeling: true` (review E4.5 round 1, rilievo 2).
  /// Senza il flag il chip della sensazione era un'affordance finta: si
  /// deselezionava, il salvataggio non scriveva nulla e al rientro nella
  /// schermata il vecchio valore tornava acceso.
  ///
  /// Distinto da [updateAnnotations], che è il writer di ciò che scrive
  /// l'app (spot risolto, snapshot condizioni) e non conosce né visibilità
  /// né gear.
  Future<void> updateMeta(
    String id, {
    String? notes,
    int? feeling,
    bool clearFeeling = false,
    String? visibility,
    List<String>? gearIds,
    required DateTime now,
  }) {
    assert(
      !(clearFeeling && feeling != null),
      'clearFeeling azzera la colonna: passare anche un feeling è ambiguo.',
    );
    return transaction(() async {
      await (update(sessions)..where((t) => t.id.equals(id))).write(
        SessionsCompanion(
          notes: notes == null ? const Value.absent() : Value(notes),
          feeling: clearFeeling
              ? const Value<int?>(null)
              : (feeling == null ? const Value.absent() : Value(feeling)),
          visibility: visibility == null
              ? const Value.absent()
              : Value(visibility),
          clientUpdatedAt: Value(now),
        ),
      );
      if (gearIds != null) {
        await (delete(sessionGear)..where((t) => t.sessionId.equals(id))).go();
        for (final String gearId in gearIds) {
          await into(sessionGear).insert(
            SessionGearCompanion.insert(sessionId: id, gearId: gearId),
          );
        }
      }
    });
  }

  /// Sessioni a cui manca ancora lo spot risolto **o** lo snapshot
  /// condizioni, dalla più recente. È la coda di riprova di
  /// `SessionEnricher`: l'arricchimento gira all'ingest, quando il telefono
  /// è spesso senza dati (watch sincronizzato in spiaggia), e senza questa
  /// query un fallimento di rete lasciava la sessione senza spot né
  /// condizioni per sempre — nessun retry, nessuna coda (fix round 1,
  /// Rilievo 1).
  ///
  /// [limit] tiene il costo della riprova bounded: un utente con anni di
  /// sessioni mai risolte (spot troppo lontano da qualunque riga di `spots`)
  /// non deve pagare una chiamata di rete per ognuna a ogni foreground.
  Future<List<String>> idsNeedingEnrichment({int limit = 20}) async {
    final List<TypedResult> rows =
        await (selectOnly(sessions)
              ..addColumns([sessions.id])
              ..where(sessions.spotId.isNull() |
                  sessions.conditionsJson.isNull() |
                  // Righe scritte prima di N222: il blob metriche è di un
                  // formato precedente a `wind`, quindi le manovre non
                  // possono essere etichettate col vento reale. Solo se non
                  // pubblicate: le pubblicate sono immutabili e resterebbero
                  // in coda per sempre. Dopo il backfill la riga passa a
                  // `currentVersion` ed esce da qui.
                  (sessions.publishedAt.isNull() &
                      sessions.metricsVersion.isSmallerThanValue(
                        SessionMetrics.currentVersion,
                      )))
              ..orderBy([OrderingTerm.desc(sessions.startedAt)])
              ..limit(limit))
            .get();
    return [for (final TypedResult r in rows) r.read(sessions.id)!];
  }

  Stream<List<SessionRow>> watchSessions() => (select(sessions)
        ..orderBy([(t) => OrderingTerm.desc(t.startedAt)]))
      .watch();

  /// `raw_payload_json IS NOT NULL` come colonna proiettata di [_metaColumns]
  /// (vedi [SessionMeta.hasRaw]). Istanza unica: [TypedResult.read] ritrova il
  /// valore a partire dall'espressione con cui la query è stata costruita.
  late final Expression<bool> _hasRawColumn = sessions.rawPayloadJson.isNotNull();

  List<Expression<Object>> get _metaColumns => [
        sessions.id, sessions.sport, sessions.startedAt, sessions.durationS,
        sessions.spotName, sessions.spotId, sessions.notes, sessions.feeling,
        sessions.metricsJson, sessions.metricsVersion, sessions.trackVersion,
        sessions.visibility, sessions.publishedAt, sessions.clientUpdatedAt,
        sessions.syncStatus, sessions.syncError, sessions.publishedByUserId,
        sessions.conditionsJson, sessions.deviceModel, _hasRawColumn,
      ];

  SessionMeta _metaFromRow(TypedResult r) => SessionMeta(
        id: r.read(sessions.id)!,
        sport: r.readWithConverter(sessions.sport)!,
        startedAt: r.read(sessions.startedAt)!,
        durationS: r.read(sessions.durationS)!,
        spotName: r.read(sessions.spotName),
        spotId: r.read(sessions.spotId),
        notes: r.read(sessions.notes),
        feeling: r.read(sessions.feeling),
        metricsJson: r.read(sessions.metricsJson)!,
        metricsVersion: r.read(sessions.metricsVersion)!,
        trackVersion: r.read(sessions.trackVersion)!,
        visibility: r.read(sessions.visibility)!,
        publishedAt: r.read(sessions.publishedAt),
        clientUpdatedAt: r.read(sessions.clientUpdatedAt),
        syncStatus: r.read(sessions.syncStatus)!,
        syncError: r.read(sessions.syncError),
        publishedByUserId: r.read(sessions.publishedByUserId),
        conditionsJson: r.read(sessions.conditionsJson),
        deviceModel: r.read(sessions.deviceModel),
        hasRaw: r.read(_hasRawColumn) ?? false,
      );

  /// Lista reattiva senza `track_json` (A39). Sostituisce [watchSessions]
  /// per ogni consumer: la vecchia query resta solo per i test legacy.
  Stream<List<SessionMeta>> watchSessionMetas() => (selectOnly(sessions)
        ..addColumns(_metaColumns)
        ..orderBy([OrderingTerm.desc(sessions.startedAt)]))
      .watch()
      .map((rows) => rows.map(_metaFromRow).toList());

  /// Sessioni la cui pubblicazione è finita in dead-letter (`syncStatus =
  /// 'failed'`, A44), dalla più recente. Lettura della superficie di sync
  /// (E4.18): quello stato esiste dal dead-letter di E1.5 ed è mostrato da
  /// E1.6, ma solo dentro il dettaglio di quella sessione — chi non lo
  /// riapre non sa che è ferma.
  Future<List<SessionMeta>> failedMetas() async {
    final List<TypedResult> rows =
        await (selectOnly(sessions)
              ..addColumns(_metaColumns)
              ..where(sessions.syncStatus.equals('failed'))
              ..orderBy([OrderingTerm.desc(sessions.startedAt)]))
            .get();
    return [for (final TypedResult r in rows) _metaFromRow(r)];
  }

  /// Metadati di una sessione senza il blob traccia (N267).
  Future<SessionMeta?> metaById(String id) async {
    final TypedResult? r = await (selectOnly(sessions)
          ..addColumns(_metaColumns)
          ..where(sessions.id.equals(id)))
        .getSingleOrNull();
    return r == null ? null : _metaFromRow(r);
  }

  /// Solo il blob traccia (per gzip/upload, thumbnail, dettaglio).
  Future<String?> trackJsonById(String id) async {
    final TypedResult? r = await (selectOnly(sessions)
          ..addColumns([sessions.trackJson])
          ..where(sessions.id.equals(id)))
        .getSingleOrNull();
    return r?.read(sessions.trackJson);
  }

  /// Solo il payload grezzo del watch e la finestra dell'ultimo crop — la
  /// colonna più grande della tabella, letta unicamente da chi il crop lo fa
  /// davvero (`SessionRepository.rawSession`/`reanalyze`) e una sola volta
  /// per operazione.
  ///
  /// `null` sia per la sessione inesistente sia per quella scritta senza raw
  /// (righe pre-v4 e righe scaricate dal server): per il chiamante i due casi
  /// sono lo stesso, «di questa sessione non esiste una registrazione da
  /// ritagliare».
  Future<({String json, int? cropFromMs, int? cropToMs})?> rawPayloadById(
    String id,
  ) async {
    final TypedResult? r = await (selectOnly(sessions)
          ..addColumns([
            sessions.rawPayloadJson,
            sessions.cropFromMs,
            sessions.cropToMs,
          ])
          ..where(sessions.id.equals(id)))
        .getSingleOrNull();
    final String? json = r?.read(sessions.rawPayloadJson);
    if (json == null) return null;
    return (
      json: json,
      cropFromMs: r!.read(sessions.cropFromMs),
      cropToMs: r.read(sessions.cropToMs),
    );
  }

  /// Dopo la cancellazione dell'account: le sessioni registrate restano sul
  /// telefono (sono dati dell'utente, e il tracking funziona senza login,
  /// spec §8), ma perdono ogni riferimento a una pubblicazione che sul
  /// server non esiste più. Ritorna il numero di righe aggiornate.
  Future<int> forgetRemoteState() => update(sessions).write(
        const SessionsCompanion(
          syncStatus: Value('local'),
          publishedAt: Value(null),
          publishedByUserId: Value(null),
        ),
      );
}
