/// Parser puro per le risposte Overpass API (query `sport~"kite",i`).
///
/// Nessuna dipendenza di rete: opera solo sulla `Map<String, dynamic>`
/// già decodificata da JSON. Importato sia da `tool/import_spots.dart`
/// (script reale) sia da `test/tool/import_spots_test.dart` (test puro
/// su fixture, niente rete).
library;

/// Attribution obbligatoria per dati OSM (licenza ODbL).
const kOsmAttribution = '© OpenStreetMap contributors (ODbL)';

/// Overpass ha risposto 200 ma con `remark`: la risposta è parziale (timeout
/// o memoria esaurita lato server). Senza questo controllo un import troncato
/// passerebbe per completo e cancellerebbe, al giro dopo, righe che esistono
/// ancora — la chiave `remark` non era gestita affatto.
class OverpassPartialResult implements Exception {
  const OverpassPartialResult(this.remark);

  final String remark;

  @override
  String toString() => 'OverpassPartialResult: $remark';
}

/// Parole che qualificano un POI commerciale o associativo, non uno spot.
/// Sono 48 righe su 290 nel dataset attuale, e 14 su 15 in Italia: lasciarle
/// in ricerca significa che chi cerca "Sardegna" trova un negozio.
const List<String> kSchoolMarkers = <String>[
  'school', 'schule', 'scuola', 'szko', 'escuela', 'école', 'ecole',
  'shop', 'store', 'negozio', 'center', 'centre', 'centro',
  'club', 'camp', 'rental', 'noleggio', 'academy', 'accademia',
  'federaz', 'association', 'associazione', 'resort', 'hotel',
];

bool _isSchool(String name) {
  final String n = name.toLowerCase();
  return kSchoolMarkers.any(n.contains);
}

/// `true` se il valore del tag `sport` nomina il kitesurf in una qualsiasi
/// delle forme usate in OSM. Il tag può essere una lista separata da `;`
/// (`sailing;kitesurfing;windsurfing`), ed è il caso che il match esatto
/// dell'import precedente perdeva: in Italia costava il 113% degli elementi
/// con nome.
bool _mentionsKite(String? sport) {
  if (sport == null) return false;
  return sport.toLowerCase().contains('kite');
}

/// Uno spot importato da OpenStreetMap, pronto per l'upsert su `spots`.
class SpotImport {
  final String name;
  final double lat;
  final double lon;
  final String osmId;
  final String? country;
  final String attribution;
  final String kind;

  const SpotImport({
    required this.name,
    required this.lat,
    required this.lon,
    required this.osmId,
    this.country,
    this.attribution = kOsmAttribution,
    this.kind = 'spot',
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
        'kind': kind,
      };

  @override
  String toString() => 'SpotImport($osmId, $name, $kind)';
}

/// Converte la risposta grezza di Overpass (`out center tags;`) in una
/// lista di [SpotImport].
///
/// Regole:
/// - se la risposta contiene `remark` viene lanciato [OverpassPartialResult]:
///   Overpass risponde 200 anche quando il risultato è troncato per timeout
///   o memoria esaurita, e un import parziale non va mai trattato come
///   completo;
/// - elementi senza `tags.name` vengono scartati;
/// - elementi il cui `tags.sport` non nomina il kitesurf (in nessuna delle
///   sue forme/varianti) vengono scartati;
/// - lat/lon vengono letti direttamente da `node`, oppure da `center`
///   per `way` (richiede `out center` nella query);
/// - `osm_id = '<type>/<id>'` (stabile, usato come chiave di conflitto
///   nell'upsert);
/// - `country` da `tags['addr:country']` se presente, altrimenti `null`;
/// - `kind = 'school'` se il nome contiene un marker di POI commerciale/
///   associativo ([kSchoolMarkers]), altrimenti `'spot'`.
List<SpotImport> parseOverpass(Map<String, dynamic> json) {
  final Object? remark = json['remark'];
  if (remark is String && remark.isNotEmpty) {
    throw OverpassPartialResult(remark);
  }

  final elements = (json['elements'] as List<dynamic>?) ?? const [];
  final spots = <SpotImport>[];

  for (final raw in elements) {
    final element = raw as Map<String, dynamic>;
    final tags = (element['tags'] as Map<String, dynamic>?) ?? const {};
    final name = tags['name'] as String?;
    if (name == null || name.isEmpty) continue;
    if (!_mentionsKite(tags['sport'] as String?)) continue;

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
      kind: _isSchool(name) ? 'school' : 'spot',
    ));
  }

  return spots;
}
