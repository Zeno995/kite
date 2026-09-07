import 'dart:convert';
import 'dart:isolate';

import '../domain/session_summary.dart';
import '../domain/track_codec.dart';
import '../domain/watch_payload.dart';
import '../metrics/metrics_engine.dart';
import 'db.dart';

/// Risultato serializzato dell'analisi, unico oggetto che attraversa il
/// confine dell'isolate (solo stringhe e valori primitivi).
class IngestOutcome {
  const IngestOutcome({required this.summary, this.metricsJson, this.trackJson});
  final SessionSummary summary;
  final String? metricsJson;
  final String? trackJson;

  /// N231: nessun campione nel payload — niente da persistere, solo l'id per
  /// l'ack verso il watch (una sessione 0:00/0 km sarebbe un dato inventato).
  bool get isEmpty => metricsJson == null;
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
    );
    onIngested?.call(out.summary.id);
    return out.summary.id;
  }
}
