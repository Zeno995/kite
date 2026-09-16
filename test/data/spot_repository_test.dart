import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/spot_repository.dart';
import 'package:kite/domain/community_models.dart';

/// Fake [SpotApi] — no network, stessa tecnica di
/// `test/data/feed_repository_test.dart`'s `FakeFeedApi` per [FeedApi].
///
/// `searchByName` ha due percorsi indipendenti, non più uno solo:
/// - [rows] + il filtro `contains` sotto — la forma originale, pre-T6, con
///   le sole colonne `id,name,lat,lon,country`; usata dai test scritti prima
///   della RPC `spots_search` (fetchById/nearby/cache/nearest e il gruppo
///   `SpotRepository.searchByName` qui sotto), che restano verdi senza
///   modifiche.
/// - [searchRows] — righe già nella forma che la RPC `spots_search` (T6)
///   restituisce davvero, comprese le colonne nuove (`admin_area`, `status`,
///   `rejected_reason`, `match_rank`); usata dal gruppo `ricerca via RPC
///   spots_search`.
///
/// Quando [searchRows] non è vuoto **vince** su [rows]: nessun test popola
/// entrambi, ma se lo facesse la RPC (searchRows) è ciò che descrive il
/// comportamento reale di produzione.
class FakeSpotApi implements SpotApi {
  final List<Map<String, dynamic>> rows = [];
  final List<String> callLog = [];

  /// Righe da restituire come se fossero già uscite dalla RPC
  /// `spots_search` (T6) — quando popolato vince su [rows]/il filtro
  /// `contains`, così i test pre-esistenti (che non lo toccano) restano
  /// verdi senza modifiche.
  final List<Map<String, dynamic>> searchRows = [];

  /// Ultima query passata a [searchByName] — verifica che il repository la
  /// inoltri alla RPC senza riscriverla.
  String? lastQuery;

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async {
    callLog.add('searchByName:$query');
    lastQuery = query;
    if (searchRows.isNotEmpty) return searchRows;
    final String needle = query.toLowerCase();
    return [
      for (final row in rows)
        if ((row['name'] as String).toLowerCase().contains(needle)) row,
    ].take(limit).toList();
  }

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async {
    callLog.add('fetchById:$id');
    for (final row in rows) {
      if (row['id'] == id) return row;
    }
    return null;
  }

  /// Filtra sul bounding box e su `kind='spot'` come farebbe PostgREST con i
  /// quattro `gte`/`lte` + `.eq('kind','spot')` (review finale I1: prima del
  /// fix questo metodo — e la query reale che rispecchia — non filtravano
  /// affatto su `kind`, quindi una scuola/negozio più vicina di uno spot
  /// vero vinceva in `nearest()`).
  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    double deltaDeg = 0.25,
    int limit = 20,
  }) async {
    callLog.add('nearby:${lat.toStringAsFixed(3)},${lon.toStringAsFixed(3)}');
    return [
      for (final row in rows)
        if ((row['kind'] as String? ?? 'spot') == 'spot' &&
            ((row['lat'] as num) - lat).abs() <= deltaDeg &&
            ((row['lon'] as num) - lon).abs() <= deltaDeg)
          row,
    ].take(limit).toList();
  }
}

Map<String, dynamic> _row({
  required String id,
  required String name,
  double lat = 37.86,
  double lon = 12.46,
  String? country,
  String kind = 'spot',
}) => {'id': id, 'name': name, 'lat': lat, 'lon': lon, 'country': country, 'kind': kind};

void main() {
  group('validHomeSpotId', () {
    test('accepts a real uuid', () {
      expect(validHomeSpotId('550e8400-e29b-41d4-a716-446655440000'), '550e8400-e29b-41d4-a716-446655440000');
    });

    test('rejects a legacy mock id (non-uuid) as unset', () {
      expect(validHomeSpotId('lo-stagnone'), isNull);
    });

    test('null in -> null out', () {
      expect(validHomeSpotId(null), isNull);
    });
  });

  group('SpotRepository.searchByName', () {
    test('empty/whitespace query never hits the network', () async {
      final FakeSpotApi api = FakeSpotApi()..rows.add(_row(id: '1', name: 'Lo Stagnone'));
      final SpotRepository repo = SpotRepository(api);

      expect(await repo.searchByName(''), isEmpty);
      expect(await repo.searchByName('   '), isEmpty);
      expect(api.callLog, isEmpty);
    });

    test('trims the query and maps rows to SpotInfo', () async {
      final FakeSpotApi api = FakeSpotApi()
        ..rows.add(_row(id: '1', name: 'Lo Stagnone', country: 'IT'));
      final SpotRepository repo = SpotRepository(api);

      final List<SpotInfo> results = await repo.searchByName('  stagnone  ');

      expect(api.callLog, ['searchByName:stagnone']);
      expect(results, hasLength(1));
      expect(results.single.id, '1');
      expect(results.single.name, 'Lo Stagnone');
      expect(results.single.cityRegion, 'IT');
    });

    test('a null/blank country maps to the honest "—" fallback, never a fabricated string', () async {
      final FakeSpotApi api = FakeSpotApi()..rows.add(_row(id: '1', name: 'No Country Spot'));
      final SpotRepository repo = SpotRepository(api);

      final List<SpotInfo> results = await repo.searchByName('no country');

      expect(results.single.cityRegion, '—');
    });

    test('marks the row matching homeSpotId as isHomeSpot', () async {
      final FakeSpotApi api = FakeSpotApi()
        ..rows.add(_row(id: '1', name: 'Lo Stagnone'))
        ..rows.add(_row(id: '2', name: 'Lo Stagnone Bis'));
      final SpotRepository repo = SpotRepository(api);

      final List<SpotInfo> results = await repo.searchByName('lo stagnone', homeSpotId: '2');

      expect(results.firstWhere((s) => s.id == '1').isHomeSpot, isFalse);
      expect(results.firstWhere((s) => s.id == '2').isHomeSpot, isTrue);
    });
  });

  group('ricerca via RPC spots_search', () {
    test('passa la query alla RPC e mappa le colonne nuove', () async {
      final FakeSpotApi api = FakeSpotApi()
        ..searchRows.add({
          'id': 'a1b2c3d4-0000-4000-8000-000000000001',
          'name': 'Lo Stagnone (Marsala)',
          'lat': 37.8604,
          'lon': 12.4809,
          'country': 'IT',
          'admin_area': 'Sicilia',
          'status': 'public',
          'match_rank': 1,
        });
      final SpotRepository repo = SpotRepository(api);

      final List<SpotInfo> out = await repo.searchByName('stagnone');

      expect(api.lastQuery, 'stagnone');
      expect(out.single.name, 'Lo Stagnone (Marsala)');
      expect(out.single.adminArea, 'Sicilia');
      expect(out.single.status, 'public');
      expect(out.single.isPending, isFalse);
    });

    test('admin_area vince su country in cityRegion', () async {
      final FakeSpotApi api = FakeSpotApi()
        ..searchRows.add({
          'id': 'a1b2c3d4-0000-4000-8000-000000000002',
          'name': 'Talamone',
          'lat': 42.5550,
          'lon': 11.1335,
          'country': 'IT',
          'admin_area': 'Toscana',
          'status': 'public',
          'match_rank': 0,
        });
      expect((await SpotRepository(api).searchByName('tala')).single.cityRegion, 'Toscana');
    });

    test('senza admin_area cade su country, e senza nemmeno quello su trattino', () async {
      final FakeSpotApi api = FakeSpotApi()
        ..searchRows.addAll(<Map<String, dynamic>>[
          {
            'id': 'a1b2c3d4-0000-4000-8000-000000000003',
            'name': 'Solo Paese',
            'lat': 1.0,
            'lon': 1.0,
            'country': 'DE',
            'admin_area': null,
            'status': 'public',
            'match_rank': 2,
          },
          {
            'id': 'a1b2c3d4-0000-4000-8000-000000000004',
            'name': 'Nudo',
            'lat': 1.0,
            'lon': 1.0,
            'country': null,
            'admin_area': null,
            'status': 'public',
            'match_rank': 2,
          },
        ]);
      final List<SpotInfo> out = await SpotRepository(api).searchByName('x');
      expect(out[0].cityRegion, 'DE');
      expect(out[1].cityRegion, '—');
    });

    test('admin_area/country di soli spazi contano come assenti, non come un valore', () async {
      final FakeSpotApi api = FakeSpotApi()
        ..searchRows.addAll(<Map<String, dynamic>>[
          {
            'id': 'a1b2c3d4-0000-4000-8000-000000000007',
            'name': 'Spazi In Admin Area',
            'lat': 1.0,
            'lon': 1.0,
            'country': 'IT',
            'admin_area': '  ',
            'status': 'public',
            'match_rank': 2,
          },
          {
            'id': 'a1b2c3d4-0000-4000-8000-000000000008',
            'name': 'Tutto Spazi',
            'lat': 1.0,
            'lon': 1.0,
            'country': '  ',
            'admin_area': '  ',
            'status': 'public',
            'match_rank': 2,
          },
        ]);
      final List<SpotInfo> out = await SpotRepository(api).searchByName('x');
      expect(out[0].cityRegion, 'IT');
      expect(out[1].cityRegion, '—');
    });

    test('uno spot proprio in attesa e marcato pending', () async {
      final FakeSpotApi api = FakeSpotApi()
        ..searchRows.add({
          'id': 'a1b2c3d4-0000-4000-8000-000000000005',
          'name': 'Mio Spot',
          'lat': 1.0,
          'lon': 1.0,
          'country': 'IT',
          'admin_area': null,
          'status': 'pending',
          'rejected_reason': null,
          'match_rank': 0,
        });
      final SpotInfo out = (await SpotRepository(api).searchByName('mio')).single;
      expect(out.isPending, isTrue);
      expect(out.isRejected, isFalse);
    });

    test('uno spot rifiutato porta con se il motivo', () async {
      final FakeSpotApi api = FakeSpotApi()
        ..searchRows.add({
          'id': 'a1b2c3d4-0000-4000-8000-000000000006',
          'name': 'Mio Spot',
          'lat': 1.0,
          'lon': 1.0,
          'country': 'IT',
          'admin_area': null,
          'status': 'rejected',
          'rejected_reason': 'esiste gia come Talamone',
          'match_rank': 0,
        });
      final SpotInfo out = (await SpotRepository(api).searchByName('mio')).single;
      expect(out.isRejected, isTrue);
      expect(out.rejectedReason, 'esiste gia come Talamone');
    });
  });

  group('SpotRepository.fetchById', () {
    test('null for an unknown id', () async {
      final SpotRepository repo = SpotRepository(FakeSpotApi());
      expect(await repo.fetchById('does-not-exist'), isNull);
    });

    test('resolves a known id', () async {
      final FakeSpotApi api = FakeSpotApi()..rows.add(_row(id: '1', name: 'Lo Stagnone', country: 'IT'));
      final SpotRepository repo = SpotRepository(api);

      final SpotInfo? spot = await repo.fetchById('1');

      expect(spot, isNotNull);
      expect(spot!.name, 'Lo Stagnone');
    });
  });

  group('SpotRepository.coordinatesFor', () {
    test('null for an unknown id', () async {
      final SpotRepository repo = SpotRepository(FakeSpotApi());
      expect(await repo.coordinatesFor('does-not-exist'), isNull);
    });

    test('resolves lat/lon for a known id', () async {
      final FakeSpotApi api = FakeSpotApi()..rows.add(_row(id: '1', name: 'Lo Stagnone', lat: 37.86, lon: 12.46));
      final SpotRepository repo = SpotRepository(api);

      final SpotCoordinates? coords = await repo.coordinatesFor('1');

      expect(coords, isNotNull);
      expect(coords!.lat, 37.86);
      expect(coords.lon, 12.46);
    });
  });

  group('SpotGroupRepository (T12)', () {
    test('fetch returns null when no group exists yet for the spot', () async {
      final SpotGroupRepository repo = SpotGroupRepository(_FakeSpotGroupApi());
      expect(await repo.fetch('spot-1', userId: 'u1'), isNull);
    });

    test('join creates a group (first join) — RPC returns its id', () async {
      final _FakeSpotGroupApi api = _FakeSpotGroupApi();
      final SpotGroupRepository repo = SpotGroupRepository(api);

      final String groupId = await repo.join('spot-1');

      expect(groupId, isNotEmpty);
      expect(api.groupsBySpot['spot-1'], groupId);
      expect(api.callLog, ['joinGroup:spot-1']);
    });

    test('fetch reports the real member count and the caller\'s membership', () async {
      final _FakeSpotGroupApi api = _FakeSpotGroupApi();
      final String groupId = await api.joinGroup('spot-1'); // creator
      api.members[groupId]!.add('other-user');

      final SpotGroupRepository repo = SpotGroupRepository(api);
      final SpotGroupInfo? asCreator = await repo.fetch('spot-1', userId: 'creator');
      final SpotGroupInfo? asStranger = await repo.fetch('spot-1', userId: 'someone-else');
      final SpotGroupInfo? signedOut = await repo.fetch('spot-1');

      expect(asCreator!.memberCount, 2);
      expect(asCreator.isMember, isTrue);
      expect(asStranger!.isMember, isFalse);
      // Signed out (no userId) never even runs a membership lookup, always
      // isMember: false.
      expect(signedOut!.isMember, isFalse);
    });

    test('leave removes the caller from the group', () async {
      final _FakeSpotGroupApi api = _FakeSpotGroupApi();
      final String groupId = await api.joinGroup('spot-1');
      final SpotGroupRepository repo = SpotGroupRepository(api);

      expect((await repo.fetch('spot-1', userId: 'creator'))!.isMember, isTrue);

      await repo.leave(groupId: groupId, userId: 'creator');

      expect((await repo.fetch('spot-1', userId: 'creator'))!.isMember, isFalse);
      expect((await repo.fetch('spot-1', userId: 'creator'))!.memberCount, 0);
    });
  });

  group('SpotRepository — cache della riga spot (N265)', () {
    test('fetchById + coordinatesFor sullo stesso id costano una sola query', () async {
      final FakeSpotApi api = FakeSpotApi()..rows.add(_row(id: 'spot-1', name: 'Lo Stagnone'));
      final SpotRepository repo = SpotRepository(api);

      final SpotInfo? info = await repo.fetchById('spot-1');
      final SpotCoordinates? coords = await repo.coordinatesFor('spot-1');

      expect(info!.name, 'Lo Stagnone');
      expect(coords!.lat, 37.86);
      expect(api.callLog, ['fetchById:spot-1']);
    });

    test('id diversi restano indipendenti', () async {
      final FakeSpotApi api = FakeSpotApi()
        ..rows.add(_row(id: 'spot-1', name: 'Lo Stagnone'))
        ..rows.add(_row(id: 'spot-2', name: 'Jericoacoara'));
      final SpotRepository repo = SpotRepository(api);

      await repo.fetchById('spot-1');
      await repo.fetchById('spot-2');

      expect(api.callLog, ['fetchById:spot-1', 'fetchById:spot-2']);
    });

    test('scaduto il TTL la riga viene riletta', () async {
      DateTime clock = DateTime(2026, 9, 5, 10);
      final FakeSpotApi api = FakeSpotApi()..rows.add(_row(id: 'spot-1', name: 'Lo Stagnone'));
      final SpotRepository repo = SpotRepository(api, rowTtl: const Duration(seconds: 60), now: () => clock);

      await repo.fetchById('spot-1');
      clock = clock.add(const Duration(seconds: 30));
      await repo.fetchById('spot-1');
      expect(api.callLog, hasLength(1));

      clock = clock.add(const Duration(seconds: 31));
      await repo.fetchById('spot-1');
      expect(api.callLog, hasLength(2));
    });

    test('un errore non viene mai messo in cache né trasformato in "non trovato" (A9)', () async {
      final _FlakySpotApi api = _FlakySpotApi(_row(id: 'spot-1', name: 'Lo Stagnone'));
      final SpotRepository repo = SpotRepository(api);

      await expectLater(repo.fetchById('spot-1'), throwsA(isA<StateError>()));

      api.failNext = false;
      final SpotInfo? info = await repo.fetchById('spot-1');
      expect(info!.name, 'Lo Stagnone');
    });
  });
  group('SpotRepository.nearest (A13)', () {
    test('sceglie lo spot più vicino entro il raggio', () async {
      final FakeSpotApi api = FakeSpotApi()
        ..rows.add(_row(id: 'stagnone', name: 'Lo Stagnone', lat: 37.8700, lon: 12.4500))
        ..rows.add(_row(id: 'birgi', name: 'Birgi', lat: 37.9000, lon: 12.4900));
      final SpotRepository repo = SpotRepository(api);

      final SpotMatch? match = await repo.nearest(lat: 37.8710, lon: 12.4510);

      expect(match, isNotNull);
      expect(match!.info.id, 'stagnone');
      expect(match.distanceKm, lessThan(1));
    });

    test('nessuno spot entro il raggio: null, mai il "meno lontano" (data honesty)', () async {
      final FakeSpotApi api = FakeSpotApi()
        ..rows.add(_row(id: 'stagnone', name: 'Lo Stagnone', lat: 37.8700, lon: 12.4500));
      final SpotRepository repo = SpotRepository(api);

      expect(await repo.nearest(lat: 45.4642, lon: 9.1900), isNull);
    });

    // Review finale I1: `nearby` (select PostgREST) non filtrava `kind`,
    // mentre la RPC `nearby_spots` sì — una scuola/negozio più vicina di uno
    // spot vero vinceva sempre. `FakeSpotApi.nearby` ora filtra `kind='spot'`
    // (mirror del fix sulla query reale): questo test fallirebbe se quel
    // filtro sparisse di nuovo da `FakeSpotApi.nearby`.
    test('una scuola più vicina non batte uno spot vero (filtro server-side)', () async {
      final FakeSpotApi api = FakeSpotApi()
        ..rows.add(_row(id: 'scuola', name: 'Scuola Vicina', lat: 37.8701, lon: 12.4501, kind: 'school'))
        ..rows.add(_row(id: 'stagnone', name: 'Lo Stagnone', lat: 37.8710, lon: 12.4520));
      final SpotRepository repo = SpotRepository(api);

      final SpotMatch? match = await repo.nearest(lat: 37.8700, lon: 12.4500);

      expect(match, isNotNull);
      expect(match!.info.id, 'stagnone');
    });

    // Rete di sicurezza lato Dart (review finale I1): anche se l'API a monte
    // tornasse righe non filtrate per `kind` — una regressione futura sulla
    // query reale, o un'implementazione diversa di `SpotApi` — `nearest()`
    // non deve comunque poter agganciare una sessione a una scuola/negozio.
    // Qui l'API stub non filtra affatto (a differenza di `FakeSpotApi`
    // sopra): se la guardia in `SpotRepository.nearest` sparisse, la scuola
    // (più vicina) vincerebbe e questo test fallirebbe.
    test('rete di sicurezza: nearest esclude kind=school anche da un\'API che non filtra', () async {
      final _UnfilteredNearbyApi api = _UnfilteredNearbyApi([
        _row(id: 'scuola', name: 'Scuola Vicina', lat: 37.8701, lon: 12.4501, kind: 'school'),
        _row(id: 'stagnone', name: 'Lo Stagnone', lat: 37.8710, lon: 12.4520),
      ]);
      final SpotRepository repo = SpotRepository(api);

      final SpotMatch? match = await repo.nearest(lat: 37.8700, lon: 12.4500);

      expect(match, isNotNull);
      expect(match!.info.id, 'stagnone');
    });
  });

}

/// `SpotApi` minimale che torna [rows] tali e quali da `nearby`, senza
/// alcun filtro (né bbox né `kind`) — simula un backend che avesse
/// dimenticato il filtro server-side, per isolare e testare la sola rete di
/// sicurezza lato Dart in `SpotRepository.nearest`.
class _UnfilteredNearbyApi implements SpotApi {
  _UnfilteredNearbyApi(this.rows);

  final List<Map<String, dynamic>> rows;

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async {
    for (final row in rows) {
      if (row['id'] == id) return row;
    }
    return null;
  }

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async => const [];

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    double deltaDeg = 0.25,
    int limit = 20,
  }) async => rows;
}

/// Fake [SpotGroupApi] — no network, mirrors `spot_groups`/`group_members`'
/// own semantics closely enough for [SpotGroupRepository]'s own logic to be
/// exercised honestly (first join creates a group id, member count is a
/// live tally, `isMember` is a real membership lookup).
class _FakeSpotGroupApi implements SpotGroupApi {
  final Map<String, String> groupsBySpot = {}; // spotId -> groupId
  final Map<String, Set<String>> members = {}; // groupId -> userIds
  final List<String> callLog = [];
  int _nextId = 1;

  @override
  Future<Map<String, dynamic>?> fetchGroupBySpot(String spotId) async {
    final String? groupId = groupsBySpot[spotId];
    return groupId == null ? null : {'id': groupId};
  }

  @override
  Future<int> countMembers(String groupId) async => members[groupId]?.length ?? 0;

  @override
  Future<bool> isMember({required String groupId, required String userId}) async {
    return members[groupId]?.contains(userId) ?? false;
  }

  @override
  Future<String> joinGroup(String spotId) async {
    callLog.add('joinGroup:$spotId');
    final String? existing = groupsBySpot[spotId];
    if (existing != null) {
      (members[existing] ??= {}).add('joiner');
      return existing;
    }
    final String groupId = 'group-${_nextId++}';
    groupsBySpot[spotId] = groupId;
    members[groupId] = {'creator'};
    return groupId;
  }

  @override
  Future<void> leaveGroup({required String groupId, required String userId}) async {
    members[groupId]?.remove(userId);
  }
}

/// Fallisce la prima `fetchById` e poi risponde: replica la rete che torna.
class _FlakySpotApi implements SpotApi {
  _FlakySpotApi(this.row);

  final Map<String, dynamic> row;
  bool failNext = true;

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async {
    if (failNext) throw StateError('rete assente');
    return row['id'] == id ? row : null;
  }

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async {
    if (failNext) throw StateError('rete assente');
    return const [];
  }

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    double deltaDeg = 0.25,
    int limit = 20,
  }) async {
    if (failNext) throw StateError('rete assente');
    return [row];
  }
}
