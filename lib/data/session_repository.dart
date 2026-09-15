import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show visibleForTesting;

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
import 'session_dao.dart';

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
  /// selezionabile: è lo stesso valore contro cui [SessionRepository.reanalyze]
  /// valida la finestra, così l'editor non può proporre un intervallo che il
  /// ricalcolo poi rifiuta.
  int get durationMs => recordingExtentMs(payload);
}

/// Estensione della registrazione (ms): la durata dichiarata dal watch, mai
/// inferiore all'ultimo campione presente. I due valori normalmente
/// coincidono; l'orologio della traccia può però essere sfasato rispetto al
/// confine di secondo (`ImuAggregator` allinea le finestre IMU, i fix GPS
/// arrivano quando arrivano), e un campione registrato non deve mai cadere
/// fuori dall'intervallo selezionabile.
int recordingExtentMs(WatchPayload p) {
  var extent = p.summary.durationS * 1000;
  for (final TrackPoint t in p.track) {
    if (t.tMs > extent) extent = t.tMs;
  }
  for (final ImuWindow w in p.imu) {
    if (w.tMs > extent) extent = w.tMs;
  }
  for (final Jump j in p.jumpsOnDevice) {
    final int end = j.tTakeoffMs + j.airtimeMs;
    if (end > extent) extent = end;
  }
  return extent;
}

/// Perché una finestra di crop è stata rifiutata. Entrambi i casi
/// scriverebbero nella riga numeri che nessuno ha misurato, ed è la stessa
/// regola che l'ingest applica a monte (N231: payload senza campioni →
/// nessuna riga, mai una sessione 0:00 / 0 km).
enum CropRejection {
  /// La finestra esce dalla registrazione. `durationS` verrebbe dalla
  /// finestra richiesta, quindi una coda senza dati si leggerebbe come
  /// tempo in acqua reale.
  outOfRange,

  /// Finestra dentro la registrazione ma senza nessun campione (buco GPS,
  /// watch in tasca): traccia e salti vuoti, distanza e velocità a 0.
  noSamples,
}

/// La sessione è già pubblicata, quindi immutabile (spec §4.2): l'unico
/// percorso è `unpublishSession` (E4.7) → crop → ripubblicazione. Ha un tipo
/// proprio perché la UI deve poter distinguere *questa* causa dalle altre
/// («sessione inesistente», «payload grezzo assente»): senza distinzione
/// l'utente riceverebbe l'invito a rimuovere dalla community anche quando la
/// community non c'entra nulla. Resta uno [StateError] — è pur sempre uno
/// stato della riga che rende illegale la chiamata — così i chiamanti che
/// già trattano il caso generico continuano a funzionare.
class SessionPublishedError extends StateError {
  SessionPublishedError(super.message);
}

/// Esito del ricalcolo su un intervallo, unico oggetto che attraversa il
/// confine dell'isolate (stringhe, primitivi, un enum e una data).
class CropOutcome {
  const CropOutcome({
    required this.recordingMs,
    this.rejection,
    this.startedAt,
    this.durationS,
    this.metricsJson,
    this.trackJson,
  });

  /// Estensione della registrazione grezza (ms), sempre valorizzata: serve
  /// anche al messaggio d'errore del rifiuto.
  final int recordingMs;
  final CropRejection? rejection;
  final DateTime? startedAt;
  final int? durationS;
  final String? metricsJson;
  final String? trackJson;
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
  ///
  /// Legge la sola colonna del raw (mai `SELECT *`) e la decodifica in
  /// `Isolate.run`: sono gli stessi MB di JSON dell'ingest, e l'editor di
  /// crop (E4.10) la chiama all'apertura.
  Future<RawSession?> rawSession(String id) async {
    final ({String json, int? cropFromMs, int? cropToMs})? raw =
        await db.sessionDao.rawPayloadById(id);
    if (raw == null) return null;
    final String json = raw.json;
    final WatchPayload payload = await Isolate.run(
      () => WatchPayload.fromJson(
        (jsonDecode(json) as Map).cast<String, dynamic>(),
      ),
    );
    return RawSession(
      payload: payload,
      cropFromMs: raw.cropFromMs,
      cropToMs: raw.cropToMs,
    );
  }

  /// Decodifica del raw, ritaglio, analisi ed encode dei due blob: tutto in
  /// un colpo solo perché è tutto ciò che deve girare fuori dall'isolate UI
  /// (A42, come [analyzeForIngest] — è la stessa pipeline sugli stessi MB).
  ///
  /// Non scrive e non legge il DB: prende il raw già letto e restituisce
  /// stringhe.
  static CropOutcome analyzeForCrop(
    String rawPayloadJson, {
    required int fromMs,
    required int toMs,
    required double? forecastWindFromDeg,
  }) {
    final WatchPayload full = WatchPayload.fromJson(
      (jsonDecode(rawPayloadJson) as Map).cast<String, dynamic>(),
    );
    final int recordingMs = recordingExtentMs(full);
    if (fromMs >= recordingMs || toMs > recordingMs) {
      return CropOutcome(
        recordingMs: recordingMs,
        rejection: CropRejection.outOfRange,
      );
    }
    final WatchPayload cropped = cropPayload(full, fromMs, toMs);
    // Stesso gate dell'ingest (N231): senza campioni non c'è niente da
    // misurare, e riscrivere la riga darebbe distanza e velocità a 0 come
    // se il rider fosse rimasto fermo.
    if (cropped.track.isEmpty && cropped.jumpsOnDevice.isEmpty) {
      return CropOutcome(
        recordingMs: recordingMs,
        rejection: CropRejection.noSamples,
      );
    }
    final ({SessionMetrics metrics, List<TrackPoint> cleanedTrack}) result =
        analyzeSession(cropped, forecastWindFromDeg: forecastWindFromDeg);
    return CropOutcome(
      recordingMs: recordingMs,
      startedAt: cropped.summary.startedAt,
      durationS: cropped.summary.durationS,
      metricsJson: jsonEncode(result.metrics.toJson()),
      trackJson: encodeTrackCompact(result.cleanedTrack),
    );
  }

  /// Ricalcola metriche e traccia sul sottoinsieme `[fromMs, toMs]` del
  /// payload grezzo (spec §3 "editing/crop tracce", §8). Riallinea i `tMs` a
  /// zero e sposta `startedAt`, così replay, dettaglio e feed restano
  /// coerenti fra loro.
  ///
  /// Rifiuta le sessioni pubblicate: sono immutabili (spec §4.2). Il
  /// percorso è `unpublishSession` (E4.7) → crop → ripubblicazione.
  ///
  /// Rifiuta anche ogni finestra che non è misurata per intero — più corta
  /// di un secondo, fuori dalla registrazione, o senza nessun campione: la
  /// riga verrebbe riscritta con la durata *richiesta* e metriche a zero,
  /// cioè lo stesso dato inventato che l'ingest scarta a monte (N231).
  /// L'estensione massima selezionabile è [RawSession.durationMs].
  Future<void> reanalyze(
    String id, {
    required int fromMs,
    required int toMs,
  }) async {
    if (fromMs < 0) {
      throw ArgumentError.value(fromMs, 'fromMs', 'deve essere >= 0');
    }
    if (toMs <= fromMs) {
      throw ArgumentError.value(toMs, 'toMs', 'deve essere > fromMs ($fromMs)');
    }
    if (toMs - fromMs < Duration.millisecondsPerSecond) {
      // `durationS` è troncato ai secondi: sotto il secondo la sessione
      // salvata direbbe 0:00 pur avendo dei campioni dentro.
      throw ArgumentError.value(
        toMs,
        'toMs',
        'finestra di ${toMs - fromMs} ms: la durata salvata sarebbe 0 s',
      );
    }
    final SessionMeta? row = await db.sessionDao.metaById(id);
    if (row == null) throw StateError('sessione $id inesistente');
    if (row.publishedAt != null || row.syncStatus != 'local') {
      throw SessionPublishedError(
        'sessione $id già pubblicata: immutabile (spec §4.2)',
      );
    }
    final ({String json, int? cropFromMs, int? cropToMs})? raw =
        await db.sessionDao.rawPayloadById(id);
    if (raw == null) throw StateError('payload grezzo assente per $id');

    final String rawJson = raw.json;
    // Il vento è già stato risolto per questa sessione: senza ripassarlo il
    // ricalcolo perderebbe `wind`, le etichette tack/gybe e la bolina, e
    // `SessionEnricher` non rimetterebbe la riga in coda (spot e condizioni
    // ci sono già). Un crop non deve far dimenticare un dato che l'app
    // conosce. La lettura è su un blob di poche centinaia di byte, quindi
    // resta qui e attraversa l'isolate come un `double`.
    final double? wind = _forecastWindFromDeg(id, row.conditionsJson);
    final CropOutcome out = await Isolate.run(
      () => analyzeForCrop(
        rawJson,
        fromMs: fromMs,
        toMs: toMs,
        forecastWindFromDeg: wind,
      ),
    );
    switch (out.rejection) {
      case CropRejection.outOfRange:
        throw ArgumentError.value(
          toMs,
          'toMs',
          'finestra [$fromMs, $toMs] fuori dalla registrazione di $id '
              '(0..${out.recordingMs} ms)',
        );
      case CropRejection.noSamples:
        throw ArgumentError.value(
          fromMs,
          'fromMs',
          'nessun campione in [$fromMs, $toMs] per $id: '
              'il ricalcolo scriverebbe metriche a zero',
        );
      case null:
        break;
    }
    await db.sessionDao.replaceTrackAndMetricsEncoded(
      id: id,
      startedAt: out.startedAt!,
      durationS: out.durationS!,
      metricsJson: out.metricsJson!,
      trackJson: out.trackJson!,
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
  ///
  /// Pubblica solo per il test che asserisce quel trasporto campione per
  /// campione: l'unico chiamante di produzione è [analyzeForCrop].
  @visibleForTesting
  static WatchPayload cropPayload(WatchPayload full, int fromMs, int toMs) {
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
