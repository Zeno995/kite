/// Proposta di uno spot mancante da parte dell'utente.
///
/// Lo spot proposto nasce `status='pending'` ed è visibile **solo a chi l'ha
/// proposto** (policy `spots_select`: `status='public' or created_by =
/// auth.uid()`). Diventa pubblico quando il founder esegue `spot_approve`
/// dal dashboard Supabase: non esiste nessuna superficie di approvazione
/// dentro l'app, per scelta.
///
/// Stesso taglio del resto di `data/community`: [SpotProposalApi] è un
/// contratto senza tipi `supabase_flutter` nella superficie pubblica, così un
/// fake nei test non ha bisogno di rete; [SupabaseSpotProposalApi] è l'unica
/// implementazione reale.
library;

import 'dart:convert';

import 'package:characters/characters.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/community_models.dart';
import '../remote/supabase_providers.dart';
import 'spot_repository.dart';

// [SpotMatch] è il tipo di ritorno di [SpotProposalRepository.candidatesNear]:
// senza questo export un file che importa solo questa libreria (com'è il
// test — vedi `test/data/spot_proposal_repository_test.dart`) non lo vede,
// perché un `import` semplice non è transitivo in Dart. Solo `SpotMatch`,
// non l'intero `spot_repository.dart`: quel file espone anche i gruppi spot
// e la ricerca per nome, estranei a questa libreria.
export 'spot_repository.dart' show SpotMatch;

/// Raggio entro cui si cerca un possibile duplicato prima di proporre.
/// 3 km: la gran parte delle proposte doppie nasce da chi non trova un nome
/// che *esiste già*, non da chi inventa un posto nuovo a 200 metri.
const double kProposalDuplicateRadiusM = 3000;

abstract interface class SpotProposalApi {
  /// `nearby_spots(lat, lon, radiusM, 10)` — righe con `distance_m`.
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    required double radiusM,
  });

  /// Insert su `spots`; ritorna l'id della riga creata.
  Future<String> insert(Map<String, dynamic> row);
}

class SupabaseSpotProposalApi implements SpotProposalApi {
  SupabaseSpotProposalApi(this._client);

  final SupabaseClient _client;

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    required double radiusM,
  }) async {
    final List<dynamic> rows = await _client.rpc<List<dynamic>>(
      'nearby_spots',
      params: {'p_lat': lat, 'p_lon': lon, 'p_radius_m': radiusM, 'p_limit': 10},
    );
    return [for (final row in rows) row as Map<String, dynamic>];
  }

  @override
  Future<String> insert(Map<String, dynamic> row) async {
    final Map<String, dynamic> created =
        await _client.from('spots').insert(row).select('id').single();
    return created['id'] as String;
  }
}

class SpotProposalRepository {
  SpotProposalRepository(this._api, {required String? userId}) : _userId = userId;

  final SpotProposalApi _api;
  final String? _userId;

  /// Spot già noti entro [radiusM] dal punto, dal più vicino. La UI li mostra
  /// prima di lasciar proporre: "intendevi questo?".
  Future<List<SpotMatch>> candidatesNear({
    required double lat,
    required double lon,
    double radiusM = kProposalDuplicateRadiusM,
  }) async {
    final List<Map<String, dynamic>> rows =
        await _api.nearby(lat: lat, lon: lon, radiusM: radiusM);
    final List<SpotMatch> out = <SpotMatch>[];
    for (final Map<String, dynamic> row in rows) {
      final Object? rowLat = row['lat'];
      final Object? rowLon = row['lon'];
      final Object? distance = row['distance_m'];
      if (rowLat is! num || rowLon is! num || distance is! num) continue;
      final String? country = row['country'] as String?;
      out.add(SpotMatch(
        info: SpotInfo(
          id: row['id'] as String,
          name: row['name'] as String,
          cityRegion: (country != null && country.trim().isNotEmpty) ? country : '—',
        ),
        distanceKm: distance.toDouble() / 1000,
        lat: rowLat.toDouble(),
        lon: rowLon.toDouble(),
      ));
    }
    out.sort((SpotMatch a, SpotMatch b) => a.distanceKm.compareTo(b.distanceKm));
    return out;
  }

  /// Crea la proposta e ne ritorna l'id.
  ///
  /// I quattro valori fissi (`status`, `kind`, `source`, `created_by`) non
  /// sono una comodità: sono esattamente ciò che il `with check` della policy
  /// `spots_propose` pretende. Scriverli qui rende l'errore leggibile in Dart
  /// invece che come un 42501 opaco.
  Future<String> propose({
    required String name,
    required double lat,
    required double lon,
    String? adminArea,
    String? country,
  }) async {
    final String userId = _userId ??
        (throw StateError('propose richiede un utente autenticato'));
    final String trimmed = name.trim();
    // `.characters.length` (grafemi), non `.length` (unità UTF-16): Postgres
    // conta caratteri con `char_length()`, e per un'emoji fuori dal BMP i due
    // divergono (review finale M4, stesso bug di `_canConfirm` nella sheet).
    final int length = trimmed.characters.length;
    if (length < 2 || length > 60) {
      throw ArgumentError.value(name, 'name', 'il nome deve stare fra 2 e 60 caratteri');
    }
    return _api.insert(<String, dynamic>{
      'name': trimmed,
      'lat': lat,
      'lon': lon,
      // Non si hardcoda 'IT': lo spot di un utente straniero verrebbe
      // etichettato italiano, e la policy non impone nulla su questa colonna.
      // Arriva da Nominatim quando c'e', altrimenti resta null e lo valorizzo
      // io in approvazione.
      'country': country,
      'admin_area': adminArea,
      'source': 'community',
      'kind': 'spot',
      'status': 'pending',
      'created_by': userId,
      'proposed_at': DateTime.now().toUtc().toIso8601String(),
      'attribution': kProposalAttribution,
    });
  }
}

/// Le coordinate arrivano da una traccia GPS dell'utente o da Nominatim
/// (OSM): in entrambi i casi l'attribuzione ODbL è dovuta.
const String kProposalAttribution =
    '© OpenStreetMap contributors (ODbL) — proposto dalla community';

// ── Geocoding ───────────────────────────────────────────────────────────

class GeocodeResult {
  const GeocodeResult({
    required this.label,
    required this.lat,
    required this.lon,
    this.adminArea,
  });

  /// Etichetta leggibile, es. "Marsala, Trapani, Sicilia".
  final String label;
  final double lat;
  final double lon;
  final String? adminArea;
}

abstract interface class GeocodeApi {
  Future<List<GeocodeResult>> search(String query, {int limit = 5});
}

/// Nominatim (OSM). Vincoli d'uso rispettati: User-Agent dedicato e
/// identificabile, una richiesta per interazione utente (il campo è già
/// debounced a 300 ms), nessun uso in batch. `countrycodes=it` perché questa
/// superficie serve a coprire l'Italia, dove la lacuna è misurata.
class NominatimGeocodeApi implements GeocodeApi {
  NominatimGeocodeApi(this._client);

  final http.Client _client;

  // Stessa forma di `tool/import_spots.dart`'s `_userAgent`: nome componente
  // + versione + contatto raggiungibile, non solo "dedicato". La buona
  // prassi di Nominatim chiede di poter essere contattati se l'uso viene
  // segnalato come abusivo — un User-Agent senza contatto la soddisfa solo a
  // metà.
  static const String _userAgent = 'kite-app-spot-proposal/1.0 (+https://github.com/)';

  @override
  Future<List<GeocodeResult>> search(String query, {int limit = 5}) async {
    final Uri uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': query,
      'format': 'jsonv2',
      'addressdetails': '1',
      'countrycodes': 'it',
      'limit': '$limit',
    });
    final http.Response response =
        await _client.get(uri, headers: {'User-Agent': _userAgent});
    if (response.statusCode != 200) {
      // Si propaga: la UI deve poter dire "non ha funzionato", non "nessun
      // risultato" (audit 9).
      throw http.ClientException(
        'Nominatim ha risposto ${response.statusCode}',
        uri,
      );
    }
    final List<dynamic> rows = jsonDecode(response.body) as List<dynamic>;
    return [
      for (final dynamic raw in rows)
        if (raw is Map<String, dynamic>) _parseResult(raw),
    ];
  }

  GeocodeResult _parseResult(Map<String, dynamic> row) {
    final Map<String, dynamic> address =
        (row['address'] as Map<String, dynamic>?) ?? const {};
    return GeocodeResult(
      label: row['display_name'] as String? ?? '',
      lat: double.parse(row['lat'] as String),
      lon: double.parse(row['lon'] as String),
      adminArea: address['state'] as String? ?? address['region'] as String?,
    );
  }
}

// ── Riverpod ────────────────────────────────────────────────────────────

final spotProposalApiProvider = Provider<SpotProposalApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseSpotProposalApi(client);
});

final spotProposalRepositoryProvider = Provider<SpotProposalRepository?>((ref) {
  final SpotProposalApi? api = ref.watch(spotProposalApiProvider);
  if (api == null) return null;
  return SpotProposalRepository(
    api,
    userId: ref.watch(authUserProvider).valueOrNull?.id,
  );
});

final geocodeApiProvider = Provider<GeocodeApi>((ref) {
  return NominatimGeocodeApi(http.Client());
});

/// Risultati del geocoding per una query. `autoDispose` e keyed sulla query,
/// come `spotSearchProvider`: ogni prefisso digitato creerebbe altrimenti
/// un'istanza trattenuta per sempre (audit 89). L'errore **si propaga**.
final geocodeSearchProvider =
    FutureProvider.autoDispose.family<List<GeocodeResult>, String>((ref, query) async {
  final String trimmed = query.trim();
  if (trimmed.isEmpty) return const [];
  return ref.watch(geocodeApiProvider).search(trimmed);
});
