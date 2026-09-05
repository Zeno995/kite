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
  const IngestOutcome({required this.summary, required this.metricsJson, required this.trackJson});
  final SessionSummary summary;
  final String metricsJson;
  final String trackJson;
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
    try {
      final WatchPayload payload = WatchPayload.fromJson(json);
      final result = analyzeSession(payload);
      return IngestOutcome(
        summary: payload.summary,
        metricsJson: jsonEncode(result.metrics.toJson()),
        trackJson: encodeTrackCompact(result.cleanedTrack),
      );
    } on TypeError catch (e) {
      // TypeError non è trasferibile fra isolate (diventerebbe un
      // RemoteError opaco): lo traduciamo in una FormatException che
      // `watch_sync.dart` mappa già su `malformed_payload`.
      throw FormatException('payload watch malformato: $e');
    }
  }

  Future<String> ingestWatchPayload(Map<String, dynamic> json) async {
    final IngestOutcome out = await Isolate.run(() => analyzeForIngest(json));
    await db.sessionDao.insertFullSessionEncoded(
      summary: out.summary,
      metricsJson: out.metricsJson,
      trackJson: out.trackJson,
    );
    onIngested?.call(out.summary.id);
    return out.summary.id;
  }
}
