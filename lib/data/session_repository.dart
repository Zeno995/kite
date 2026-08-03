import '../domain/watch_payload.dart';
import '../metrics/metrics_engine.dart';
import 'db.dart';

/// Pipeline di ingest: payload JSON dal watch → parse (con controllo schema)
/// → motore metriche → persistenza locale. Idempotente sull'id sessione.
class SessionRepository {
  final KiteDb db;

  SessionRepository(this.db);

  Future<String> ingestWatchPayload(Map<String, dynamic> json) async {
    final payload = WatchPayload.fromJson(json);
    final result = analyzeSession(payload);
    await db.sessionDao.insertFullSession(
      summary: payload.summary,
      metrics: result.metrics,
      cleanedTrack: result.cleanedTrack,
    );
    return payload.summary.id;
  }
}
