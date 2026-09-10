import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kite/data/coach/coach_repository.dart';
import 'package:kite/data/community/feed_repository.dart';
import 'package:kite/data/community/leaderboard_providers.dart';
import 'package:kite/data/community/profile_repository.dart';
import 'package:kite/data/community/spot_repository.dart';
import 'package:kite/data/community/weather_providers.dart';
import 'package:kite/data/sync/supabase_sync_api.dart';
import 'package:kite/data/sync/sync_api.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../fixtures/mock_supabase.dart';

void main() {
  group('SupabaseFeedApi', () {
    test('fetchFeedPage: embed disambiguato, keyset composito, ordine e limit', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await SupabaseFeedApi(mock.client).fetchFeedPage(
        before: FeedCursor(startedAt: DateTime.utc(2026, 9, 1, 8, 30), id: 'sess-9'),
        limit: 21,
      );

      final CapturedRequest req = mock.single;
      expect(req.method, 'GET');
      expect(req.url.path, '/rest/v1/sessions');
      // PGRST201 (HTTP 300) in produzione: `profiles!inner` da solo è ambiguo
      // da quando anche `reactions` ha una FK verso `profiles`. L'hint sul
      // nome del vincolo è l'unica forma che il server accetta.
      expect(req.param('select'), contains('profiles!sessions_user_id_fkey!inner(username,display_name,avatar_url)'));
      expect(req.param('select'), contains('session_metrics(max_jump_m,max_speed_kn,jump_count,foil_time_s)'));
      expect(req.param('select'), contains('reactions(count)'));
      expect(req.param('select'), isNot(contains('session_metrics(*)')));
      expect(
        req.params('or').single,
        '(started_at.lt.2026-09-01T08:30:00.000Z,and(started_at.eq.2026-09-01T08:30:00.000Z,id.lt.sess-9))',
      );
      expect(req.param('order'), 'started_at.desc.nullslast,id.desc.nullslast');
      expect(req.param('limit'), '21');
    });

    test(
      'fetchFeedPage con currentUserId: filtro privacy (C0) E keyset, due `or` distinti sul filo',
      () async {
        // C0 «sessioni private nel feed»: `currentUserId` aggiunge un secondo
        // `.or(...)` (privacy) accanto a quello del cursore keyset. Un
        // singolo `req.params('or').single` non basta più a descrivere la
        // richiesta — qui si asserisce l'intera lista, nell'ordine reale in
        // cui `fetchFeedPage` li applica (privacy prima, keyset dopo).
        final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
        addTearDown(mock.dispose);

        await SupabaseFeedApi(mock.client).fetchFeedPage(
          before: FeedCursor(startedAt: DateTime.utc(2026, 9, 1, 8, 30), id: 'sess-9'),
          limit: 21,
          currentUserId: 'me-1',
        );

        final CapturedRequest req = mock.single;
        final List<String> ors = req.params('or');
        expect(ors, hasLength(2));
        expect(ors[0], '(visibility.eq.public,user_id.neq.me-1)');
        expect(
          ors[1],
          '(started_at.lt.2026-09-01T08:30:00.000Z,and(started_at.eq.2026-09-01T08:30:00.000Z,id.lt.sess-9))',
        );
      },
    );

    test('fetchComments: keyset, limit e avatar nel profilo embeddato', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await SupabaseFeedApi(mock.client).fetchComments(
        'sess-1',
        before: CommentCursor(createdAt: DateTime.utc(2026, 9, 1, 9), id: 'c-9'),
        limit: FeedRepository.commentPageSize + 1,
      );

      final CapturedRequest req = mock.single;
      expect(req.url.path, '/rest/v1/comments');
      expect(req.param('select'), contains('profiles!inner(username,display_name,avatar_url)'));
      expect(req.param('select'), contains('sessions(user_id)'));
      expect(req.params('session_id').single, 'eq.sess-1');
      expect(req.params('or').single, contains('created_at.lt.2026-09-01T09:00:00.000Z'));
      expect(req.param('order'), 'created_at.desc.nullslast,id.desc.nullslast');
      expect(req.param('limit'), '51');
    });

    test('addReaction: insert sulla tabella reactions con le due colonne della PK', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await SupabaseFeedApi(mock.client).addReaction(sessionId: 'sess-1', userId: 'u1');

      final CapturedRequest req = mock.single;
      expect(req.method, 'POST');
      expect(req.url.path, '/rest/v1/reactions');
      expect(req.json, {'session_id': 'sess-1', 'user_id': 'u1'});
    });
  });

  group('SupabaseProfileApi', () {
    test('fetchProfile: colonne esatte e maybeSingle', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows([
        {'id': 'u1', 'username': 'sofia'},
      ]));
      addTearDown(mock.dispose);

      final Map<String, dynamic>? row = await SupabaseProfileApi(mock.client).fetchProfile('u1');

      expect(row!['username'], 'sofia');
      final CapturedRequest req = mock.single;
      expect(req.url.path, '/rest/v1/profiles');
      // N239: home_spot_id/level/sports non sono più concesse in SELECT ad
      // anon/authenticated — chiederle darebbe 42501 sull'intera query.
      expect(req.param('select'), 'id,username,display_name,avatar_url');
      expect(req.params('id').single, 'eq.u1');
    });

    test('fetchMyProfile: RPC get_my_profile senza parametri (N239)', () async {
      final MockSupabase mock = MockSupabase(
        (_) => jsonRows([
          {'id': 'u1', 'username': 'sofia', 'home_spot_id': 'spot-1', 'level': 'advanced', 'sports': ['kite']},
        ]),
      );
      addTearDown(mock.dispose);

      final Map<String, dynamic>? row = await SupabaseProfileApi(mock.client).fetchMyProfile();

      expect(row!['home_spot_id'], 'spot-1');
      final CapturedRequest req = mock.single;
      expect(req.method, 'POST');
      expect(req.url.path, '/rest/v1/rpc/get_my_profile');
      expect(req.json, isEmpty);
    });

    test('removeAvatarObject: DELETE sull\'oggetto <uid>/avatar.jpg del bucket avatars (N252)', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await SupabaseProfileApi(mock.client).removeAvatarObject('u1');

      final CapturedRequest req = mock.single;
      expect(req.method, 'DELETE');
      expect(req.url.path, '/storage/v1/object/avatars');
      expect(req.json, {
        'prefixes': ['u1/avatar.jpg'],
      });
    });

    test('fetchFollowCounts: una sola RPC follow_counts_visible con p_user (N249)', () async {
      final MockSupabase mock = MockSupabase(
        (_) => jsonRows([
          {'followers': 7, 'following': 3},
        ]),
      );
      addTearDown(mock.dispose);

      final ProfileCounts counts = await SupabaseProfileApi(mock.client).fetchFollowCounts('u1');

      expect(counts.followers, 7);
      expect(counts.following, 3);
      // `follows` non è più leggibile in blocco: un `count` REST tornerebbe 0.
      expect(mock.requests, hasLength(1));
      final CapturedRequest req = mock.single;
      expect(req.method, 'POST');
      // `follow_counts_visible`, non `follow_counts`: il contatore deve
      // contare le stesse righe che la lista mostra, bloccati esclusi (fix
      // round 1, rilievo 2).
      expect(req.url.path, '/rest/v1/rpc/follow_counts_visible');
      expect(req.json, {'p_user': 'u1'});
    });

    test('insertReport: il duplicato (23505) è un no-op, non un errore (A113)', () async {
      // `reports_uniq (reporter_id, target_kind, target_id)` (E8.7): il
      // secondo tocco su "Segnala" non deve diventare un messaggio d'errore
      // — la segnalazione c'è già, per chi l'ha inviata è un successo.
      final MockSupabase mock = MockSupabase(
        (_) => http.Response(
          jsonEncode({
            'code': '23505',
            'message': 'duplicate key value violates unique constraint "reports_uniq"',
          }),
          409,
          headers: const {'content-type': 'application/json'},
        ),
      );
      addTearDown(mock.dispose);

      await SupabaseProfileApi(mock.client).insertReport(
        reporterId: 'me',
        targetKind: 'profile',
        targetId: 'u1',
        reason: 'abuse',
      );

      final CapturedRequest req = mock.single;
      expect(req.method, 'POST');
      expect(req.url.path, '/rest/v1/reports');
    });

    test('insertReport: un errore diverso da 23505 arriva al chiamante (A113)', () async {
      final MockSupabase mock = MockSupabase(
        (_) => http.Response(
          jsonEncode({
            'code': '42501',
            'message': 'new row violates row-level security policy for table "reports"',
          }),
          403,
          headers: const {'content-type': 'application/json'},
        ),
      );
      addTearDown(mock.dispose);

      await expectLater(
        SupabaseProfileApi(mock.client).insertReport(
          reporterId: 'me',
          targetKind: 'profile',
          targetId: 'u1',
          reason: 'abuse',
        ),
        throwsA(isA<PostgrestException>()),
      );
    });

    test('follow: 42501 (blocco) diventa ProfileBlockedException (A26)', () async {
      final MockSupabase mock = MockSupabase(
        (_) => http.Response(
          jsonEncode({
            'code': '42501',
            'message': 'new row violates row-level security policy for table "follows"',
          }),
          403,
          headers: const {'content-type': 'application/json'},
        ),
      );
      addTearDown(mock.dispose);

      await expectLater(
        SupabaseProfileApi(mock.client).follow(followerId: 'me', followeeId: 'blocker'),
        throwsA(isA<ProfileBlockedException>()),
      );
    });
  });

  group('SupabaseSpotApi / SupabaseSpotGroupApi', () {
    test('searchByName: ilike con i wildcard, order e limit', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await SupabaseSpotApi(mock.client).searchByName('stagno', limit: 20);

      final CapturedRequest req = mock.single;
      expect(req.url.path, '/rest/v1/spots');
      expect(req.param('select'), 'id,name,lat,lon,country');
      expect(req.params('name').single, 'ilike.%stagno%');
      // NB: `spot_repository.dart` chiama `.order('name')` e in postgrest
      // il default è `ascending: false` — l'ordine reale è quindi Z→A. Il
      // test fotografa la stringa che il server riceve oggi; se si decide di
      // ordinare A→Z va cambiata la query (`ascending: true`) e poi questa
      // riga, mai solo questa riga.
      expect(req.param('order'), 'name.desc.nullslast');
      expect(req.param('limit'), '20');
    });

    test('joinGroup: rpc join_spot_group con il parametro nominato dal server', () async {
      final MockSupabase mock = MockSupabase((_) => jsonObject(const {'value': 'group-1'}));
      addTearDown(mock.dispose);

      try {
        await SupabaseSpotGroupApi(mock.client).joinGroup('spot-1');
      } on TypeError {
        // `join_spot_group` restituisce un `text` scalare: il cast del corpo
        // finto non è ciò che questo test verifica.
      }

      final CapturedRequest req = mock.single;
      expect(req.method, 'POST');
      expect(req.url.path, '/rest/v1/rpc/join_spot_group');
      expect(req.json, {'p_spot_id': 'spot-1'});
    });
  });

  group('SupabaseLeaderboardApi', () {
    test('get_leaderboard/get_my_rank: nomi e forma dei parametri della RPC', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await SupabaseLeaderboardApi(mock.client).fetchLeaderboard(
        period: 'month',
        sport: 'kite',
        metric: 'max_jump_m',
        spotId: null,
        limit: 50,
      );
      await SupabaseLeaderboardApi(mock.client).fetchMyRank(
        period: 'month',
        sport: 'kite',
        metric: 'max_jump_m',
        spotId: 'spot-1',
      );

      expect(mock.requests.first.url.path, '/rest/v1/rpc/get_leaderboard');
      expect(mock.requests.first.json, {
        'p_period': 'month',
        'p_sport': 'kite',
        'p_metric': 'max_jump_m',
        // `null` esplicito = classifica globale: non deve sparire dal body.
        'p_spot': null,
        'p_limit': 50,
      });
      expect(mock.requests.last.url.path, '/rest/v1/rpc/get_my_rank');
      expect(mock.requests.last.json, {
        'p_period': 'month',
        'p_sport': 'kite',
        'p_metric': 'max_jump_m',
        'p_spot': 'spot-1',
      });
    });
  });

  group('SupabaseWeatherApi', () {
    test('invoke weather: GET su /functions/v1/weather con lat/lon in query', () async {
      final MockSupabase mock = MockSupabase(
        (_) => jsonObject(const {
          'hourly': [
            {'time': '2026-09-05T12:00:00Z', 'windKn': 18, 'gustKn': 24, 'dirDeg': 160},
          ],
        }),
      );
      addTearDown(mock.dispose);

      final WeatherPayload payload = await SupabaseWeatherApi(
        mock.client,
      ).fetchHourly(lat: 37.86, lon: 12.46);

      expect(payload.hourly.single['windKn'], 18);
      final CapturedRequest req = mock.single;
      expect(req.method, 'GET');
      expect(req.url.path, '/functions/v1/weather');
      expect(req.param('lat'), '37.86');
      expect(req.param('lon'), '12.46');
    });
  });

  group('SupabaseCoachApi', () {
    test('invokeCoach: POST su /functions/v1/coach con il payload sul filo', () async {
      final MockSupabase mock = MockSupabase(
        (_) => jsonObject(const {
          'insights': [
            {'kind': 'pattern', 'headline': 'Vento medio', 'body': 'testo'},
          ],
          'cached': true,
        }),
      );
      addTearDown(mock.dispose);

      final Map<String, dynamic> out = await SupabaseCoachApi(mock.client).invokeCoach(const {
        'scope': 'period',
        'scopeKey': 'period:30',
        'metrics': {'sessions': 4},
      });

      expect(out['cached'], true);
      expect((out['insights'] as List).single, isA<Map<Object?, Object?>>());
      final CapturedRequest req = mock.single;
      expect(req.method, 'POST');
      expect(req.url.path, '/functions/v1/coach');
      expect(req.json, {
        'scope': 'period',
        'scopeKey': 'period:30',
        'metrics': {'sessions': 4},
      });
    });

    test('invokeCoach: ogni stato non 2xx diventa CoachHttpStatus con lo stesso status', () async {
      for (final int status in const [402, 403, 429, 500]) {
        final MockSupabase mock = MockSupabase(
          (_) => http.Response(
            jsonEncode(const {'error': 'nope'}),
            status,
            headers: const {'content-type': 'application/json'},
          ),
        );
        addTearDown(mock.dispose);

        await expectLater(
          SupabaseCoachApi(mock.client).invokeCoach(const {'scope': 'period'}),
          throwsA(
            isA<CoachHttpStatus>().having((CoachHttpStatus e) => e.status, 'status', status),
          ),
        );
      }
    });

    test('invokeCoach: 200 con un corpo che non è un oggetto → CoachHttpStatus(502)', () async {
      // Data honesty: una risposta 200 inutilizzabile non deve poter
      // scendere nel repository come se fosse un insight valido.
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await expectLater(
        SupabaseCoachApi(mock.client).invokeCoach(const {'scope': 'period'}),
        throwsA(isA<CoachHttpStatus>().having((CoachHttpStatus e) => e.status, 'status', 502)),
      );
    });

    test('fetchConsent: select delle due sole colonne, eq su user_id, riga singola', () async {
      final MockSupabase mock = MockSupabase(
        (_) => jsonRows(const [
          {'opted_in_at': '2026-09-05T10:00:00Z', 'revoked_at': null},
        ]),
      );
      addTearDown(mock.dispose);

      final Map<String, dynamic>? row = await SupabaseCoachApi(mock.client).fetchConsent('u1');

      expect(row?['opted_in_at'], '2026-09-05T10:00:00Z');
      final CapturedRequest req = mock.single;
      expect(req.method, 'GET');
      expect(req.url.path, '/rest/v1/coach_consent');
      expect(req.param('select'), 'opted_in_at,revoked_at');
      expect(req.params('user_id').single, 'eq.u1');
    });

    test('fetchConsent: nessuna riga → null, non un errore', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      expect(await SupabaseCoachApi(mock.client).fetchConsent('u1'), isNull);
    });

    test('writeConsent(granted): upsert su user_id, opted_in_at ora UTC, revoked_at azzerato', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      final DateTime before = DateTime.now().toUtc();
      await SupabaseCoachApi(mock.client).writeConsent(userId: 'u1', granted: true);
      final DateTime after = DateTime.now().toUtc();

      final CapturedRequest req = mock.single;
      expect(req.method, 'POST');
      expect(req.url.path, '/rest/v1/coach_consent');
      // Senza `on_conflict` PostgREST rifiuta la seconda scrittura con un
      // 409 sulla PK: l'upsert idempotente è tutto in questi due parametri.
      expect(req.param('on_conflict'), 'user_id');
      expect(req.headers['Prefer'], contains('resolution=merge-duplicates'));

      final Map<String, dynamic> body = req.json;
      expect(body['user_id'], 'u1');
      expect(body['revoked_at'], isNull);
      final DateTime optedIn = DateTime.parse(body['opted_in_at'] as String);
      expect(optedIn.isUtc, isTrue);
      expect(optedIn.isBefore(before), isFalse);
      expect(optedIn.isAfter(after), isFalse);
      expect(body['updated_at'], body['opted_in_at']);
    });

    test('writeConsent(revoked): revoked_at valorizzato e opted_in_at mai toccato', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await SupabaseCoachApi(mock.client).writeConsent(userId: 'u1', granted: false);

      final Map<String, dynamic> body = mock.single.json;
      // La revoca non deve riscrivere `opted_in_at`: `coach_consent_active`
      // confronta le due date, e sovrascriverlo con "adesso" rimetterebbe
      // il consenso attivo (revoked_at < opted_in_at).
      expect(body.containsKey('opted_in_at'), isFalse);
      expect(body['revoked_at'], isNotNull);
      expect(DateTime.parse(body['revoked_at'] as String).isUtc, isTrue);
      expect(mock.single.param('on_conflict'), 'user_id');
    });
  });

  group('SupabaseSyncApi', () {
    test('get_own_sessions: cursore keyset serializzato in UTC ISO-8601', () async {
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await SupabaseSyncApi(mock.client).fetchOwnSessions(
        beforeStartedAt: DateTime.utc(2026, 8, 20, 10),
        beforeId: 's9',
        limit: 50,
      );

      final CapturedRequest req = mock.single;
      expect(req.url.path, '/rest/v1/rpc/get_own_sessions');
      expect(req.json, {
        'p_before_started_at': '2026-08-20T10:00:00.000Z',
        'p_before_id': 's9',
        'p_limit': 50,
      });
    });

    test(
      'update_session_meta: i sette nomi di parametro e client_updated_at serializzato in UTC (N0)',
      () async {
        // N0: prima di questo test, i sette nomi di `p_*` e la conversione
        // UTC di `p_client_updated_at` erano verificati solo da
        // `test/fixtures/fake_sync_api.dart` — mai contro la RPC reale che
        // regge la LWW sui metadati (`update_session_meta`).
        final MockSupabase mock = MockSupabase((_) => jsonObject(const {}));
        addTearDown(mock.dispose);
        // Locale, non UTC: la richiesta reale deve comunque arrivare in UTC
        // — se `.toUtc()` sparisse dall'implementazione questo confronto con
        // `local.toUtc().toIso8601String()` fallirebbe pur restando verde su
        // qualunque macchina/CI, a prescindere dal suo fuso orario.
        final DateTime local = DateTime(2026, 8, 20, 15, 30);

        await SupabaseSyncApi(mock.client).updateSessionMeta(
          sessionId: 's1',
          notes: 'bel vento',
          feeling: 4,
          visibility: 'public',
          spotId: 'spot-1',
          conditions: const {'windKn': 18},
          clientUpdatedAt: local,
        );

        final CapturedRequest req = mock.single;
        expect(req.method, 'POST');
        expect(req.url.path, '/rest/v1/rpc/update_session_meta');
        expect(req.json, {
          'p_session_id': 's1',
          'p_notes': 'bel vento',
          'p_feeling': 4,
          'p_visibility': 'public',
          'p_spot_id': 'spot-1',
          'p_conditions': {'windKn': 18},
          'p_client_updated_at': local.toUtc().toIso8601String(),
        });
      },
    );

    test(
      'update_session_meta: notes/feeling/spot_id/conditions null restano nel body (unset ≠ null per PostgREST RPC)',
      () async {
        final MockSupabase mock = MockSupabase((_) => jsonObject(const {}));
        addTearDown(mock.dispose);

        await SupabaseSyncApi(mock.client).updateSessionMeta(
          sessionId: 's1',
          visibility: 'private',
          clientUpdatedAt: DateTime.utc(2026, 8, 20, 15, 30),
        );

        final CapturedRequest req = mock.single;
        expect(req.json, {
          'p_session_id': 's1',
          'p_notes': null,
          'p_feeling': null,
          'p_visibility': 'private',
          'p_spot_id': null,
          'p_conditions': null,
          'p_client_updated_at': '2026-08-20T15:30:00.000Z',
        });
      },
    );

    test(
      'update_session_meta: la RPC risponde con le righe aggiornate e il client le legge (E8.1/N148)',
      () async {
        // La funzione restituisce `integer` (migration
        // `20260906150000_sessions_integrity.sql`): PostgREST lo serializza
        // come numero JSON nudo. `0` significa "il server ha un
        // client_updated_at più recente, questa modifica non è passata".
        final MockSupabase accepted = MockSupabase((_) => jsonScalar(1));
        addTearDown(accepted.dispose);
        expect(
          await SupabaseSyncApi(accepted.client).updateSessionMeta(
            sessionId: 's1',
            visibility: 'public',
            clientUpdatedAt: DateTime.utc(2026, 8, 20, 15, 30),
          ),
          1,
        );

        final MockSupabase refused = MockSupabase((_) => jsonScalar(0));
        addTearDown(refused.dispose);
        expect(
          await SupabaseSyncApi(refused.client).updateSessionMeta(
            sessionId: 's1',
            visibility: 'public',
            clientUpdatedAt: DateTime.utc(2026, 8, 20, 15, 30),
          ),
          0,
        );

        // Versione vecchia della funzione (`returns void` → corpo vuoto):
        // vale 0, cioè "riprova", mai una falsa conferma.
        final MockSupabase legacy = MockSupabase((_) => jsonObject(const {}));
        addTearDown(legacy.dispose);
        expect(
          await SupabaseSyncApi(legacy.client).updateSessionMeta(
            sessionId: 's1',
            visibility: 'public',
            clientUpdatedAt: DateTime.utc(2026, 8, 20, 15, 30),
          ),
          0,
        );
      },
    );

    test(
      'fetchSessionMeta: select dei soli metadati della propria sessione (review E8.1 round 1)',
      () async {
        // La lettura di controllo dopo un rifiuto della LWW: deve essere una
        // GET su `sessions` filtrata per id, sulle sole colonne che
        // `update_session_meta` governa — niente `metrics`, niente traccia.
        final MockSupabase mock = MockSupabase(
          (_) => jsonRows(const [
            {
              'id': 's1',
              'notes': 'dall\'altro telefono',
              'feeling': 4,
              'visibility': 'followers',
              'spot_id': 'sp1',
              'conditions': {'v': 1, 'wind_kt': 18},
              'client_updated_at': '2026-08-20T15:30:00+00:00',
            },
          ]),
        );
        addTearDown(mock.dispose);

        final RemoteSessionMeta? meta =
            await SupabaseSyncApi(mock.client).fetchSessionMeta('s1');

        final CapturedRequest req = mock.single;
        expect(req.method, 'GET');
        expect(req.url.path, '/rest/v1/sessions');
        expect(req.param('id'), 'eq.s1');
        expect(
          req.param('select'),
          'id,notes,feeling,visibility,spot_id,conditions,client_updated_at',
        );

        expect(meta!.notes, 'dall\'altro telefono');
        expect(meta.feeling, 4);
        expect(meta.visibility, 'followers');
        expect(meta.spotId, 'sp1');
        expect(meta.conditions, {'v': 1, 'wind_kt': 18});
        expect(meta.clientUpdatedAt, DateTime.utc(2026, 8, 20, 15, 30));
      },
    );

    test(
      'fetchSessionMeta: riga assente → null, non un errore (review E8.1 round 1)',
      () async {
        final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
        addTearDown(mock.dispose);

        expect(await SupabaseSyncApi(mock.client).fetchSessionMeta('s1'), isNull);
      },
    );

    test('deleteGear: DELETE su /rest/v1/gear filtrato per id (review E4.4)', () async {
      // La proprietà la mette la RLS `gear_own`, non il client: qui si
      // verifica solo che il filtro sia `id=eq.<gearId>` e che il verbo sia
      // DELETE — se diventasse una select o perdesse il filtro, cancellerebbe
      // tutto il quiver.
      final MockSupabase mock = MockSupabase((_) => jsonRows(const []));
      addTearDown(mock.dispose);

      await SupabaseSyncApi(mock.client).deleteGear('g1');

      final CapturedRequest req = mock.single;
      expect(req.method, 'DELETE');
      expect(req.url.path, '/rest/v1/gear');
      expect(req.param('id'), 'eq.g1');
    });
  });
}
