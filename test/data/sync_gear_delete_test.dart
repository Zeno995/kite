/// Cancellazione di un gear dal quiver (review E4.4, rilievo 1). Prima la
/// delete era solo locale: il gear finisce su `public.gear` al primo
/// `publish_session` che lo linka, e `pullOwnSessions` chiama
/// `upsertPulledGear(await api.fetchOwnGear())` a ogni evento auth — bastava
/// riaprire l'app per ritrovarselo nel quiver, mentre la riga remota e il
/// link `session_gear` restavano intatti e le sessioni pubblicate
/// continuavano a mostrarlo in community.
library;

import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/sync/outbox_dao.dart';
import 'package:kite/data/sync/sync_api.dart';
import 'package:kite/data/sync/sync_scheduler.dart';
import 'package:kite/data/sync/sync_service.dart';
import 'package:kite/metrics/metrics_engine.dart';

import '../fixtures/fake_sync_api.dart';
import '../fixtures/pump.dart';
import '../fixtures/synth.dart';

/// Timer manuale: registra durata e callback, il test lo fa scattare (stessa
/// forma di `sync_scheduler_test.dart`).
class _ManualTimer implements Timer {
  _ManualTimer(this.duration, this.callback);

  final Duration duration;
  final void Function() callback;
  bool _active = true;

  void fire() {
    if (_active) {
      _active = false;
      callback();
    }
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}

void main() {
  late KiteDb db;
  setUp(() => db = KiteDb(NativeDatabase.memory()));
  tearDown(() => db.close());

  SyncService service(FakeSyncApi api, {String? userId = 'me'}) => SyncService(
    db: db,
    api: api,
    autoDrain: false,
    currentUserId: () => userId,
    now: () => DateTime.utc(2026, 9, 7, 12),
  );

  Future<void> insertGear(String id) => db.gearDao.insertGear(
    id: id,
    kind: 'wing',
    name: 'Duotone Slick',
    sizeLabel: '5.0',
  );

  test('deleteGear cancella in locale e porta via anche la riga remota', () async {
    final FakeSyncApi api = FakeSyncApi()
      ..ownGear.add(
        const RemoteGear(
          id: 'g1',
          userId: 'me',
          kind: 'wing',
          name: 'Duotone Slick',
          sizeLabel: '5.0',
        ),
      );
    await insertGear('g1');
    final SyncService sync = service(api);

    await sync.deleteGear('g1');

    // Locale: sparito subito, senza aspettare la rete (offline-first).
    expect(await db.select(db.gearItems).get(), isEmpty);
    // Remoto: ancora lì finché l'outbox non drena.
    expect(api.deletedGearIds, isEmpty);

    await sync.drainOnce();

    expect(api.deletedGearIds, ['g1']);
    expect(api.ownGear, isEmpty);
    expect(await OutboxDao(db).refIdsOfKind(kKindDeleteGear), isEmpty);
  });

  test(
    'un pull che arriva prima del drain non resuscita il gear cancellato',
    () async {
      final FakeSyncApi api = FakeSyncApi()
        ..ownGear.add(
          const RemoteGear(
            id: 'g1',
            userId: 'me',
            kind: 'wing',
            name: 'Duotone Slick',
            sizeLabel: '5.0',
          ),
        );
      await insertGear('g1');
      final SyncService sync = service(api);

      await sync.deleteGear('g1');
      // L'evento auth lancia `drainOnce` e `pullOwnSessions` entrambi
      // `unawaited`: qui il pull vince la corsa e la cancellazione è ancora
      // in coda. Senza il filtro sull'outbox, `upsertPulledGear` la
      // annullerebbe.
      await sync.pullOwnSessions();

      expect(await db.select(db.gearItems).get(), isEmpty);

      // Dopo il drain la riga remota non c'è più: il pull successivo non ha
      // nemmeno più nulla da reinserire.
      await sync.drainOnce();
      await sync.pullOwnSessions();
      expect(await db.select(db.gearItems).get(), isEmpty);
    },
  );

  test('un gear NON cancellato continua a essere ripristinato dal pull', () async {
    final FakeSyncApi api = FakeSyncApi()
      ..ownGear.addAll(const [
        RemoteGear(id: 'g1', userId: 'me', kind: 'wing', name: 'Slick', sizeLabel: '5.0'),
        RemoteGear(id: 'g2', userId: 'me', kind: 'kite', name: 'Reach', sizeLabel: '9.0'),
      ]);
    await insertGear('g1');
    final SyncService sync = service(api);

    await sync.deleteGear('g1');
    await sync.pullOwnSessions();

    final List<GearRow> rows = await db.select(db.gearItems).get();
    expect([for (final GearRow g in rows) g.id], ['g2']);
  });

  test(
    'la delete accodata da un altro account non parte, resta in coda',
    () async {
      final FakeSyncApi api = FakeSyncApi();
      await insertGear('g1');
      await service(api).deleteGear('g1');

      // Stesso outbox, ora è loggato un altro utente (N142).
      await service(api, userId: 'someone-else').drainOnce();

      expect(api.deletedGearIds, isEmpty);
      expect(await OutboxDao(db).refIdsOfKind(kKindDeleteGear), {'g1'});
    },
  );

  test('da sloggati la delete resta in coda e parte al login', () async {
    final FakeSyncApi api = FakeSyncApi();
    await insertGear('g1');
    String? uid;
    final SyncService sync = SyncService(
      db: db,
      api: api,
      autoDrain: false,
      currentUserId: () => uid,
      now: () => DateTime.utc(2026, 9, 7, 12),
    );

    await sync.deleteGear('g1');
    await sync.drainOnce();
    // Nessun utente: il worker si mette in pausa invece di consumare
    // l'entry, come per ogni altra scrittura remota.
    expect(api.deletedGearIds, isEmpty);

    // Login: l'entry non ha proprietario (accodata da sloggati), quindi la
    // prima sessione valida che arriva è quella giusta.
    uid = 'me';
    sync.resumeAfterAuth();
    await sync.drainOnce();
    expect(api.deletedGearIds, ['g1']);
  });

  test('deleteGear toglie anche i link locali della sessione', () async {
    final FakeSyncApi api = FakeSyncApi();
    await insertGear('g1');
    final synth = buildKiteSession();
    final result = analyzeSession(synth.payload);
    await db.sessionDao.insertFullSession(
      summary: synth.payload.summary,
      metrics: result.metrics,
      cleanedTrack: result.cleanedTrack,
    );
    await db
        .into(db.sessionGear)
        .insert(
          SessionGearCompanion.insert(
            sessionId: synth.payload.summary.id,
            gearId: 'g1',
          ),
        );

    await service(api).deleteGear('g1');

    expect(await db.select(db.sessionGear).get(), isEmpty);
    // La sessione resta: perde l'annotazione gear, non i suoi dati.
    expect(await db.select(db.sessions).get(), hasLength(1));
  });

  test(
    'un drain che completa DURANTE la fetch del pull non fa rientrare il gear',
    () async {
      // Review E4.4 round 2, rilievo 1. Con un solo snapshot dell'outbox
      // preso *dopo* `fetchOwnGear` restava una finestra: se il drain
      // cancella la riga remota e rimuove l'entry proprio mentre la fetch è
      // in volo, `refIdsOfKind` torna vuoto e la lista in mano al pull è
      // stale — contiene ancora il gear, che rientra nel quiver.
      final FakeSyncApi api = FakeSyncApi()
        ..ownGear.add(
          const RemoteGear(
            id: 'g1',
            userId: 'me',
            kind: 'wing',
            name: 'Duotone Slick',
            sizeLabel: '5.0',
          ),
        );
      await insertGear('g1');
      final SyncService sync = service(api);
      await sync.deleteGear('g1');

      // La lista è già stata catturata (contiene ancora g1); qui dentro il
      // drain porta a termine la delete remota e svuota l'outbox.
      api.onFetchOwnGear = () async {
        await sync.drainOnce();
        expect(api.deletedGearIds, ['g1']);
        expect(await OutboxDao(db).refIdsOfKind(kKindDeleteGear), isEmpty);
      };

      await sync.pullOwnSessions();

      expect(await db.select(db.gearItems).get(), isEmpty);
    },
  );

  test(
    'una delete_gear che fallisce in modo permanente non muore: resta in coda '
    'e riparte più tardi',
    () async {
      // Review E4.4 round 2, rilievo 2. Con la dead-letter classica l'entry
      // spariva dall'outbox: il pull smetteva di filtrare e il gear tornava
      // nel quiver da solo, senza niente che lo dicesse all'utente.
      final FakeSyncApi api = FakeSyncApi()
        ..ownGear.add(
          const RemoteGear(
            id: 'g1',
            userId: 'me',
            kind: 'wing',
            name: 'Duotone Slick',
            sizeLabel: '5.0',
          ),
        );
      await insertGear('g1');
      DateTime now = DateTime.utc(2026, 9, 7, 12);
      final SyncService sync = SyncService(
        db: db,
        api: api,
        autoDrain: false,
        currentUserId: () => 'me',
        now: () => now,
      );

      await sync.deleteGear('g1');
      api.failNextCall(
        'deleteGear',
        const SyncPermanentException('42501', 'RLS'),
      );
      await sync.drainOnce();

      // Non è passata, ma l'entry è ancora lì: parcheggiata, non persa.
      expect(api.deletedGearIds, isEmpty);
      expect(await OutboxDao(db).refIdsOfKind(kKindDeleteGear), {'g1'});
      // …quindi il pull continua a filtrare il gear: niente ricomparsa muta.
      await sync.pullOwnSessions();
      expect(await db.select(db.gearItems).get(), isEmpty);

      // Un drain immediato non riprova: l'entry non è esigibile.
      await sync.drainOnce();
      expect(api.deletedGearIds, isEmpty);

      // Passate 24h riparte, e questa volta passa.
      now = now.add(const Duration(hours: 25));
      await sync.drainOnce();
      expect(api.deletedGearIds, ['g1']);
      expect(await OutboxDao(db).refIdsOfKind(kKindDeleteGear), isEmpty);
    },
  );

  test(
    "l'INTERO ciclo enqueue → drain → remove dentro la finestra della fetch "
    'non fa rientrare il gear',
    () async {
      // Review E4.4 round 3, osservazione 2. È il residuo che i due snapshot
      // dell'outbox non coprono: quando il pull prende il primo snapshot
      // l'entry non esiste ancora, quando prende il secondo è già stata
      // rimossa dal drain — eppure la lista, catturata dal server *prima*
      // della DELETE, contiene ancora il gear. Senza il terzo termine
      // dell'unione (`_gearDeletedDuringPull`) `upsertPulledGear` lo
      // reinserisce e la cancellazione si annulla da sola.
      final FakeSyncApi api = FakeSyncApi()
        ..ownGear.add(
          const RemoteGear(
            id: 'g1',
            userId: 'me',
            kind: 'wing',
            name: 'Duotone Slick',
            sizeLabel: '5.0',
          ),
        );
      await insertGear('g1');
      final SyncService sync = service(api);

      // Niente delete accodata prima del pull: nasce e muore tutta qui
      // dentro, mentre la lista è già stata catturata.
      api.onFetchOwnGear = () async {
        await sync.deleteGear('g1');
        await sync.drainOnce();
        expect(api.deletedGearIds, ['g1']);
        expect(await OutboxDao(db).refIdsOfKind(kKindDeleteGear), isEmpty);
      };

      await sync.pullOwnSessions();

      expect(await db.select(db.gearItems).get(), isEmpty);
    },
  );

  test(
    'un gear cancellato in un pull precedente non resta filtrato per sempre',
    () async {
      // Contro-prova del test sopra: `_gearDeletedDuringPull` deve valere
      // solo per il pull in cui la DELETE è passata. Se restasse popolato,
      // un gear ricreato con lo stesso id (o rimesso sul server da un altro
      // dispositivo) non tornerebbe mai più nel quiver.
      final FakeSyncApi api = FakeSyncApi();
      await insertGear('g1');
      final SyncService sync = service(api);

      api.onFetchOwnGear = () async {
        await sync.deleteGear('g1');
        await sync.drainOnce();
      };
      await sync.pullOwnSessions();
      expect(await db.select(db.gearItems).get(), isEmpty);

      // Secondo pull, nessuna delete in gioco: il server ha di nuovo g1.
      api.onFetchOwnGear = null;
      api.ownGear.add(
        const RemoteGear(
          id: 'g1',
          userId: 'me',
          kind: 'wing',
          name: 'Duotone Slick',
          sizeLabel: '5.0',
        ),
      );
      await sync.pullOwnSessions();

      expect(
        (await db.select(db.gearItems).get()).map((GearRow g) => g.id),
        ['g1'],
      );
    },
  );

  test(
    'una delete_gear parcheggiata arma un solo timer a 24h: un tick al '
    'giorno, nessuno spin',
    () async {
      // Review E4.4 round 3, osservazione 3: il costo dichiarato del
      // parcheggio è che l'outbox non è mai vuoto, quindi `nextDueAt` non
      // torna mai null e lo `SyncScheduler` resta armato. Qui il costo è
      // misurato invece che asserito a parole.
      final FakeSyncApi api = FakeSyncApi()
        ..ownGear.add(
          const RemoteGear(
            id: 'g1',
            userId: 'me',
            kind: 'wing',
            name: 'Duotone Slick',
            sizeLabel: '5.0',
          ),
        );
      await insertGear('g1');
      DateTime clock = DateTime.utc(2026, 9, 7, 12);
      final SyncService sync = SyncService(
        db: db,
        api: api,
        autoDrain: false,
        currentUserId: () => 'me',
        now: () => clock,
      );
      final List<_ManualTimer> timers = [];
      final SyncScheduler scheduler = SyncScheduler(
        sync,
        now: () => clock,
        createTimer: (Duration d, void Function() cb) {
          final _ManualTimer t = _ManualTimer(d, cb);
          timers.add(t);
          return t;
        },
      );
      addTearDown(scheduler.cancel);

      await sync.deleteGear('g1');
      api.failNextCall(
        'deleteGear',
        const SyncPermanentException('42501', 'RLS'),
      );
      await scheduler.kick();

      // Un solo timer, e non a delay zero: esattamente il parcheggio.
      expect(timers, hasLength(1));
      expect(timers.single.duration, kRemoteDeleteParkDelay);

      // Il tick non entra in loop: un drain, un tentativo, un nuovo timer.
      clock = clock.add(kRemoteDeleteParkDelay);
      api.failNextCall(
        'deleteGear',
        const SyncPermanentException('42501', 'RLS'),
      );
      timers.single.fire();
      await waitUntil(
        () async => timers.length == 2,
        reason: 'il tick non ha riarmato',
      );
      expect(timers, hasLength(2));
      expect(timers[1].duration, kRemoteDeleteParkDelay);
      expect(api.deletedGearIds, isEmpty);

      // Quando finalmente passa, la coda si svuota e nessun timer resta.
      clock = clock.add(kRemoteDeleteParkDelay);
      timers[1].fire();
      await waitUntil(
        () async => api.deletedGearIds.isNotEmpty,
        reason: 'il secondo tick non ha ridrenato',
      );
      expect(await OutboxDao(db).refIdsOfKind(kKindDeleteGear), isEmpty);
      expect(timers.where((_ManualTimer t) => t.isActive), isEmpty);
    },
  );
}
