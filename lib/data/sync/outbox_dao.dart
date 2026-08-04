import 'package:drift/drift.dart';

import '../db.dart';

part 'outbox_dao.g.dart';

/// Drift accessor for [SyncOutbox] (schema added in T2). Not registered in
/// `KiteDb`'s `@DriftDatabase(daos: [...])` list — [SyncService] constructs
/// it directly (`OutboxDao(db)`), same as any other standalone
/// `DatabaseAccessor`; there's no second consumer that would benefit from a
/// `db.outboxDao` convenience getter.
@DriftAccessor(tables: [SyncOutbox])
class OutboxDao extends DatabaseAccessor<KiteDb> with _$OutboxDaoMixin {
  OutboxDao(super.db);

  /// Queues a new entry, due immediately (`nextRetryAt` unset — [dueEntries]
  /// treats a null `nextRetryAt` as "due now").
  Future<void> enqueue({
    required String kind,
    required String refId,
    required DateTime now,
  }) => into(syncOutbox).insert(
    SyncOutboxCompanion.insert(kind: kind, refId: refId, createdAt: now),
  );

  /// Any already-queued entry of this exact `(kind, refId)` pair — used by
  /// `SyncService.publishSession` to avoid enqueueing a second
  /// `publish_session` entry for a session that's already queued (double-tap
  /// idempotence), without needing a DB-level uniqueness constraint.
  Future<SyncOutboxData?> pendingFor({
    required String kind,
    required String refId,
  }) => (select(
    syncOutbox,
  )..where((t) => t.kind.equals(kind) & t.refId.equals(refId))).getSingleOrNull();

  /// Entries ready to be attempted now, FIFO by insertion order — a null
  /// `nextRetryAt` (fresh entry, never failed) is always due; a set one is
  /// due once it's not in the future.
  Future<List<SyncOutboxData>> dueEntries(DateTime now) =>
      (select(syncOutbox)
            ..where((t) => t.nextRetryAt.isNull() | t.nextRetryAt.isSmallerOrEqualValue(now))
            ..orderBy([(t) => OrderingTerm.asc(t.id)]))
          .get();

  /// Records a failed attempt: bump [attempts], push [nextRetryAt] out by
  /// the worker's backoff delay, remember [lastError] for diagnostics.
  Future<void> recordFailedAttempt({
    required int id,
    required int attempts,
    required DateTime nextRetryAt,
    required String lastError,
  }) => (update(syncOutbox)..where((t) => t.id.equals(id))).write(
    SyncOutboxCompanion(
      attempts: Value(attempts),
      nextRetryAt: Value(nextRetryAt),
      lastError: Value(lastError),
    ),
  );

  /// Ack-after-persist: removed only once every remote step for this entry
  /// has completed (mirrors fase 1b's watch-ingest ack contract).
  Future<void> remove(int id) => (delete(syncOutbox)..where((t) => t.id.equals(id))).go();
}
