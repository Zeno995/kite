/// Cancellazione di un gear dal quiver (review E4.4, rilievo 1). Prima la
/// delete era solo locale: il gear finisce su `public.gear` al primo
/// `publish_session` che lo linka, e `pullOwnSessions` chiama
/// `upsertPulledGear(await api.fetchOwnGear())` a ogni evento auth — bastava
/// riaprire l'app per ritrovarselo nel quiver, mentre la riga remota e il
/// link `session_gear` restavano intatti e le sessioni pubblicate
/// continuavano a mostrarlo in community.
library;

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
}
