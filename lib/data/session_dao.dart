import 'dart:convert';

import 'package:drift/drift.dart';

import '../domain/session_metrics.dart';
import '../domain/session_summary.dart';
import '../domain/sport.dart';
import '../domain/track_codec.dart';
import '../domain/track_point.dart';
import 'db.dart';

part 'session_dao.g.dart';

/// Riga `Sessions` senza `trackJson`: tutto ciò che lista, Home, sync dei
/// metadati e dettaglio (prima di aprire la traccia) leggono. Il blob della
/// traccia (~1,3 MB per 3 h) viaggia solo via [SessionDao.trackJsonById] e
/// [SessionDao.sessionById].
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
  }) => insertFullSessionEncoded(
    summary: summary,
    metricsJson: jsonEncode(metrics.toJson()),
    trackJson: encodeTrackCompact(cleanedTrack),
    spotName: spotName,
    notes: notes,
  );

  /// Variante con blob già serializzati (da un `Isolate.run`): l'isolate UI
  /// non paga né l'encode né la copia degli oggetti.
  Future<void> insertFullSessionEncoded({
    required SessionSummary summary,
    required String metricsJson,
    required String trackJson,
    String? spotName,
    String? notes,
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
      ),
      mode: InsertMode.insertOrIgnore,
    );
  }

  Future<List<SessionRow>> allSessions() => (select(sessions)
        ..orderBy([(t) => OrderingTerm.desc(t.startedAt)]))
      .get();

  Future<SessionRow?> sessionById(String id) =>
      (select(sessions)..where((t) => t.id.equals(id))).getSingleOrNull();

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
              ..where(sessions.spotId.isNull() | sessions.conditionsJson.isNull())
              ..orderBy([OrderingTerm.desc(sessions.startedAt)])
              ..limit(limit))
            .get();
    return [for (final TypedResult r in rows) r.read(sessions.id)!];
  }

  Stream<List<SessionRow>> watchSessions() => (select(sessions)
        ..orderBy([(t) => OrderingTerm.desc(t.startedAt)]))
      .watch();

  List<Expression<Object>> get _metaColumns => [
        sessions.id, sessions.sport, sessions.startedAt, sessions.durationS,
        sessions.spotName, sessions.spotId, sessions.notes, sessions.feeling,
        sessions.metricsJson, sessions.metricsVersion, sessions.trackVersion,
        sessions.visibility, sessions.publishedAt, sessions.clientUpdatedAt,
        sessions.syncStatus, sessions.syncError, sessions.publishedByUserId,
        sessions.conditionsJson,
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
      );

  /// Lista reattiva senza `track_json` (A39). Sostituisce [watchSessions]
  /// per ogni consumer: la vecchia query resta solo per i test legacy.
  Stream<List<SessionMeta>> watchSessionMetas() => (selectOnly(sessions)
        ..addColumns(_metaColumns)
        ..orderBy([OrderingTerm.desc(sessions.startedAt)]))
      .watch()
      .map((rows) => rows.map(_metaFromRow).toList());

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
}
