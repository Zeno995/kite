import 'dart:async';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kite/core/kite_log.dart';
import 'package:kite/data/community/feed_providers.dart';
import 'package:kite/data/community/feed_repository.dart';
import 'package:kite/data/community/profile_repository.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/domain/community_models.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/ui/foundation/l10n_ext.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/foundation/widgets/kite_avatar.dart';
import 'package:kite/ui/foundation/widgets/kite_card.dart';
import 'package:kite/ui/foundation/widgets/mini_profile_sheet.dart';
import 'package:kite/ui/screens/feed/feed_screen.dart';
import 'package:kite/ui/screens/feed/post_detail_screen.dart';
import 'package:kite/ui/screens/history/history_screen.dart';
import 'package:kite/ui/screens/leaderboard/leaderboard_screen.dart';
import 'package:kite/ui/shell/router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../fixtures/fake_feed_api.dart';
import '../support/pump_localized.dart';
import 'harness/phone.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

/// Fake [ProfileApi] — no network, same technique
/// `test/data/profile_repository_test.dart`'s own `FakeProfileApi` uses
/// (duplicated locally per this codebase's established per-file-fixture
/// convention).
class _FakeProfileApi implements ProfileApi {
  final Map<String, Map<String, dynamic>> profiles = {};
  final List<Map<String, dynamic>> reports = [];
  final Set<(String, String)> blocks = {};

  /// Fires after [block] records the pair — tests wire this to keep a
  /// `FakeFeedApi`'s own `blockedByMe` set in sync, the same way the real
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
  Future<Map<String, dynamic>?> fetchMyProfile() async => null;

  @override
  Future<void> removeAvatarObject(String userId) async {}

  @override
  Future<void> claimUsername({required String userId, required String username}) async {}

  @override
  Future<void> updateProfile(String userId, Map<String, dynamic> patch) async {}

  @override
  Future<String> uploadAvatarBytes({required String userId, required Uint8List bytes}) async => '';

  @override
  Future<ProfileCounts> fetchFollowCounts(String userId) async =>
      const ProfileCounts(followers: 3, following: 5);

  @override
  Future<bool> isFollowing({required String followerId, required String followeeId}) async => false;

  /// Fix round 1, Important 3 coverage — forces [follow] to fail so a
  /// widget test can prove the mini profile sheet's `_handleFollowTap` now
  /// catches it (SnackBar) instead of silently swallowing it as before.
  bool throwOnFollow = false;

  /// Il server rifiuta la follow con 42501 quando fra i due utenti esiste un
  /// blocco: `SupabaseProfileApi.follow` lo traduce in
  /// [ProfileBlockedException] prima di attraversare l'interfaccia.
  bool throwBlockedOnFollow = false;

  @override
  Future<void> follow({required String followerId, required String followeeId}) async {
    if (throwBlockedOnFollow) throw const ProfileBlockedException();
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

  @override
  Future<void> unblock({required String blockerId, required String blockedId}) async {
    blocks.remove((blockerId, blockedId));
  }

  @override
  Future<List<Map<String, dynamic>>> fetchBlockedProfiles(String blockerId) async => const [];

  @override
  Future<List<Map<String, dynamic>>> searchProfiles(String query, {int limit = 20}) async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchFollowers(
    String userId, {
    required int limit,
    FollowCursor? cursor,
  }) async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchFollowing(
    String userId, {
    required int limit,
    FollowCursor? cursor,
  }) async => const [];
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
    String? accessToken,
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
  return localizedApp(overrides: overrides, home: child);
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
      GoRoute(
        path: '/post/:id',
        builder: (context, state) =>
            Scaffold(body: Text('POST ${state.pathParameters['id']}')),
      ),
    ],
  );
  return localizedRouterApp(overrides: overrides, routerConfig: router);
}

/// Il minimo che serve ad aprire il mini profilo fuori dal feed: un bottone
/// `apri` che chiama `showMiniProfileSheet`.
class _MiniProfileHarness extends ConsumerWidget {
  const _MiniProfileHarness({required this.userId});

  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => showMiniProfileSheet(context, ref, userId: userId),
          child: const Text('apri'),
        ),
      ),
    );
  }
}

/// Porta "CARICA ALTRI" nel viewport. Con la lista lazy (N256) il bottone non
/// è costruito finché non ci si avvicina, quindi `ensureVisible` — che
/// pretende un widget già nell'albero — non basta più.
Future<void> _scrollToLoadMore(WidgetTester tester) async {
  // `scrollUntilVisible` si ferma appena il widget **esiste** (basta la cache
  // extent), che può ancora essere fuori dal viewport: senza `ensureVisible`
  // il tap successivo mancherebbe il bersaglio.
  await tester.scrollUntilVisible(
    find.text(_en.feedLoadMore.toUpperCase()),
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(find.text(_en.feedLoadMore.toUpperCase()));
  await tester.pumpAndSettle();
}

void main() {
  final DateTime fixedNow = DateTime.utc(2026, 8, 4, 12);

  List<Override> repoOverride(FakeFeedApi api) => [
    feedRepositoryProvider.overrideWithValue(FeedRepository(api)),
    // E7.3: il "tempo fa" non è più precotto nel modello — la card lo
    // formatta al build da `post.startedAt`, leggendo l'ora da
    // [clockProvider].
    clockProvider.overrideWithValue(() => fixedNow),
  ];

  group('FeedScreen (ui-spec §3 5.1) — offline/empty', () {
    testWidgets('backend not configured: shows the dedicated offline copy, no crash', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const FeedScreen()));
      await tester.pumpAndSettle();

      expect(
        find.text(_en.feedOffline),
        findsOneWidget,
      );
    });

    testWidgets('empty feed, signed out: shows the empty copy + Accedi CTA', (tester) async {
      final FakeFeedApi api = FakeFeedApi();
      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      expect(
        find.text(_en.feedEmpty),
        findsOneWidget,
      );
      expect(find.text(_en.loginTitle.toUpperCase()), findsOneWidget);
      expect(find.text(_en.feedGoToSessions.toUpperCase()), findsNothing);
    });

    testWidgets(
      'empty feed, signed in: shows the "go to sessions" CTA and it navigates to History',
      (tester) async {
        final FakeFeedApi api = FakeFeedApi();
        await tester.pumpWidget(
          _wrapWithRouter(
            home: const FeedScreen(),
            overrides: [...repoOverride(api), ..._signedInOverrides('me')],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(_en.feedGoToSessions.toUpperCase()), findsOneWidget);

        await tester.tap(find.text(_en.feedGoToSessions.toUpperCase()));
        await tester.pumpAndSettle();

        expect(find.text('HISTORY SCREEN'), findsOneWidget);
      },
    );

    testWidgets(
      'A15: "VAI ALLE SESSIONI" usa go → branch STATS attivo, non una push dentro il branch Feed',
      (tester) async {
        SharedPreferences.setMockInitialValues({'onboarding_done': true});
        final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
        final KiteDb db = KiteDb(NativeDatabase.memory());
        final FakeFeedApi api = FakeFeedApi();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              preferencesProvider.overrideWithValue(prefs),
              kiteDbProvider.overrideWithValue(db),
              ...repoOverride(api),
              ..._signedInOverrides('me'),
            ],
            child: Consumer(
              builder: (context, ref, _) => MaterialApp.router(
                theme: kiteDarkTheme,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                routerConfig: ref.watch(routerProvider),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text(_en.tabFeedCaption));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_en.feedGoToSessions.toUpperCase()));
        await tester.pumpAndSettle();

        final StatefulNavigationShell shell = tester.widget(find.byType(StatefulNavigationShell));
        expect(shell.currentIndex, 1);
        expect(find.byType(HistoryScreen), findsOneWidget);

        // Teardown esplicito dello stream Drift (vedi router_test.dart `_settle`).
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await db.close();
      },
    );

    testWidgets('apertura del feed già loggati: una sola fetch della prima pagina (N325)', (
      tester,
    ) async {
      final FakeFeedApi api = FakeFeedApi();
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
      final FakeFeedApi api = FakeFeedApi()
        ..sessions.add(
          fakeFeedRow(id: 'p1', userId: 'marco-id', startedAt: fixedNow.subtract(const Duration(hours: 1))),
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
      final FakeFeedApi api = FakeFeedApi()
        ..failNextFetchBlocked = Exception('network down')
        ..sessions.add(fakeFeedRow(id: 'p1', userId: 'marco-id', startedAt: fixedNow.subtract(const Duration(hours: 1))));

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
        final FakeFeedApi api = FakeFeedApi()
          ..failFetchBlockedAlways = Exception('network down')
          ..blockedByMe.add('marco-id')
          ..sessions.add(
            fakeFeedRow(id: 'p1', userId: 'marco-id', startedAt: fixedNow.subtract(const Duration(hours: 1))),
          );

        await tester.pumpWidget(
          _wrap(const FeedScreen(), overrides: [...repoOverride(api), ..._signedInOverrides('me')]),
        );
        await tester.pumpAndSettle();

        expect(find.text('Marco Fadda'), findsNothing);
        expect(find.text(_en.feedLoadError), findsOneWidget);

        // …e appena la lista torna leggibile, il feed si recupera senza i
        // post del bloccato.
        api.failFetchBlockedAlways = null;
        api.sessions.add(
          fakeFeedRow(
            id: 'p2',
            userId: 'lea-id',
            authorName: 'Lea Rossi',
            startedAt: fixedNow.subtract(const Duration(hours: 2)),
          ),
        );
        await tester.fling(find.byType(CustomScrollView), const Offset(0, 300), 1000);
        await tester.pumpAndSettle();

        expect(find.text('Lea Rossi'), findsOneWidget);
        expect(find.text('Marco Fadda'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('blocked_users fallisce al refresh: vale l\'ultimo set valido, il bloccato non torna', (
      tester,
    ) async {
      final FakeFeedApi api = FakeFeedApi()
        ..blockedByMe.add('marco-id')
        ..sessions.add(
          fakeFeedRow(id: 'p1', userId: 'marco-id', startedAt: fixedNow.subtract(const Duration(hours: 1))),
        )
        ..sessions.add(
          fakeFeedRow(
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
      await tester.fling(find.byType(CustomScrollView), const Offset(0, 300), 1000);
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
      final FakeFeedApi api = FakeFeedApi()
        ..failNextFetchFeedPage = Exception('network down')
        ..sessions.add(fakeFeedRow(id: 'p1', userId: 'marco-id', startedAt: fixedNow.subtract(const Duration(hours: 1))));

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();
      expect(find.text(_en.feedLoadError), findsOneWidget);

      await tester.fling(find.byType(CustomScrollView), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();

      expect(find.text('Marco Fadda'), findsOneWidget);
      expect(find.text(_en.feedLoadError), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('refresh fallito con lista già a schermo: la lista resta, SnackBar (A35)', (tester) async {
      final FakeFeedApi api = FakeFeedApi()
        ..sessions.add(fakeFeedRow(id: 'p1', userId: 'marco-id', startedAt: fixedNow.subtract(const Duration(hours: 1))));

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();
      expect(find.text('Marco Fadda'), findsOneWidget);

      api.failNextFetchFeedPage = Exception('network down');
      await tester.fling(find.byType(CustomScrollView), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();

      expect(find.text('Marco Fadda'), findsOneWidget, reason: 'i post caricati non spariscono');
      expect(find.text(_en.feedRefreshError), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('A59: loadMore fallito → SnackBar dedicata, CARICA ALTRI resta, prima pagina intatta', (
      tester,
    ) async {
      final FakeFeedApi api = FakeFeedApi();
      for (int i = 0; i < 25; i++) {
        api.sessions.add(
          fakeFeedRow(
            id: 'p$i',
            userId: 'marco-id',
            authorName: 'Rider $i',
            startedAt: fixedNow.subtract(Duration(minutes: i + 1)),
          ),
        );
      }

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      api.failNextFetchFeedPage = Exception('network down');
      await _scrollToLoadMore(tester);
      await tester.tap(find.text(_en.feedLoadMore.toUpperCase()));
      await tester.pumpAndSettle();

      expect(find.text(_en.feedLoadMore.toUpperCase()), findsOneWidget);
      // Copia dedicata: un "carica altri" fallito non è un refresh fallito.
      expect(find.text(_en.feedLoadMoreError), findsOneWidget);
      expect(tester.takeException(), isNull);

      // La prima pagina resta a schermo.
      await tester.scrollUntilVisible(
        find.text('Rider 0'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Rider 0'), findsOneWidget);
    });
  });

  group('FeedPostsNotifier — coerenza dello stato', () {
    test('un loadMore in volo non sovrascrive un refresh già concluso (A88)', () async {
      final SlowFeedApi api = SlowFeedApi();
      for (int i = 0; i < 25; i++) {
        api.sessions.add(
          fakeFeedRow(id: 'p$i', userId: 'marco-id', startedAt: fixedNow.subtract(Duration(minutes: i + 1))),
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
        fakeFeedRow(id: 'nuovo', userId: 'marco-id', startedAt: fixedNow),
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
      final FakeFeedApi api = FakeFeedApi()
        ..sessions.add(
          fakeFeedRow(id: 'p1', userId: 'marco-id', startedAt: fixedNow.subtract(const Duration(hours: 1))),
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
      final FakeFeedApi api = FakeFeedApi()
        ..sessions.add(
          fakeFeedRow(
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
    testWidgets('N278: 375×667 a 1.6× — header Feed + chip SPOT/FOLLOWING senza overflow', (tester) async {
      usePhoneSurface(tester, logical: kSmallPhoneLogicalSize, dpr: 2.0);
      useTextScale(tester, 1.6);
      final FakeFeedApi api = FakeFeedApi()
        ..sessions.add(fakeFeedRow(id: 's1', userId: 'u1', startedAt: fixedNow.subtract(const Duration(hours: 1))));

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('renders a real post with the contract field mapping', (tester) async {
      final FakeFeedApi api = FakeFeedApi()
        ..sessions.add(
          fakeFeedRow(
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
      expect(find.text(_en.feedSpotRecordCaption), findsNothing);
      // Nessun tracciato decorativo: la card di un post reale non contiene
      // alcun CustomPaint (A58) finché non esiste una traccia vera.
      expect(
        find.descendant(of: find.byType(KiteCard), matching: find.byType(CustomPaint)),
        findsNothing,
      );
    });

    testWidgets('missing spot/metrics render the honest "—" fallback, not zeros', (tester) async {
      final FakeFeedApi api = FakeFeedApi()
        ..sessions.add(
          fakeFeedRow(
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
      final FakeFeedApi api = FakeFeedApi();
      SharedPreferences.setMockInitialValues({});
      final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
      await tester.pumpWidget(
        _wrapWithRouter(
          home: const FeedScreen(),
          overrides: [...repoOverride(api), preferencesProvider.overrideWithValue(prefs)],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.feedLeaderboardsLink), findsOneWidget);
      expect(find.byType(LeaderboardScreen), findsNothing);

      await tester.tap(find.text(_en.feedLeaderboardsLink));
      await tester.pumpAndSettle();

      expect(find.byType(LeaderboardScreen), findsOneWidget);
      final BuildContext leaderboardContext = tester.element(find.byType(LeaderboardScreen));
      expect(Navigator.of(leaderboardContext).canPop(), isTrue);
    });

    testWidgets('shows Carica altri when there are more pages, and loadMore appends them', (
      tester,
    ) async {
      final FakeFeedApi api = FakeFeedApi();
      for (int i = 0; i < 25; i++) {
        api.sessions.add(
          fakeFeedRow(
            id: 'session-$i',
            userId: 'u$i',
            authorName: 'Rider $i',
            startedAt: fixedNow.subtract(Duration(hours: i)),
          ),
        );
      }

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      // First page is `FeedRepository.pageSize` (20) posts. La lista è lazy
      // (N256): la card 19 e il bottone si costruiscono solo scrollando.
      expect(find.text('Rider 0'), findsOneWidget);
      await _scrollToLoadMore(tester);
      expect(find.text('Rider 19'), findsOneWidget);
      expect(find.text('Rider 20'), findsNothing);
      expect(find.text(_en.feedLoadMore.toUpperCase()), findsOneWidget);

      await tester.tap(find.text(_en.feedLoadMore.toUpperCase()));
      await tester.pumpAndSettle();

      // La pagina 2 si attacca dove stava il bottone; l'ultima card si
      // raggiunge scrollando ancora (lista lazy: Rider 20 esce dall'albero).
      expect(find.text('Rider 20'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Rider 24'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Rider 24'), findsOneWidget);
      // Only 25 total sessions — no more pages left.
      expect(find.text(_en.feedLoadMore.toUpperCase()), findsNothing);
    });

    testWidgets('la card del feed monta l\'avatar del rider, non un cerchio vuoto (N67)', (tester) async {
      final FakeFeedApi api = FakeFeedApi()
        ..sessions.add(
          fakeFeedRow(
            id: 's1',
            userId: 'u1',
            startedAt: fixedNow.subtract(const Duration(hours: 4)),
            authorName: 'Sofia Marino',
            avatarUrl: 'https://cdn.test/u1.jpg',
          ),
        );

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      expect(find.byType(KiteAvatar), findsOneWidget);
      final KiteAvatar avatar = tester.widget<KiteAvatar>(find.byType(KiteAvatar));
      expect(avatar.avatarUrl, 'https://cdn.test/u1.jpg');
      // In flutter_test ogni richiesta di rete risponde 400: si vede
      // l'iniziale reale, non un cerchio muto.
      expect(find.text('S'), findsOneWidget);
    });

    testWidgets('SPOT chip filters to the home spot; FOLLOWING to followed authors + me', (tester) async {
      const String home = '550e8400-e29b-41d4-a716-446655440000';
      const String other = '660e8400-e29b-41d4-a716-446655440000';
      final FakeFeedApi api = FakeFeedApi()
        ..sessions.addAll([
          fakeFeedRow(id: 'p-home', userId: 'u-stranger', spotId: home, authorName: 'Home Rider', startedAt: fixedNow),
          fakeFeedRow(
            id: 'p-away',
            userId: 'u-friend',
            spotId: other,
            authorName: 'Friend Rider',
            startedAt: fixedNow.subtract(const Duration(hours: 1)),
          ),
          fakeFeedRow(
            id: 'p-mine',
            userId: 'me',
            spotId: null,
            authorName: 'Me',
            startedAt: fixedNow.subtract(const Duration(hours: 2)),
          ),
        ])
        ..followees['me'] = ['u-friend'];
      SharedPreferences.setMockInitialValues({'pref_home_spot': home});
      final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());

      await tester.pumpWidget(
        _wrap(
          const FeedScreen(),
          overrides: [
            ...repoOverride(api),
            ..._signedInOverrides('me'),
            preferencesProvider.overrideWithValue(prefs),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Home Rider'), findsOneWidget);
      expect(find.text('Friend Rider'), findsOneWidget);
      expect(find.text('Me'), findsOneWidget);

      await tester.tap(find.text(_en.feedFilterSpotCaption));
      await tester.pumpAndSettle();
      expect(find.text('Home Rider'), findsOneWidget);
      expect(find.text('Friend Rider'), findsNothing);
      expect(find.text('Me'), findsNothing);

      await tester.tap(find.text(_en.feedFilterFollowingCaption));
      await tester.pumpAndSettle();
      expect(find.text('Home Rider'), findsNothing);
      expect(find.text('Friend Rider'), findsOneWidget);
      expect(find.text('Me'), findsOneWidget);

      await tester.tap(find.text(_en.feedFilterAllCaption));
      await tester.pumpAndSettle();
      expect(find.text('Home Rider'), findsOneWidget);
    });

    testWidgets('SPOT without a home spot explains itself instead of silently doing nothing', (tester) async {
      final FakeFeedApi api = FakeFeedApi()..sessions.add(fakeFeedRow(id: 'p1', userId: 'u1', startedAt: fixedNow));
      SharedPreferences.setMockInitialValues({});
      final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
      await tester.pumpWidget(
        _wrap(
          const FeedScreen(),
          overrides: [...repoOverride(api), preferencesProvider.overrideWithValue(prefs)],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(_en.feedFilterSpotCaption));
      await tester.pumpAndSettle();
      expect(find.text(_en.feedNoHomeSpot), findsOneWidget);
      expect(find.text('Marco Fadda'), findsOneWidget); // resta su ALL
    });

    testWidgets(
      'A57: prima pagina interamente bloccata + hasMore → si salta alla pagina '
      'visibile, niente "feed vuoto"',
      (tester) async {
        final FakeFeedApi api = FakeFeedApi()..blockedByMe.add('bad');
        for (int i = 0; i < 21; i++) {
          api.sessions.add(
            fakeFeedRow(
              id: 'bad-$i',
              userId: 'bad',
              authorName: 'Bad Rider',
              startedAt: fixedNow.subtract(Duration(hours: i)),
            ),
          );
        }
        api.sessions.add(
          fakeFeedRow(
            id: 'good-1',
            userId: 'good',
            authorName: 'Good Rider',
            startedAt: fixedNow.subtract(const Duration(days: 2)),
          ),
        );

        await tester.pumpWidget(
          _wrap(const FeedScreen(), overrides: [...repoOverride(api), ..._signedInOverrides('me')]),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(_en.feedEmpty),
          findsNothing,
        );
        expect(find.text('Good Rider'), findsOneWidget);
        expect(find.text('Bad Rider'), findsNothing);
      },
    );

    testWidgets(
      'la card è un bottone con nome accessibile e VoiceOver la può aprire (N281)',
      (tester) async {
        // Il tap "apri il post" è la navigazione primaria del Feed. Il nodo
        // che lo porta deve avere un nome (WCAG 4.1.2) ed essere una foglia:
        // un contenitore con figli non-merged, su iOS, non è esposto come
        // accessibility element e il tap diventa irraggiungibile.
        final SemanticsHandle handle = tester.ensureSemantics();
        final FakeFeedApi api = FakeFeedApi()
          ..sessions.add(
            fakeFeedRow(
              id: 'p1',
              userId: 'u1',
              authorName: 'Marco Fadda',
              startedAt: fixedNow,
            ),
          );

        await tester.pumpWidget(
          _wrapWithRouter(home: const FeedScreen(), overrides: repoOverride(api)),
        );
        await tester.pumpAndSettle();

        expect(
          tester.getSemantics(find.bySemanticsLabel(_en.a11yOpenPost('Marco Fadda'))),
          isSemantics(
            isButton: true,
            hasTapAction: true,
            label: _en.a11yOpenPost('Marco Fadda'),
          ),
        );
        // …e il contenuto della card resta leggibile riga per riga: la label
        // del bottone non si è anteposta a autore/spot/metriche (N281).
        expect(find.bySemanticsLabel(_en.a11yOpenProfileOf('Marco Fadda')), findsOneWidget);
        expect(find.text('LO STAGNONE · NOW'), findsOneWidget);

        tester.semantics.tap(find.semantics.byLabel(_en.a11yOpenPost('Marco Fadda')));
        await tester.pumpAndSettle();

        expect(find.text('POST p1'), findsOneWidget);
        handle.dispose();
      },
    );

    testWidgets(
      'A98: il glifo send-it deriva da reacted e la cella è tappabile; niente ⤴',
      (tester) async {
        final FakeFeedApi api = FakeFeedApi()
          ..sessions.add(fakeFeedRow(id: 'p1', userId: 'u1', authorName: 'Rider 1', startedAt: fixedNow))
          ..sessions.add(
            fakeFeedRow(
              id: 'p2',
              userId: 'u2',
              authorName: 'Rider 2',
              startedAt: fixedNow.subtract(const Duration(hours: 1)),
            ),
          )
          ..reactions['p1'] = {'me'};

        await tester.pumpWidget(
          _wrap(const FeedScreen(), overrides: [...repoOverride(api), ..._signedInOverrides('me')]),
        );
        await tester.pumpAndSettle();

        expect(find.text('▲ 1'), findsOneWidget); // p1: già reagito
        expect(find.text('△ 0'), findsOneWidget); // p2: non ancora
        expect(find.text('⤴'), findsNothing);

        await tester.tap(find.text('△ 0'));
        await tester.pumpAndSettle();

        expect(api.reactions['p2'], contains('me'));
        expect(find.text('▲ 1'), findsNWidgets(2));
        // Il tap sulla cella NON ha aperto il post detail (niente router qui:
        // una `context.push` avrebbe lanciato).
        expect(tester.takeException(), isNull);
        expect(find.byType(FeedScreen), findsOneWidget);
      },
    );

    testWidgets(
      'fix round 1: doppio tap sulla stessa cella send-it → una sola scrittura, '
      'nessun falso errore',
      (tester) async {
        // Senza guard di re-entrancy il secondo tap partiva prima che la card
        // si ricostruisse con `reacted: true`, quindi con lo stesso
        // `currentlyReacted: false` stantio: due `addReaction` identiche, la
        // seconda contro l'unicità `(session_id, user_id)` → toast di errore
        // su una reazione in realtà riuscita.
        final SlowFeedApi api = SlowFeedApi()
          ..sessions.add(
            fakeFeedRow(id: 'p1', userId: 'u1', authorName: 'Rider 1', startedAt: fixedNow),
          );

        await tester.pumpWidget(
          _wrap(const FeedScreen(), overrides: [...repoOverride(api), ..._signedInOverrides('me')]),
        );
        await tester.pumpAndSettle();

        api.gate = Completer<void>();
        await tester.tap(find.text('△ 0'));
        await tester.pump();
        // Secondo tap mentre la prima scrittura è ancora in volo: la cella è
        // ancora `△ 0`, il contatore non si è mosso.
        await tester.tap(find.text('△ 0'));
        await tester.pump();
        api.gate!.complete();
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(api.addReactionCalls, 1, reason: 'il secondo tap non deve arrivare al server');
        expect(api.removeReactionCalls, 0);
        expect(find.text(_en.feedReactionError), findsNothing);
        expect(find.text('▲ 1'), findsOneWidget);
        expect(api.reactions['p1'], contains('me'));
        // Il tap "bloccato" è stato assorbito dalla cella, non è caduto sulla
        // card (che avrebbe aperto il post detail).
        expect(find.byType(FeedScreen), findsOneWidget);
      },
    );

    testWidgets(
      'N256: la lista è lazy — con 20 post la card 20 non è costruita finché non si scrolla',
      (tester) async {
        final FakeFeedApi api = FakeFeedApi();
        for (int i = 0; i < 20; i++) {
          api.sessions.add(
            fakeFeedRow(
              id: 'session-$i',
              userId: 'u$i',
              authorName: 'Rider $i',
              startedAt: fixedNow.subtract(Duration(hours: i)),
            ),
          );
        }

        await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
        await tester.pumpAndSettle();

        expect(find.byType(SliverList), findsOneWidget);
        expect(find.text('Rider 0'), findsOneWidget);
        expect(find.text('Rider 19'), findsNothing);
      },
    );
  });

  group('PostDetailScreen (ui-spec §3 5.2) — offline/not-found', () {
    testWidgets('backend not configured: shows the dedicated offline copy', (tester) async {
      await tester.pumpWidget(_wrap(const PostDetailScreen(postId: 'any')));
      await tester.pumpAndSettle();

      expect(find.text(_en.postOffline), findsOneWidget);
    });

    testWidgets('unknown post id: shows the not-found status message', (tester) async {
      final FakeFeedApi api = FakeFeedApi();
      await tester.pumpWidget(
        _wrap(const PostDetailScreen(postId: 'does-not-exist'), overrides: repoOverride(api)),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.postNotFound), findsOneWidget);
    });
  });

  group('PostDetailScreen (ui-spec §3 5.2) — real post', () {
    FakeFeedApi apiWithSofia() {
      final FakeFeedApi api = FakeFeedApi();
      api.sessions.add(
        fakeFeedRow(
          id: 'feed-sofia-1',
          userId: 'sofia-id',
          sport: 'kite',
          authorName: 'Sofia Marino',
          startedAt: fixedNow.subtract(const Duration(hours: 5)),
          metrics: {'max_jump_m': 13.2, 'max_speed_kn': 34.2, 'jump_count': 31},
          durationS: 7440, // 2H04
          reactionCount: 168,
          // Conteggio del server, non la lunghezza della pagina caricata
          // (N257) — deve coincidere con i 2 commenti seminati sotto.
          commentCount: 2,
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
      final FakeFeedApi api = apiWithSofia();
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
      expect(find.text(_en.postAuthorBadge), findsOneWidget);
      // `MonoLabel` uppercases its text.
      expect(find.text('2 COMMENTS'), findsOneWidget);
      // A61/N179: etichetta onesta, niente airtime fabbricato, niente arco
      // trascritto dal mockup.
      expect(find.text(_en.postBestJumpCaption), findsOneWidget);
      expect(find.textContaining('SPOT RECORD'), findsNothing);
      expect(find.textContaining('S AIRTIME'), findsNothing);
      // `find.byType(CustomPaint)` da solo troverebbe anche il `CustomPaint`
      // interno che Material dipinge per il bordo del vero `OutlinedButton`
      // "replay this jump" qui sotto (`_ShapeBorderPaint`, sempre presente
      // su qualunque bottone con `shape`) — non è l'arco decorativo rimosso.
      // Si isola quindi il conteggio proprio del bottone e lo si sottrae dal
      // totale della card: quel che resta deve essere zero.
      final int customPaintsInCard = tester
          .widgetList(find.descendant(of: find.byType(KiteCard), matching: find.byType(CustomPaint)))
          .length;
      final int customPaintsInButton = tester
          .widgetList(
            find.descendant(of: find.byType(OutlinedButton), matching: find.byType(CustomPaint)),
          )
          .length;
      expect(customPaintsInCard - customPaintsInButton, 0);
    });

    testWidgets('signed out: tapping SEND IT opens the sign-in sheet instead of reacting', (
      tester,
    ) async {
      final FakeFeedApi api = apiWithSofia();
      await tester.pumpWidget(
        _wrap(const PostDetailScreen(postId: 'feed-sofia-1'), overrides: repoOverride(api)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('SEND IT · 168'));
      await tester.pumpAndSettle();

      expect(
        find.text(lookupAppLocalizations(const Locale('en')).loginTitle),
        findsOneWidget,
      );
      expect(api.reactions['feed-sofia-1'], isNull);
    });

    testWidgets('signed in: SEND IT toggles a real reaction on then off', (tester) async {
      final FakeFeedApi api = apiWithSofia();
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

      expect(find.textContaining('SENT IT · 169'), findsOneWidget);
      expect(api.reactions['feed-sofia-1'], contains('me'));

      await tester.tap(find.textContaining('SENT IT · 169'));
      await tester.pumpAndSettle();

      expect(find.textContaining('SEND IT · 168'), findsOneWidget);
      expect(api.reactions['feed-sofia-1']!.contains('me'), isFalse);
    });

    testWidgets(
      'fix round 1, Important 3: a failed SEND IT shows an error SnackBar, no unhandled '
      'exception, count stays unchanged',
      (tester) async {
        final FakeFeedApi api = apiWithSofia()..throwOnReact = true;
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
        expect(find.text(_en.feedReactionError), findsOneWidget);
        // Count never actually moved — the mutation genuinely failed, this
        // isn't an optimistic update left un-rolled-back.
        expect(find.textContaining('SEND IT · 168'), findsOneWidget);
        expect(api.reactions['feed-sofia-1'], isNull);
      },
    );

    testWidgets('signed in: composer posts a real comment and it appears in the list', (
      tester,
    ) async {
      final FakeFeedApi api = apiWithSofia();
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
      final FakeFeedApi api = apiWithSofia();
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

      // L'harness monta `en`: la copy esce dall'ARB, non da `data/`.
      expect(
        find.text(
          lookupAppLocalizations(const Locale('en')).feedError(FeedErrorCode.moderated),
        ),
        findsOneWidget,
      );
      // Never persisted — still just the original 2 seeded comments.
      expect(api.commentsBySession['feed-sofia-1'], hasLength(2));
      // The composer keeps the rejected text (not cleared) so the user can
      // edit and resubmit, rather than losing what they typed.
      expect(find.text('you are banned from here'), findsOneWidget);
    });

    testWidgets(
      'fix round 1, Important 1 (E1.15): COMMENTI PRECEDENTI fallito mostra un toast, '
      'nessuna eccezione non gestita, e il bottone resta per un retry',
      (tester) async {
        final FakeFeedApi api = FakeFeedApi();
        api.sessions.add(
          fakeFeedRow(
            id: 'feed-molti-commenti',
            userId: 'sofia-id',
            startedAt: fixedNow.subtract(const Duration(hours: 5)),
            commentCount: 51,
          ),
        );
        // 51 righe (`commentPageSize` è 50): la prima pagina espone
        // `hasOlder: true`, quindi "COMMENTI PRECEDENTI" è a schermo e la
        // seconda pagina è quella che [FakeFeedApi.failNextFetchComments] fa
        // fallire.
        api.commentsBySession['feed-molti-commenti'] = [
          for (int i = 0; i < 51; i++)
            {
              'id': 'c$i',
              'user_id': 'luca-id',
              'body': 'commento $i',
              'created_at': fixedNow.subtract(Duration(minutes: i + 1)).toIso8601String(),
              'profiles': {'username': 'lucaf', 'display_name': 'Luca Ferrari'},
              'sessions': {'user_id': 'sofia-id'},
            },
        ];

        await tester.pumpWidget(
          _wrap(const PostDetailScreen(postId: 'feed-molti-commenti'), overrides: repoOverride(api)),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text(_en.postOlderCommentsCaption));
        expect(find.text(_en.postOlderCommentsCaption), findsOneWidget);

        api.failNextFetchComments = Exception('network down');
        await tester.tap(find.text(_en.postOlderCommentsCaption));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text(_en.postOlderCommentsError), findsOneWidget);
        // Nessuna riscrittura ottimistica: lo stato resta quello della prima
        // pagina, quindi il bottone di retry è ancora lì.
        expect(find.text(_en.postOlderCommentsCaption), findsOneWidget);
      },
    );

    testWidgets('uscire dal post durante un SEND IT lento non lascia errori (N297)', (tester) async {
      // Il `WidgetRef` dello `State` non sopravvive allo smontaggio: prima di
      // E1.12 la `ref.invalidate` che seguiva l'`await` lanciava uno
      // `StateError` finito nel `catch` generico, quindi la scrittura andava a
      // buon fine ma nessuna vista veniva allineata — e in log restava un
      // warning che l'utente non poteva spiegarsi (audit 33, N297).
      final SlowFeedApi api = SlowFeedApi()
        ..sessions.add(fakeFeedRow(id: 'p1', userId: 'marco-id', startedAt: fixedNow, reactionCount: 42));
      final List<Override> overrides = [...repoOverride(api), ..._signedInOverrides('me')];
      final List<KiteLogRecord> logged = <KiteLogRecord>[];
      void sink(KiteLogRecord record) => logged.add(record);
      KiteLog.addSink(sink);
      addTearDown(() => KiteLog.removeSink(sink));

      await tester.pumpWidget(_wrap(const PostDetailScreen(postId: 'p1'), overrides: overrides));
      await tester.pumpAndSettle();

      api.gate = Completer<void>();
      await tester.tap(find.textContaining('SEND IT · 42'));
      await tester.pump();
      // Il rider torna indietro mentre la scrittura è ancora in volo: stessa
      // `ProviderScope` (e stesso container), schermo smontato.
      await tester.pumpWidget(_wrap(const SizedBox.shrink(), overrides: overrides));
      await tester.pump();
      api.gate!.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(api.reactions['p1'], contains('me'));
      expect(logged, isEmpty, reason: 'nessun errore dopo lo smontaggio: il container è ancora vivo');
    });

    testWidgets(
      'A62 (già N297): commento fallito per rete → SnackBar, testo conservato nel composer, '
      'nessuna eccezione non gestita',
      (tester) async {
        final FakeFeedApi api = apiWithSofia()..throwOnComment = true;

        await tester.pumpWidget(
          _wrap(
            const PostDetailScreen(postId: 'feed-sofia-1'),
            overrides: [...repoOverride(api), ..._signedInOverrides('me')],
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'sono offline');
        await tester.tap(find.byKey(const Key('postDetailSendButton')));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text(_en.postCommentError), findsOneWidget);
        // A62: quel che si è scritto non va perso — resta nel campo per un
        // secondo tentativo, come già succede per il rifiuto di moderazione.
        expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'sono offline');
      },
    );

    testWidgets('N320: con la tastiera aperta (viewInsets 300) il composer resta visibile sopra', (
      tester,
    ) async {
      final FakeFeedApi api = apiWithSofia();
      await tester.pumpWidget(
        _wrap(
          MediaQuery(
            data: const MediaQueryData(viewInsets: EdgeInsets.only(bottom: 300)),
            child: const PostDetailScreen(postId: 'feed-sofia-1'),
          ),
          overrides: repoOverride(api),
        ),
      );
      await tester.pumpAndSettle();

      final Rect send = tester.getRect(find.byKey(const Key('postDetailSendButton')));
      final double screenHeight = tester.getSize(find.byType(Scaffold)).height;
      expect(send.bottom, lessThanOrEqualTo(screenHeight - 300));
    });

    testWidgets(
      'A63: commenti in errore → copy + RIPROVA, contatore dal post (2), mai "0 comments"',
      (tester) async {
        final FakeFeedApi api = apiWithSofia()..failNextFetchComments = Exception('rls');
        await tester.pumpWidget(
          _wrap(const PostDetailScreen(postId: 'feed-sofia-1'), overrides: repoOverride(api)),
        );
        await tester.pumpAndSettle();

        // Il contatore resta quello del server (embed `comments(count)`):
        // una lista che non ha caricato non è una lista vuota.
        expect(find.text('0 COMMENTS'), findsNothing);
        expect(find.text('2 COMMENTS'), findsOneWidget);
        expect(find.text(_en.postCommentsUnavailable), findsOneWidget);
        expect(find.text('Mostruoso. Che kite avevi su?'), findsNothing);

        await tester.tap(find.text(_en.commonRetry.toUpperCase()));
        await tester.pumpAndSettle();

        expect(find.text(_en.postCommentsUnavailable), findsNothing);
        expect(find.text('Mostruoso. Che kite avevi su?'), findsOneWidget);
        expect(find.text('2 COMMENTS'), findsOneWidget);
      },
    );

    testWidgets('N82: durante l\'invio il bottone ↑ è disabilitato e mostra lo spinner', (
      tester,
    ) async {
      final FakeFeedApi api = apiWithSofia()..commentGate = Completer<void>();
      await tester.pumpWidget(
        _wrap(
          const PostDetailScreen(postId: 'feed-sofia-1'),
          overrides: [...repoOverride(api), ..._signedInOverrides('me')],
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Grande!');
      await tester.tap(find.byKey(const Key('postDetailSendButton')));
      await tester.pump();

      expect(
        find.descendant(
          of: find.byKey(const Key('postDetailSendButton')),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      // Un secondo tap mentre l'invio è in volo non parte: niente doppio
      // commento.
      await tester.tap(find.byKey(const Key('postDetailSendButton')));
      await tester.pump();

      // Fix round 1 — il campo NON si disabilita durante l'invio: con
      // `enabled: false` perderebbe il fuoco e su rete lenta la tastiera si
      // chiuderebbe e riaprirebbe da sola. Resta scrivibile e tiene il fuoco.
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isNot(false));
      expect(
        tester.binding.focusManager.primaryFocus,
        tester.state<EditableTextState>(find.byType(EditableText)).widget.focusNode,
      );
      await tester.enterText(find.byType(TextField), 'Grande! e pure lungo');
      await tester.pump();

      api.commentGate!.complete();
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Grande!'), findsOneWidget);
      expect(api.commentsBySession['feed-sofia-1'], hasLength(3));
      // Il testo digitato mentre l'invio era in volo non viene cancellato
      // dalla `clear` di fine invio.
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Grande! e pure lungo',
      );
    });

    testWidgets('N322: post già reagito → "▲ SENT IT · N" in outline, non il primario ambra', (
      tester,
    ) async {
      final FakeFeedApi api = apiWithSofia()..reactions['feed-sofia-1'] = {'me'};
      await tester.pumpWidget(
        _wrap(
          const PostDetailScreen(postId: 'feed-sofia-1'),
          overrides: [...repoOverride(api), ..._signedInOverrides('me')],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('▲ SENT IT · 169'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, '▲ SENT IT · 169'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, '▲ SENT IT · 169'), findsNothing);
    });

    testWidgets('N66: autore e spot lunghissimi a 375pt — nessun overflow, ellissi', (tester) async {
      usePhoneSurface(tester, logical: kSmallPhoneLogicalSize, dpr: 2.0);
      final FakeFeedApi api = FakeFeedApi()
        ..sessions.add(
          fakeFeedRow(
            id: 'long',
            userId: 'u-long',
            authorName: 'Massimiliano Alessandro Della Rovere',
            spotName: "Lido di Camaiore – Foce del Fosso dell'Abate",
            startedAt: fixedNow,
          ),
        );
      api.commentsBySession['long'] = [
        {
          'id': 'c1',
          'user_id': 'u-long',
          'body': 'ok',
          'created_at': fixedNow.toIso8601String(),
          'profiles': {'username': 'x', 'display_name': 'Massimiliano Alessandro Della Rovere'},
          'sessions': {'user_id': 'u-long'},
        },
      ];
      await tester.pumpWidget(_wrap(const PostDetailScreen(postId: 'long'), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      expectNoOverflow(tester);
    });

    testWidgets('N80: sul proprio post e sul proprio commento il menu ⋯ non compare', (tester) async {
      final FakeFeedApi api = apiWithSofia();
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _wrap(
          const PostDetailScreen(postId: 'feed-sofia-1'),
          overrides: [...repoOverride(api), ..._signedInOverrides('sofia-id')],
        ),
      );
      await tester.pumpAndSettle();

      // Header (post di Sofia) + commento c2 (di Sofia): nessun "More";
      // resta solo quello del commento c1 di Luca.
      expect(find.bySemanticsLabel('More'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('N81: "▶ REPLAY THIS JUMP" non esiste più; sul proprio post c\'è "APRI LA SESSIONE"', (
      tester,
    ) async {
      final FakeFeedApi api = apiWithSofia();
      // Stesso `_FakeAuthClient` per tutta la durata del test (come
      // `_authOverrides` più sopra): un secondo `pumpWidget` con una lista
      // di override di lunghezza diversa fa fallire Riverpod
      // ("Tried to change the number of overrides"), quindi il login si
      // pilota facendo emettere allo stream una nuova sessione, non
      // sostituendo l'override. `emitSignedOut()` fa emettere subito il
      // primo valore sloggato: senza, `authUserProvider.future` (letto da
      // `feedPostProvider`) resterebbe in attesa per sempre e la pagina non
      // caricherebbe mai il post.
      final _FakeAuthClient auth = _FakeAuthClient()..emitSignedOut();
      await tester.pumpWidget(
        _wrap(
          const PostDetailScreen(postId: 'feed-sofia-1'),
          overrides: [...repoOverride(api), ..._authOverrides(auth)],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('▶ REPLAY THIS JUMP'), findsNothing);
      expect(find.text(_en.postOpenSession.toUpperCase()), findsNothing);

      auth.emitSignedIn(_fakeUser('sofia-id'));
      await tester.pumpAndSettle();
      expect(find.text(_en.postOpenSession.toUpperCase()), findsOneWidget);
    });

    testWidgets('N79: tap sul nome del commentatore apre il mini profilo di quell\'utente', (tester) async {
      final FakeFeedApi api = apiWithSofia();
      final _FakeProfileApi profiles = _FakeProfileApi()
        ..profiles['luca-id'] = {'id': 'luca-id', 'username': 'lucaf', 'display_name': 'Luca Ferrari', 'avatar_url': null};
      await tester.pumpWidget(
        _wrap(
          const PostDetailScreen(postId: 'feed-sofia-1'),
          overrides: [
            ...repoOverride(api),
            profileRepositoryProvider.overrideWithValue(ProfileRepository(profiles)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Luca Ferrari'));
      await tester.pumpAndSettle();

      expect(find.byType(MiniProfileSheet), findsOneWidget);
      expect(find.text('@lucaf'), findsOneWidget);
    });

    testWidgets('N277/N293: ⋯ del commento è 48×48; il chip ◻ scorre ai commenti; niente ⤴', (
      tester,
    ) async {
      final FakeFeedApi api = apiWithSofia();
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(_wrap(const PostDetailScreen(postId: 'feed-sofia-1'), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      for (final Element e in find.bySemanticsLabel('More').evaluate()) {
        expect(e.size, const Size(48, 48));
      }
      expect(find.text('⤴'), findsNothing);
      expect(
        tester.getSemantics(find.text('◻ 2')),
        matchesSemantics(isButton: true, label: _en.postComments(2), hasTapAction: true),
      );
      handle.dispose();
    });
  });

  group('Mini profile sheet + report/block (T12)', () {
    List<Override> profileOverride(_FakeProfileApi api) => [
      profileRepositoryProvider.overrideWithValue(ProfileRepository(api)),
    ];

    testWidgets('tapping the feed card avatar opens the mini profile sheet with real data', (
      tester,
    ) async {
      final FakeFeedApi feedApi = FakeFeedApi()
        ..sessions.add(
          fakeFeedRow(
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

      await tester.tap(find.bySemanticsLabel(_en.a11yOpenProfileOf('Marco Fadda')).first);
      await tester.pumpAndSettle();

      expect(find.text('@marcof'), findsOneWidget);
      expect(find.text('3'), findsOneWidget); // followers
      expect(find.text('5'), findsOneWidget); // following
    });

    testWidgets(
      'fix round 1, Important 3: a failed Follow tap in the mini profile sheet shows an '
      'error SnackBar, no unhandled exception',
      (tester) async {
        final FakeFeedApi feedApi = FakeFeedApi()
          ..sessions.add(
            fakeFeedRow(id: 'feed-marco-1', userId: 'marco-id', authorName: 'Marco Fadda', startedAt: fixedNow),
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

        await tester.tap(find.bySemanticsLabel(_en.a11yOpenProfileOf('Marco Fadda')).first);
        await tester.pumpAndSettle();

        expect(find.text(_en.miniProfileFollowCaption), findsOneWidget);
        await tester.tap(find.text(_en.miniProfileFollowCaption));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text(_en.miniProfileUpdateFailed), findsOneWidget);
        // Never actually flipped to Following — the mutation genuinely
        // failed.
        expect(find.text(_en.miniProfileFollowCaption), findsOneWidget);
      },
    );

    testWidgets(
      'A26: Follow rifiutata perché esiste un blocco mostra la copy dedicata, '
      "non l'invito a riprovare",
      (tester) async {
        final FakeFeedApi feedApi = FakeFeedApi()
          ..sessions.add(
            fakeFeedRow(id: 'feed-marco-1', userId: 'marco-id', authorName: 'Marco Fadda', startedAt: fixedNow),
          );
        final _FakeProfileApi profileApi = _FakeProfileApi()
          ..profiles['marco-id'] = {'id': 'marco-id', 'username': 'marcof'}
          ..throwBlockedOnFollow = true;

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

        await tester.tap(find.bySemanticsLabel(_en.a11yOpenProfileOf('Marco Fadda')).first);
        await tester.pumpAndSettle();

        await tester.tap(find.text(_en.miniProfileFollowCaption));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text(_en.miniProfileBlockedNote), findsOneWidget);
        // Un blocco non è un guasto: nessun invito al retry.
        expect(find.text(_en.miniProfileUpdateFailed), findsNothing);
        expect(find.text(_en.miniProfileFollowCaption), findsOneWidget);
      },
    );

    testWidgets(
      'CRITICAL FIX (round 1): blocking from the mini profile sheet — the most common '
      'block path (avatar → mini profile → ⋯ → Blocca) — removes the blocked author\'s '
      'post from the feed in the same session, without an app restart',
      (tester) async {
        final FakeFeedApi feedApi = FakeFeedApi()
          ..sessions.add(
            fakeFeedRow(
              id: 's-blocked',
              userId: 'blocked-id',
              authorName: 'Blocked Author',
              startedAt: fixedNow,
            ),
          )
          ..sessions.add(
            fakeFeedRow(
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
        await tester.tap(find.text(_en.blockUserTitle));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_en.commonBlock));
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
      final FakeFeedApi feedApi = FakeFeedApi()
        ..sessions.add(fakeFeedRow(id: 's1', userId: 'author-1', startedAt: fixedNow));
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

      expect(find.text(_en.reportUser), findsOneWidget);
      expect(find.text(_en.blockUserTitle), findsOneWidget);

      await tester.tap(find.text(_en.reportUser));
      await tester.pumpAndSettle();

      expect(find.text(_en.reportReasonSpam), findsOneWidget);
      await tester.tap(find.text(_en.reportReasonSpam));
      await tester.pumpAndSettle();

      expect(profileApi.reports.single, {
        'reporter_id': 'me',
        'target_kind': 'session',
        'target_id': 's1',
        'reason': 'spam',
      });
      expect(find.text(_en.reportSent), findsOneWidget);
    });

    testWidgets('post detail "⋯" → Blocca utente → confirm records a real block', (tester) async {
      final FakeFeedApi feedApi = FakeFeedApi()
        ..sessions.add(fakeFeedRow(id: 's1', userId: 'author-1', startedAt: fixedNow));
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
      await tester.tap(find.text(_en.blockUserTitle));
      await tester.pumpAndSettle();

      // Confirmation dialog.
      expect(find.text(_en.commonBlock), findsOneWidget);
      await tester.tap(find.text(_en.commonBlock));
      await tester.pumpAndSettle();

      expect(profileApi.blocks, contains(('me', 'author-1')));
      expect(find.text(_en.userBlocked), findsOneWidget);
    });

    testWidgets('a comment row\'s own "⋯" targets that comment, not the post', (tester) async {
      final FakeFeedApi feedApi = FakeFeedApi()
        ..sessions.add(fakeFeedRow(id: 'feed-sofia-1', userId: 'sofia-id', startedAt: fixedNow))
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
      await tester.tap(find.text(_en.reportUser));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.reportReasonSpam));
      await tester.pumpAndSettle();

      expect(profileApi.reports.single['target_kind'], 'comment');
      expect(profileApi.reports.single['target_id'], 'c1');
    });

    testWidgets('bloccare dal mini profilo aggiorna il bottone e ne impedisce il ri-follow (N121)', (
      tester,
    ) async {
      // Il trigger di `integrity_hardening.sql` recide le follow nei due
      // sensi e la RLS rifiuta un nuovo follow: il bottone FOLLOW che restava
      // a schermo era un'azione che non poteva riuscire (N121).
      final _FakeProfileApi profileApi = _FakeProfileApi()
        ..profiles['marco-id'] = {
          'id': 'marco-id',
          'username': 'marco',
          'display_name': 'Marco Fadda',
          'avatar_url': null,
        };
      final FakeFeedApi feedApi = FakeFeedApi();
      profileApi.onBlockRecorded = (_, String blockedId) => feedApi.blockedByMe.add(blockedId);

      await tester.pumpWidget(
        _wrap(
          const _MiniProfileHarness(userId: 'marco-id'),
          overrides: [
            ...repoOverride(feedApi),
            ...profileOverride(profileApi),
            ..._signedInOverrides('me'),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('apri'));
      await tester.pumpAndSettle();

      expect(find.text(_en.miniProfileFollowCaption), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('More').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.blockUserTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.commonBlock));
      await tester.pumpAndSettle();

      expect(profileApi.blocks, contains(('me', 'marco-id')));
      expect(find.text(_en.miniProfileFollowCaption), findsNothing);
      expect(find.text(_en.miniProfileBlockedCaption), findsOneWidget);
    });
  });
}
