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
  /// treats a null `nextRetryAt` as "due now"). [userId] è il proprietario
  /// dell'operazione, catturato al momento dell'accodamento (N142): al drain
  /// il worker confronta quel valore con l'utente loggato invece di caricare
  /// la sessione di un altro account.
  Future<void> enqueue({
    required String kind,
    required String refId,
    required DateTime now,
    String? userId,
  }) => into(syncOutbox).insert(
    SyncOutboxCompanion.insert(
      kind: kind,
      refId: refId,
      createdAt: now,
      userId: Value(userId),
    ),
  );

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

  /// Rende l'entry di nuovo esigibile subito, azzerando l'attesa scritta da
  /// [recordFailedAttempt]. Usata quando l'attesa non ha più senso: l'entry
  /// parcheggiata per un mismatch di proprietario e l'account giusto è
  /// tornato (N142).
  Future<void> markDueNow(int id) =>
      (update(syncOutbox)..where((t) => t.id.equals(id)))
          .write(const SyncOutboxCompanion(nextRetryAt: Value(null)));

  /// Istante del prossimo tentativo utile: `null` a coda vuota, [now] se
  /// esiste almeno un'entry mai fallita, altrimenti il minimo `nextRetryAt`.
  Future<DateTime?> nextDueAt(DateTime now) async {
    final List<SyncOutboxData> all = await select(syncOutbox).get();
    if (all.isEmpty) return null;
    DateTime? min;
    for (final SyncOutboxData e in all) {
      final DateTime due = e.nextRetryAt ?? now;
      if (min == null || due.isBefore(min)) min = due;
    }
    return min!.isBefore(now) ? now : min;
  }

  /// Entry più vecchia ancora in coda per questa coppia `(kind, refId)`,
  /// `null` se non ce n'è nessuna. Serve alla deduplica di
  /// `update_session_meta` (A20): quel push manda sempre lo stato locale
  /// corrente, quindi una seconda entry sarebbe un reinvio identico.
  Future<SyncOutboxData?> pendingFor({
    required String kind,
    required String refId,
  }) => (select(syncOutbox)
        ..where((t) => t.kind.equals(kind) & t.refId.equals(refId))
        ..orderBy([(t) => OrderingTerm.asc(t.id)])
        ..limit(1))
      .getSingleOrNull();

  /// `refId` di ogni entry ancora in coda per questo `kind`, in attesa o in
  /// backoff. Serve al pull (review E4.4, rilievo 1): un gear con una
  /// cancellazione ancora da drenare non va reinserito in locale da
  /// `upsertPulledGear`, altrimenti riappare nel quiver ogni volta che il
  /// pull vince la corsa contro il drain (entrambi partiti `unawaited` dallo
  /// stesso evento auth, `supabase_providers.dart`).
  Future<Set<String>> refIdsOfKind(String kind) async {
    final List<SyncOutboxData> rows =
        await (select(syncOutbox)..where((t) => t.kind.equals(kind))).get();
    return {for (final SyncOutboxData r in rows) r.refId};
  }

  /// Ogni entry ancora in coda, dalla più vecchia — in attesa, in backoff o
  /// parcheggiata. È la lettura su cui la superficie di sync (E4.18) risponde
  /// a "c'è qualcosa che non è ancora passato?": [dueEntries] non basta,
  /// perché un'entry parcheggiata a +24 h è esattamente quella che l'utente
  /// deve poter vedere, e [count] dà un numero senza dire di che cosa.
  Future<List<SyncOutboxData>> allEntries() =>
      (select(syncOutbox)..orderBy([(t) => OrderingTerm.asc(t.id)])).get();

  /// Ack-after-persist: removed only once every remote step for this entry
  /// has completed (mirrors fase 1b's watch-ingest ack contract).
  Future<void> remove(int id) => (delete(syncOutbox)..where((t) => t.id.equals(id))).go();

  /// Svuota la coda. Unico chiamante: la cancellazione account — ogni entry
  /// punta a un utente che non esiste più, ritentarla produrrebbe solo 401.
  Future<int> clearAll() => delete(syncOutbox).go();

  /// Numero di operazioni ancora in coda. Usato solo dalla diagnostica
  /// allegata alle richieste di supporto.
  Future<int> count() async =>
      (await (selectOnly(syncOutbox)..addColumns([syncOutbox.id.count()]))
              .getSingle())
          .read(syncOutbox.id.count()) ??
      0;

  /// Elimina ogni entry di questa coppia `(kind, refId)` — la dead-letter e
  /// il riaccodamento manuale (`SyncService.retryFailed`/`discardFailed`)
  /// non devono mai lasciare indietro un duplicato.
  Future<void> removeByRef({required String kind, required String refId}) =>
      (delete(syncOutbox)..where((t) => t.kind.equals(kind) & t.refId.equals(refId))).go();

  /// Toglie ogni entry riferita a [refId] (usato da `unpublishSession`:
  /// un publish/update pendente per una sessione che sta per essere
  /// cancellata remotamente non deve più partire).
  Future<void> removeFor({required String refId}) =>
      (delete(syncOutbox)..where((t) => t.refId.equals(refId))).go();
}
