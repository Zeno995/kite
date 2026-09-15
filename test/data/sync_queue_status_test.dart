/// E4.18 — lettura dello stato della coda di sync, cioè la risposta a
/// "c'è qualcosa che non è ancora passato al server?".
///
/// Copre i tre `kind` che [SyncService] parcheggia invece di buttare via
/// (`delete_gear`, `delete_session_remote`, `update_session_meta`): l'intento
/// resta in coda con il suo `last_error`, ma finora nessuno lo leggeva. E le
/// sessioni in dead-letter (`syncStatus = 'failed'`, A44), che E1.6 mostra
/// solo dentro il dettaglio di quella sessione.
library;

import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/sync/outbox_dao.dart';
import 'package:kite/data/sync/sync_api.dart';
import 'package:kite/data/sync/sync_service.dart';
import 'package:kite/metrics/metrics_engine.dart';

import '../fixtures/fake_sync_api.dart';
import '../fixtures/synth.dart';

void main() {
  late KiteDb db;

  setUp(() => db = KiteDb(NativeDatabase.memory()));
  tearDown(() => db.close());

  final DateTime t0 = DateTime.utc(2026, 9, 15, 10);

  SyncService service(FakeSyncApi api, {String? userId = 'me'}) => SyncService(
    db: db,
    api: api,
    autoDrain: false,
    currentUserId: () => userId,
    now: () => t0,
  );

  Future<String> seedSession() async {
    final SynthSession s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
      spotName: 'Talamone',
    );
    return s.payload.summary.id;
  }

  Future<void> seedGear(String id) =>
      db.gearDao.insertGear(id: id, kind: 'wing', name: 'Slick', sizeLabel: '5.0');

  group('OutboxDao.allEntries', () {
    test('coda vuota: nessuna riga, nessun conteggio inventato', () async {
      expect(await OutboxDao(db).allEntries(), isEmpty);
    });

    test('ogni entry in ordine di accodamento, con motivo e attesa', () async {
      final OutboxDao dao = OutboxDao(db);
      await dao.enqueue(kind: 'delete_gear', refId: 'g1', now: t0, userId: 'me');
      await dao.enqueue(kind: 'publish_session', refId: 's1', now: t0, userId: 'me');
      final int firstId = (await dao.dueEntries(t0)).first.id;
      await dao.recordFailedAttempt(
        id: firstId,
        attempts: 0,
        nextRetryAt: t0.add(const Duration(hours: 24)),
        lastError: 'SyncPermanentException(42501): RLS',
      );

      final List<SyncOutboxData> rows = await dao.allEntries();

      expect([for (final SyncOutboxData r in rows) r.kind], [
        'delete_gear',
        'publish_session',
      ]);
      expect(rows.first.refId, 'g1');
      expect(rows.first.lastError, contains('42501'));
      // Drift rilegge l'epoch in ora locale: il confronto è sull'istante.
      expect(rows.first.nextRetryAt!.toUtc(), t0.add(const Duration(hours: 24)));
      // Mai tentata: nessun errore da mostrare, e non è un errore vuoto.
      expect(rows.last.lastError, isNull);
      expect(rows.last.attempts, 0);
    });
  });

  group('SyncService.queueStatus', () {
    test('niente in coda e niente di fermo: stato vuoto', () async {
      final SyncQueueStatus status = await service(FakeSyncApi()).queueStatus();
      expect(status.isEmpty, isTrue);
      expect(status.pending, isEmpty);
      expect(status.failedSessions, isEmpty);
      expect(status.total, 0);
    });

    test('una delete_gear parcheggiata è leggibile: cosa, conseguenza, motivo', () async {
      final FakeSyncApi api = FakeSyncApi();
      await seedGear('g1');
      final SyncService sync = service(api);
      await sync.deleteGear('g1');
      api.failNextCall(
        'deleteGear',
        const SyncPermanentException('42501', 'row-level security'),
      );
      await sync.drainOnce();

      final SyncQueueStatus status = await sync.queueStatus();

      expect(status.isEmpty, isFalse);
      expect(status.total, 1);
      final PendingSyncOp op = status.pending.single;
      expect(op.kind, kKindDeleteGear);
      expect(op.refId, 'g1');
      expect(op.label, isNotEmpty);
      expect(op.consequence, 'il gear resta fuori dal quiver');
      // In chiaro, non "errore generico".
      expect(op.lastError, contains('42501'));
      expect(op.nextRetryAt!.toUtc(), t0.add(kRemoteDeleteParkDelay));
    });

    test('una entry mai tentata non ha né motivo né conseguenza inventati', () async {
      final String id = await seedSession();
      final SyncService sync = service(FakeSyncApi());
      await sync.publishSession(id, 'public');

      final PendingSyncOp op = (await sync.queueStatus()).pending.single;

      expect(op.kind, 'publish_session');
      expect(op.lastError, isNull);
      expect(op.attempts, 0);
      // `publish_session` non viene parcheggiato: il suo fallimento
      // definitivo marca la riga `failed`, e quello lo dice `failedSessions`.
      expect(op.consequence, isNull);
    });

    test('una sessione in dead-letter compare anche a coda vuota', () async {
      final String id = await seedSession();
      final FakeSyncApi api = FakeSyncApi();
      api.failNextCall(
        'publishSession',
        const SyncPermanentException('23514', 'violates check max_jump_m'),
      );
      final SyncService sync = service(api);
      await sync.publishSession(id, 'public');
      await sync.drainOnce();

      final SyncQueueStatus status = await sync.queueStatus();

      expect(status.pending, isEmpty);
      final FailedPublish failed = status.failedSessions.single;
      expect(failed.sessionId, id);
      expect(failed.error, contains('23514'));
      expect(failed.startedAt, (await db.sessionDao.metaById(id))!.startedAt);
      expect(status.total, 1);
    });
  });

  group('SyncService.retryQueuedNow', () {
    test('rende esigibile subito una entry parcheggiata e la fa passare', () async {
      final FakeSyncApi api = FakeSyncApi();
      await seedGear('g1');
      final SyncService sync = service(api);
      await sync.deleteGear('g1');
      api.failNextCall(
        'deleteGear',
        const SyncPermanentException('42501', 'row-level security'),
      );
      await sync.drainOnce();
      expect(api.deletedGearIds, isEmpty);

      // Senza il riprova esplicito l'entry resta ferma fino a domani.
      await sync.drainOnce();
      expect(api.deletedGearIds, isEmpty);

      expect(await sync.retryQueuedNow(), SyncRetryOutcome.drained);

      expect(api.deletedGearIds, ['g1']);
      expect((await sync.queueStatus()).isEmpty, isTrue);
    });

    test('un riprova che fallisce di nuovo lascia l\'entry in coda col motivo nuovo', () async {
      final FakeSyncApi api = FakeSyncApi();
      await seedGear('g1');
      final SyncService sync = service(api);
      await sync.deleteGear('g1');
      api.failNextCall(
        'deleteGear',
        const SyncPermanentException('42501', 'row-level security'),
      );
      await sync.drainOnce();

      api.failNextCall(
        'deleteGear',
        const SyncPermanentException('42703', 'column does not exist'),
      );
      // Ha provato davvero: l'esito è `drained` anche quando la singola
      // entry fallisce di nuovo — il motivo nuovo è nella coda, non nell'esito.
      expect(await sync.retryQueuedNow(), SyncRetryOutcome.drained);

      final PendingSyncOp op = (await sync.queueStatus()).pending.single;
      expect(op.lastError, contains('42703'));
      expect(api.deletedGearIds, isEmpty);
    });

    // Fix round 1, rilievo 2: `drainOnce` esce senza segnale a worker in
    // pausa, ed è proprio la sessione scaduta a produrre la maggior parte
    // delle entry ferme. Senza esito la sola azione della sheet era muta.
    test('worker in pausa per un 401: dice authPaused e non prova niente', () async {
      final FakeSyncApi api = FakeSyncApi();
      await seedGear('g1');
      final SyncService sync = service(api);
      await sync.deleteGear('g1');
      api.failNextCall(
        'deleteGear',
        const SyncAuthException(SyncErrorCode.unauthorized, 'expired'),
      );
      await sync.drainOnce();
      expect(sync.authPaused, isTrue);

      api.deletedGearIds.clear();
      expect(await sync.retryQueuedNow(), SyncRetryOutcome.authPaused);
      expect(api.deletedGearIds, isEmpty);

      // L'entry resta comunque esigibile: al rientro basta il sign-in.
      sync.resumeAfterAuth();
      expect(await sync.retryQueuedNow(), SyncRetryOutcome.drained);
      expect(api.deletedGearIds, ['g1']);
    });

    test('pausa che scatta dentro il giro: authPaused, non un "fatto"', () async {
      final FakeSyncApi api = FakeSyncApi();
      await seedGear('g1');
      final SyncService sync = service(api);
      await sync.deleteGear('g1');
      api.failNextCall(
        'deleteGear',
        const SyncAuthException(SyncErrorCode.unauthorized, 'expired'),
      );

      expect(await sync.retryQueuedNow(), SyncRetryOutcome.authPaused);
      expect((await sync.queueStatus()).pending.single.kind, 'delete_gear');
    });

    test('drain già in volo: dice busy invece di fingere un tentativo', () async {
      final FakeSyncApi api = FakeSyncApi();
      await seedGear('g1');
      final SyncService sync = service(api);
      await sync.deleteGear('g1');

      // `deleteGear` resta appeso: mentre il primo drain è dentro la chiamata
      // remota, il secondo è un no-op guardato dalla re-entrancy.
      final Completer<void> hold = Completer<void>();
      api.onDeleteGear = (_) => hold.future;
      final Future<void> inFlight = sync.drainOnce();
      await pumpEventQueue();
      expect(sync.draining, isTrue);

      expect(await sync.retryQueuedNow(), SyncRetryOutcome.busy);

      hold.complete();
      await inFlight;
      expect(api.deletedGearIds, ['g1']);
    });
  });

  group('SyncService.watchQueueStatus', () {
    test('emette lo stato corrente e poi ogni cambiamento', () async {
      final FakeSyncApi api = FakeSyncApi();
      await seedGear('g1');
      final SyncService sync = service(api);

      final List<SyncQueueStatus> seen = <SyncQueueStatus>[];
      final sub = sync.watchQueueStatus().listen(seen.add);
      addTearDown(sub.cancel);

      await pumpEventQueue();
      expect(seen.last.isEmpty, isTrue);

      await sync.deleteGear('g1');
      await pumpEventQueue();
      expect(seen.last.pending.single.kind, kKindDeleteGear);

      await sync.drainOnce();
      await pumpEventQueue();
      expect(seen.last.isEmpty, isTrue);
    });
  });
}
