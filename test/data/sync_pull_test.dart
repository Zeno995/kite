/// Ripristino dello storico dopo un reinstall (N141): finché `sync_api.dart`
/// aveva solo scritture, un telefono nuovo (o una reinstallazione senza
/// backup) restava con il DB Drift vuoto mentre `sessions`/`session_metrics`/
/// `tracks` erano ancora sul server — e il watch cancella il payload dopo
/// l'ack, quindi il server è l'unica copia rimasta. Qui si verifica il verso
/// mancante: server → locale, senza mai sovrascrivere una riga locale.
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/session_dao.dart';
import 'package:kite/data/sync/outbox_dao.dart';
import 'package:kite/data/sync/sync_api.dart';
import 'package:kite/data/sync/sync_service.dart';
import 'package:kite/domain/sport.dart';

import '../fixtures/fake_sync_api.dart';

Map<String, dynamic> _metricsBlob() => {
  'v': 1,
  'speed': {
    'distanceM': 12000.0,
    'maxSpeedMs': 14.2,
    'avgMovingSpeedMs': 8.1,
    'movingTimeS': 1480,
  },
  'jumps': <Map<String, dynamic>>[],
};

RemoteOwnSession _ownSession({
  required String id,
  required DateTime startedAt,
  String? trackRef,
  List<String> gearIds = const [],
  bool withMetrics = true,
  String? spotId,
  String? spotName,
}) => RemoteOwnSession(
  id: id,
  sport: 'wing',
  spotId: spotId,
  spotName: spotName,
  startedAt: startedAt,
  durationS: 3600,
  visibility: 'public',
  notes: 'nota dal server',
  feeling: 4,
  conditions: null,
  publishedAt: startedAt.add(const Duration(hours: 2)),
  clientUpdatedAt: startedAt.add(const Duration(hours: 2)),
  metrics: withMetrics ? _metricsBlob() : null,
  metricsVersion: 1,
  trackRef: trackRef,
  trackVersion: 1,
  gearIds: gearIds,
);

void main() {
  late KiteDb db;
  setUp(() => db = KiteDb(NativeDatabase.memory()));
  tearDown(() => db.close());

  SyncService service(FakeSyncApi api) => SyncService(
    db: db,
    api: api,
    autoDrain: false,
    currentUserId: () => 'me',
    now: () => DateTime.utc(2026, 9, 5, 12),
  );

  test('pullOwnSessions ripopola sessioni, traccia e gear su un DB vuoto (N141)', () async {
    final List<int> gz = gzip.encode(
      utf8.encode(jsonEncode([
        {'tMs': 0, 'lat': 37.86, 'lon': 12.46, 'speedMs': 7.0},
      ])),
    );
    final FakeSyncApi api = FakeSyncApi()
      ..ownGear.add(
        const RemoteGear(id: 'gear-1', userId: 'me', kind: 'wing', name: 'Duotone', sizeLabel: '6.0'),
      )
      ..storedTracks['me/s1.json.gz'] = gz
      ..ownSessions.add(
        _ownSession(
          id: 's1',
          startedAt: DateTime.utc(2026, 8, 20, 10),
          trackRef: 'me/s1.json.gz',
          gearIds: const ['gear-1'],
        ),
      );

    final int inserted = await service(api).pullOwnSessions();

    expect(inserted, 1);
    final List<SessionRow> rows = await db.sessionDao.allSessions();
    expect(rows, hasLength(1));
    expect(rows.single.id, 's1');
    expect(rows.single.sport, Sport.wing);
    expect(rows.single.visibility, 'public');
    expect(rows.single.syncStatus, 'synced');
    expect(rows.single.notes, 'nota dal server');
    expect(rows.single.publishedAt, isNotNull);
    // La traccia è stata scaricata e scompattata, non lasciata vuota.
    expect((jsonDecode(rows.single.trackJson) as List), hasLength(1));
    // Gear e link ripristinati.
    expect(await db.select(db.gearItems).get(), hasLength(1));
    expect(await db.select(db.sessionGear).get(), hasLength(1));
  });

  test('pullOwnSessions non sovrascrive mai una sessione già presente in locale (N141)', () async {
    await db.into(db.sessions).insert(
      SessionsCompanion.insert(
        id: 's1',
        sport: Sport.wing,
        startedAt: DateTime.utc(2026, 8, 20, 10),
        durationS: 3600,
        notes: const Value('nota locale'),
        metricsJson: jsonEncode(_metricsBlob()),
        trackJson: '[]',
      ),
    );

    final FakeSyncApi api = FakeSyncApi()
      ..ownSessions.add(_ownSession(id: 's1', startedAt: DateTime.utc(2026, 8, 20, 10)));

    final int inserted = await service(api).pullOwnSessions();

    expect(inserted, 0);
    final SessionRow row = (await db.sessionDao.allSessions()).single;
    expect(row.notes, 'nota locale');
    // Nessun download inutile per una sessione che c'è già.
    expect(api.downloadedTrackRefs, isEmpty);
  });

  test('pullOwnSessions pagina finché il server restituisce righe piene (N141)', () async {
    final FakeSyncApi api = FakeSyncApi();
    for (int i = 0; i < kPullPageSize + 7; i++) {
      api.ownSessions.add(
        _ownSession(id: 's$i', startedAt: DateTime.utc(2026, 8, 20, 10).subtract(Duration(days: i))),
      );
    }

    final int inserted = await service(api).pullOwnSessions();

    expect(inserted, kPullPageSize + 7);
    expect(api.fetchOwnSessionsCalls, 2);
  });

  test('una sessione senza blob metriche viene saltata, non inserita con numeri finti', () async {
    // `metrics` è null quando `session_metrics` non ha (ancora) la riga —
    // una pubblicazione interrotta prima della RPC atomica.
    final FakeSyncApi api = FakeSyncApi()
      ..ownSessions.add(
        _ownSession(
          id: 's1',
          startedAt: DateTime.utc(2026, 8, 20, 10),
          trackRef: 'me/s1.json.gz',
          withMetrics: false,
        ),
      );

    final int inserted = await service(api).pullOwnSessions();

    expect(inserted, 0);
    expect(await db.sessionDao.allSessions(), isEmpty);
    expect(api.downloadedTrackRefs, isEmpty);
  });

  test('lo spot del server torna con il suo nome, non come "—" (N141)', () async {
    // La RPC fa il join su `public.spots`: senza `spot_name` ogni sessione
    // recuperata mostrerebbe "—" in Home e "Unnamed spot" nello Storico,
    // perché nessun altro percorso riempie `spotName` dopo un reinstall
    // (`SessionEnricher` lo scrive solo all'ingest dal watch).
    final FakeSyncApi api = FakeSyncApi()
      ..ownSessions.add(
        _ownSession(
          id: 's1',
          startedAt: DateTime.utc(2026, 8, 20, 10),
          spotId: '11111111-2222-3333-4444-555555555555',
          spotName: 'Lo Stagnone',
        ),
      );

    expect(await service(api).pullOwnSessions(), 1);
    final SessionRow row = (await db.sessionDao.allSessions()).single;
    expect(row.spotName, 'Lo Stagnone');
    expect(row.spotId, '11111111-2222-3333-4444-555555555555');
  });

  test('traccia non scaricata: la sessione si recupera e il pull dopo riprende la traccia', () async {
    // Su un restore reale sono decine di download seriali su rete mobile:
    // qualcuno fallisce. La sessione deve comunque tornare, ma la traccia
    // non deve restare persa per sempre — il server è l'unica copia.
    final List<int> gz = gzip.encode(
      utf8.encode(jsonEncode([
        {'tMs': 0, 'lat': 37.86, 'lon': 12.46, 'speedMs': 7.0},
      ])),
    );
    final FakeSyncApi api = FakeSyncApi()
      ..storedTracks['me/s1.json.gz'] = gz
      ..ownSessions.add(
        _ownSession(
          id: 's1',
          startedAt: DateTime.utc(2026, 8, 20, 10),
          trackRef: 'me/s1.json.gz',
        ),
      )
      ..failNextCall('downloadTrack', const SocketException('rete assente'));

    expect(await service(api).pullOwnSessions(), 1);
    SessionRow row = (await db.sessionDao.allSessions()).single;
    expect(jsonDecode(row.trackJson), isEmpty, reason: 'traccia vuota, non finta');
    expect(row.trackVersion, kTrackPendingVersion, reason: 'marcata da riprovare');

    // Secondo pull: la sessione c'è già (0 inserimenti) ma la traccia sì.
    expect(await service(api).pullOwnSessions(), 0);
    row = (await db.sessionDao.allSessions()).single;
    expect((jsonDecode(row.trackJson) as List), hasLength(1));
    expect(row.trackVersion, 1);
  });

  test('la traccia già scaricata non viene mai riscaricata al pull successivo', () async {
    final List<int> gz = gzip.encode(
      utf8.encode(jsonEncode([
        {'tMs': 0, 'lat': 37.86, 'lon': 12.46, 'speedMs': 7.0},
      ])),
    );
    final FakeSyncApi api = FakeSyncApi()
      ..storedTracks['me/s1.json.gz'] = gz
      ..ownSessions.add(
        _ownSession(
          id: 's1',
          startedAt: DateTime.utc(2026, 8, 20, 10),
          trackRef: 'me/s1.json.gz',
        ),
      );

    await service(api).pullOwnSessions();
    await service(api).pullOwnSessions();

    expect(api.downloadedTrackRefs, hasLength(1));
  });

  test('401 sulla traccia mette in pausa il pull invece di svuotare le altre sessioni', () async {
    // Il token scade a metà pagina: proseguire con lo stesso token invalido
    // inserirebbe tutte le righe restanti con traccia vuota e definitiva.
    final FakeSyncApi api = FakeSyncApi()
      ..storedTracks['me/s1.json.gz'] = gzip.encode(utf8.encode('[]'))
      ..storedTracks['me/s2.json.gz'] = gzip.encode(utf8.encode('[]'))
      ..ownSessions.add(
        _ownSession(
          id: 's1',
          startedAt: DateTime.utc(2026, 8, 20, 10),
          trackRef: 'me/s1.json.gz',
        ),
      )
      ..ownSessions.add(
        _ownSession(
          id: 's2',
          startedAt: DateTime.utc(2026, 8, 19, 10),
          trackRef: 'me/s2.json.gz',
        ),
      )
      ..failNextCall('downloadTrack', const SyncAuthException(SyncErrorCode.unauthorized, '401'));

    final SyncService svc = service(api);
    expect(await svc.pullOwnSessions(), 0);
    // Nessun secondo download con il token invalido, nessuna riga inserita.
    expect(api.downloadedTrackRefs, hasLength(1));
    expect(await db.sessionDao.allSessions(), isEmpty);
    // Worker in pausa: il pull successivo non tocca la rete finché non si
    // rientra da `resumeAfterAuth`.
    expect(await svc.pullOwnSessions(), 0);
    expect(api.fetchOwnSessionsCalls, 1);
  });

  test('gear non scaricabile: lo storico si ripopola lo stesso', () async {
    // Una risorsa secondaria (il catalogo gear) non deve azzerare
    // l'obiettivo primario del pull.
    final FakeSyncApi api = FakeSyncApi()
      ..ownGear.add(
        const RemoteGear(id: 'gear-1', userId: 'me', kind: 'wing', name: 'Duotone', sizeLabel: '6.0'),
      )
      ..ownSessions.add(
        _ownSession(
          id: 's1',
          startedAt: DateTime.utc(2026, 8, 20, 10),
          gearIds: const ['gear-1'],
        ),
      )
      ..failNextCall('fetchOwnGear', const SocketException('rete lenta'));

    expect(await service(api).pullOwnSessions(), 1);
    expect(await db.sessionDao.allSessions(), hasLength(1));
    // Il gear sconosciuto non viene collegato, ma la sessione c'è.
    expect(await db.select(db.sessionGear).get(), isEmpty);
  });

  test('catalogo gear non scaricato: un salvataggio cieco non cancella i link remoti', () async {
    // Il pull dichiara che un `fetchOwnGear` fallito lascia "uno storico
    // senza attrezzatura collegata". Da lì in poi l'assenza di link locali
    // non è una scelta dell'utente ma un buco: nessun push deve tradurla in
    // una DELETE remota (review E4.5 round 1, rilievo 1).
    final FakeSyncApi api = FakeSyncApi()
      ..ownGear.add(
        const RemoteGear(id: 'gear-1', userId: 'me', kind: 'wing', name: 'Duotone', sizeLabel: '6.0'),
      )
      ..ownSessions.add(
        _ownSession(id: 's1', startedAt: DateTime.utc(2026, 8, 20, 10), gearIds: const ['gear-1']),
      )
      ..failNextCall('fetchOwnGear', const SocketException('rete lenta'));

    final SyncService svc = service(api);
    expect(await svc.pullOwnSessions(), 1);
    expect(await db.select(db.sessionGear).get(), isEmpty);
    // Stato remoto reale: la sessione pubblicata *ha* il suo gear.
    api.sessionGearLinks['s1'] = <String>['gear-1'];
    api.callLog.clear();

    // Il quiver locale è vuoto, la schermata non mostra un solo chip: il
    // salvataggio riguarda le note, non il gear.
    await svc.updateMeta('s1', notes: 'raffiche', gearIds: const []);
    await svc.drainOnce();

    expect(api.callLog, ['updateSessionMeta:s1']);
    expect(api.sessionGearLinks['s1'], ['gear-1']);
    // L'entry non resta appesa: è stata consumata, non messa in retry.
    expect(await OutboxDao(db).dueEntries(DateTime.utc(2026, 9, 6)), isEmpty);
  });

  test('401 sul gear mette in pausa il pull invece di essere inghiottito', () async {
    final FakeSyncApi api = FakeSyncApi()
      ..ownSessions.add(_ownSession(id: 's1', startedAt: DateTime.utc(2026, 8, 20, 10)))
      ..failNextCall('fetchOwnGear', const SyncAuthException(SyncErrorCode.unauthorized, '401'));

    final SyncService svc = service(api);
    expect(await svc.pullOwnSessions(), 0);
    expect(api.fetchOwnSessionsCalls, 0);
    expect(await svc.pullOwnSessions(), 0, reason: 'worker in pausa');
  });

  test('una sessione con la delete remota ancora in coda non rientra dal pull', () async {
    // Review finale, finding 2: per il gear il pull filtrava già le
    // cancellazioni pendenti, per le sessioni no. L'utente cancella dalla
    // History una sessione pubblicata mentre è offline (riga locale via
    // subito, `delete_session_remote` in backoff); al ritorno della rete
    // `syncResumeProvider` lancia drain e pull in parallelo, il pull vince
    // la corsa e la sessione cancellata ricompare in Home/History — per di
    // più marcata `synced`/`publishedAt`.
    final FakeSyncApi api = FakeSyncApi()
      ..ownSessions.addAll([
        _ownSession(id: 's1', startedAt: DateTime.utc(2026, 8, 20, 10)),
        _ownSession(id: 's2', startedAt: DateTime.utc(2026, 8, 21, 10)),
      ]);
    await OutboxDao(db).enqueue(
      kind: 'delete_session_remote',
      refId: 's1',
      now: DateTime.utc(2026, 9, 5, 12),
      userId: 'me',
    );

    expect(await service(api).pullOwnSessions(), 1);

    final List<SessionRow> rows = await db.sessionDao.allSessions();
    expect([for (final SessionRow r in rows) r.id], ['s2']);
  });

  test("l'INTERO ciclo enqueue → drain → remove dentro la finestra della fetch "
      'non fa rientrare la sessione', () async {
    // Il terzo termine del filtro, come per il gear (review finale round 1,
    // rilievo 1: prima l'enqueue stava *fuori* dalla finestra, quindi il
    // primo snapshot la vedeva e il test copriva il primo termine, non il
    // terzo). Qui l'entry nasce e muore tutta dentro `onFetchOwnSessions`:
    // quando il pull prende lo snapshot pre-ciclo non esiste ancora, quando
    // prende quello post-pagina è già stata rimossa dal drain — eppure la
    // lista, catturata dal server *prima* della DELETE, contiene ancora la
    // sessione. Senza `_sessionsDeletedDuringPull` il pull la reinserisce e
    // la cancellazione si annulla da sola.
    final FakeSyncApi api = FakeSyncApi()
      ..ownSessions.add(_ownSession(id: 's1', startedAt: DateTime.utc(2026, 8, 20, 10)));
    final SyncService svc = service(api);
    api.onFetchOwnSessions = () async {
      api.onFetchOwnSessions = null;
      // Niente delete accodata prima del pull: enqueue e drain stanno
      // entrambi qui dentro, mentre la pagina è già stata catturata.
      await OutboxDao(db).enqueue(
        kind: 'delete_session_remote',
        refId: 's1',
        now: DateTime.utc(2026, 9, 5, 12),
        userId: 'me',
      );
      await svc.drainOnce();
      expect(api.deletedSessions, ['s1']);
      expect(await OutboxDao(db).refIdsOfKind('delete_session_remote'), isEmpty);
    };

    expect(await svc.pullOwnSessions(), 0);
    expect(await db.sessionDao.allSessions(), isEmpty);
  });

  test('la cancellazione arrivata *durante* il ciclo delle righe non fa '
      'rientrare la sessione', () async {
    // Review finale round 2, rilievo 1. Il filtro delle cancellazioni
    // pendenti è uno *snapshot*: `pendingSessionDeletes` si calcola una
    // volta per pagina, subito dopo la fetch, mentre il ciclo per riga dura
    // quanto i download delle tracce — secondi o minuti su una pagina da
    // cinquanta. In quella finestra l'utente cancella dalla History una
    // sessione che sta *più avanti nella stessa pagina*: la riga locale se
    // ne va, il drain porta a termine la delete remota e toglie l'entry
    // dall'outbox. Quando il ciclo ci arriva, lo snapshot non la contiene
    // (era stato preso prima dell'enqueue) e senza rileggere l'insieme vivo
    // la sessione rientra come `synced`/`publishedAt`: ricompare nello
    // storico dichiarandosi pubblicata mentre sul server non esiste più.
    //
    // Il percorso gear non ha il problema perché applica il filtro in un
    // solo `upsertPulledGear`, senza attese in mezzo.
    final List<int> gz = gzip.encode(
      utf8.encode(jsonEncode([
        {'tMs': 0, 'lat': 37.86, 'lon': 12.46, 'speedMs': 7.0},
      ])),
    );
    final FakeSyncApi api = FakeSyncApi()
      ..ownSessions.addAll([
        // Più recente: la fetch la ordina per prima, quindi il suo download
        // è l'attesa *dentro* la quale arriva la cancellazione di 's2'.
        _ownSession(
          id: 's1',
          startedAt: DateTime.utc(2026, 8, 21, 10),
          trackRef: 'me/s1.json.gz',
        ),
        _ownSession(id: 's2', startedAt: DateTime.utc(2026, 8, 20, 10)),
      ])
      ..storedTracks['me/s1.json.gz'] = gz;

    final SyncService svc = service(api);
    api.onDownloadTrack = (_) async {
      api.onDownloadTrack = null;
      // Niente di accodato prima del pull: enqueue e drain stanno entrambi
      // qui, cioè **dopo** lo snapshot per pagina e prima che il ciclo
      // arrivi a 's2'.
      await OutboxDao(db).enqueue(
        kind: 'delete_session_remote',
        refId: 's2',
        now: DateTime.utc(2026, 9, 5, 12),
        userId: 'me',
      );
      await svc.drainOnce();
      expect(api.deletedSessions, ['s2']);
      expect(await OutboxDao(db).refIdsOfKind('delete_session_remote'), isEmpty);
    };

    expect(await svc.pullOwnSessions(), 1);
    final List<SessionRow> rows = await db.sessionDao.allSessions();
    expect([for (final SessionRow r in rows) r.id], ['s1']);
  });

  test('sloggato: pullOwnSessions è un no-op senza toccare la rete', () async {
    final FakeSyncApi api = FakeSyncApi()
      ..ownSessions.add(_ownSession(id: 's1', startedAt: DateTime.utc(2026, 8, 20, 10)));
    final SyncService svc = SyncService(db: db, api: api, autoDrain: false, currentUserId: () => null);

    expect(await svc.pullOwnSessions(), 0);
    expect(api.fetchOwnSessionsCalls, 0);
  });
}
