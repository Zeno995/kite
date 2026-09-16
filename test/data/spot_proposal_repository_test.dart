import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/spot_proposal_repository.dart';

class _FakeProposalApi implements SpotProposalApi {
  _FakeProposalApi({this.nearbyRows = const [], this.throwOnInsert});

  final List<Map<String, dynamic>> nearbyRows;
  final Object? throwOnInsert;
  Map<String, dynamic>? lastRow;

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    required double radiusM,
  }) async => nearbyRows;

  @override
  Future<String> insert(Map<String, dynamic> row) async {
    if (throwOnInsert != null) throw throwOnInsert!;
    lastRow = row;
    return 'nuovo-id';
  }
}

void main() {
  test('candidatesNear ordina per distanza crescente', () async {
    final repo = SpotProposalRepository(
      _FakeProposalApi(nearbyRows: <Map<String, dynamic>>[
        {'id': 'b', 'name': 'Lontano', 'lat': 37.90, 'lon': 12.50,
         'country': 'IT', 'distance_m': 2400.0},
        {'id': 'a', 'name': 'Vicino', 'lat': 37.86, 'lon': 12.48,
         'country': 'IT', 'distance_m': 180.0},
      ]),
      userId: 'u1',
    );

    final List<SpotMatch> out =
        await repo.candidatesNear(lat: 37.8604, lon: 12.4809);

    expect(out.map((m) => m.info.name), <String>['Vicino', 'Lontano']);
    expect(out.first.distanceKm, closeTo(0.18, 0.001));
  });

  test('propose scrive la riga con gli invarianti che la policy pretende', () async {
    final _FakeProposalApi api = _FakeProposalApi();
    final repo = SpotProposalRepository(api, userId: 'u1');

    final String id = await repo.propose(
      name: '  Lo Stagnone  ',
      lat: 37.8604,
      lon: 12.4809,
      adminArea: 'Sicilia',
    );

    expect(id, 'nuovo-id');
    expect(api.lastRow!['name'], 'Lo Stagnone');       // trimmato
    expect(api.lastRow!['status'], 'pending');
    expect(api.lastRow!['kind'], 'spot');
    expect(api.lastRow!['source'], 'community');
    expect(api.lastRow!['created_by'], 'u1');
    expect(api.lastRow!.containsKey('osm_id'), isFalse);
    expect(api.lastRow!['admin_area'], 'Sicilia');
  });

  test('propose rifiuta un nome piu corto di 2 caratteri senza toccare la rete', () async {
    final _FakeProposalApi api = _FakeProposalApi();
    await expectLater(
      SpotProposalRepository(api, userId: 'u1').propose(name: ' a ', lat: 1, lon: 1),
      throwsA(isA<ArgumentError>()),
    );
    expect(api.lastRow, isNull);
  });

  test('propose senza utente e un errore, non un no-op silenzioso', () async {
    await expectLater(
      SpotProposalRepository(_FakeProposalApi(), userId: null)
          .propose(name: 'Valido', lat: 1, lon: 1),
      throwsA(isA<StateError>()),
    );
  });

  test('un errore di rete sull insert si propaga', () async {
    await expectLater(
      SpotProposalRepository(
        _FakeProposalApi(throwOnInsert: Exception('rete')),
        userId: 'u1',
      ).propose(name: 'Valido', lat: 1, lon: 1),
      throwsA(isA<Exception>()),
    );
  });
}
