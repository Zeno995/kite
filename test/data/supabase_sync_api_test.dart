import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kite/data/sync/supabase_sync_api.dart';
import 'package:kite/data/sync/sync_api.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('classifySyncError (A43, N143, N100)', () {
    test('AuthRetryableFetchException (rete durante il refresh) → backoff, NON auth', () {
      final Object e = AuthRetryableFetchException(message: 'SocketException');
      expect(classifySyncError(e), same(e));
    });

    test('AuthSessionMissingException e AuthApiException → SyncAuthException', () {
      // `AuthSessionMissingException` non ha un costruttore const in
      // gotrue 2.27 — unica deviazione dal brief, che lo assumeva const.
      expect(classifySyncError(AuthSessionMissingException()), isA<SyncAuthException>());
      expect(
        classifySyncError(const AuthApiException('Invalid Refresh Token', statusCode: '400')),
        isA<SyncAuthException>(),
      );
    });

    test('PostgrestException PGRST301 (JWT expired) → auth', () {
      expect(
        classifySyncError(const PostgrestException(message: 'JWT expired', code: 'PGRST301')),
        isA<SyncAuthException>(),
      );
    });

    test('42501 con "jwt" nel messaggio NON è auth: è permanente', () {
      final Object mapped = classifySyncError(
        const PostgrestException(message: 'permission denied (jwt role)', code: '42501'),
      );
      expect(mapped, isA<SyncPermanentException>());
      expect((mapped as SyncPermanentException).code, '42501');
    });

    test('23514 check_violation → permanente', () {
      expect(
        classifySyncError(const PostgrestException(message: 'violates check', code: '23514')),
        isA<SyncPermanentException>(),
      );
    });

    test('StorageException 401 → auth, 413 → permanente, 503 → backoff', () {
      expect(classifySyncError(const StorageException('x', statusCode: '401')), isA<SyncAuthException>());
      expect(classifySyncError(const StorageException('x', statusCode: '413')), isA<SyncPermanentException>());
      final Object e = const StorageException('x', statusCode: '503');
      expect(classifySyncError(e), same(e));
    });

    test('SocketException e ClientException passano invariati (backoff)', () {
      final Object s = const SocketException('down');
      final Object c = http.ClientException('reset');
      expect(classifySyncError(s), same(s));
      expect(classifySyncError(c), same(c));
    });
  });

  group('publishSession RPC (N150)', () {
    test('una sola chiamata rpc/publish_session con i tre payload e gli id gear', () async {
      final List<http.Request> requests = [];
      final SupabaseClient client = SupabaseClient(
        'http://localhost:54321',
        'anon-key',
        httpClient: MockClient((http.Request req) async {
          requests.add(req);
          // `request:` è obbligatorio: postgrest legge `response.request!`
          // per distinguere una HEAD, e MockClient non lo popola da solo.
          return http.Response('"inserted"', 200, request: req, headers: {'content-type': 'application/json'});
        }),
      );
      addTearDown(client.dispose);
      final SupabaseSyncApi api = SupabaseSyncApi(client);

      await api.publishSession(
        session: RemoteSession(
          id: 'synth-kite-1', userId: 'user-1', sport: 'kite', spotId: null,
          startedAt: DateTime.utc(2026, 8, 1, 10), durationS: 240, visibility: 'public',
          notes: null, feeling: null, conditions: null,
          publishedAt: DateTime.utc(2026, 8, 1, 12), clientUpdatedAt: DateTime.utc(2026, 8, 1, 12),
        ),
        metrics: const RemoteMetrics(
          sessionId: 'synth-kite-1', metricsVersion: 1, distanceM: 2300, maxSpeedKn: 23.3,
          avgSpeedKn: 18.2, jumpCount: 2, maxJumpM: 3.1, totalAirtimeS: 2.9, foilTimeS: null,
          metrics: {'v': 1}, trackRef: 'user-1/synth-kite-1.json.gz', trackVersion: 1,
        ),
        gear: const [RemoteGear(id: 'gear-1', userId: 'user-1', kind: 'kite', name: 'K', sizeLabel: '9')],
        gearIds: const ['gear-1'],
      );

      expect(requests, hasLength(1));
      expect(requests.single.url.path, '/rest/v1/rpc/publish_session');
      final Map<String, dynamic> body = (jsonDecode(requests.single.body) as Map).cast<String, dynamic>();
      final Map<String, dynamic> sessionJson = (body['p_session'] as Map).cast<String, dynamic>();
      final Map<String, dynamic> metricsJson = (body['p_metrics'] as Map).cast<String, dynamic>();
      expect(sessionJson['id'], 'synth-kite-1');
      expect(sessionJson['started_at'], '2026-08-01T10:00:00.000Z');
      expect(metricsJson['track_ref'], 'user-1/synth-kite-1.json.gz');
      expect(body['p_gear'], hasLength(1));
      expect(body['p_gear_ids'], ['gear-1']);
    });

    test('un esito diverso da inserted/exists è permanente (N149)', () async {
      final SupabaseClient client = SupabaseClient(
        'http://localhost:54321', 'anon-key',
        httpClient: MockClient(
          (http.Request req) async =>
              http.Response('null', 200, request: req, headers: {'content-type': 'application/json'}),
        ),
      );
      addTearDown(client.dispose);
      await expectLater(
        SupabaseSyncApi(client).publishSession(
          session: _anySession(), metrics: _anyMetrics(), gear: const [], gearIds: const [],
        ),
        throwsA(isA<SyncPermanentException>()),
      );
    });
  });
}

RemoteSession _anySession() => RemoteSession(
  id: 's1', userId: 'user-1', sport: 'kite', spotId: null, startedAt: DateTime.utc(2026), durationS: 1,
  visibility: 'private', notes: null, feeling: null, conditions: null,
  publishedAt: DateTime.utc(2026), clientUpdatedAt: DateTime.utc(2026),
);
RemoteMetrics _anyMetrics() => const RemoteMetrics(
  sessionId: 's1', metricsVersion: 1, distanceM: 0, maxSpeedKn: 0, avgSpeedKn: 0, jumpCount: 0,
  maxJumpM: null, totalAirtimeS: 0, foilTimeS: null, metrics: {'v': 1}, trackRef: 'user-1/s1.json.gz', trackVersion: 1,
);
