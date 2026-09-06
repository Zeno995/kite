import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kite/data/community/feed_providers.dart';
import 'package:kite/data/community/feed_repository.dart';
import 'package:kite/data/community/profile_repository.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/domain/community_models.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/screens/feed/feed_screen.dart';
import 'package:kite/ui/screens/feed/post_detail_screen.dart';
import 'package:kite/ui/screens/leaderboard/leaderboard_screen.dart';
import 'package:kite/ui/shell/router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Fake [ProfileApi] — no network, same technique
/// `test/data/profile_repository_test.dart`'s own `FakeProfileApi` uses
/// (duplicated locally per this codebase's established per-file-fixture
/// convention).
class _FakeProfileApi implements ProfileApi {
  final Map<String, Map<String, dynamic>> profiles = {};
  final List<Map<String, dynamic>> reports = [];
  final Set<(String, String)> blocks = {};

  /// Fires after [block] records the pair — tests wire this to keep a
  /// `_FakeFeedApi`'s own `blockedByMe` set in sync, the same way the real
  /// `blocked_users` table backs both `ProfileApi.block`'s insert and
  /// `FeedApi.fetchBlockedUserIds`'s select (two different tables' worth of
  /// fake state in this test file would otherwise silently drift apart).
  void Function(String blockerId, String blockedId)? onBlockRecorded;

  @override
  Future<Map<String, dynamic>?> fetchProfile(String userId) async {
    final Map<String, dynamic>? row = profiles[userId];
    return row == null ? null : Map<String, dynamic>.of(row);
  }

  @override
  Future<void> claimUsername({required String userId, required String username}) async {}

  @override
  Future<void> updateProfile(String userId, Map<String, dynamic> patch) async {}

  @override
  Future<String> uploadAvatarBytes({required String userId, required Uint8List bytes}) async => '';

  @override
  Future<int> countFollowers(String userId) async => 3;

  @override
  Future<int> countFollowing(String userId) async => 5;

  @override
  Future<bool> isFollowing({required String followerId, required String followeeId}) async => false;

  /// Fix round 1, Important 3 coverage — forces [follow] to fail so a
  /// widget test can prove the mini profile sheet's `_handleFollowTap` now
  /// catches it (SnackBar) instead of silently swallowing it as before.
  bool throwOnFollow = false;

  @override
  Future<void> follow({required String followerId, required String followeeId}) async {
    if (throwOnFollow) throw Exception('network down');
  }

  @override
  Future<void> unfollow({required String followerId, required String followeeId}) async {}

  @override
  Future<void> insertReport({
    required String reporterId,
    required String targetKind,
    required String targetId,
    required String reason,
  }) async {
    reports.add({
      'reporter_id': reporterId,
      'target_kind': targetKind,
      'target_id': targetId,
      'reason': reason,
    });
  }

  @override
  Future<void> block({required String blockerId, required String blockedId}) async {
    blocks.add((blockerId, blockedId));
    onBlockRecorded?.call(blockerId, blockedId);
  }
}

/// Fake [FeedApi] — no network at all, same technique
/// `test/data/feed_repository_test.dart`'s own fake uses (and
/// `sync_service_test.dart`'s `FakeSyncApi` before it): each `_test.dart`
/// file that needs one defines its own, matching this codebase's
/// established convention rather than sharing a cross-file fixture.
class _FakeFeedApi implements FeedApi {
  final List<Map<String, dynamic>> sessions = [];
  final Map<String, List<Map<String, dynamic>>> commentsBySession = {};

  /// Extra reactors toggled *during* a test, on top of whatever baseline
  /// `_row(reactionCount: ...)` baked into the row — [_withLiveCounts] adds
  /// this set's size to that baseline so `addReaction`/`removeReaction`
  /// visibly move the count a real server's live `reactions(count)` embed
  /// would also move after the same mutation.
  final Map<String, Set<String>> reactions = {};

  Map<String, dynamic> _withLiveCounts(Map<String, dynamic> row) {
    final String id = row['id'] as String;
    final List<dynamic> baseline = row['reactions'] as List<dynamic>;
    final int base = baseline.isEmpty ? 0 : (baseline.first as Map)['count'] as int;
    final int live = base + (reactions[id]?.length ?? 0);
    return {...row, 'reactions': [{'count': live}]};
  }

  /// Quante volte la lista è stata chiesta — serve a provare che il login dal
  /// feed vuoto non fa partire due fetch concorrenti della prima pagina
  /// (N325).
  int feedPageCalls = 0;

  /// Il `currentUserId` di **ogni** chiamata, in ordine: un `null` qui
  /// significa una pagina chiesta da sloggati — niente filtro proprietario
  /// lato server né cintura `_isOwnNonPublic`, cioè il buco C0 (fix round 1,
  /// Important 2).
  final List<String?> currentUserIds = [];

  /// Errori di rete iniettabili (N2): prima di questo, `_FakeFeedApi` non
  /// poteva fallire su nessuna lettura, quindi nessun test copriva il
  /// recupero da un errore transitorio (audit 8/35/88).
  Object? failNextFetchFeedPage;

  /// Fallisce **una sola** lettura dei bloccati: il provider ritenta, quindi
  /// questo flag descrive un blip transitorio.
  Object? failNextFetchBlocked;

  /// Fallisce **ogni** lettura dei bloccati finché non torna `null` — serve a
  /// provare che un guasto duraturo non fa mai ricomparire nel feed chi ho
  /// bloccato (fix round 1, Important 1).
  Object? failFetchBlockedAlways;

  @override
  Future<List<Map<String, dynamic>>> fetchFeedPage({
    FeedCursor? before,
    required int limit,
    String? currentUserId,
  }) async {
    feedPageCalls++;
    currentUserIds.add(currentUserId);
    final Object? failure = failNextFetchFeedPage;
    if (failure != null) {
      failNextFetchFeedPage = null;
      throw failure;
    }
    // `started_at desc, id desc` — same composite order/tie-break the real
    // `SupabaseFeedApi` now requests (fix round 1, Important 2).
    final List<Map<String, dynamic>> sorted = List.of(sessions)
      ..sort((a, b) {
        final int byDate = (b['started_at'] as String).compareTo(a['started_at'] as String);
        if (byDate != 0) return byDate;
        return (b['id'] as String).compareTo(a['id'] as String);
      });
    final List<Map<String, dynamic>> filtered = before == null
        ? sorted
        : [
            for (final row in sorted)
              if (_isAfterCursor(row, before)) row,
          ];
    return filtered.take(limit).map(_withLiveCounts).toList();
  }

  bool _isAfterCursor(Map<String, dynamic> row, FeedCursor cursor) {
    final DateTime rowStartedAt = DateTime.parse(row['started_at'] as String);
    final String rowId = row['id'] as String;
    if (rowStartedAt.isBefore(cursor.startedAt)) return true;
    if (rowStartedAt.isAtSameMomentAs(cursor.startedAt) && rowId.compareTo(cursor.id) < 0) return true;
    return false;
  }

  @override
  Future<Map<String, dynamic>?> fetchSession(String sessionId) async {
    for (final row in sessions) {
      if (row['id'] == sessionId) return _withLiveCounts(row);
    }
    return null;
  }

  @override
  Future<List<Map<String, dynamic>>> fetchComments(String sessionId) async {
    return List.of(commentsBySession[sessionId] ?? const []);
  }

  @override
  Future<Set<String>> fetchReactedSessionIds({
    required String userId,
    required List<String> sessionIds,
  }) async {
    return {
      for (final id in sessionIds)
        if (reactions[id]?.contains(userId) == true) id,
    };
  }

  /// Kept in sync with a `_FakeProfileApi.onBlockRecorded` hook (real
  /// blocks go through `blocked_users`, which backs both the insert and
  /// this select server-side — see that field's own doc comment).
  final Set<String> blockedByMe = {};

  @override
  Future<Set<String>> fetchBlockedUserIds(String userId) async {
    final Object? always = failFetchBlockedAlways;
    if (always != null) throw always;
    final Object? failure = failNextFetchBlocked;
    if (failure != null) {
      failNextFetchBlocked = null;
      throw failure;
    }
    return Set.of(blockedByMe);
  }

  /// Fix round 1, Important 3 coverage — forces `addReaction`/
  /// `removeReaction` to fail so the widget test can prove `_handleSendIt`
  /// now catches it (SnackBar, no unhandled exception) instead of silently
  /// swallowing it as before.
  bool throwOnReact = false;

  @override
  Future<void> addReaction({required String sessionId, required String userId}) async {
    if (throwOnReact) throw Exception('network down');
    (reactions[sessionId] ??= {}).add(userId);
  }

  @override
  Future<void> removeReaction({required String sessionId, required String userId}) async {
    if (throwOnReact) throw Exception('network down');
    reactions[sessionId]?.remove(userId);
  }

  @override
  Future<void> addComment({
    required String sessionId,
    required String userId,
    required String body,
  }) async {
    if (body.toLowerCase().contains('banned')) {
      throw const FeedModerationException('violates check constraint "comments_clean"');
    }
    final String authorId = sessions.firstWhere((s) => s['id'] == sessionId)['user_id'] as String;
    (commentsBySession[sessionId] ??= []).add({
      'id': 'comment-${commentsBySession[sessionId]!.length}',
      'user_id': userId,
      'body': body,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'profiles': {'username': 'you', 'display_name': 'You'},
      'sessions': {'user_id': authorId},
    });
  }
}

/// [_FakeFeedApi] che sa trattenere la **pagina successiva** finché il test
/// non apre [gate]: serve a far atterrare un `loadMore` partito prima di un
/// refresh e concluso dopo (audit 88). Solo le richieste con un cursore
/// (`before != null`) passano dal gate — la prima pagina, che il refresh
/// stesso rilegge, non deve poter andare in stallo.
class _SlowFeedApi extends _FakeFeedApi {
  Completer<void>? gate;

  @override
  Future<List<Map<String, dynamic>>> fetchFeedPage({
    FeedCursor? before,
    required int limit,
    String? currentUserId,
  }) async {
    if (before != null) await gate?.future;
    return super.fetchFeedPage(before: before, limit: limit, currentUserId: currentUserId);
  }
}

Map<String, dynamic> _row({
  required String id,
  required String userId,
  String sport = 'wing',
  String? spotName = 'Lo Stagnone',
  required DateTime startedAt,
  String visibility = 'public',
  int durationS = 8460,
  String? notes,
  String authorName = 'Marco Fadda',
  Map<String, dynamic>? metrics,
  int reactionCount = 0,
  int commentCount = 0,
}) {
  return {
    'id': id,
    'user_id': userId,
    'sport': sport,
    'started_at': startedAt.toIso8601String(),
    'visibility': visibility,
    'duration_s': durationS,
    'notes': notes,
    'profiles': {'username': authorName.toLowerCase(), 'display_name': authorName, 'avatar_url': null},
    'session_metrics': metrics,
    'spots': spotName == null ? null : {'name': spotName},
    'reactions': [
      {'count': reactionCount},
    ],
    'comments': [
      {'count': commentCount},
    ],
  };
}

/// [AuthClient] fixture pilotabile — the "SEND IT"/composer mutation tests
/// need `authRepositoryProvider` to resolve to a non-null current user id
/// (`ensureSignedIn` short-circuits true via `isSignedInProvider`, which is
/// itself derived from this fake's `userChanges` stream — no separate
/// `authUserProvider`/`isSignedInProvider` override needed).
///
/// [onAuthStateChange] replica un `BehaviorSubject` come il vero
/// `GoTrueClient`: ogni nuovo ascoltatore riceve subito lo stato corrente e
/// poi le transizioni successive. Prima era uno `Stream.value` costante, che
/// non poteva emettere **una transizione**: sloggato → login non era
/// riproducibile e nessun test copriva davvero N325 (fix round 1,
/// Important 3).
class _FakeAuthClient implements AuthClient {
  _FakeAuthClient([User? user]) {
    if (user != null) emitSignedIn(user);
  }

  final StreamController<AuthState> _controller = StreamController<AuthState>.broadcast();
  AuthState? _last;
  User? _current;

  @override
  User? get currentUser => _current;

  @override
  Stream<AuthState> get onAuthStateChange async* {
    final AuthState? last = _last;
    if (last != null) yield last;
    yield* _controller.stream;
  }

  void emitSignedIn(User user) {
    _current = user;
    _emit(
      AuthState(
        AuthChangeEvent.signedIn,
        Session(accessToken: 'test-access-token', tokenType: 'bearer', user: user),
      ),
    );
  }

  void emitSignedOut() {
    _current = null;
    _emit(AuthState(AuthChangeEvent.signedOut, null));
  }

  void _emit(AuthState state) {
    _last = state;
    if (_controller.hasListener) _controller.add(state);
  }

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? nonce,
  }) => throw UnimplementedError('not exercised by these tests');

  @override
  Future<void> signOut() async => emitSignedOut();
}

User _fakeUser(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-08-04T00:00:00.000Z',
);

List<Override> _signedInOverrides(String userId) => [
  authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient(_fakeUser(userId)))),
];

/// Come [_signedInOverrides], ma con il client in mano al test: serve a
/// pilotare la transizione sloggato → login (N325) e a far partire un
/// refresh **prima** che lo stream auth abbia emesso (C0).
List<Override> _authOverrides(_FakeAuthClient client) => [
  authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(client)),
];

Widget _wrap(Widget child, {List<Override> overrides = const []}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(theme: kiteDarkTheme, home: child),
  );
}

/// A minimal real `GoRouter` — needed by the tests that actually navigate
/// (LEADERBOARDS link, the empty-feed "go to sessions" CTA).
Widget _wrapWithRouter({required Widget home, List<Override> overrides = const []}) {
  final GoRouter router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (context, state) => home),
      GoRoute(
        path: KiteRoutes.leaderboard,
        builder: (context, state) => const LeaderboardScreen(),
      ),
      GoRoute(
        path: KiteRoutes.history,
        builder: (context, state) => const Scaffold(body: Text('HISTORY SCREEN')),
      ),
    ],
  );
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(theme: kiteDarkTheme, routerConfig: router),
  );
}

void main() {
  final DateTime fixedNow = DateTime.utc(2026, 8, 4, 12);

  List<Override> repoOverride(_FakeFeedApi api) => [
    feedRepositoryProvider.overrideWithValue(FeedRepository(api, now: () => fixedNow)),
  ];

  group('FeedScreen (ui-spec §3 5.1) — offline/empty', () {
    testWidgets('backend not configured: shows the dedicated offline copy, no crash', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const FeedScreen()));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Serve una connessione per il feed'),
        findsOneWidget,
      );
    });

    testWidgets('empty feed, signed out: shows the empty copy + Accedi CTA', (tester) async {
      final _FakeFeedApi api = _FakeFeedApi();
      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      expect(
        find.text('Il feed è vuoto — segui altri rider o pubblica una sessione'),
        findsOneWidget,
      );
      expect(find.text('ACCEDI'), findsOneWidget);
      expect(find.text('VAI ALLE SESSIONI'), findsNothing);
    });

    testWidgets(
      'empty feed, signed in: shows the "go to sessions" CTA and it navigates to History',
      (tester) async {
        final _FakeFeedApi api = _FakeFeedApi();
        await tester.pumpWidget(
          _wrapWithRouter(
            home: const FeedScreen(),
            overrides: [...repoOverride(api), ..._signedInOverrides('me')],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('VAI ALLE SESSIONI'), findsOneWidget);

        await tester.tap(find.text('VAI ALLE SESSIONI'));
        await tester.pumpAndSettle();

        expect(find.text('HISTORY SCREEN'), findsOneWidget);
      },
    );

    testWidgets('apertura del feed già loggati: una sola fetch della prima pagina (N325)', (
      tester,
    ) async {
      final _FakeFeedApi api = _FakeFeedApi();
      await tester.pumpWidget(
        _wrap(const FeedScreen(), overrides: [...repoOverride(api), ..._signedInOverrides('me')]),
      );
      await tester.pumpAndSettle();

      expect(api.feedPageCalls, 1);
      expect(api.currentUserIds, ['me']);
    });

    testWidgets('sloggato → login: il feed si ricarica da solo, una volta sola (N325)', (
      tester,
    ) async {
      // Il difetto N325 è la doppia fetch **al login**, e il fix ha tolto la
      // `refresh()` esplicita dopo il sign-in contando sul fatto che il
      // `build` riparta da solo: senza questo test quell'affermazione non era
      // verificata da nulla e una regressione avrebbe lasciato il feed vuoto
      // dopo l'accesso (fix round 1, Important 3).
      final _FakeFeedApi api = _FakeFeedApi()
        ..sessions.add(
          _row(id: 'p1', userId: 'marco-id', startedAt: fixedNow.subtract(const Duration(hours: 1))),
        );
      final _FakeAuthClient auth = _FakeAuthClient()..emitSignedOut();

      await tester.pumpWidget(
        _wrap(const FeedScreen(), overrides: [...repoOverride(api), ..._authOverrides(auth)]),
      );
      await tester.pumpAndSettle();

      expect(find.text('Marco Fadda'), findsOneWidget);
      expect(api.currentUserIds, [null], reason: 'la prima pagina è chiesta da sloggati');

      auth.emitSignedIn(_fakeUser('me'));
      await tester.pumpAndSettle();

      expect(find.text('Marco Fadda'), findsOneWidget, reason: 'il feed non resta vuoto dopo il login');
      expect(
        api.currentUserIds,
        [null, 'me'],
        reason: 'una sola nuova fetch al login, e da loggati (N325 + C0)',
      );
      expect(api.feedPageCalls, 2);
      expect(tester.takeException(), isNull);
    });
  });

  group('FeedScreen — recupero dagli errori (N2)', () {
    testWidgets('blocked_users fallisce al primo build: il feed carica lo stesso (A8)', (tester) async {
      final _FakeFeedApi api = _FakeFeedApi()
        ..failNextFetchBlocked = Exception('network down')
        ..sessions.add(_row(id: 'p1', userId: 'marco-id', startedAt: fixedNow.subtract(const Duration(hours: 1))));

      await tester.pumpWidget(
        _wrap(const FeedScreen(), overrides: [...repoOverride(api), ..._signedInOverrides('me')]),
      );
      await tester.pumpAndSettle();

      expect(find.text('Marco Fadda'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'blocked_users fallisce sempre: il feed resta in errore invece di mostrare i bloccati',
      (tester) async {
        // Fix round 1, Important 1: la RLS **non** filtra i bloccati sul feed
        // (`sessions_public_select` guarda solo `visibility`), quindi
        // degradare a "nessuno bloccato" li rimetterebbe a schermo. Meglio lo
        // stato di errore, con il pull-to-refresh per riprovare.
        final _FakeFeedApi api = _FakeFeedApi()
          ..failFetchBlockedAlways = Exception('network down')
          ..blockedByMe.add('marco-id')
          ..sessions.add(
            _row(id: 'p1', userId: 'marco-id', startedAt: fixedNow.subtract(const Duration(hours: 1))),
          );

        await tester.pumpWidget(
          _wrap(const FeedScreen(), overrides: [...repoOverride(api), ..._signedInOverrides('me')]),
        );
        await tester.pumpAndSettle();

        expect(find.text('Marco Fadda'), findsNothing);
        expect(find.text('Non è stato possibile caricare il feed.'), findsOneWidget);

        // …e appena la lista torna leggibile, il feed si recupera senza i
        // post del bloccato.
        api.failFetchBlockedAlways = null;
        api.sessions.add(
          _row(
            id: 'p2',
            userId: 'lea-id',
            authorName: 'Lea Rossi',
            startedAt: fixedNow.subtract(const Duration(hours: 2)),
          ),
        );
        await tester.fling(find.byType(SingleChildScrollView), const Offset(0, 300), 1000);
        await tester.pumpAndSettle();

        expect(find.text('Lea Rossi'), findsOneWidget);
        expect(find.text('Marco Fadda'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('blocked_users fallisce al refresh: vale l\'ultimo set valido, il bloccato non torna', (
      tester,
    ) async {
      final _FakeFeedApi api = _FakeFeedApi()
        ..blockedByMe.add('marco-id')
        ..sessions.add(
          _row(id: 'p1', userId: 'marco-id', startedAt: fixedNow.subtract(const Duration(hours: 1))),
        )
        ..sessions.add(
          _row(
            id: 'p2',
            userId: 'lea-id',
            authorName: 'Lea Rossi',
            startedAt: fixedNow.subtract(const Duration(hours: 2)),
          ),
        );

      await tester.pumpWidget(
        _wrap(const FeedScreen(), overrides: [...repoOverride(api), ..._signedInOverrides('me')]),
      );
      await tester.pumpAndSettle();
      expect(find.text('Lea Rossi'), findsOneWidget);
      expect(find.text('Marco Fadda'), findsNothing);

      api.failFetchBlockedAlways = Exception('network down');
      await tester.fling(find.byType(SingleChildScrollView), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();

      expect(find.text('Lea Rossi'), findsOneWidget, reason: 'il refresh riesce lo stesso');
      expect(
        find.text('Marco Fadda'),
        findsNothing,
        reason: 'l\'ultimo set valido di bloccati resta in vigore',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('prima pagina fallita: pull-to-refresh recupera (A8)', (tester) async {
      final _FakeFeedApi api = _FakeFeedApi()
        ..failNextFetchFeedPage = Exception('network down')
        ..sessions.add(_row(id: 'p1', userId: 'marco-id', startedAt: fixedNow.subtract(const Duration(hours: 1))));

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();
      expect(find.text('Non è stato possibile caricare il feed.'), findsOneWidget);

      await tester.fling(find.byType(SingleChildScrollView), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();

      expect(find.text('Marco Fadda'), findsOneWidget);
      expect(find.text('Non è stato possibile caricare il feed.'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('refresh fallito con lista già a schermo: la lista resta, SnackBar (A35)', (tester) async {
      final _FakeFeedApi api = _FakeFeedApi()
        ..sessions.add(_row(id: 'p1', userId: 'marco-id', startedAt: fixedNow.subtract(const Duration(hours: 1))));

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();
      expect(find.text('Marco Fadda'), findsOneWidget);

      api.failNextFetchFeedPage = Exception('network down');
      await tester.fling(find.byType(SingleChildScrollView), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();

      expect(find.text('Marco Fadda'), findsOneWidget, reason: 'i post caricati non spariscono');
      expect(find.text('Aggiornamento non riuscito. Riprova.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('loadMore fallito: CARICA ALTRI resta e avvisa', (tester) async {
      final _FakeFeedApi api = _FakeFeedApi();
      for (int i = 0; i < 25; i++) {
        api.sessions.add(
          _row(id: 'p$i', userId: 'marco-id', startedAt: fixedNow.subtract(Duration(minutes: i + 1))),
        );
      }

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      api.failNextFetchFeedPage = Exception('network down');
      await tester.ensureVisible(find.text('CARICA ALTRI'));
      await tester.tap(find.text('CARICA ALTRI'));
      await tester.pumpAndSettle();

      expect(find.text('CARICA ALTRI'), findsOneWidget);
      expect(find.text('Aggiornamento non riuscito. Riprova.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('FeedPostsNotifier — coerenza dello stato', () {
    test('un loadMore in volo non sovrascrive un refresh già concluso (A88)', () async {
      final _SlowFeedApi api = _SlowFeedApi();
      for (int i = 0; i < 25; i++) {
        api.sessions.add(
          _row(id: 'p$i', userId: 'marco-id', startedAt: fixedNow.subtract(Duration(minutes: i + 1))),
        );
      }
      final ProviderContainer container = ProviderContainer(overrides: repoOverride(api));
      addTearDown(container.dispose);

      await container.read(feedPostsProvider.future);
      final FeedPostsNotifier notifier = container.read(feedPostsProvider.notifier);

      api.gate = Completer<void>();
      final Future<Object?> more = notifier.loadMore();
      api.sessions.insert(
        0,
        _row(id: 'nuovo', userId: 'marco-id', startedAt: fixedNow),
      );
      await notifier.refresh();
      api.gate!.complete();
      await more;

      final FeedPostsState state = container.read(feedPostsProvider).requireValue;
      expect(state.posts.first.id, 'nuovo', reason: 'il refresh non deve essere perso');
      expect(state.posts, hasLength(20), reason: 'il loadMore obsoleto non appende nulla');
    });

    test('refresh partito prima della prima emissione auth: pagina chiesta da loggati (C0)', () async {
      // Fix round 1, Important 2: `refresh()`/`loadMore()` leggevano
      // `authUserProvider` con `valueOrNull`. Finché lo stream auth non ha
      // emesso — pull-to-refresh durante il primo caricamento — quel valore è
      // `null` e la pagina partiva da sloggata: niente `or(...)` lato server,
      // niente cintura `_isOwnNonPublic`, e `sessions_select_own` rimetteva
      // nel feed le proprie sessioni private.
      final _FakeFeedApi api = _FakeFeedApi()
        ..sessions.add(
          _row(id: 'p1', userId: 'marco-id', startedAt: fixedNow.subtract(const Duration(hours: 1))),
        );
      final _FakeAuthClient auth = _FakeAuthClient(); // nessuna emissione, ancora
      final ProviderContainer container = ProviderContainer(
        overrides: [...repoOverride(api), ..._authOverrides(auth)],
      );
      addTearDown(container.dispose);

      final FeedPostsNotifier notifier = container.read(feedPostsProvider.notifier);
      final Future<Object?> refreshing = notifier.refresh();
      final Future<Object?> more = notifier.loadMore();
      auth.emitSignedIn(_fakeUser('me'));

      expect(await refreshing, isNull);
      await more;
      await container.read(feedPostsProvider.future);

      expect(api.currentUserIds, isNotEmpty);
      expect(
        api.currentUserIds,
        everyElement('me'),
        reason: 'nessuna pagina chiesta da sloggati',
      );
    });

    test('patchPost allinea i contatori della card senza rifare la pagina (A34)', () async {
      final _FakeFeedApi api = _FakeFeedApi()
        ..sessions.add(
          _row(
            id: 'p1',
            userId: 'marco-id',
            startedAt: fixedNow.subtract(const Duration(hours: 1)),
            reactionCount: 42,
            commentCount: 7,
          ),
        );
      final ProviderContainer container = ProviderContainer(overrides: repoOverride(api));
      addTearDown(container.dispose);

      await container.read(feedPostsProvider.future);
      container.read(feedPostsProvider.notifier).patchPost('p1', sendItDelta: 1, commentDelta: 1);

      final FeedPost post = container.read(feedPostsProvider).requireValue.posts.single;
      expect(post.sendItCount, 43);
      expect(post.commentCount, 8);
    });
  });

  group('FeedScreen (ui-spec §3 5.1) — real cards', () {
    testWidgets('renders a real post with the contract field mapping', (tester) async {
      final _FakeFeedApi api = _FakeFeedApi()
        ..sessions.add(
          _row(
            id: 'feed-marco-1',
            userId: 'marco-id',
            authorName: 'Marco Fadda',
            startedAt: fixedNow.subtract(const Duration(hours: 2)),
            notes: 'Finalmente il gybe in toeside senza cadere...',
            metrics: {'max_jump_m': 7.90, 'max_speed_kn': 24.8, 'foil_time_s': 1862},
            reactionCount: 42,
            commentCount: 7,
          ),
        );

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      expect(find.text('Marco Fadda'), findsOneWidget);
      expect(find.text('LO STAGNONE · 2H AGO'), findsOneWidget);
      expect(find.text('7.90'), findsOneWidget);
      expect(find.text('31:02'), findsOneWidget); // foilTimeLabel from foil_time_s=1862
      expect(find.text('24.8'), findsOneWidget);
      expect(
        find.textContaining('Finalmente il gybe in toeside'),
        findsOneWidget,
      );
      expect(find.text('△ 42'), findsOneWidget);
      expect(find.text('◻ 7'), findsOneWidget);
      // No pump-rate column exists server-side (data honesty) — PUMP/MIN is
      // always the dash fallback for real posts, never a fabricated number.
      expect(find.text('—'), findsOneWidget);
      // Never fabricated (no spot-record backend in fase 2): the hero
      // "M · SPOT RECORD" card variant never renders for real data.
      expect(find.text('M · SPOT RECORD'), findsNothing);
    });

    testWidgets('missing spot/metrics render the honest "—" fallback, not zeros', (tester) async {
      final _FakeFeedApi api = _FakeFeedApi()
        ..sessions.add(
          _row(
            id: 's1',
            userId: 'u1',
            spotName: null,
            startedAt: fixedNow,
            metrics: null,
          ),
        );

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      expect(find.textContaining('— · NOW'), findsOneWidget);
      // heightM/foilTimeLabel/topSpeedKt/pumpPerMin all null → 4 dashes.
      expect(find.text('—'), findsNWidgets(4));
    });

    testWidgets('LEADERBOARDS link pushes /leaderboard (a genuine push, not go)', (tester) async {
      final _FakeFeedApi api = _FakeFeedApi();
      await tester.pumpWidget(
        _wrapWithRouter(home: const FeedScreen(), overrides: repoOverride(api)),
      );
      await tester.pumpAndSettle();

      expect(find.text('LEADERBOARDS ›'), findsOneWidget);
      expect(find.byType(LeaderboardScreen), findsNothing);

      await tester.tap(find.text('LEADERBOARDS ›'));
      await tester.pumpAndSettle();

      expect(find.byType(LeaderboardScreen), findsOneWidget);
      final BuildContext leaderboardContext = tester.element(find.byType(LeaderboardScreen));
      expect(Navigator.of(leaderboardContext).canPop(), isTrue);
    });

    testWidgets('shows Carica altri when there are more pages, and loadMore appends them', (
      tester,
    ) async {
      final _FakeFeedApi api = _FakeFeedApi();
      for (int i = 0; i < 25; i++) {
        api.sessions.add(
          _row(
            id: 'session-$i',
            userId: 'u$i',
            authorName: 'Rider $i',
            startedAt: fixedNow.subtract(Duration(hours: i)),
          ),
        );
      }

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      // First page is `FeedRepository.pageSize` (20) posts.
      expect(find.text('Rider 0'), findsOneWidget);
      expect(find.text('Rider 19'), findsOneWidget);
      expect(find.text('Rider 20'), findsNothing);
      expect(find.text('CARICA ALTRI'), findsOneWidget);

      // 20 stacked cards push the button below the test viewport's default
      // 800×600 — scroll it into view before tapping (`ensureVisible` finds
      // the ancestor `Scrollable`, same technique any long-list widget test
      // in this codebase would need).
      await tester.ensureVisible(find.text('CARICA ALTRI'));
      await tester.tap(find.text('CARICA ALTRI'));
      await tester.pumpAndSettle();

      expect(find.text('Rider 20'), findsOneWidget);
      expect(find.text('Rider 24'), findsOneWidget);
      // Only 25 total sessions — no more pages left.
      expect(find.text('CARICA ALTRI'), findsNothing);
    });
  });

  group('PostDetailScreen (ui-spec §3 5.2) — offline/not-found', () {
    testWidgets('backend not configured: shows the dedicated offline copy', (tester) async {
      await tester.pumpWidget(_wrap(const PostDetailScreen(postId: 'any')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Serve una connessione per questo post'), findsOneWidget);
    });

    testWidgets('unknown post id: shows the not-found status message', (tester) async {
      final _FakeFeedApi api = _FakeFeedApi();
      await tester.pumpWidget(
        _wrap(const PostDetailScreen(postId: 'does-not-exist'), overrides: repoOverride(api)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Post non trovato.'), findsOneWidget);
    });
  });

  group('PostDetailScreen (ui-spec §3 5.2) — real post', () {
    _FakeFeedApi apiWithSofia() {
      final _FakeFeedApi api = _FakeFeedApi();
      api.sessions.add(
        _row(
          id: 'feed-sofia-1',
          userId: 'sofia-id',
          sport: 'kite',
          authorName: 'Sofia Marino',
          startedAt: fixedNow.subtract(const Duration(hours: 5)),
          metrics: {'max_jump_m': 13.2, 'max_speed_kn': 34.2, 'jump_count': 31},
          durationS: 7440, // 2H04
          reactionCount: 168,
          commentCount: 1,
        ),
      );
      api.commentsBySession['feed-sofia-1'] = [
        {
          'id': 'c1',
          'user_id': 'luca-id',
          'body': 'Mostruoso. Che kite avevi su?',
          'created_at': fixedNow.subtract(const Duration(hours: 4)).toIso8601String(),
          'profiles': {'username': 'lucaf', 'display_name': 'Luca Ferrari'},
          'sessions': {'user_id': 'sofia-id'},
        },
        {
          'id': 'c2',
          'user_id': 'sofia-id',
          'body': '9 m North Reach, con 24 nodi era al limite',
          'created_at': fixedNow.subtract(const Duration(hours: 3)).toIso8601String(),
          'profiles': {'username': 'sofiam', 'display_name': 'Sofia Marino'},
          'sessions': {'user_id': 'sofia-id'},
        },
      ];
      return api;
    }

    testWidgets('renders header/stats/reaction count/comments for a real post', (tester) async {
      final _FakeFeedApi api = apiWithSofia();
      await tester.pumpWidget(
        _wrap(const PostDetailScreen(postId: 'feed-sofia-1'), overrides: repoOverride(api)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sofia Marino'), findsWidgets);
      expect(find.text('13.2'), findsOneWidget);
      expect(find.text('31'), findsOneWidget); // jumps
      expect(find.text('34.2'), findsOneWidget); // kt top
      expect(find.text('2H04'), findsOneWidget); // riding time
      expect(find.textContaining('SEND IT · 168'), findsOneWidget);
      expect(find.text('Mostruoso. Che kite avevi su?'), findsOneWidget);
      expect(find.text('9 m North Reach, con 24 nodi era al limite'), findsOneWidget);
      // Sofia is both the post author and the 2nd comment's author.
      expect(find.text('AUTHOR'), findsOneWidget);
      // `MonoLabel` uppercases its text.
      expect(find.text('2 COMMENTS'), findsOneWidget);
    });

    testWidgets('signed out: tapping SEND IT opens the sign-in sheet instead of reacting', (
      tester,
    ) async {
      final _FakeFeedApi api = apiWithSofia();
      await tester.pumpWidget(
        _wrap(const PostDetailScreen(postId: 'feed-sofia-1'), overrides: repoOverride(api)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('SEND IT · 168'));
      await tester.pumpAndSettle();

      expect(find.text('Accedi'), findsOneWidget);
      expect(api.reactions['feed-sofia-1'], isNull);
    });

    testWidgets('signed in: SEND IT toggles a real reaction on then off', (tester) async {
      final _FakeFeedApi api = apiWithSofia();
      await tester.pumpWidget(
        _wrap(
          const PostDetailScreen(postId: 'feed-sofia-1'),
          overrides: [...repoOverride(api), ..._signedInOverrides('me')],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('SEND IT · 168'), findsOneWidget);

      await tester.tap(find.textContaining('SEND IT · 168'));
      await tester.pumpAndSettle();

      expect(find.textContaining('SEND IT · 169'), findsOneWidget);
      expect(api.reactions['feed-sofia-1'], contains('me'));

      await tester.tap(find.textContaining('SEND IT · 169'));
      await tester.pumpAndSettle();

      expect(find.textContaining('SEND IT · 168'), findsOneWidget);
      expect(api.reactions['feed-sofia-1']!.contains('me'), isFalse);
    });

    testWidgets(
      'fix round 1, Important 3: a failed SEND IT shows an error SnackBar, no unhandled '
      'exception, count stays unchanged',
      (tester) async {
        final _FakeFeedApi api = apiWithSofia()..throwOnReact = true;
        await tester.pumpWidget(
          _wrap(
            const PostDetailScreen(postId: 'feed-sofia-1'),
            overrides: [...repoOverride(api), ..._signedInOverrides('me')],
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.textContaining('SEND IT · 168'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Non è stato possibile aggiornare la reazione. Riprova.'), findsOneWidget);
        // Count never actually moved — the mutation genuinely failed, this
        // isn't an optimistic update left un-rolled-back.
        expect(find.textContaining('SEND IT · 168'), findsOneWidget);
        expect(api.reactions['feed-sofia-1'], isNull);
      },
    );

    testWidgets('signed in: composer posts a real comment and it appears in the list', (
      tester,
    ) async {
      final _FakeFeedApi api = apiWithSofia();
      await tester.pumpWidget(
        _wrap(
          const PostDetailScreen(postId: 'feed-sofia-1'),
          overrides: [...repoOverride(api), ..._signedInOverrides('me')],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bello davvero, complimenti!'), findsNothing);

      await tester.enterText(find.byType(TextField), 'Bello davvero, complimenti!');
      await tester.tap(find.byKey(const Key('postDetailSendButton')));
      await tester.pumpAndSettle();

      expect(find.text('Bello davvero, complimenti!'), findsOneWidget);
      // The original two comments are still there — appended, not replaced.
      expect(find.text('Mostruoso. Che kite avevi su?'), findsOneWidget);
      expect(find.text('3 COMMENTS'), findsOneWidget);
      expect(api.commentsBySession['feed-sofia-1'], hasLength(3));
    });

    testWidgets('signed in: a banned-word comment is rejected with the required copy', (
      tester,
    ) async {
      final _FakeFeedApi api = apiWithSofia();
      await tester.pumpWidget(
        _wrap(
          const PostDetailScreen(postId: 'feed-sofia-1'),
          overrides: [...repoOverride(api), ..._signedInOverrides('me')],
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'you are banned from here');
      await tester.tap(find.byKey(const Key('postDetailSendButton')));
      await tester.pumpAndSettle();

      expect(find.text('Linguaggio non consentito.'), findsOneWidget);
      // Never persisted — still just the original 2 seeded comments.
      expect(api.commentsBySession['feed-sofia-1'], hasLength(2));
      // The composer keeps the rejected text (not cleared) so the user can
      // edit and resubmit, rather than losing what they typed.
      expect(find.text('you are banned from here'), findsOneWidget);
    });
  });

  group('Mini profile sheet + report/block (T12)', () {
    List<Override> profileOverride(_FakeProfileApi api) => [
      profileRepositoryProvider.overrideWithValue(ProfileRepository(api)),
    ];

    testWidgets('tapping the feed card avatar opens the mini profile sheet with real data', (
      tester,
    ) async {
      final _FakeFeedApi feedApi = _FakeFeedApi()
        ..sessions.add(
          _row(
            id: 'feed-marco-1',
            userId: 'marco-id',
            authorName: 'Marco Fadda',
            startedAt: fixedNow.subtract(const Duration(hours: 2)),
          ),
        );
      final _FakeProfileApi profileApi = _FakeProfileApi()
        ..profiles['marco-id'] = {'id': 'marco-id', 'username': 'marcof', 'display_name': 'Marco Fadda'};

      await tester.pumpWidget(
        _wrap(
          const FeedScreen(),
          overrides: [...repoOverride(feedApi), ...profileOverride(profileApi)],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('Marco Fadda — open profile').first);
      await tester.pumpAndSettle();

      expect(find.text('@marcof'), findsOneWidget);
      expect(find.text('3'), findsOneWidget); // followers
      expect(find.text('5'), findsOneWidget); // following
    });

    testWidgets(
      'fix round 1, Important 3: a failed Follow tap in the mini profile sheet shows an '
      'error SnackBar, no unhandled exception',
      (tester) async {
        final _FakeFeedApi feedApi = _FakeFeedApi()
          ..sessions.add(
            _row(id: 'feed-marco-1', userId: 'marco-id', authorName: 'Marco Fadda', startedAt: fixedNow),
          );
        final _FakeProfileApi profileApi = _FakeProfileApi()
          ..profiles['marco-id'] = {'id': 'marco-id', 'username': 'marcof'}
          ..throwOnFollow = true;

        await tester.pumpWidget(
          _wrap(
            const FeedScreen(),
            overrides: [
              ...repoOverride(feedApi),
              ...profileOverride(profileApi),
              ..._signedInOverrides('me'),
            ],
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.bySemanticsLabel('Marco Fadda — open profile').first);
        await tester.pumpAndSettle();

        expect(find.text('FOLLOW'), findsOneWidget);
        await tester.tap(find.text('FOLLOW'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Aggiornamento non riuscito. Riprova.'), findsOneWidget);
        // Never actually flipped to Following — the mutation genuinely
        // failed.
        expect(find.text('FOLLOW'), findsOneWidget);
      },
    );

    testWidgets(
      'CRITICAL FIX (round 1): blocking from the mini profile sheet — the most common '
      'block path (avatar → mini profile → ⋯ → Blocca) — removes the blocked author\'s '
      'post from the feed in the same session, without an app restart',
      (tester) async {
        final _FakeFeedApi feedApi = _FakeFeedApi()
          ..sessions.add(
            _row(
              id: 's-blocked',
              userId: 'blocked-id',
              authorName: 'Blocked Author',
              startedAt: fixedNow,
            ),
          )
          ..sessions.add(
            _row(
              id: 's-other',
              userId: 'other-id',
              authorName: 'Other Rider',
              startedAt: fixedNow.subtract(const Duration(hours: 1)),
            ),
          );
        final _FakeProfileApi profileApi = _FakeProfileApi()
          ..profiles['blocked-id'] = {'id': 'blocked-id', 'username': 'blockeduser'}
          ..onBlockRecorded = (blockerId, blockedId) => feedApi.blockedByMe.add(blockedId);

        await tester.pumpWidget(
          _wrap(
            const FeedScreen(),
            overrides: [
              ...repoOverride(feedApi),
              ...profileOverride(profileApi),
              ..._signedInOverrides('me'),
            ],
          ),
        );
        await tester.pumpAndSettle();

        // Both posts visible before the block.
        expect(find.text('Blocked Author'), findsOneWidget);
        expect(find.text('Other Rider'), findsOneWidget);

        // Avatar → mini profile → ⋯ → Blocca utente → confirm.
        await tester.tap(find.bySemanticsLabel('Blocked Author — open profile').first);
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('More').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Blocca utente'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Blocca'));
        await tester.pumpAndSettle();

        expect(profileApi.blocks, contains(('me', 'blocked-id')));
        // The bug (fix round 1, Critical 1): the blocked author's post
        // stayed visible in the feed list because neither
        // `blockedUserIdsProvider` nor `feedPostsProvider` were refreshed
        // from this path. Now both are, via the one centralized
        // `blockUserAndRefreshFeed`.
        expect(find.text('Blocked Author'), findsNothing);
        expect(find.text('Other Rider'), findsOneWidget);
      },
    );

    testWidgets('post detail "⋯" opens the action sheet; Segnala → Spam records a report', (
      tester,
    ) async {
      final _FakeFeedApi feedApi = _FakeFeedApi()
        ..sessions.add(_row(id: 's1', userId: 'author-1', startedAt: fixedNow));
      final _FakeProfileApi profileApi = _FakeProfileApi();

      await tester.pumpWidget(
        _wrap(
          const PostDetailScreen(postId: 's1'),
          overrides: [
            ...repoOverride(feedApi),
            ...profileOverride(profileApi),
            ..._signedInOverrides('me'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('More').first);
      await tester.pumpAndSettle();

      expect(find.text('Segnala'), findsOneWidget);
      expect(find.text('Blocca utente'), findsOneWidget);

      await tester.tap(find.text('Segnala'));
      await tester.pumpAndSettle();

      expect(find.text('Spam'), findsOneWidget);
      await tester.tap(find.text('Spam'));
      await tester.pumpAndSettle();

      expect(profileApi.reports.single, {
        'reporter_id': 'me',
        'target_kind': 'session',
        'target_id': 's1',
        'reason': 'spam',
      });
      expect(find.text('Segnalazione inviata.'), findsOneWidget);
    });

    testWidgets('post detail "⋯" → Blocca utente → confirm records a real block', (tester) async {
      final _FakeFeedApi feedApi = _FakeFeedApi()
        ..sessions.add(_row(id: 's1', userId: 'author-1', startedAt: fixedNow));
      final _FakeProfileApi profileApi = _FakeProfileApi();

      await tester.pumpWidget(
        _wrap(
          const PostDetailScreen(postId: 's1'),
          overrides: [
            ...repoOverride(feedApi),
            ...profileOverride(profileApi),
            ..._signedInOverrides('me'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('More').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Blocca utente'));
      await tester.pumpAndSettle();

      // Confirmation dialog.
      expect(find.text('Blocca'), findsOneWidget);
      await tester.tap(find.text('Blocca'));
      await tester.pumpAndSettle();

      expect(profileApi.blocks, contains(('me', 'author-1')));
      expect(find.text('Utente bloccato.'), findsOneWidget);
    });

    testWidgets('a comment row\'s own "⋯" targets that comment, not the post', (tester) async {
      final _FakeFeedApi feedApi = _FakeFeedApi()
        ..sessions.add(_row(id: 'feed-sofia-1', userId: 'sofia-id', startedAt: fixedNow))
        ..commentsBySession['feed-sofia-1'] = [
          {
            'id': 'c1',
            'user_id': 'luca-id',
            'body': 'Mostruoso. Che kite avevi su?',
            'created_at': fixedNow.subtract(const Duration(hours: 4)).toIso8601String(),
            'profiles': {'username': 'lucaf', 'display_name': 'Luca Ferrari'},
            'sessions': {'user_id': 'sofia-id'},
          },
        ];
      final _FakeProfileApi profileApi = _FakeProfileApi();

      await tester.pumpWidget(
        _wrap(
          const PostDetailScreen(postId: 'feed-sofia-1'),
          overrides: [
            ...repoOverride(feedApi),
            ...profileOverride(profileApi),
            ..._signedInOverrides('me'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // 1 post-header "More" + 1 comment-row "More" (index 0 and 1) — the
      // comment row itself is below the fold at the default test viewport,
      // so scroll it into view before tapping (otherwise the tap can land
      // on the sticky composer instead).
      final Finder moreButtons = find.bySemanticsLabel('More');
      expect(moreButtons, findsNWidgets(2));
      await tester.ensureVisible(moreButtons.at(1));
      await tester.pumpAndSettle();

      // Tap the comment's own "⋯" (Luca Ferrari's, `user_id: luca-id`) —
      // not the post header's.
      await tester.tap(moreButtons.at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Segnala'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Spam'));
      await tester.pumpAndSettle();

      expect(profileApi.reports.single['target_kind'], 'comment');
      expect(profileApi.reports.single['target_id'], 'c1');
    });
  });
}
