// Test del parser puro Overpass su fixture statica. Nessuna rete: verifica
// solo `parseOverpass` (tool/src/overpass_parser.dart), mai il main dello
// script (tool/import_spots.dart, che fa I/O reale e non va importato qui).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/src/overpass_parser.dart';

void main() {
  final fixture = jsonDecode(
    File('tool/fixtures/overpass_sample.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  test('scarta gli elementi senza tags.name', () {
    final spots = parseOverpass(fixture);
    expect(spots, hasLength(2));
  });

  test('nodo con nome: lat/lon letti direttamente dal nodo', () {
    final spots = parseOverpass(fixture);
    final spot = spots.firstWhere((s) => s.osmId == 'node/2547891023');
    expect(spot.name, 'Spiaggia di Jesolo');
    expect(spot.lat, 45.4368);
    expect(spot.lon, 12.3155);
    expect(spot.country, isNull);
    expect(spot.attribution, kOsmAttribution);
  });

  test('way con center: lat/lon letti da tags.center, country da addr:country', () {
    final spots = parseOverpass(fixture);
    final spot = spots.firstWhere((s) => s.osmId == 'way/389012456');
    expect(spot.name, 'Playa de Levante');
    expect(spot.lat, 38.9765);
    expect(spot.lon, 1.4321);
    expect(spot.country, 'ES');
  });

  test('nodo senza tags.name viene scartato', () {
    final spots = parseOverpass(fixture);
    expect(spots.any((s) => s.osmId == 'node/5501234987'), isFalse);
  });

  test('osm_id stabile nel formato <type>/<id>', () {
    final spots = parseOverpass(fixture);
    final ids = spots.map((s) => s.osmId).toSet();
    expect(ids, {'node/2547891023', 'way/389012456'});
  });

  test('toRow produce le colonne attese per l\'upsert su spots', () {
    final spots = parseOverpass(fixture);
    final row = spots.firstWhere((s) => s.osmId == 'way/389012456').toRow();
    expect(row, {
      'name': 'Playa de Levante',
      'lat': 38.9765,
      'lon': 1.4321,
      'country': 'ES',
      'source': 'osm',
      'osm_id': 'way/389012456',
      'attribution': kOsmAttribution,
      'kind': 'spot',
    });
  });

  test('parser puro: nessuna dipendenza dalla fixture su disco', () {
    final minimal = {
      'elements': [
        {
          'type': 'node',
          'id': 1,
          'lat': 0.0,
          'lon': 0.0,
          'tags': {'name': 'Test Spot', 'sport': 'kitesurfing'},
        },
      ],
    };
    final spots = parseOverpass(minimal);
    expect(spots, hasLength(1));
    expect(spots.single.osmId, 'node/1');
  });

  test('elements assente/vuoto → lista vuota, nessun crash', () {
    expect(parseOverpass(const {}), isEmpty);
    expect(parseOverpass(const {'elements': <dynamic>[]}), isEmpty);
  });

  group('parseOverpass — tag allargati e classificazione', () {
    late List<SpotImport> spots;

    setUpAll(() {
      final Map<String, dynamic> json =
          jsonDecode(File('tool/fixtures/overpass_multivalue.json').readAsStringSync())
              as Map<String, dynamic>;
      spots = parseOverpass(json);
    });

    test('tiene i valori sport multipli separati da ;', () {
      expect(spots.map((s) => s.name), contains('Adriatico Wind Club'));
    });

    test('tiene le varianti kitesurf e kite_surf', () {
      expect(spots.map((s) => s.name), containsAll(<String>['Kitelife', 'Punta Vera']));
    });

    test('scarta ancora gli elementi senza nome', () {
      expect(spots.length, 4);
    });

    test('classifica scuole e negozi come kind=school', () {
      final SpotImport scuola =
          spots.firstWhere((s) => s.name == 'Scuola Kite Salento');
      expect(scuola.kind, 'school');
    });

    test('uno spot normale resta kind=spot', () {
      final SpotImport spot = spots.firstWhere((s) => s.name == 'Punta Vera');
      expect(spot.kind, 'spot');
      expect(spot.country, 'IT');
    });

    test('toRow include kind', () {
      final SpotImport spot = spots.firstWhere((s) => s.name == 'Punta Vera');
      expect(spot.toRow()['kind'], 'spot');
    });
  });

  test('una risposta con remark e un risultato parziale, non un successo', () {
    expect(
      () => parseOverpass(<String, dynamic>{
        'remark': 'runtime error: Query timed out',
        'elements': <dynamic>[],
      }),
      throwsA(isA<OverpassPartialResult>()),
    );
  });
}
