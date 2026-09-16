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

    // Copertura del ramo di esclusione di `_mentionsKite`: senza questi due
    // casi la fixture non esercita mai il filtro (fix round 1, rilievo 3) —
    // un `_mentionsKite` sempre-vero avrebbe fatto passare gli stessi test.
    test('scarta chi non nomina affatto il kite (es. sport=swimming)', () {
      expect(spots.map((s) => s.name), isNot(contains('Piscina Comunale')));
    });

    test('scarta il kite volato a terra (sport=kite nudo, non kitesurf)', () {
      expect(
        spots.map((s) => s.name),
        isNot(contains('Tai Hang Tun Kite Flying Area')),
      );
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

  // Fix round 1: `_isSchool` faceva match a sottostringa e classificava
  // `school` tre spot veri (Nitinaht Lake Campground, Thorsminde Camping,
  // Velvang Camping) perché "camp" è contenuto in "camping"/"campground".
  // Questo gruppo copre il confine di parola introdotto per risolverlo, sui
  // casi reali trovati nel DB dal revisore.
  group('parseOverpass — classificazione school, confini di parola (fix round 1)', () {
    late List<SpotImport> spots;

    setUpAll(() {
      final Map<String, dynamic> json = jsonDecode(
        File('tool/fixtures/overpass_school_classification.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      spots = parseOverpass(json);
    });

    SpotImport find(String name) => spots.firstWhere((s) => s.name == name);

    test('"camp" non cattura "campground": lo spot resta kind=spot', () {
      expect(find('Nitinaht Lake Campground').kind, 'spot');
    });

    test('"shop" cattura anche il composto senza spazio "Coreshop"', () {
      expect(find('Coreshop').kind, 'school');
    });

    test('il pattern "sport &" cattura i negozi con l\'ampersand nel nome', () {
      expect(find("Robban's Sport & Surf").kind, 'school');
    });

    test('"Sport" nudo senza ampersand resta fuori (coda lunga non inseguita)', () {
      expect(find('Emes Sport').kind, 'spot');
    });

    test('il marcatore composto "wassersport" classifica school', () {
      expect(find('Wassersport Holnis').kind, 'school');
    });

    test('"e.v." (associazione tedesca) classifica school', () {
      expect(find('KBC Kite Boarding Chiemsee e.V.').kind, 'school');
    });

    test('il prefisso "federaz" classifica school a desinenza variabile', () {
      expect(find('Federazione Sportiva Kitesurf Italia').kind, 'school');
    });

    test(
      '"Watersport" (inglese, descrittivo) non fa scattare il marcatore school: '
      'resta uno spot vero, non un negozio',
      () {
        expect(find('Britannia Watersport Beach').kind, 'spot');
      },
    );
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
