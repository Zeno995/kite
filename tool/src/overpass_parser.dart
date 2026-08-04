/// Parser puro per le risposte Overpass API (query `sport=kitesurfing`).
///
/// Nessuna dipendenza di rete: opera solo sulla `Map<String, dynamic>`
/// già decodificata da JSON. Importato sia da `tool/import_spots.dart`
/// (script reale) sia da `test/tool/import_spots_test.dart` (test puro
/// su fixture, niente rete).
library;

/// Attribution obbligatoria per dati OSM (licenza ODbL).
const kOsmAttribution = '© OpenStreetMap contributors (ODbL)';

/// Uno spot importato da OpenStreetMap, pronto per l'upsert su `spots`.
class SpotImport {
  final String name;
  final double lat;
  final double lon;
  final String osmId;
  final String? country;
  final String attribution;

  const SpotImport({
    required this.name,
    required this.lat,
    required this.lon,
    required this.osmId,
    this.country,
    this.attribution = kOsmAttribution,
  });

  /// Riga pronta per `POST /rest/v1/spots` (colonne della tabella `spots`).
  Map<String, dynamic> toRow() => {
        'name': name,
        'lat': lat,
        'lon': lon,
        'country': country,
        'source': 'osm',
        'osm_id': osmId,
        'attribution': attribution,
      };

  @override
  String toString() => 'SpotImport($osmId, $name)';
}

/// Converte la risposta grezza di Overpass (`out center tags;`) in una
/// lista di [SpotImport].
///
/// Regole:
/// - elementi senza `tags.name` vengono scartati;
/// - lat/lon vengono letti direttamente da `node`, oppure da `center`
///   per `way` (richiede `out center` nella query);
/// - `osm_id = '<type>/<id>'` (stabile, usato come chiave di conflitto
///   nell'upsert);
/// - `country` da `tags['addr:country']` se presente, altrimenti `null`.
List<SpotImport> parseOverpass(Map<String, dynamic> json) {
  final elements = (json['elements'] as List<dynamic>?) ?? const [];
  final spots = <SpotImport>[];

  for (final raw in elements) {
    final element = raw as Map<String, dynamic>;
    final tags = (element['tags'] as Map<String, dynamic>?) ?? const {};
    final name = tags['name'] as String?;
    if (name == null || name.isEmpty) continue;

    final type = element['type'] as String;
    final id = element['id'];

    double? lat;
    double? lon;
    if (type == 'node') {
      lat = (element['lat'] as num?)?.toDouble();
      lon = (element['lon'] as num?)?.toDouble();
    } else {
      final center = element['center'] as Map<String, dynamic>?;
      lat = (center?['lat'] as num?)?.toDouble();
      lon = (center?['lon'] as num?)?.toDouble();
    }
    // Difensivo: con `out center` un way senza centro calcolabile non
    // dovrebbe verificarsi, ma non vogliamo che un dato anomalo faccia
    // fallire l'intero import.
    if (lat == null || lon == null) continue;

    spots.add(SpotImport(
      name: name,
      lat: lat,
      lon: lon,
      osmId: '$type/$id',
      country: tags['addr:country'] as String?,
    ));
  }

  return spots;
}
