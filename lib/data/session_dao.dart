import 'dart:convert';

import 'package:drift/drift.dart';

import '../domain/session_metrics.dart';
import '../domain/session_summary.dart';
import '../domain/track_point.dart';
import 'db.dart';

part 'session_dao.g.dart';

@DriftAccessor(tables: [Sessions, GearItems, SessionGear])
class SessionDao extends DatabaseAccessor<KiteDb> with _$SessionDaoMixin {
  SessionDao(super.db);

  Future<void> insertFullSession({
    required SessionSummary summary,
    required SessionMetrics metrics,
    required List<TrackPoint> cleanedTrack,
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
        metricsJson: jsonEncode(metrics.toJson()),
        trackJson: jsonEncode(cleanedTrack.map((p) => p.toJson()).toList()),
      ),
      mode: InsertMode.insertOrReplace,
    );
  }

  Future<List<SessionRow>> allSessions() => (select(sessions)
        ..orderBy([(t) => OrderingTerm.desc(t.startedAt)]))
      .get();

  Future<SessionRow?> sessionById(String id) =>
      (select(sessions)..where((t) => t.id.equals(id))).getSingleOrNull();

  Stream<List<SessionRow>> watchSessions() => (select(sessions)
        ..orderBy([(t) => OrderingTerm.desc(t.startedAt)]))
      .watch();
}
