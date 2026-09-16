// Import spot kitesurfing da OpenStreetMap (Overpass API) su Supabase.
//
// Uso: dart run tool/import_spots.dart   (eseguire dalla repo root: legge
// `.env` dal cwd).
//
// Richiede SUPABASE_URL e SUPABASE_SERVICE_ROLE_KEY in `.env` (MAI la anon
// key: la tabella `spots` non consente insert/update ad anon/authenticated,
// solo a service_role). Idempotente: upsert con
// `on_conflict=osm_id` + `Prefer: resolution=merge-duplicates`.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import 'src/overpass_parser.dart';

const _primaryEndpoint = 'https://overpass-api.de/api/interpreter';
const _fallbackEndpoint = 'https://overpass.kumi.systems/api/interpreter';
// `sport~"kite",i` invece del match esatto su "kitesurfing": il tag `sport`
// in OSM è spesso una lista (`sailing;kitesurfing;windsurfing`) o una
// variante (`kitesurf`, `kite_surf`). Il match esatto, misurato il
// 2026-09-15, perdeva il 71% degli elementi italiani e il 113% di quelli con
// nome. Le `relation` restano fuori: in Italia sono 0, misurate.
const _overpassQuery = '[out:json][timeout:180];'
    '( node["sport"~"kite",i]; way["sport"~"kite",i]; );'
    ' out center tags;';
const _batchSize = 500;
// overpass-api.de (Apache) risponde 406 se lo User-Agent è assente o è il
// default del client HTTP (es. "Dart/x.y (dart:io)"): serve uno User-Agent
// esplicito e descrittivo (verificato empiricamente).
const _userAgent = 'kite-app-osm-import/1.0 (+https://github.com/)';

Future<void> main(List<String> args) async {
  final env = _loadEnv(File('.env'));

  final supabaseUrl = env['SUPABASE_URL'];
  final serviceKey = env['SUPABASE_SERVICE_ROLE_KEY'];

  if (supabaseUrl == null || supabaseUrl.isEmpty) {
    stderr.writeln('import_spots: SUPABASE_URL mancante in .env');
    exit(1);
  }
  if (serviceKey == null || serviceKey.isEmpty) {
    stderr.writeln(
      'import_spots: SUPABASE_SERVICE_ROLE_KEY mancante in .env '
      '(MAI la anon key: spots non accetta insert/update da anon/authenticated)',
    );
    exit(1);
  }

  stdout.writeln('import_spots: query Overpass in corso (può richiedere '
      'fino a 3 minuti)...');
  final json = await _fetchOverpass();

  final elements = (json['elements'] as List<dynamic>?) ?? const [];
  final totalElements = elements.length;

  final List<SpotImport> spots;
  try {
    spots = parseOverpass(json);
  } on OverpassPartialResult catch (e) {
    // 200 con `remark` è un fallimento travestito da successo: interrompere
    // è l'unica risposta onesta, perché un upsert parziale non è
    // distinguibile a valle da un import completo.
    stderr.writeln('import_spots: risposta PARZIALE da Overpass — ${e.remark}');
    stderr.writeln('import_spots: nessun upsert eseguito, riprovare più tardi.');
    exit(1);
  }

  final discarded = totalElements - spots.length;
  final schools = spots.where((s) => s.kind == 'school').length;

  stdout.writeln(
    'import_spots: elementi totali=$totalElements '
    'scartati=$discarded parsati=${spots.length} '
    '(spot=${spots.length - schools} scuole/negozi=$schools)',
  );

  if (spots.isEmpty) {
    stdout.writeln('import_spots: nessuno spot da importare, fine.');
    return;
  }

  final upserted = await _upsertSpots(
    supabaseUrl: supabaseUrl,
    serviceKey: serviceKey,
    spots: spots,
  );

  stdout.writeln(
    'import_spots: FATTO — totale=$totalElements '
    // Stessa etichetta della riga 76: `discarded` conta ogni scarto (senza
    // nome O non-kite), non solo i senza-nome — l'etichetta vecchia
    // (`scartati_senza_nome`) mentiva da quando `_mentionsKite` ha iniziato
    // a scartare anche in base al tag `sport` (review finale M5).
    'scartati=$discarded upsertati=$upserted',
  );
}

/// Parsing minimale di `.env` (chiave=valore, commenti `#`, niente
/// dipendenze). Non usa `dotenv` per restare coerente con `tool/db.sh`.
Map<String, String> _loadEnv(File file) {
  if (!file.existsSync()) {
    stderr.writeln(
      'import_spots: manca ${file.path} (eseguire dalla repo root, '
      'copiare .env.example in .env e compilare)',
    );
    exit(1);
  }
  final env = <String, String>{};
  for (final rawLine in file.readAsLinesSync()) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final eq = line.indexOf('=');
    if (eq == -1) continue;
    final key = line.substring(0, eq).trim();
    var value = line.substring(eq + 1).trim();
    final isQuoted = value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")));
    if (isQuoted) {
      value = value.substring(1, value.length - 1);
    }
    env[key] = value;
  }
  return env;
}

/// Interroga Overpass con un piano di retry: tentativo primario, se
/// 429/504/errore di rete attende 60s e riprova sullo stesso endpoint,
/// infine un ultimo tentativo su un endpoint mirror.
Future<Map<String, dynamic>> _fetchOverpass() async {
  final plan = <({String endpoint, Duration? waitBefore})>[
    (endpoint: _primaryEndpoint, waitBefore: null),
    (endpoint: _primaryEndpoint, waitBefore: const Duration(seconds: 60)),
    (endpoint: _fallbackEndpoint, waitBefore: null),
  ];

  Object? lastError;
  for (final step in plan) {
    if (step.waitBefore != null) {
      stdout.writeln(
        'import_spots: attendo ${step.waitBefore!.inSeconds}s prima di '
        'riprovare...',
      );
      await Future<void>.delayed(step.waitBefore!);
    }
    try {
      stdout.writeln('import_spots: POST ${step.endpoint}');
      final response = await http
          .post(
            Uri.parse(step.endpoint),
            headers: {'User-Agent': _userAgent},
            body: _overpassQuery,
          )
          .timeout(const Duration(seconds: 190));
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      lastError = 'HTTP ${response.statusCode}';
      stderr.writeln(
        'import_spots: risposta non ok (${response.statusCode}) da '
        '${step.endpoint}',
      );
    } catch (e) {
      lastError = e;
      stderr.writeln('import_spots: errore rete su ${step.endpoint}: $e');
    }
  }

  stderr.writeln('import_spots: impossibile ottenere dati da Overpass: '
      '$lastError');
  exit(1);
}

/// Upsert a batch da [_batchSize] via REST, `on_conflict=osm_id` +
/// `merge-duplicates` (idempotente: aggiorna nome/posizione se OSM cambia).
Future<int> _upsertSpots({
  required String supabaseUrl,
  required String serviceKey,
  required List<SpotImport> spots,
}) async {
  final uri = Uri.parse('$supabaseUrl/rest/v1/spots?on_conflict=osm_id');
  var upserted = 0;

  for (var i = 0; i < spots.length; i += _batchSize) {
    final end = math.min(i + _batchSize, spots.length);
    final batch = spots.sublist(i, end);
    final body = jsonEncode(batch.map((s) => s.toRow()).toList());

    final response = await http
        .post(
          uri,
          headers: {
            'apikey': serviceKey,
            'Authorization': 'Bearer $serviceKey',
            'Content-Type': 'application/json',
            'Prefer': 'resolution=merge-duplicates,return=minimal',
          },
          body: body,
        )
        .timeout(const Duration(seconds: 60));

    if (response.statusCode == 200 || response.statusCode == 201) {
      upserted += batch.length;
      stdout.writeln(
        'import_spots: batch ${i ~/ _batchSize + 1} ok (${batch.length} '
        'righe)',
      );
    } else {
      stderr.writeln(
        'import_spots: batch fallito (${response.statusCode}): '
        '${response.body}',
      );
      exit(1);
    }
  }

  return upserted;
}
