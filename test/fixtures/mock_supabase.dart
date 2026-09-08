/// Un `SupabaseClient` vero con un `MockClient` di `package:http` al posto
/// del socket: le query PostgREST/RPC/Functions vengono costruite dal
/// pacchetto reale (stessi encoder, stessi header) e catturate qui, così un
/// test può asserire sulla stringa che finirebbe davvero sul filo (N0).
library;

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CapturedRequest {
  const CapturedRequest({
    required this.method,
    required this.url,
    required this.headers,
    required this.body,
  });

  final String method;
  final Uri url;
  final Map<String, String> headers;
  final String body;

  /// Primo valore del query param [name] (`null` se assente).
  String? param(String name) => url.queryParameters[name];

  /// Tutti i valori del query param [name] (PostgREST ne appende più d'uno
  /// per `eq`/`or` sulla stessa colonna).
  List<String> params(String name) => url.queryParametersAll[name] ?? const [];

  Map<String, dynamic> get json => (jsonDecode(body) as Map).cast<String, dynamic>();

  @override
  String toString() => '$method ${url.path}?${url.query}';
}

class MockSupabase {
  MockSupabase(this._respond) {
    client = SupabaseClient(
      baseUrl,
      'test-anon-key',
      httpClient: MockClient(_handle),
      // Niente timer di auto-refresh né retry: il test deve fare esattamente
      // una richiesta e finire senza timer pendenti.
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      postgrestOptions: const PostgrestClientOptions(retryEnabled: false),
    );
  }

  static const String baseUrl = 'https://contract.test';

  final http.Response Function(CapturedRequest request) _respond;
  final List<CapturedRequest> requests = [];
  late final SupabaseClient client;

  CapturedRequest get single => requests.single;

  Future<http.Response> _handle(http.Request request) async {
    final CapturedRequest captured = CapturedRequest(
      method: request.method,
      url: request.url,
      headers: Map<String, String>.of(request.headers),
      body: request.body,
    );
    requests.add(captured);
    final http.Response response = _respond(captured);
    // `postgrest` legge `response.request!.method` per distinguere HEAD:
    // la Response va ricostruita con la request originale allegata.
    return http.Response.bytes(
      response.bodyBytes,
      response.statusCode,
      request: request,
      headers: response.headers,
    );
  }

  Future<void> dispose() => client.dispose();
}

http.Response jsonRows(List<Map<String, dynamic>> rows) =>
    http.Response(jsonEncode(rows), 200, headers: const {'content-type': 'application/json'});

http.Response jsonObject(Map<String, dynamic> row) =>
    http.Response(jsonEncode(row), 200, headers: const {'content-type': 'application/json'});

/// Risposta di una RPC che restituisce uno scalare (`returns integer`):
/// PostgREST manda il numero nudo, non un oggetto.
http.Response jsonScalar(num value) =>
    http.Response(jsonEncode(value), 200, headers: const {'content-type': 'application/json'});

/// Risposta di un `.count(CountOption.exact)` — HEAD, corpo vuoto, il numero
/// sta nell'header `content-range` (chiave minuscola: è così che `postgrest`
/// la cerca).
http.Response headCount(int count) =>
    http.Response('', 200, headers: {'content-range': '0-0/$count'});
