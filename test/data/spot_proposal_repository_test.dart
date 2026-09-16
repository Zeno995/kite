import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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

  // Fix round 1 (rilievo IMPORTANT): NominatimGeocodeApi non aveva alcun
  // test — il parsing (double.parse su lat/lon, accesso annidato ad
  // address['state']) e il ramo di errore su status ≠ 200 erano scoperti,
  // e la sheet di proposta (task successivo) si appoggia proprio a questa
  // classe. Nessuna richiesta vera a Nominatim: MockClient di
  // `package:http/testing.dart`, stessa tecnica di
  // `test/data/supabase_bootstrap_test.dart`.
  group('NominatimGeocodeApi', () {
    test('la richiesta e quella giusta: host, path, parametri e User-Agent dedicato', () async {
      http.Request? captured;
      final NominatimGeocodeApi api = NominatimGeocodeApi(MockClient((http.Request request) async {
        captured = request;
        return http.Response('[]', 200);
      }));

      await api.search('Marsala', limit: 3);

      expect(captured, isNotNull);
      expect(captured!.method, 'GET');
      expect(captured!.url.host, 'nominatim.openstreetmap.org');
      expect(captured!.url.path, '/search');
      expect(captured!.url.queryParameters['q'], 'Marsala');
      expect(captured!.url.queryParameters['format'], 'jsonv2');
      expect(captured!.url.queryParameters['addressdetails'], '1');
      expect(captured!.url.queryParameters['countrycodes'], 'it');
      expect(captured!.url.queryParameters['limit'], '3');
      // Presente e non il default del client HTTP (che userebbe qualcosa
      // come "Dart/x.y (dart:io)") — dedicato e con un contatto, non solo
      // "un valore qualsiasi diverso dal default".
      final String? userAgent = captured!.headers['User-Agent'];
      expect(userAgent, isNotNull);
      expect(userAgent, isNot(contains('Dart')));
      expect(userAgent, contains('kite-app-spot-proposal'));
    });

    test('il parsing di una risposta valida produce i GeocodeResult attesi', () async {
      final NominatimGeocodeApi api = NominatimGeocodeApi(MockClient((http.Request request) async {
        return http.Response(
          jsonEncode(<Map<String, dynamic>>[
            {
              'display_name': 'Marsala, Trapani, Sicilia, Italia',
              // Nominatim manda lat/lon come stringhe, non numeri.
              'lat': '37.8604',
              'lon': '12.4809',
              'address': {'state': 'Sicilia'},
            },
          ]),
          200,
        );
      }));

      final List<GeocodeResult> out = await api.search('Marsala');

      expect(out, hasLength(1));
      expect(out.single.label, 'Marsala, Trapani, Sicilia, Italia');
      expect(out.single.lat, closeTo(37.8604, 0.0001));
      expect(out.single.lon, closeTo(12.4809, 0.0001));
      expect(out.single.adminArea, 'Sicilia');
    });

    test('adminArea cade su region quando manca state, resta null quando mancano entrambi', () async {
      final NominatimGeocodeApi apiConRegion = NominatimGeocodeApi(MockClient((http.Request request) async {
        return http.Response(
          jsonEncode(<Map<String, dynamic>>[
            {
              'display_name': 'X',
              'lat': '1.0',
              'lon': '2.0',
              'address': {'region': 'Toscana'},
            },
          ]),
          200,
        );
      }));
      final List<GeocodeResult> outConRegion = await apiConRegion.search('x');
      expect(outConRegion.single.adminArea, 'Toscana');

      final NominatimGeocodeApi apiSenzaNulla = NominatimGeocodeApi(MockClient((http.Request request) async {
        return http.Response(
          jsonEncode(<Map<String, dynamic>>[
            {'display_name': 'Y', 'lat': '1.0', 'lon': '2.0', 'address': <String, dynamic>{}},
          ]),
          200,
        );
      }));
      final List<GeocodeResult> outSenzaNulla = await apiSenzaNulla.search('y');
      expect(outSenzaNulla.single.adminArea, isNull);
    });

    test('uno status diverso da 200 si propaga come eccezione, non come lista vuota', () async {
      final NominatimGeocodeApi api = NominatimGeocodeApi(MockClient((http.Request request) async {
        // 503: Nominatim sovraccarico e un esito realistico.
        return http.Response('Service Unavailable', 503);
      }));

      await expectLater(
        api.search('Marsala'),
        throwsA(isA<http.ClientException>()),
      );
    });

    test('un array vuoto e un vero nessun risultato, diverso dall errore', () async {
      final NominatimGeocodeApi api = NominatimGeocodeApi(MockClient((http.Request request) async {
        return http.Response('[]', 200);
      }));

      final List<GeocodeResult> out = await api.search('xyzzy-inesistente');

      expect(out, isEmpty);
    });
  });
}
