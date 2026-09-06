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
}) => RemoteOwnSession(
  id: id,
  sport: 'wing',
  spotId: null,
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

  test('sloggato: pullOwnSessions è un no-op senza toccare la rete', () async {
    final FakeSyncApi api = FakeSyncApi()
      ..ownSessions.add(_ownSession(id: 's1', startedAt: DateTime.utc(2026, 8, 20, 10)));
    final SyncService svc = SyncService(db: db, api: api, autoDrain: false, currentUserId: () => null);

    expect(await svc.pullOwnSessions(), 0);
    expect(api.fetchOwnSessionsCalls, 0);
  });
}
