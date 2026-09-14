import 'dart:async';
import 'dart:typed_data';

// `show Value`: `package:drift/drift.dart` esporta anche `Column`, che in un
// widget test collide con quella di Flutter.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kite/config/legal_urls.dart';
import 'package:kite/data/community/profile_repository.dart';
import 'package:kite/data/community/spot_repository.dart';
import 'package:kite/data/iap/iap_providers.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/remote/account_deletion.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/data/sync/outbox_dao.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/platform/host_platform.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/metrics/speed_stats.dart';
import 'package:kite/platform/watch_status.dart';
import 'package:kite/ui/foundation/l10n_ext.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/foundation/widgets/kite_buttons.dart';
import 'package:kite/ui/foundation/widgets/legal_links.dart';
import 'package:kite/ui/screens/gear/gear_screen.dart';
import 'package:kite/ui/screens/paywall/paywall_screen.dart';
import 'package:kite/ui/screens/profile/delete_account_sheet.dart';
import 'package:kite/ui/screens/profile/profile_screen.dart';
import 'package:kite/ui/shell/router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../support/fake_entitlement_api.dart';
import '../support/pump_localized.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

const String _kSpotUuid = '550e8400-e29b-41d4-a716-446655440000';

/// Fake [SpotApi] — no network, same fixture shape
/// `test/ui/onboarding_test.dart`'s own `_FakeSpotApi` uses (this file's
/// per-file-fixture convention). Only the home-spot picker tests inject it;
/// everywhere else `spotRepositoryProvider` stays `null` (offline).
class _FakeSpotApi implements SpotApi {
  final List<Map<String, dynamic>> rows = [
    {'id': _kSpotUuid, 'name': 'Lo Stagnone', 'lat': 37.87, 'lon': 12.45, 'country': 'IT'},
  ];

  /// Fix round 1, Important 1/2: una ricerca (o una `fetchById`) che
  /// *fallisce* non è una ricerca senza risultati, e la UI deve dirlo.
  bool throwOnSearch = false;
  bool throwOnFetchById = false;

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async {
    if (throwOnSearch) throw Exception('network down');
    return [
      for (final row in rows)
        if ((row['name'] as String).toLowerCase().contains(query.toLowerCase())) row,
    ];
  }

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async {
    if (throwOnFetchById) throw Exception('network down');
    for (final row in rows) {
      if (row['id'] == id) return row;
    }
    return null;
  }

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    double deltaDeg = 0.25,
    int limit = 20,
  }) async => const [];
}

/// Fake [ProfileApi] — no network, same technique
/// `test/data/profile_repository_test.dart`'s own `FakeProfileApi` uses;
/// duplicated locally (this codebase's established per-file-fixture
/// convention, see `feed_test.dart`'s identical `_FakeFeedApi`).
class _FakeProfileApi implements ProfileApi {
  final Map<String, Map<String, dynamic>> profiles = {};
  final Set<String> takenUsernames = {};

  /// (follower, followee) pairs — stessa forma di
  /// `test/data/profile_repository_test.dart:15`'s `FakeProfileApi.follows`.
  final Set<(String, String)> follows = {};

  /// N301: blocca fetch e conteggi finche' il test non apre il cancello --
  /// serve a osservare lo stato di caricamento, prima indistinguibile da
  /// "profilo vuoto".
  Completer<void>? gate;

  Future<void> _awaitGate() async {
    final Completer<void>? g = gate;
    if (g != null) await g.future;
  }

  @override
  Future<Map<String, dynamic>?> fetchProfile(String userId) async {
    await _awaitGate();
    final Map<String, dynamic>? row = profiles[userId];
    return row == null ? null : Map<String, dynamic>.of(row);
  }

  String currentUserId = 'u1';
  final List<String> removedAvatars = [];

  /// Passa dal `gate` come [fetchProfile]: da E8.6 `myProfileProvider` legge
  /// il proprio profilo da qui, e senza il cancello il test N301 non
  /// vedrebbe più lo stato di caricamento.
  @override
  Future<Map<String, dynamic>?> fetchMyProfile() async {
    await _awaitGate();
    final Map<String, dynamic>? row = profiles[currentUserId];
    return row == null ? null : Map<String, dynamic>.of(row);
  }

  @override
  Future<void> removeAvatarObject(String userId) async => removedAvatars.add(userId);

  @override
  Future<void> claimUsername({required String userId, required String username}) async {
    if (takenUsernames.contains(username)) {
      throw const ProfileUsernameConflictException();
    }
    takenUsernames.add(username);
    (profiles[userId] ??= {})['username'] = username;
  }

  /// Fix round 1, Important 3 coverage — forces [updateProfile] to fail
  /// with a *generic* (non-`ProfileValidationException`) error, so a widget
  /// test can prove `_EditProfileSheetState._save` now catches it too (it
  /// used to only catch `ProfileValidationException`, leaving network/
  /// storage failures unhandled).
  bool throwGenericOnUpdate = false;

  @override
  Future<void> updateProfile(String userId, Map<String, dynamic> patch) async {
    if (throwGenericOnUpdate) throw Exception('network down');
    (profiles[userId] ??= {}).addAll(patch);
  }

  @override
  Future<String> uploadAvatarBytes({required String userId, required Uint8List bytes}) async =>
      'https://storage.test/$userId/avatar.jpg';

  @override
  Future<ProfileCounts> fetchFollowCounts(String userId) async {
    await _awaitGate();
    return ProfileCounts(
      followers: follows.where((pair) => pair.$2 == userId).length,
      following: follows.where((pair) => pair.$1 == userId).length,
    );
  }

  @override
  Future<bool> isFollowing({required String followerId, required String followeeId}) async =>
      follows.contains((followerId, followeeId));

  @override
  Future<void> follow({required String followerId, required String followeeId}) async {
    follows.add((followerId, followeeId));
  }

  @override
  Future<void> unfollow({required String followerId, required String followeeId}) async {
    follows.remove((followerId, followeeId));
  }

  @override
  Future<void> insertReport({
    required String reporterId,
    required String targetKind,
    required String targetId,
    required String reason,
  }) async {}

  @override
  Future<void> block({required String blockerId, required String blockedId}) async {}

  @override
  Future<void> unblock({required String blockerId, required String blockedId}) async {}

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

/// Fake della Edge Function `delete-account`: registra il codice Apple
/// ricevuto e restituisce l'esito che il test vuole verificare.
class _FakeDeleteAccountApi implements DeleteAccountApi {
  _FakeDeleteAccountApi({this.result = const AccountDeletionResult(appleRevoked: true, storageRemoved: {'tracks': 2, 'avatars': 1}), this.error, this.pending});

  final AccountDeletionResult result;
  final AccountDeletionException? error;

  /// Se valorizzata, la richiesta resta in volo finché il test non completa
  /// questo future: è l'unico modo di osservare lo stato "in volo" della
  /// sheet (bottoni disabilitati, sheet non chiudibile).
  final Future<void>? pending;

  int calls = 0;
  String? lastAppleAuthorizationCode;

  @override
  Future<AccountDeletionResult> deleteAccount({required String? appleAuthorizationCode}) async {
    calls += 1;
    lastAppleAuthorizationCode = appleAuthorizationCode;
    final Future<void>? wait = pending;
    if (wait != null) await wait;
    final AccountDeletionException? failure = error;
    if (failure != null) throw failure;
    return result;
  }
}

const AuthorizationCredentialAppleID _fakeAppleCredential = AuthorizationCredentialAppleID(
  userIdentifier: 'apple-uid',
  givenName: null,
  familyName: null,
  authorizationCode: 'fresh-code',
  email: null,
  identityToken: 'id-token',
  state: null,
);

/// Override "utente collegato con seam Apple iniettato": la sheet di
/// cancellazione chiede un authorization code fresco prima di chiamare la
/// function, e in un widget test il plugin nativo non esiste.
List<Override> _signedInWithAppleSeam(User user) => [
  authRepositoryProvider.overrideWithValue(
    AuthRepository.withAuthClient(
      _FakeAuthClient(user),
      getAppleCredential: ({required String nonce}) async => _fakeAppleCredential,
    ),
  ),
];

User _fakeUser(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-08-04T00:00:00.000Z',
);

/// Signed-in [AuthClient] fixture — same technique `test/ui/feed_test.dart`'s
/// own `_FakeAuthClient`/`_signedInOverrides` use. Needed (not just an
/// `authUserProvider` override) because the mutation actions
/// (`claimUsernameAction`/`setDisplayNameAction`/`uploadAvatarAction`) all
/// read the current user id from `authRepositoryProvider?.currentUser?.id`,
/// same convention `feed_providers.dart`'s `toggleReaction`/`addFeedComment`
/// follow. Overriding this alone is also enough to make `authUserProvider`
/// resolve to the same user (it derives from
/// `authRepositoryProvider.userChanges`) — no separate override needed.
class _FakeAuthClient implements AuthClient {
  _FakeAuthClient(this._user);

  final User _user;

  int signOutCalls = 0;

  @override
  User? get currentUser => _user;

  @override
  Stream<AuthState> get onAuthStateChange => Stream.value(
    AuthState(
      AuthChangeEvent.signedIn,
      Session(accessToken: 'test-access-token', tokenType: 'bearer', user: _user),
    ),
  );

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? accessToken,
    String? nonce,
  }) => throw UnimplementedError('not exercised by these tests');

  @override
  Future<void> signOut() async {
    signOutCalls++;
  }
}

/// m/s → nodi — same conversion `profileStatsProvider` uses internally
/// (`data/session_providers.dart`'s private `_msToKt`), duplicated here (not
/// exported) so the expected top-speed string is *derived*, not a
/// hand-computed literal that could silently drift from the real formula.
const double _msToKt = 1.9438444924;

/// A minimal, `ProfileScreen`-scoped `GoRouter` — same rationale as
/// `coach_test.dart`'s `_wrapWithRouter` (its doc comment: "`CoachScreen`'s
/// CTA does call `context.push` ... so the one test that taps it uses a real
/// (minimal) `GoRouter` instead of a bare `MaterialApp`"). `ProfileScreen`
/// pushes both `KiteRoutes.gear` and `KiteRoutes.paywall` — routing through
/// the *full* app router/`AppShell` (`routerProvider`, all 5 tabs behind a
/// `StatefulShellRoute.indexedStack`) would additionally build every other
/// tab's screen (`IndexedStack` lays out every branch, not just the active
/// one), which is unrelated surface area this task doesn't own; this scoped
/// router carries only the 3 routes these tests actually exercise.
///
/// [extraOverrides] — T8's account row reads `authUserProvider`
/// (default-`null`, i.e. guest, when unset) — the auth tests below pass an
/// `authUserProvider` override here rather than growing this helper's
/// positional parameter list.
Widget _profileApp(
  KitePreferences prefs,
  KiteDb db, {
  List<Override> extraOverrides = const [],
}) {
  final GoRouter router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (context, state) => const ProfileScreen()),
      GoRoute(
        path: KiteRoutes.gear,
        builder: (context, state) => const GearScreen(),
      ),
      GoRoute(
        path: KiteRoutes.paywall,
        builder: (context, state) => const PaywallScreen(),
      ),
    ],
  );
  return localizedRouterAppFollowingProvider(
    routerConfig: router,
    overrides: [
      preferencesProvider.overrideWithValue(prefs),
      kiteDbProvider.overrideWithValue(db),
      // In un widget test `defaultTargetPlatform` è sempre
      // TargetPlatform.android (foundation/platform.dart): senza questo
      // default ogni test di questo file leggerebbe la copy Android.
      hostPlatformProvider.overrideWithValue(KiteHostPlatform.ios),
      ...extraOverrides,
    ],
  );
}

Future<KitePreferences> _prefsWith(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues({'onboarding_done': true, ...values});
  return KitePreferences(await SharedPreferences.getInstance());
}

/// `ProfileScreen` (like `HomeScreen`/`GearScreen`) holds a live
/// `sessionsStreamProvider` subscription via Drift's `.watch()` — tearing it
/// down schedules a zero-duration `Timer` that only fires once the widget
/// tree is actually disposed. Same fix as `gear_test.dart`/`home_test.dart`'s
/// identical doc comment: swap in an empty tree and settle once more, still
/// inside the test body, before returning.
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

Future<void> _insertSession(
  KiteDb db, {
  required String id,
  required Sport sport,
  required DateTime startedAt,
  required int durationS,
  required double maxSpeedMs,
  List<Jump> jumps = const [],
}) {
  return db.sessionDao.insertFullSession(
    summary: SessionSummary(
      id: id,
      sport: sport,
      startedAt: startedAt,
      durationS: durationS,
    ),
    metrics: SessionMetrics(
      speed: SpeedStats(
        maxSpeedMs: maxSpeedMs,
        avgMovingSpeedMs: maxSpeedMs * 0.6,
        distanceM: 1000,
        movingTimeS: 0,
      ),
      jumps: jumps,
      maneuvers: const [],
      foil: null,
      issues: const [],
    ),
    cleanedTrack: const [],
    spotName: 'Lo Stagnone',
  );
}

/// `ProfileScreen`'s full content (identity + PB grid + 8 settings rows +
/// subscription card + footnote) is taller than `flutter_test`'s default
/// 800×600 surface — same reasoning `jump_replay_test.dart`'s identical
/// `_useTallSurface` helper documents for its own tall screen. A tall
/// logical surface matching an iPhone's own aspect ratio means every row is
/// actually laid out within the hit-testable viewport, no
/// `ensureVisible`/scroll-into-view needed per interactive row.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(402, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  group('ProfileScreen (ui-spec §3 10.1)', () {
    late KiteDb db;

    setUp(() {
      db = KiteDb(NativeDatabase.memory());
      // Reale da bundle in produzione (`PackageInfo.fromPlatform`); qui un
      // valore mock fisso così il footer verifica la stringa esatta invece
      // di un formato generico (N173).
      PackageInfo.setMockInitialValues(
        appName: 'Kite',
        packageName: 'com.enzocorsiero.kite',
        version: '1.0.0',
        buildNumber: '3',
        buildSignature: '',
      );
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets('identity header shows the onboarding display name, not "Rider" (A67)', (tester) async {
      final KitePreferences prefs = await _prefsWith({'pref_display_name': 'Enzo'});
      await tester.pumpWidget(_profileApp(prefs, db));
      await tester.pumpAndSettle();

      expect(find.text('Enzo'), findsOneWidget);
      expect(find.text('Rider'), findsNothing);

      await _settle(tester);
    });

    testWidgets(
      'renders PB grid values from real stats + settings rows + subscription card',
      (tester) async {
        const double maxSpeedMs = 16.5;
        final double expectedTopSpeedKt = maxSpeedMs * _msToKt;

        await _insertSession(
          db,
          id: 's1',
          sport: Sport.wing,
          startedAt: DateTime.now().subtract(const Duration(days: 1)),
          durationS: 7200, // 2h
          maxSpeedMs: maxSpeedMs,
          jumps: const [
            Jump(
              tTakeoffMs: 1000,
              airtimeMs: 2940,
              heightM: 8.42,
              landingPeakG: 1.8,
            ),
          ],
        );

        // Deliberately not the defaults (wing/intermediate) so the caption
        // assertion below proves it's reading real prefs, not a hardcoded
        // fallback string.
        final KitePreferences prefs = await _prefsWith({
          'pref_sport': 'both',
          'pref_level': 'advanced',
          'pref_home_spot': 'lo-stagnone',
        });

        await tester.pumpWidget(_profileApp(prefs, db));
        await tester.pumpAndSettle();

        // Identity caption — REAL, from `preferencesProvider`.
        // `'lo-stagnone'` è un id legacy non-uuid: `validHomeSpotId` lo
        // scarta, quindi nessun nome spot reale esiste e la caption lo dice
        // invece di inventarne uno (A17) — mai il vecchio fallback "LO
        // STAGNONE" (A74).
        expect(
          find.text('WING + KITE · ADVANCED · NO HOME SPOT'),
          findsOneWidget,
        );
        expect(find.textContaining('LO STAGNONE'), findsNothing);

        // 2×2 PB grid — REAL, from `profileStatsProvider`.
        expect(find.text('8.42'), findsOneWidget); // best height
        expect(find.text('2.94'), findsOneWidget); // best airtime (2940ms)
        expect(
          find.text(expectedTopSpeedKt.toStringAsFixed(1)),
          findsOneWidget,
        );
        // formatHoursValue/formatHoursUnit (N189) + inline "H" unit — one
        // `Text.rich` node, so its plain text is the concatenation of both
        // spans. 7200s = 2.0h, and under 10h `formatHoursValue` keeps one
        // decimal (never `.round()`, which would silently hide real
        // fractional hours elsewhere).
        expect(find.text('2.0H'), findsOneWidget);

        // Settings rows.
        expect(find.text('Units'), findsOneWidget);
        expect(find.text('METRES · KNOTS ›'), findsOneWidget); // Units è tappabile
        final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
        expect(find.text(l10n.profileSettingsLanguage), findsOneWidget);
        // E7.1: la riga è tappabile (apre il selettore) ⇒ chevron; senza
        // override la lingua segue il sistema, mai "ITALIANO" per default.
        expect(find.text('${l10n.languageSystemCaption} ›'), findsOneWidget);
        expect(find.textContaining('ITALIANO'), findsNothing);
        expect(find.text('Appearance'), findsNothing);
        expect(find.text('GPX · JSON ›'), findsOneWidget);
        expect(find.text('Watch app'), findsOneWidget);
        // Senza bridge nativo (test host) lo stato è sconosciuto: '—', mai
        // "ULTRA 2" con pallino verde (A103).
        expect(find.text('— ›'), findsWidgets);
        expect(find.textContaining('ULTRA 2'), findsNothing);
        expect(find.text('Measurement & tolerance'), findsOneWidget);
        expect(find.text('Export my data'), findsOneWidget);
        expect(find.text('Gear / Quiver'), findsOneWidget);

        // Subscription card — stato reale (E10.15): `premiumEntitlementProvider`
        // senza backend configurato risolve a `false`, quindi NOT ACTIVE.
        // Mai una data di rinnovo o un prezzo: quelli li conosce solo lo store.
        expect(
          find.byKey(const ValueKey('profile-subscription-card')),
          findsOneWidget,
        );
        expect(find.text('Kite Pro'), findsOneWidget);
        expect(find.text('NOT ACTIVE'), findsOneWidget);
        expect(find.textContaining('RENEWS'), findsNothing);
        expect(find.textContaining('€/YR'), findsNothing);
        expect(find.textContaining('ANTEPRIMA'), findsNothing);
        // In locale `en` la stessa riga era "PREVIEW · BILLING COMING SOON":
        // si cercano entrambe, altrimenti la guardia passerebbe da sola. Le
        // chiavi `paywallPreviewBanner`/`paywallBillingComingSoon` non
        // esistono più nell'ARB (fix round 1, rilievo 1).
        expect(find.textContaining('BILLING'), findsNothing);
        expect(find.textContaining('PREVIEW'), findsNothing);

        await _settle(tester);
      },
    );

    // Fix round 1, rilievo 3 — `has_premium()` irraggiungibile (abbonato
    // offline): lo stato è ignoto, non "non abbonato". La card deve dire `—`.
    // Prima `premiumEntitlementProvider` inghiottiva l'eccezione e ritornava
    // `false`, quindi un abbonato offline leggeva NOT ACTIVE.
    testWidgets('subscription card: has_premium() irraggiungibile → "—", mai NOT ACTIVE', (
      tester,
    ) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      final FakeEntitlementApi api = FakeEntitlementApi(
        hasPremiumError: Exception('network down'),
      );

      await tester.pumpWidget(
        _profileApp(
          prefs,
          db,
          extraOverrides: [
            entitlementApiProvider.overrideWithValue(api),
            authUserProvider.overrideWith((ref) => Stream<User?>.value(_fakeUser('u1'))),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(api.hasPremiumCalls, 1);
      expect(find.text('Kite Pro'), findsOneWidget);
      expect(find.text('NOT ACTIVE'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('profile-subscription-card')),
          matching: find.text('—'),
        ),
        findsOneWidget,
      );

      await _settle(tester);
    });

    testWidgets('Watch app row reflects the real WCSession state (A103)', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      Widget app(WatchStatus state) => _profileApp(
        prefs,
        db,
        extraOverrides: [watchStatusSourceProvider.overrideWithValue(FakeWatchStatusSource(state))],
      );

      await tester.pumpWidget(
        app(
          const WatchStatus(
            supported: true,
            isPaired: true,
            isWatchAppInstalled: true,
            activationState: 'activated',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('PAIRED ›'), findsOneWidget);
      await _settle(tester);

      await tester.pumpWidget(
        app(
          const WatchStatus(
            supported: true,
            isPaired: true,
            isWatchAppInstalled: false,
            activationState: 'activated',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('APP NOT INSTALLED ›'), findsOneWidget);

      await tester.tap(find.text('Watch app'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Watch app on your iPhone'), findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      await _settle(tester);
    });

    testWidgets('identity caption resolves the real home spot name by uuid (A74)', (tester) async {
      final KitePreferences prefs = await _prefsWith({'pref_home_spot': _kSpotUuid});

      await tester.pumpWidget(
        _profileApp(
          prefs,
          db,
          extraOverrides: [
            spotRepositoryProvider.overrideWithValue(SpotRepository(_FakeSpotApi())),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // `_FakeSpotApi`'s one fixture row: `_kSpotUuid` → 'Lo Stagnone'.
      expect(find.text('WING · INTERMEDIATE · LO STAGNONE'), findsOneWidget);
      expect(find.textContaining(_kSpotUuid.toUpperCase()), findsNothing);

      await _settle(tester);
    });

    testWidgets('footer reads the real version/build and never mentions iCloud (N173)', (tester) async {
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(_profileApp(prefs, db));
      await tester.pumpAndSettle();

      expect(find.text('v1.0.0 (3) · Sessions are stored on this device.'), findsOneWidget);
      expect(find.textContaining('iCloud'), findsNothing);
      expect(find.textContaining('v0.1.0'), findsNothing);

      await _settle(tester);
    });

    testWidgets('signed-in account row: no "in arrivo" subtitle and no dead chevron (N85)', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      final User signedInUser = User(
        id: 'u1',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        email: 'rider@example.com',
        createdAt: '2026-08-04T00:00:00.000Z',
      );
      await tester.pumpWidget(
        _profileApp(
          prefs,
          db,
          extraOverrides: [authUserProvider.overrideWith((ref) => Stream.value(signedInUser))],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(_en.profileCommunityLinked), findsOneWidget);
      expect(find.textContaining('in arrivo'), findsNothing);
      final Finder row = find.byKey(const ValueKey('profile-account-row'));
      expect(find.descendant(of: row, matching: find.text('›')), findsNothing);

      await _settle(tester);
    });

    testWidgets('Sport row opens a picker and persists the choice into prefs', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({'pref_sport': 'wing'});
      await tester.pumpWidget(_profileApp(prefs, db));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-sport-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onboardingSportKite));
      await tester.pumpAndSettle();

      expect(prefs.sport, 'kite');
      expect(find.textContaining('KITE · INTERMEDIATE'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('Units picker switches the PB grid to feet/mph', (tester) async {
      _useTallSurface(tester);
      await _insertSession(
        db,
        id: 's1',
        sport: Sport.wing,
        startedAt: DateTime.now(),
        durationS: 3600,
        maxSpeedMs: 10,
        jumps: const [
          Jump(tTakeoffMs: 1000, airtimeMs: 2000, heightM: 8.42, landingPeakG: 1.8),
        ],
      );
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(_profileApp(prefs, db));
      await tester.pumpAndSettle();
      expect(find.text('8.42'), findsOneWidget);

      await tester.tap(find.text('Units'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Feet · mph'));
      await tester.pumpAndSettle();

      expect(prefs.units, 'imperial');
      expect(find.text('27.62'), findsOneWidget);
      expect(find.text('BEST HEIGHT FT'), findsOneWidget);
      expect(find.text('22.4'), findsOneWidget);
      expect(find.text('FEET · MPH ›'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('Level row opens a picker and persists the choice into prefs', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(_profileApp(prefs, db));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-level-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Advanced'));
      await tester.pumpAndSettle();

      expect(prefs.level, 'advanced');
      expect(find.text('ADVANCED ›'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('Session privacy row shows the real default (FOLLOWERS) and persists a change', (
      tester,
    ) async {
      // A23, fix round 1: senza scelta esplicita la riga mostrava PRIVATE
      // mentre il selettore di publish partiva da Follower — l'app dichiarava
      // un default più restrittivo di quello che poi applicava. Ora entrambe
      // leggono `kDefaultVisibility`.
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(_profileApp(prefs, db));
      await tester.pumpAndSettle();

      expect(find.text('PRIVATE ›'), findsNothing);
      expect(find.text('FOLLOWERS ›'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('profile-privacy-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.visibilityPrivate));
      await tester.pumpAndSettle();

      expect(prefs.defaultVisibility, 'private');
      expect(find.text('PRIVATE ›'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('Home spot row: picking a search result persists the uuid and updates the caption', (
      tester,
    ) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(
        _profileApp(
          prefs,
          db,
          extraOverrides: [
            spotRepositoryProvider.overrideWithValue(SpotRepository(_FakeSpotApi())),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('NO HOME SPOT'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('profile-homespot-row')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'stag');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lo Stagnone'));
      await tester.pumpAndSettle();

      expect(prefs.homeSpot, _kSpotUuid);
      // Due superfici, non una: la caption dell'header e il valore della
      // riga settings, entrambe risolte dal nome reale dello spot.
      expect(find.text('WING · INTERMEDIATE · LO STAGNONE'), findsOneWidget);
      expect(find.text('LO STAGNONE ›'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets(
      'home spot impostato ma non risolvibile: "—" con nota, mai "non impostato"',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({
          'pref_home_spot': _kSpotUuid,
        });
        // Nessun override di `spotRepositoryProvider`: offline. L'id c'è ed è
        // valido, il nome no — due fatti diversi da "nessuno spot impostato".
        await tester.pumpWidget(_profileApp(prefs, db));
        await tester.pumpAndSettle();

        expect(find.textContaining('NO HOME SPOT'), findsNothing);
        expect(find.text('NOT SET ›'), findsNothing);
        expect(find.text('WING · INTERMEDIATE · —'), findsOneWidget);
        // '— ›' compare anche sulla riga Watch app (nessun bridge nativo nel
        // test host, A103): scoping sulla riga Home spot per key.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('profile-homespot-row')),
            matching: find.text('— ›'),
          ),
          findsOneWidget,
        );
        // Due superfici, una nota ciascuna: caption dell'header e sottotitolo
        // della riga settings.
        expect(
          find.text(_en.profileHomeSpotError),
          findsNWidgets(2),
        );
        await _settle(tester);
      },
    );

    testWidgets(
      'home spot con errore di rete su fetchById: stesso stato "non risolvibile"',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({
          'pref_home_spot': _kSpotUuid,
        });
        final _FakeSpotApi api = _FakeSpotApi()..throwOnFetchById = true;
        await tester.pumpWidget(
          _profileApp(
            prefs,
            db,
            extraOverrides: [
              spotRepositoryProvider.overrideWithValue(SpotRepository(api)),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('NO HOME SPOT'), findsNothing);
        expect(find.text('WING · INTERMEDIATE · —'), findsOneWidget);
        // '— ›' compare anche sulla riga Watch app (nessun bridge nativo nel
        // test host, A103): scoping sulla riga Home spot per key.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('profile-homespot-row')),
            matching: find.text('— ›'),
          ),
          findsOneWidget,
        );
        expect(
          find.text(_en.profileHomeSpotError),
          findsNWidgets(2),
        );
        await _settle(tester);
      },
    );

    testWidgets(
      'spot picker: una ricerca fallita lo dice (non "Nessuno spot trovato.") e offre Riprova',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeSpotApi api = _FakeSpotApi()..throwOnSearch = true;
        await tester.pumpWidget(
          _profileApp(
            prefs,
            db,
            extraOverrides: [
              spotRepositoryProvider.overrideWithValue(SpotRepository(api)),
            ],
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('profile-homespot-row')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'stag');
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();

        expect(find.text(_en.spotSearchError), findsOneWidget);
        expect(find.text(_en.spotSearchNoResults), findsNothing);

        // Il retry rifà davvero la richiesta: con la rete tornata, i
        // risultati compaiono senza ridigitare la query.
        api.throwOnSearch = false;
        await tester.tap(find.byKey(const ValueKey('spot-picker-retry')));
        await tester.pumpAndSettle();
        expect(find.text(_en.spotSearchError), findsNothing);
        expect(find.text('Lo Stagnone'), findsOneWidget);
        await _settle(tester);
      },
    );

    testWidgets('the cog next to the avatar scrolls to Settings (it is a real button now)', (
      tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      // Superficie stretta e corta apposta (un iPhone reale, non gli 800x600
      // di default): l'intestazione SETTINGS deve partire *sotto* il
      // viewport, altrimenti "ci scorre" non è osservabile.
      tester.view.physicalSize = const Size(402, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(_profileApp(prefs, db));
      await tester.pumpAndSettle();

      // NON si asserisce `find.text('Gear / Quiver')`: quella riga è dentro
      // lo stesso `SingleChildScrollView` ed esiste comunque, fuori viewport
      // compresa — passerebbe anche con `onSettingsTap: () {}`.
      final Finder scrollable = find.byType(Scrollable);
      expect(scrollable, findsOneWidget);
      final Rect viewport = tester.getRect(scrollable);
      final ScrollableState scrollState = tester.state<ScrollableState>(
        scrollable,
      );
      final Finder settingsLabel = find.text(_en.profileSettingsCaption);
      expect(scrollState.position.pixels, 0);
      expect(
        tester.getRect(settingsLabel).top,
        greaterThan(viewport.bottom),
        reason: 'precondizione: SETTINGS parte fuori dal viewport',
      );

      final Finder cog = find.byKey(const ValueKey('profile-settings-icon'));
      expect(tester.getSemantics(cog).flagsCollection.isButton, isTrue);
      await tester.tap(cog);
      await tester.pumpAndSettle();

      expect(scrollState.position.pixels, greaterThan(0));
      final Rect labelRect = tester.getRect(settingsLabel);
      expect(labelRect.top, greaterThanOrEqualTo(viewport.top));
      expect(labelRect.bottom, lessThanOrEqualTo(viewport.bottom));
      await _settle(tester);
      handle.dispose();
    });

    testWidgets(
      'Measurement & tolerance row opens the canonical tolerance sheet',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        await tester.pumpWidget(_profileApp(prefs, db));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Measurement & tolerance'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining(
            'MEASUREMENT NOTE — always on screen, never hidden',
          ),
          findsOneWidget,
        );

        // Dismiss the sheet before tearing the tree down.
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();
        await _settle(tester);
      },
    );

    testWidgets('Gear/Quiver row navigates to the real Gear screen', (
      tester,
    ) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(_profileApp(prefs, db));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-gear-row')));
      await tester.pumpAndSettle();

      // GearScreen's own title (ui-spec §3 9.1) — proves the push landed on
      // the real screen, not a stub.
      expect(find.text('Quiver'), findsOneWidget);

      await _settle(tester);
    });

    testWidgets('subscription card navigates to the Paywall', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(_profileApp(prefs, db));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-subscription-card')));
      await tester.pumpAndSettle();

      expect(find.text(_en.paywallFreeTitle), findsOneWidget);

      await _settle(tester);
    });

    testWidgets(
      'account row (T8): guest state shows the exact OSPITE copy and opens '
      'the login sheet on tap',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        // No auth overrides — authUserProvider defaults to a null user
        // (guest), authRepositoryProvider stays null (backend not
        // configured), matching every other offline-only test in this
        // suite. The login sheet itself still renders (it just shows the
        // data-honesty offline copy instead of the Apple button — see
        // login_sheet_test.dart) so this only asserts the row's own copy +
        // that tapping it opens *something*.
        await tester.pumpWidget(_profileApp(prefs, db));
        await tester.pumpAndSettle();

        expect(find.text(_en.profileGuestCaption), findsOneWidget);
        expect(
          find.text(_en.profileSignInExplainer),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('profile-account-row')));
        await tester.pumpAndSettle();

        expect(
          find.text(lookupAppLocalizations(const Locale('en')).loginTitle),
          findsOneWidget,
        );

        // Dismiss the sheet before tearing the tree down.
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();
        await _settle(tester);
      },
    );

    testWidgets(
      'account row (T8): signed-in state shows the account email, not the '
      'OSPITE guest copy',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final User signedInUser = User(
          id: 'u1',
          appMetadata: const {},
          userMetadata: const {},
          aud: 'authenticated',
          email: 'rider@example.com',
          createdAt: '2026-08-04T00:00:00.000Z',
        );

        await tester.pumpWidget(
          _profileApp(
            prefs,
            db,
            extraOverrides: [
              authUserProvider.overrideWith(
                (ref) => Stream.value(signedInUser),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('rider@example.com'), findsOneWidget);
        expect(find.text(_en.profileGuestCaption), findsNothing);

        await _settle(tester);
      },
    );

    testWidgets('signed in: tapping the account row opens the account sheet and Esci signs out', (
      tester,
    ) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      final _FakeAuthClient auth = _FakeAuthClient(_fakeUser('user-1'));

      await tester.pumpWidget(
        _profileApp(
          prefs,
          db,
          extraOverrides: [
            authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(auth)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Riga account cliccabile anche da loggati (era `onTap: null`).
      await tester.tap(find.byKey(const ValueKey('profile-account-row')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('profile-signout-row')), findsOneWidget);
      expect(find.text(_en.profileSignOutExplainer), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('profile-signout-row')));
      await tester.pumpAndSettle();
      expect(auth.signOutCalls, 1);
      // La sheet si chiude dopo il logout.
      expect(find.byKey(const ValueKey('profile-signout-row')), findsNothing);

      await _settle(tester);
    });

    testWidgets('footer no longer promises an account deletion that does not exist', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(_profileApp(prefs, db));
      await tester.pumpAndSettle();

      expect(find.textContaining('Delete your account'), findsNothing);
      expect(find.textContaining('iCloud'), findsNothing);

      await _settle(tester);
    });

    List<Override> realProfileOverrides(String userId, _FakeProfileApi api) => [
      authRepositoryProvider.overrideWithValue(
        AuthRepository.withAuthClient(_FakeAuthClient(_fakeUser(userId))),
      ),
      profileRepositoryProvider.overrideWithValue(ProfileRepository(api)),
    ];

    testWidgets(
      'N301: durante il caricamento mostra "—", mai "Scegli uno username", e '
      'la riga non apre il foglio',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeProfileApi api = _FakeProfileApi()
          ..profiles['u1'] = {'id': 'u1', 'username': 'riderone', 'display_name': 'Rider One'}
          ..gate = Completer<void>();
        addTearDown(() {
          if (!api.gate!.isCompleted) api.gate!.complete();
        });

        await tester.pumpWidget(
          _profileApp(prefs, db, extraOverrides: realProfileOverrides('u1', api)),
        );
        await tester.pump();

        expect(find.text(_en.profilePickUsername), findsNothing);
        // I contatori sono due Text distinti (N53: ognuno apre la sua lista).
        expect(find.text(_en.profileFollowersCount('—')), findsOneWidget);
        expect(find.text(_en.profileFollowingCount('—')), findsOneWidget);
        expect(find.text(_en.profileFollowersCount('0')), findsNothing);

        // Nessun foglio: non c'è ancora niente da modificare.
        await tester.tap(find.byKey(const ValueKey('profile-identity-row')));
        await tester.pumpAndSettle();
        expect(find.text(_en.profileEditTitle), findsNothing);

        api.gate!.complete();
        await tester.pumpAndSettle();
        expect(find.text('@riderone'), findsOneWidget);
        expect(find.text(_en.profileFollowersCount('0')), findsOneWidget);
        expect(find.text('0 following'), findsOneWidget);

        await _settle(tester);
      },
    );

    testWidgets(
      'A71: dopo un upload riuscito l\'avatar cambia anche dentro il foglio, '
      'senza chiuderlo',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeProfileApi api = _FakeProfileApi()..profiles['u1'] = {'id': 'u1'};

        await tester.pumpWidget(
          _profileApp(prefs, db, extraOverrides: realProfileOverrides('u1', api)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('profile-identity-row')));
        await tester.pumpAndSettle();
        expect(find.text(_en.profileEditTitle), findsOneWidget);
        expect(find.byType(Image), findsNothing);

        // Esito di un upload riuscito: `uploadAvatarAction` scrive la riga e
        // invalida `myProfileProvider`.
        api.profiles['u1']!['avatar_url'] = 'https://storage.test/avatars/u1/avatar.jpg?v=1';
        final ProviderContainer container = ProviderScope.containerOf(
          tester.element(find.byType(ProfileScreen)),
        );
        container.invalidate(myProfileProvider);
        await tester.pumpAndSettle();

        // Riga sottostante + foglio aperto: due avatar, entrambi aggiornati.
        final List<Image> avatars = tester.widgetList<Image>(find.byType(Image)).toList();
        expect(avatars, hasLength(2));
        for (final Image avatar in avatars) {
          // `KiteAvatar` incarta la `NetworkImage` in una `ResizeImage`.
          final ResizeImage resized = avatar.image as ResizeImage;
          expect((resized.imageProvider as NetworkImage).url, endsWith('avatar.jpg?v=1'));
        }

        await _settle(tester);
      },
    );

    testWidgets(
      'N252: con un avatar caricato lo sheet offre "Rimuovi foto" e la rimozione azzera avatar_url',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeProfileApi api = _FakeProfileApi()
          ..profiles['u1'] = {
            'id': 'u1',
            'username': 'riderone',
            'avatar_url': 'https://storage.test/avatars/u1/avatar.jpg?v=1',
          };

        await tester.pumpWidget(
          _profileApp(prefs, db, extraOverrides: realProfileOverrides('u1', api)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('profile-identity-row')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('profile-remove-avatar')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('profile-remove-avatar')));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(api.removedAvatars, ['u1']);
        expect(api.profiles['u1']!['avatar_url'], isNull);

        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();
        await _settle(tester);
      },
    );

    testWidgets(
      'N252: senza avatar il bottone "Rimuovi foto" non compare',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeProfileApi api = _FakeProfileApi()
          ..profiles['u1'] = {'id': 'u1', 'username': 'riderone'};

        await tester.pumpWidget(
          _profileApp(prefs, db, extraOverrides: realProfileOverrides('u1', api)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('profile-identity-row')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('profile-remove-avatar')), findsNothing);

        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();
        await _settle(tester);
      },
    );

    testWidgets(
      'N285: i due campi del foglio sono annunciati come "Nome" e "Username"',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeProfileApi api = _FakeProfileApi()..profiles['u1'] = {'id': 'u1'};
        final SemanticsHandle handle = tester.ensureSemantics();

        await tester.pumpWidget(
          _profileApp(prefs, db, extraOverrides: realProfileOverrides('u1', api)),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('profile-identity-row')));
        await tester.pumpAndSettle();

        final SemanticsNode nome = tester.getSemantics(find.byType(TextField).at(0));
        expect(nome.label, _en.profileNameLabel);
        expect(nome.getSemanticsData().flagsCollection.isTextField, isTrue);

        final SemanticsNode username = tester.getSemantics(find.byType(TextField).at(1));
        expect(username.label, _en.profileUsernameLabel);

        handle.dispose();
        await _settle(tester);
      },
    );

    testWidgets(
      'identity section: una fetch fallita mostra "Profilo non disponibile" + RIPROVA, mai 0 follower (N310)',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FailingProfileApi api = _FailingProfileApi();

        await tester.pumpWidget(
          _profileApp(prefs, db, extraOverrides: realProfileOverrides('u1', api)),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('profile-identity-error')), findsOneWidget);
        expect(find.text(_en.profileUnavailable), findsOneWidget);
        expect(find.text(_en.commonRetryCaption), findsOneWidget);
        // Data honesty: mai contatori inventati né "Scegli uno username" su errore.
        expect(find.textContaining(_en.profileFollowersCount('0')), findsNothing);
        expect(find.text(_en.profilePickUsername), findsNothing);
        // N301: al posto della riga c'è il blocco d'errore, quindi non c'è
        // modo di aprire il foglio "Modifica" su campi mai caricati.
        expect(find.byKey(const ValueKey('profile-identity-row')), findsNothing);

        // Il retry rifà davvero entrambe le fetch.
        api.failing = false;
        await tester.tap(find.byKey(const ValueKey('profile-identity-retry')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('profile-identity-error')), findsNothing);
        expect(find.text('@riderone'), findsOneWidget);

        await _settle(tester);
      },
    );

    testWidgets(
      'toggleFollowAction invalida anche i contatori del follower (A37)',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeProfileApi api = _FakeProfileApi()
          ..profiles['u1'] = {'id': 'u1', 'username': 'riderone'}
          ..profiles['other'] = {'id': 'other', 'username': 'sofia'};

        late WidgetRef capturedRef;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              preferencesProvider.overrideWithValue(prefs),
              kiteDbProvider.overrideWithValue(db),
              ...realProfileOverrides('u1', api),
            ],
            child: MaterialApp(
              theme: kiteDarkTheme,
              home: Consumer(
                builder: (BuildContext context, WidgetRef ref, Widget? child) {
                  capturedRef = ref;
                  final ProfileCounts? counts = ref.watch(profileCountsProvider('u1')).valueOrNull;
                  return Scaffold(
                    body: Text(counts == null ? '—' : 'following:${counts.following}'),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('following:0'), findsOneWidget);

        await toggleFollowAction(capturedRef, 'other', currentlyFollowing: false);
        await tester.pumpAndSettle();

        expect(find.text('following:1'), findsOneWidget);
      },
    );

    testWidgets(
      'identity section (T12): signed in + online shows real follower/following '
      'counts and a "choose username" prompt when none is claimed yet',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeProfileApi api = _FakeProfileApi()..profiles['u1'] = {'id': 'u1'};

        await tester.pumpWidget(
          _profileApp(prefs, db, extraOverrides: realProfileOverrides('u1', api)),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('profile-identity-row')), findsOneWidget);
        expect(find.text(_en.profilePickUsername), findsOneWidget);
        // N53: i due contatori sono ora tappabili separatamente (ognuno
        // apre la sua lista), quindi sono due Text distinti.
        expect(find.byKey(const ValueKey('profile-followers-count')), findsOneWidget);
        expect(find.text(_en.profileFollowersCount('0')), findsOneWidget);
        expect(find.byKey(const ValueKey('profile-following-count')), findsOneWidget);
        expect(find.text('0 following'), findsOneWidget);
        // Fix round 1 — ui-spec §1.3/§4: il tap target dei due contatori
        // deve essere >= 48, non l'altezza del testo a 9.5pt.
        for (final String key in ['profile-followers-count', 'profile-following-count']) {
          final Size size = tester.getSize(find.byKey(ValueKey(key)));
          expect(size.height, greaterThanOrEqualTo(48), reason: key);
          expect(size.width, greaterThanOrEqualTo(48), reason: key);
        }

        await _settle(tester);
      },
    );

    testWidgets(
      'identity section (T12): tapping the row opens the edit sheet, claiming a '
      'free username saves and closes it',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeProfileApi api = _FakeProfileApi()..profiles['u1'] = {'id': 'u1'};

        await tester.pumpWidget(
          _profileApp(prefs, db, extraOverrides: realProfileOverrides('u1', api)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('profile-identity-row')));
        await tester.pumpAndSettle();

        expect(find.text(_en.profileEditTitle), findsOneWidget);

        // 2nd TextField in the sheet is Username (1st is Nome).
        await tester.enterText(find.byType(TextField).at(1), 'riderone');
        await tester.tap(find.text(_en.profileSave.toUpperCase()));
        await tester.pumpAndSettle();

        expect(find.text(_en.profileEditTitle), findsNothing); // sheet closed
        expect(api.profiles['u1']!['username'], 'riderone');

        await _settle(tester);
      },
    );

    testWidgets(
      'identity section (T12): claiming a taken username shows the exact required '
      'copy inline and keeps the sheet open',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeProfileApi api = _FakeProfileApi()
          ..profiles['u1'] = {'id': 'u1'}
          ..takenUsernames.add('taken');

        await tester.pumpWidget(
          _profileApp(prefs, db, extraOverrides: realProfileOverrides('u1', api)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('profile-identity-row')));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).at(1), 'taken');
        await tester.tap(find.text(_en.profileSave.toUpperCase()));
        await tester.pumpAndSettle();

        // L'harness monta `en`: la copy esce dall'ARB, non da `data/`.
        expect(
          find.text(
            lookupAppLocalizations(
              const Locale('en'),
            ).profileError(ProfileErrorCode.usernameTaken),
          ),
          findsOneWidget,
        );
        expect(find.text(_en.profileEditTitle), findsOneWidget); // sheet still open

        // Dismiss before teardown.
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();
        await _settle(tester);
      },
    );

    testWidgets(
      'fix round 1, Important 3: a generic (network) failure on Salva shows a sobrio '
      'inline error too, not just ProfileValidationException',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeProfileApi api = _FakeProfileApi()
          ..profiles['u1'] = {'id': 'u1'}
          ..throwGenericOnUpdate = true;

        await tester.pumpWidget(
          _profileApp(prefs, db, extraOverrides: realProfileOverrides('u1', api)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('profile-identity-row')));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, 'Marco');
        await tester.tap(find.text(_en.profileSave.toUpperCase()));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text(_en.errorSaveFailed), findsOneWidget);
        expect(find.text(_en.profileEditTitle), findsOneWidget); // sheet still open

        // Dismiss before teardown.
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();
        await _settle(tester);
      },
    );

    testWidgets(
      'identity section (T12): hidden when profileRepositoryProvider is null '
      '(offline) even while signed in',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});

        await tester.pumpWidget(
          _profileApp(
            prefs,
            db,
            extraOverrides: [
              authUserProvider.overrideWith((ref) => Stream.value(_fakeUser('u1'))),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('profile-identity-row')), findsNothing);

        await _settle(tester);
      },
    );

    group('language row (E7.1)', () {
      testWidgets('null preference reads SYSTEM, not ITALIANO', (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
        await tester.pumpWidget(_profileApp(prefs, db));
        await tester.pumpAndSettle();

        expect(find.textContaining(l10n.languageSystemCaption), findsOneWidget);
        expect(find.textContaining('ITALIANO'), findsNothing);
        await _settle(tester);
      });

      testWidgets('picking Italiano persists pref_locale=it and rebuilds the app in Italian',
          (tester) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final AppLocalizations en = lookupAppLocalizations(const Locale('en'));
        final AppLocalizations it = lookupAppLocalizations(const Locale('it'));
        await tester.pumpWidget(_profileApp(prefs, db));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('profile-language-row')));
        await tester.pumpAndSettle();
        // Il titolo del foglio è già maiuscolo nell'ARB (chiave caption), e
        // non si confonde con la riga "Language" sotto, che resta natural case.
        expect(find.text(en.languageSheetTitle), findsOneWidget);
        expect(en.languageSheetTitle, en.languageSheetTitle.toUpperCase());
        // La scelta corrente è annunciata come tale, non solo disegnata
        // (stesso contratto degli altri picker delle impostazioni).
        expect(
          tester.getSemantics(
            find.byKey(const ValueKey('language-option-system')),
          ),
          isSemantics(isSelected: true, isButton: true),
        );
        expect(
          tester.getSemantics(find.byKey(const ValueKey('language-option-it'))),
          isSemantics(isSelected: false, isButton: true),
        );
        handle.dispose();

        await tester.tap(find.byKey(const ValueKey('language-option-it')));
        await tester.pumpAndSettle();

        expect(prefs.locale, 'it');
        // The whole MaterialApp re-resolved its locale: the row label is now Italian.
        expect(find.text(it.profileSettingsLanguage), findsOneWidget);
        expect(find.textContaining(it.languageItalianCaption), findsOneWidget);
        await _settle(tester);
      });

      testWidgets('picking Sistema clears the override', (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({'pref_locale': 'en'});
        await tester.pumpWidget(_profileApp(prefs, db));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('profile-language-row')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('language-option-system')));
        await tester.pumpAndSettle();

        expect(prefs.locale, isNull);
        await _settle(tester);
      });
    });

    testWidgets('su Android non c\'è la riga Watch app e l\'account non è "Apple" (N214)',
        (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(_profileApp(prefs, db, extraOverrides: [
        hostPlatformProvider.overrideWithValue(KiteHostPlatform.android),
      ]));
      await tester.pumpAndSettle();

      expect(find.text('Watch app'), findsNothing,
          reason: 'una riga che può solo dire "—" è rumore dove il Watch '
              'non c\'entra');
      expect(find.textContaining('Apple'), findsNothing);
      await _settle(tester);
    });

    testWidgets(
        'account collegato senza email: l\'etichetta non nomina più un provider (N214)',
        (tester) async {
      // A differenza del test sopra (utente sloggato: `authUserProvider`
      // resta `null` e la riga mostra `profileGuestCaption`, "GUEST" — mai
      // il ramo `user!.email ?? l10n.profileAccountLinked`), qui l'utente è
      // firmato ma senza email (`_fakeUser` non ne imposta una, come i
      // signed-in seam usati altrove in questo file), esattamente la
      // condizione che raggiunge `l10n.profileAccountLinked` in
      // `_AccountRow` (profile_screen.dart). Da E12.4 il provider può essere
      // Google: l'etichetta non deve nominare Apple né qui né su iOS.
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(_profileApp(prefs, db, extraOverrides: [
        authUserProvider.overrideWith((ref) => Stream<User?>.value(_fakeUser('u1'))),
      ]));
      await tester.pumpAndSettle();

      expect(find.text(_en.profileAccountLinked), findsOneWidget,
          reason: 'senza questa asserzione il ramo che il fix ARB tocca '
              'non verrebbe mai eseguito');
      expect(find.textContaining('Apple'), findsNothing);
      await _settle(tester);
    });
  });

  group('Elimina account (N140/N237)', () {
    late KiteDb db;
    final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));

    setUp(() {
      db = KiteDb(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets('la sheet account offre la cancellazione e la conferma digitata la abilita', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      final _FakeDeleteAccountApi api = _FakeDeleteAccountApi();
      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: [
          ..._signedInWithAppleSeam(_fakeUser('u1')),
          deleteAccountApiProvider.overrideWithValue(api),
        ]),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-account-row')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('profile-delete-account-row')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('profile-delete-account-row')));
      await tester.pumpAndSettle();

      // Nessun tap distratto: finché la parola non è esatta il bottone è
      // disabilitato (App Store 5.1.1(v) chiede una conferma esplicita).
      final Finder confirm = find.byKey(const ValueKey('delete-account-confirm-button'));
      expect(tester.widget<KitePrimaryButton>(confirm).onPressed, isNull);

      await tester.enterText(find.byKey(const ValueKey('delete-account-confirm-field')), 'elimin');
      await tester.pump();
      expect(tester.widget<KitePrimaryButton>(confirm).onPressed, isNull);
      expect(api.calls, 0);

      await tester.enterText(find.byKey(const ValueKey('delete-account-confirm-field')), l10n.accountDeleteConfirmWord);
      await tester.pump();
      expect(tester.widget<KitePrimaryButton>(confirm).onPressed, isNotNull);

      await _settle(tester);
    });

    testWidgets('conferma: chiama la function col codice Apple fresco, ripulisce lo stato locale e resta onesta sull esito', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await prefs.setOnboardingOwnerUid('u1');
      await _insertSession(
        db,
        id: 'published-1',
        sport: Sport.wing,
        startedAt: DateTime.now().subtract(const Duration(days: 2)),
        durationS: 3600,
        maxSpeedMs: 10,
      );
      await (db.update(db.sessions)..where((t) => t.id.equals('published-1'))).write(
        SessionsCompanion(
          syncStatus: const Value('synced'),
          publishedAt: Value(DateTime.now()),
          publishedByUserId: const Value('u1'),
        ),
      );
      await OutboxDao(db).enqueue(kind: 'publish_session', refId: 'published-1', now: DateTime.now(), userId: 'u1');

      final _FakeDeleteAccountApi api = _FakeDeleteAccountApi(
        result: const AccountDeletionResult(appleRevoked: false, storageRemoved: {'tracks': 1, 'avatars': 0}),
      );
      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: [
          ..._signedInWithAppleSeam(_fakeUser('u1')),
          deleteAccountApiProvider.overrideWithValue(api),
        ]),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-account-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-delete-account-row')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('delete-account-confirm-field')), l10n.accountDeleteConfirmWord);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('delete-account-confirm-button')));
      await tester.pumpAndSettle();

      expect(api.calls, 1);
      expect(api.lastAppleAuthorizationCode, 'fresh-code');

      // Le sessioni NON spariscono dal telefono: sparisce solo lo stato
      // remoto, che non ha più un account a cui riferirsi.
      final SessionRow row = (await db.sessionDao.sessionById('published-1'))!;
      expect(row.syncStatus, 'local');
      expect(row.publishedAt, isNull);
      expect(row.publishedByUserId, isNull);
      expect(await OutboxDao(db).dueEntries(DateTime.now().add(const Duration(days: 1))), isEmpty);
      expect(prefs.onboardingOwnerUid, isNull);

      // Revoca Apple fallita lato server → lo diciamo, non lo nascondiamo.
      expect(find.text(l10n.accountDeleteDone), findsOneWidget);
      expect(find.text(l10n.accountDeleteAppleNotRevoked), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('delete-account-close-button')));
      await tester.pumpAndSettle();
      expect(find.byType(DeleteAccountSheet), findsNothing);

      await _settle(tester);
    });

    testWidgets('errore del server: messaggio esplicito e nessuna pulizia locale', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await prefs.setOnboardingOwnerUid('u1');
      final _FakeDeleteAccountApi api = _FakeDeleteAccountApi(
        error: const AccountDeletionException(AccountDeletionFailure.server, status: 500),
      );
      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: [
          ..._signedInWithAppleSeam(_fakeUser('u1')),
          deleteAccountApiProvider.overrideWithValue(api),
        ]),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-account-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-delete-account-row')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('delete-account-confirm-field')), l10n.accountDeleteConfirmWord);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('delete-account-confirm-button')));
      await tester.pumpAndSettle();

      expect(find.text(l10n.accountDeleteErrorRetry), findsOneWidget);
      expect(find.text(l10n.accountDeleteDone), findsNothing);
      // L'account esiste ancora: guai a ripulire il telefono.
      expect(prefs.onboardingOwnerUid, 'u1');

      await _settle(tester);
    });

    testWidgets('offline: la cancellazione non parte e lo dice', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      // Nessun override di deleteAccountApiProvider: senza backend è `null`
      // (stesso contratto offline-first di ogni superficie remota).
      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: _signedInWithAppleSeam(_fakeUser('u1'))),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-account-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-delete-account-row')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('delete-account-confirm-field')), l10n.accountDeleteConfirmWord);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('delete-account-confirm-button')));
      await tester.pumpAndSettle();

      expect(find.text(l10n.accountDeleteErrorOffline), findsOneWidget);

      await _settle(tester);
    });

    testWidgets('richiesta in volo: la sheet non si chiude né col barrier né con lo swipe, e l esito arriva a schermo', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await prefs.setOnboardingOwnerUid('u1');
      // La function resta appesa finché il test non la sblocca: è la
      // finestra in cui l'utente potrebbe far sparire la sheet.
      final Completer<void> inFlight = Completer<void>();
      final _FakeDeleteAccountApi api = _FakeDeleteAccountApi(
        result: const AccountDeletionResult(appleRevoked: false, storageRemoved: {'tracks': 1, 'avatars': 0}),
        pending: inFlight.future,
      );
      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: [
          ..._signedInWithAppleSeam(_fakeUser('u1')),
          deleteAccountApiProvider.overrideWithValue(api),
        ]),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-account-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-delete-account-row')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('delete-account-confirm-field')), l10n.accountDeleteConfirmWord);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('delete-account-confirm-button')));
      await tester.pump();

      // In volo: etichetta di attesa, campo e uscite disabilitati.
      final Finder confirm = find.byKey(const ValueKey('delete-account-confirm-button'));
      expect(tester.widget<KitePrimaryButton>(confirm).label, l10n.accountDeleteBusy);
      expect(tester.widget<KitePrimaryButton>(confirm).onPressed, isNull);
      expect(
        tester.widget<KiteOutlineButton>(find.byKey(const ValueKey('delete-account-cancel-button'))).onPressed,
        isNull,
      );
      expect(tester.widget<TextField>(find.byKey(const ValueKey('delete-account-confirm-field'))).enabled, isFalse);
      expect(api.calls, 1);

      // Tap sul barrier sopra la sheet: non chiude nulla.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.byType(DeleteAccountSheet), findsOneWidget);

      // Swipe verso il basso: nemmeno.
      await tester.drag(find.byType(DeleteAccountSheet), const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(find.byType(DeleteAccountSheet), findsOneWidget);

      // Il server risponde: la sheet è ancora lì per dirlo, compresa la
      // revoca Apple fallita (l'istruzione che l'utente deve leggere).
      inFlight.complete();
      await tester.pumpAndSettle();
      expect(find.text(l10n.accountDeleteDone), findsOneWidget);
      expect(find.text(l10n.accountDeleteAppleNotRevoked), findsOneWidget);
      expect(prefs.onboardingOwnerUid, isNull);

      await _settle(tester);
    });

    testWidgets('prima della conferma si può uscire: Annulla chiude la sheet senza cancellare nulla', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await prefs.setOnboardingOwnerUid('u1');
      final _FakeDeleteAccountApi api = _FakeDeleteAccountApi();
      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: [
          ..._signedInWithAppleSeam(_fakeUser('u1')),
          deleteAccountApiProvider.overrideWithValue(api),
        ]),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-account-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('profile-delete-account-row')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('delete-account-confirm-field')), l10n.accountDeleteConfirmWord);
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('delete-account-cancel-button')));
      await tester.pumpAndSettle();

      expect(find.byType(DeleteAccountSheet), findsNothing);
      expect(api.calls, 0);
      expect(prefs.onboardingOwnerUid, 'u1');

      await _settle(tester);
    });

    testWidgets('widget smontato a metà: la pulizia locale avviene lo stesso, senza StateError', (tester) async {
      // Cintura oltre alle bretelle della sheet non chiudibile: se per
      // qualsiasi via il chiamante sparisce mentre la function è in volo,
      // `deleteAccountAction` non deve toccare `ref` per la pulizia (dopo il
      // dispose lancerebbe `StateError`, lasciando il telefono collegato a
      // un account che sul server non esiste più).
      final KitePreferences prefs = await _prefsWith({});
      await prefs.setOnboardingOwnerUid('u1');
      await _insertSession(
        db,
        id: 'published-1',
        sport: Sport.wing,
        startedAt: DateTime.now().subtract(const Duration(days: 2)),
        durationS: 3600,
        maxSpeedMs: 10,
      );
      await (db.update(db.sessions)..where((t) => t.id.equals('published-1'))).write(
        SessionsCompanion(
          syncStatus: const Value('synced'),
          publishedAt: Value(DateTime.now()),
          publishedByUserId: const Value('u1'),
        ),
      );
      await OutboxDao(db).enqueue(kind: 'publish_session', refId: 'published-1', now: DateTime.now(), userId: 'u1');

      final Completer<void> inFlight = Completer<void>();
      final _FakeDeleteAccountApi api = _FakeDeleteAccountApi(pending: inFlight.future);
      Future<AccountDeletionResult>? call;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            preferencesProvider.overrideWithValue(prefs),
            kiteDbProvider.overrideWithValue(db),
            ..._signedInWithAppleSeam(_fakeUser('u1')),
            deleteAccountApiProvider.overrideWithValue(api),
          ],
          child: _DeleteAccountRunner((Future<AccountDeletionResult> future) => call = future),
        ),
      );
      await tester.pump();
      expect(api.calls, 1);

      // Il chiamante sparisce mentre la richiesta è ancora in volo.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      inFlight.complete();
      final AccountDeletionResult result = await call!;
      expect(result.appleRevoked, isTrue);

      final SessionRow row = (await db.sessionDao.sessionById('published-1'))!;
      expect(row.syncStatus, 'local');
      expect(row.publishedAt, isNull);
      expect(row.publishedByUserId, isNull);
      expect(await OutboxDao(db).dueEntries(DateTime.now().add(const Duration(days: 1))), isEmpty);
      expect(prefs.onboardingOwnerUid, isNull);

      await _settle(tester);
    });
  });

  group('Privacy, termini e supporto (A76/N63)', () {
    late KiteDb db;
    final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));

    setUp(() {
      db = KiteDb(NativeDatabase.memory());
      PackageInfo.setMockInitialValues(
        appName: 'Kite',
        packageName: 'com.enzocorsiero.kite',
        version: '1.0.0',
        buildNumber: '3',
        buildSignature: '',
      );
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets('la riga Privacy & termini apre i due documenti pubblicati', (tester) async {
      _useTallSurface(tester);
      final List<Uri> opened = <Uri>[];
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: [
          urlOpenerProvider.overrideWithValue((Uri url) async {
            opened.add(url);
            return true;
          }),
        ]),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-legal-row')));
      await tester.pumpAndSettle();

      expect(find.textContaining(LegalUrls.lastUpdated), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('legal-link-privacy')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('legal-link-terms')));
      await tester.pumpAndSettle();

      expect(opened, [LegalUrls.privacy, LegalUrls.terms]);

      await _settle(tester);
    });

    testWidgets('link che non si apre: lo diciamo con l URL, mai un tap muto', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: [
          urlOpenerProvider.overrideWithValue((Uri url) async => false),
        ]),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-legal-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('legal-link-privacy')));
      await tester.pumpAndSettle();

      expect(find.text(l10n.legalOpenFailed(LegalUrls.privacy.toString())), findsOneWidget);

      await _settle(tester);
    });

    testWidgets('la riga supporto dichiara i tempi di risposta e mostra la diagnostica che invia', (tester) async {
      _useTallSurface(tester);
      final List<Uri> opened = <Uri>[];
      final KitePreferences prefs = await _prefsWith({});
      await OutboxDao(db).enqueue(kind: 'publish_session', refId: 's1', now: DateTime.now(), userId: null);

      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: [
          urlOpenerProvider.overrideWithValue((Uri url) async {
            opened.add(url);
            return true;
          }),
        ]),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('profile-support-row')));
      await tester.pumpAndSettle();

      expect(find.text(l10n.supportReplyPolicy(LegalUrls.supportEmail)), findsOneWidget);
      // Data honesty: la diagnostica mostrata è quella davvero allegata —
      // versione reale (package_info) e coda reale (1 entry). Il prefisso
      // 'Kite v...' distingue il blocco diagnostico dal footer del Profilo
      // (sotto la sheet, ancora montato) che mostra la stessa versione in
      // un'altra frase.
      expect(find.textContaining('Kite v1.0.0 (3)'), findsOneWidget);
      expect(find.textContaining('queued sessions: 1'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('support-email-button')));
      await tester.pumpAndSettle();

      expect(opened.single.scheme, 'mailto');
      expect(opened.single.path, LegalUrls.supportEmail);
      expect(opened.single.queryParameters['body'], contains('v1.0.0 (3)'));

      await tester.tap(find.byKey(const ValueKey('support-faq-link')));
      await tester.pumpAndSettle();
      expect(opened.last, LegalUrls.support);

      await _settle(tester);
    });
  });
}

/// Chiama [deleteAccountAction] appena montato e consegna il future al test,
/// che può smontarlo mentre la richiesta è ancora in volo.
class _DeleteAccountRunner extends ConsumerStatefulWidget {
  const _DeleteAccountRunner(this.onStarted);

  final void Function(Future<AccountDeletionResult>) onStarted;

  @override
  ConsumerState<_DeleteAccountRunner> createState() => _DeleteAccountRunnerState();
}

class _DeleteAccountRunnerState extends ConsumerState<_DeleteAccountRunner> {
  @override
  void initState() {
    super.initState();
    widget.onStarted(deleteAccountAction(ref));
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Fallisce finché [failing] è `true` — per lo stato d'errore onesto della
/// identity row (N310).
class _FailingProfileApi extends _FakeProfileApi {
  bool failing = true;

  @override
  Future<Map<String, dynamic>?> fetchProfile(String userId) async {
    if (failing) throw Exception('rete non disponibile');
    return {'id': userId, 'username': 'riderone'};
  }

  /// Il proprio profilo passa dalla RPC (E8.6): senza questo override la
  /// fetch fallita non arriverebbe più a `myProfileProvider`.
  @override
  Future<Map<String, dynamic>?> fetchMyProfile() async {
    if (failing) throw Exception('rete non disponibile');
    return {'id': 'u1', 'username': 'riderone'};
  }

  @override
  Future<ProfileCounts> fetchFollowCounts(String userId) async {
    if (failing) throw Exception('rete non disponibile');
    return const ProfileCounts(followers: 0, following: 0);
  }
}
