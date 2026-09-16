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
/// o memoria esaurita lato server). Senza questo controllo un import
/// troncato passerebbe per completo. `_upsertSpots` non cancella mai nulla
/// (è un upsert, non una sostituzione totale), quindi il rischio non è
/// perdere righe già in `spots`: è che un import parziale non è
/// distinguibile a valle da uno completo — gli elementi mancati in questo
/// giro restano silenziosamente assenti, senza alcun segnale che manchi
/// qualcosa — la chiave `remark` non era gestita affatto.
class OverpassPartialResult implements Exception {
  const OverpassPartialResult(this.remark);

  final String remark;

  @override
  String toString() => 'OverpassPartialResult: $remark';
}

/// Parole che qualificano un POI commerciale o associativo, non uno spot.
/// Sono 48 righe su 290 nel dataset attuale, e 14 su 15 in Italia: lasciarle
/// in ricerca significa che chi cerca "Sardegna" trova un negozio.
///
/// Vanno controllate come PAROLA, non come sottostringa qualunque: un match
/// a sottostringa su `camp` cattura anche "Camping" e "Campground",
/// cancellando spot veri (fix round 1: Nitinaht Lake Campground, Thorsminde
/// Camping, Velvang Camping erano finiti `kind='school'` per questo). Qui il
/// confine si controlla solo a destra (il marker non dev'essere seguito da
/// un'altra lettera/cifra): basta a bloccare "camping"/"campground" perché
/// lì la lettera in più viene DOPO il marker, e non serve un confine anche a
/// sinistra — che romperebbe casi legittimi come "shop" dentro "Coreshop"
/// (nome composto, resta `school` a ragione).
const List<String> kSchoolWordMarkers = <String>[
  'school', 'schule', 'scuola', 'escuela', 'école', 'ecole',
  'shop', 'store', 'negozio', 'center', 'centre', 'centro',
  'club', 'camp', 'rental', 'noleggio', 'academy', 'accademia',
  'resort', 'hotel', 'e.v',
];

/// Marcatori-prefisso deliberati: la desinenza è variabile (szkoła/szkoły,
/// federazione/federazioni, associazione/associazioni, association/
/// associations), quindi si fissa solo l'inizio della parola (il marker non
/// dev'essere preceduto da un'altra lettera/cifra), non l'uguaglianza
/// intera.
const List<String> kSchoolPrefixMarkers = <String>[
  'szko', 'federaz', 'associazion', 'association',
];

/// Marcatori composti abbastanza lunghi e specifici da non avere bisogno di
/// alcun confine di parola: si cercano come sottostringa ovunque.
///
/// `wassersport` copre anche i composti senza spazi (`Wassersportbasis`,
/// `Wassersportcenter`): un termine di 11 caratteri non rischia di comparire
/// per caso dentro una parola non correlata.
///
/// `sport &`/`& sport` coprono negozi il cui nome usa "Sport" affiancato da
/// `&` (`Robban's Sport & Surf`, `Get Wet Bike & Sports`) SENZA usare la
/// parola nuda `sport` come marker: un marker nudo cattura anche
/// "Watersport" nel senso descrittivo di attività (falso positivo reale
/// trovato in `Britannia Watersport Beach`, uno spot vero sul fiume Ottawa,
/// non un negozio) — l'ampersand è il segnale che rende il nome
/// riconoscibile come insegna commerciale. Un caso come "Emes Sport" (senza
/// `&`) resta fuori: è la coda lunga che questa euristica non insegue.
const List<String> kSchoolCompoundMarkers = <String>[
  'wassersport',
  'sport &',
  '& sport',
];

/// Caratteri considerati parte di una "parola" per i confini di matching
/// qui sotto: lettere ASCII, cifre, e le principali lettere accentate usate
/// nei nomi OSM che trattiamo (italiano, francese, tedesco, spagnolo).
const String _wordCharClass = 'a-zà-öø-ÿ0-9';

/// `true` se [marker] compare in [text] (già minuscolo) senza essere
/// seguito da un'altra lettera o cifra.
bool _hasWordSuffixMatch(String text, String marker) {
  return RegExp('${RegExp.escape(marker)}(?![$_wordCharClass])')
      .hasMatch(text);
}

/// `true` se [marker] compare in [text] (già minuscolo) senza essere
/// preceduto da un'altra lettera o cifra (o è a inizio stringa).
bool _hasWordPrefixMatch(String text, String marker) {
  return RegExp('(?:^|[^$_wordCharClass])${RegExp.escape(marker)}')
      .hasMatch(text);
}

bool _isSchool(String name) {
  final String n = name.toLowerCase();
  if (kSchoolWordMarkers.any((m) => _hasWordSuffixMatch(n, m))) return true;
  if (kSchoolPrefixMarkers.any((m) => _hasWordPrefixMatch(n, m))) return true;
  return kSchoolCompoundMarkers.any(n.contains);
}

/// Forme del tag `sport` che indicano kitesurf/kiteboarding vero e proprio.
/// `sport=kite` da solo è il kite volato a terra (kite flying), non il
/// kitesurf, e va escluso esplicitamente (fix round 1: 大坑墩風箏場 Tai Hang
/// Tun Kite Flying Area, Hong Kong, era entrato come spot per un match
/// troppo largo su "contains('kite')"). Il tag può essere una lista
/// separata da `;` (`sailing;kitesurfing;windsurfing`): ogni valore va
/// valutato singolarmente, non l'intera stringa.
bool _mentionsKite(String? sport) {
  if (sport == null) return false;
  return sport.split(';').any((raw) {
    final String v = raw.trim().toLowerCase().replaceAll(RegExp(r'[ _-]'), '');
    return v.contains('kitesurf') || v.contains('kiteboard') || v.contains('kitesail');
  });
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
///   associativo ([kSchoolWordMarkers], [kSchoolPrefixMarkers] o
///   [kSchoolCompoundMarkers]), altrimenti `'spot'`.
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
