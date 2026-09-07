import 'dart:convert';
import 'dart:isolate';

import '../core/kite_log.dart';
import '../domain/imu_window.dart';
import '../domain/jump.dart';
import '../domain/session_conditions.dart';
import '../domain/session_metrics.dart';
import '../domain/session_summary.dart';
import '../domain/track_codec.dart';
import '../domain/track_point.dart';
import '../domain/watch_payload.dart';
import '../metrics/metrics_engine.dart';
import 'db.dart';

/// Risultato serializzato dell'analisi, unico oggetto che attraversa il
/// confine dell'isolate (solo stringhe e valori primitivi).
class IngestOutcome {
  const IngestOutcome({
    required this.summary,
    this.metricsJson,
    this.trackJson,
    this.rawPayloadJson,
  });
  final SessionSummary summary;
  final String? metricsJson;
  final String? trackJson;

  /// Il payload del watch così com'è arrivato, ri-serializzato dentro
  /// l'isolate: è la sola base da cui un crop può rifare le metriche.
  final String? rawPayloadJson;

  /// N231: nessun campione nel payload — niente da persistere, solo l'id per
  /// l'ack verso il watch (una sessione 0:00/0 km sarebbe un dato inventato).
  bool get isEmpty => metricsJson == null;
}

/// Registrazione grezza di una sessione: il `WatchPayload` originale più la
/// finestra dell'ultimo crop applicato (`null` = sessione intera). È la base
/// dell'editor di crop (E4.10): ogni ricalcolo riparte da qui, mai dalla
/// traccia già tagliata.
class RawSession {
  const RawSession({
    required this.payload,
    required this.cropFromMs,
    required this.cropToMs,
  });

  final WatchPayload payload;
  final int? cropFromMs;
  final int? cropToMs;

  /// Durata dell'intera registrazione (ms), cioè l'estensione massima
  /// selezionabile.
  int get durationMs => payload.summary.durationS * 1000;
}

/// Pipeline di ingest: payload JSON dal watch → parse (con controllo schema)
/// → motore metriche → persistenza locale. Idempotente sull'id sessione.
/// Parse + analisi + encode girano in `Isolate.run` (A42): una sessione di
/// 4 h non blocca più l'isolate UI per l'intera pipeline.
class SessionRepository {
  SessionRepository(this.db);

  final KiteDb db;

  /// Notifica post-persistenza (E1.10 vi aggancia l'arricchimento spot/
  /// condizioni). Mai invocata se l'insert è stato ignorato per id duplicato?
  /// Sì, invocata comunque: l'arricchimento è idempotente.
  void Function(String sessionId)? onIngested;

  static IngestOutcome analyzeForIngest(Map<String, dynamic> json) {
    // Solo il parse è "payload rotto": `WatchPayload.validated` traduce
    // TypeError/FormatException in `MalformedPayloadError`, che attraversa il
    // confine dell'isolate senza degradare a RemoteError e che
    // `watch_sync.dart` mappa su `malformed_payload` (A32).
    final WatchPayload payload = WatchPayload.validated(json);
    if (payload.track.isEmpty && payload.jumpsOnDevice.isEmpty) {
      return IngestOutcome(summary: payload.summary);
    }
    // Da qui in poi il payload è strutturalmente sano: un errore in
    // `analyzeSession`/encode è un bug nostro, NON un payload malformato, e
    // risale non tradotto — lato iOS resta un guasto transitorio e il file
    // non viene messo in quarantena né ackato.
    final result = analyzeSession(payload);
    return IngestOutcome(
      summary: payload.summary,
      metricsJson: jsonEncode(result.metrics.toJson()),
      trackJson: encodeTrackCompact(result.cleanedTrack),
      rawPayloadJson: jsonEncode(json),
    );
  }

  Future<String> ingestWatchPayload(Map<String, dynamic> json) async {
    final IngestOutcome out = await Isolate.run(() => analyzeForIngest(json));
    if (out.isEmpty) {
      // N231: ack idempotente — il watch rilascia l'outbox, ma non c'è
      // nessuna riga da scrivere né arricchimento da notificare.
      return out.summary.id;
    }
    await db.sessionDao.insertFullSessionEncoded(
      summary: out.summary,
      metricsJson: out.metricsJson!,
      trackJson: out.trackJson!,
      rawPayloadJson: out.rawPayloadJson,
    );
    onIngested?.call(out.summary.id);
    return out.summary.id;
  }

  /// Payload grezzo della sessione, `null` se la sessione non esiste o è
  /// stata scritta senza raw — le righe importate prima dello schema v4 e
  /// quelle scaricate dal server. Per loro il crop non è disponibile: mai
  /// ricostruito per stima dalla traccia già pulita.
  Future<RawSession?> rawSession(String id) async {
    final SessionRow? row = await db.sessionDao.sessionById(id);
    final String? raw = row?.rawPayloadJson;
    if (row == null || raw == null) return null;
    return RawSession(
      payload: WatchPayload.fromJson(
        (jsonDecode(raw) as Map).cast<String, dynamic>(),
      ),
      cropFromMs: row.cropFromMs,
      cropToMs: row.cropToMs,
    );
  }

  /// Ricalcola metriche e traccia sul sottoinsieme `[fromMs, toMs]` del
  /// payload grezzo (spec §3 "editing/crop tracce", §8). Riallinea i `tMs` a
  /// zero e sposta `startedAt`, così replay, dettaglio e feed restano
  /// coerenti fra loro.
  ///
  /// Rifiuta le sessioni pubblicate: sono immutabili (spec §4.2). Il
  /// percorso è `unpublishSession` (E4.7) → crop → ripubblicazione.
  Future<void> reanalyze(
    String id, {
    required int fromMs,
    required int toMs,
  }) async {
    if (toMs <= fromMs) {
      throw ArgumentError.value(toMs, 'toMs', 'deve essere > fromMs ($fromMs)');
    }
    final SessionRow? row = await db.sessionDao.sessionById(id);
    if (row == null) throw StateError('sessione $id inesistente');
    if (row.publishedAt != null || row.syncStatus != 'local') {
      throw StateError(
        'sessione $id già pubblicata: immutabile (spec §4.2)',
      );
    }
    final RawSession? raw = await rawSession(id);
    if (raw == null) throw StateError('payload grezzo assente per $id');

    final WatchPayload cropped = _crop(raw.payload, fromMs, toMs);
    final ({SessionMetrics metrics, List<TrackPoint> cleanedTrack}) result =
        analyzeSession(
      cropped,
      // Il vento è già stato risolto per questa sessione: senza ripassarlo
      // il ricalcolo perderebbe `wind`, le etichette tack/gybe e la bolina,
      // e `SessionEnricher` non rimetterebbe la riga in coda (spot e
      // condizioni ci sono già). Un crop non deve far dimenticare un dato
      // che l'app conosce.
      forecastWindFromDeg: _forecastWindFromDeg(id, row.conditionsJson),
    );
    await db.sessionDao.replaceTrackAndMetrics(
      id: id,
      startedAt: cropped.summary.startedAt,
      durationS: cropped.summary.durationS,
      metrics: result.metrics,
      cleanedTrack: result.cleanedTrack,
      cropFromMs: fromMs,
      cropToMs: toMs,
    );
  }

  /// `null` quando le condizioni non ci sono o non sono leggibili: il
  /// ricalcolo prosegue senza vento (metriche assenti, mai stimate).
  double? _forecastWindFromDeg(String sessionId, String? conditionsJson) {
    if (conditionsJson == null) return null;
    try {
      return SessionConditions.fromJson(
        (jsonDecode(conditionsJson) as Map).cast<String, dynamic>(),
      ).dirDeg.toDouble();
    } catch (e, st) {
      KiteLog.w(
        'sessions',
        'condizioni illeggibili per $sessionId: crop ricalcolato senza vento',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }

  /// Sottoinsieme del payload nella finestra `[fromMs, toMs]`, con tutti i
  /// tempi riportati a zero. `baroAvailable` e gli estremi di quota delle
  /// finestre IMU viaggiano intatti: senza il primo il motore crederebbe di
  /// avere altezze misurate su un watch senza barometro, senza i secondi
  /// `refineJumps` perderebbe la baseline pre-stacco (N315).
  static WatchPayload _crop(WatchPayload full, int fromMs, int toMs) {
    bool inRange(int t) => t >= fromMs && t <= toMs;
    return WatchPayload(
      summary: SessionSummary(
        id: full.summary.id,
        sport: full.summary.sport,
        startedAt: full.summary.startedAt.add(Duration(milliseconds: fromMs)),
        durationS: (toMs - fromMs) ~/ 1000,
        baroAvailable: full.summary.baroAvailable,
      ),
      track: [
        for (final TrackPoint p in full.track)
          if (inRange(p.tMs))
            TrackPoint(
              tMs: p.tMs - fromMs,
              lat: p.lat,
              lon: p.lon,
              speedMs: p.speedMs,
              accuracyM: p.accuracyM,
              baroAltM: p.baroAltM,
            ),
      ],
      imu: [
        for (final ImuWindow w in full.imu)
          if (inRange(w.tMs))
            ImuWindow(
              tMs: w.tMs - fromMs,
              vertPeakG: w.vertPeakG,
              vertRmsG: w.vertRmsG,
              baroAltM: w.baroAltM,
              baroMinAltM: w.baroMinAltM,
              baroMaxAltM: w.baroMaxAltM,
            ),
      ],
      jumpsOnDevice: [
        for (final Jump j in full.jumpsOnDevice)
          if (inRange(j.tTakeoffMs))
            Jump(
              tTakeoffMs: j.tTakeoffMs - fromMs,
              airtimeMs: j.airtimeMs,
              heightM: j.heightM,
              landingPeakG: j.landingPeakG,
            ),
      ],
    );
  }
}
