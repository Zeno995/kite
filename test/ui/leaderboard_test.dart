import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/data/community/leaderboard_providers.dart';
import 'package:kite/data/community/spot_repository.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/ui/foundation/widgets/kite_avatar.dart';
import 'package:kite/ui/foundation/widgets/kite_chips.dart';
import 'package:kite/ui/foundation/widgets/mini_profile_sheet.dart';
import 'package:kite/ui/screens/leaderboard/leaderboard_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'harness/phone.dart';

import '../support/pump_localized.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

/// Fake [LeaderboardApi] — no network, same technique
/// `test/data/leaderboard_providers_test.dart`'s own fake uses.
class _FakeLeaderboardApi implements LeaderboardApi {
  final List<Map<String, dynamic>> rows = [];
  Map<String, dynamic>? myRankRow;
  final List<String> callLog = [];

  /// A68 — fa fallire `get_leaderboard` come farebbe la RPC reale su
  /// matview non aggiornata / timeout / permessi.
  bool throwOnFetch = false;

  @override
  Future<List<Map<String, dynamic>>> fetchLeaderboard({
    required String period,
    required String sport,
    required String metric,
    String? spotId,
    int limit = 50,
  }) async {
    callLog.add('fetchLeaderboard:$period:$sport:$metric:${spotId ?? '-'}');
    if (throwOnFetch) throw Exception('rpc get_leaderboard failed');
    final List<Map<String, dynamic>> sorted = List.of(rows)
      ..sort((a, b) => (a['rank'] as int).compareTo(b['rank'] as int));
    return sorted;
  }

  @override
  Future<Map<String, dynamic>?> fetchMyRank({
    required String period,
    required String sport,
    required String metric,
    String? spotId,
  }) async {
    callLog.add('fetchMyRank:$period:$sport:$metric:${spotId ?? '-'}');
    return myRankRow;
  }
}

/// Fake [SpotApi] resolving [_kHomeSpotUuid] to a real name — needed so the
/// row's initial label ("Lo Stagnone") never collides with the sheet's own
/// "Tutti gli spot" option: with `spotRepositoryProvider` left un-overridden
/// (`null`, same offline-first default `leaderboardRepositoryProvider`
/// documents), the row would *also* fall back to "Tutti gli spot" while the
/// home spot is in scope, making `find.text(_en.leaderboardScopeAllSpots)` ambiguous.
class _FakeSpotApi implements SpotApi {
  @override
  Future<Map<String, dynamic>?> fetchById(String id) async =>
      id == _kHomeSpotUuid ? {'id': id, 'name': 'Lo Stagnone', 'lat': 37.87, 'lon': 12.45, 'country': 'IT'} : null;

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async => const [];

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    double deltaDeg = 0.25,
    int limit = 20,
  }) async => const [];
}

/// Fake [SpotApi] whose `fetchById` always fails — the "spot filter active but
/// its name is not (yet) resolvable" case (rete giù, riga non leggibile,
/// primo frame): la riga di scope non deve ripiegare su "Tutti gli spot".
class _FailingSpotApi implements SpotApi {
  @override
  Future<Map<String, dynamic>?> fetchById(String id) async =>
      throw Exception('spots select failed');

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async => const [];

  @override
  Future<List<Map<String, dynamic>>> nearby({
    required double lat,
    required double lon,
    double deltaDeg = 0.25,
    int limit = 20,
  }) async => const [];
}

const String _kHomeSpotUuid = '550e8400-e29b-41d4-a716-446655440000';

Map<String, dynamic> _row({
  required int rank,
  required String userId,
  required String displayName,
  required double value,
}) => {'rank': rank, 'user_id': userId, 'username': null, 'display_name': displayName, 'value': value};

/// Signed-in [AuthClient] fixture — same technique `test/ui/feed_test.dart`
/// uses.
class _FakeAuthClient implements AuthClient {
  _FakeAuthClient(this._user);

  final User _user;

  @override
  User? get currentUser => _user;

  @override
  Stream<AuthState> get onAuthStateChange => Stream.value(
    AuthState(AuthChangeEvent.signedIn, Session(accessToken: 'test-token', tokenType: 'bearer', user: _user)),
  );

  @override
  Future<AuthResponse> signInWithIdToken({required OAuthProvider provider, required String idToken, String? accessToken, String? nonce}) =>
      throw UnimplementedError('not exercised by these tests');

  @override
  Future<void> signOut() async {}
}

User _fakeUser(String id) =>
    User(id: id, appMetadata: const {}, userMetadata: const {}, aud: 'authenticated', createdAt: '2026-08-04T00:00:00.000Z');

Future<KitePreferences> _freshPrefs({String? sport}) async {
  SharedPreferences.setMockInitialValues(sport == null ? {} : {'pref_sport': sport});
  return KitePreferences(await SharedPreferences.getInstance());
}

Widget _wrap(KitePreferences prefs, {List<Override> overrides = const []}) {
  return ProviderScope(
    overrides: [preferencesProvider.overrideWithValue(prefs), ...overrides],
    child: localizedHome(home: const LeaderboardScreen()),
  );
}

void main() {
  group('LeaderboardScreen (ui-spec §3 6.1) — offline/empty', () {
    testWidgets('leaderboardRepositoryProvider null: shows the offline note, no crash', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_wrap(prefs));
      await tester.pumpAndSettle();

      expect(find.text(_en.leaderboardOffline), findsOneWidget);
    });
  });

  group('LeaderboardScreen (ui-spec §3 6.1) — real data', () {
    List<Override> repoOverride(_FakeLeaderboardApi api) => [
      leaderboardRepositoryProvider.overrideWithValue(LeaderboardRepository(api)),
    ];

    Widget wrapOnline(KitePreferences prefs, _FakeLeaderboardApi api, {List<Override> extra = const []}) {
      return ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(prefs), ...repoOverride(api), ...extra],
        child: localizedHome(home: const LeaderboardScreen()),
      );
    }

    testWidgets('N278: 375×667 a 1.6× — titolo Leaderboards senza overflow', (tester) async {
      usePhoneSurface(tester, logical: kSmallPhoneLogicalSize, dpr: 2.0);
      useTextScale(tester, 1.6);
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.add(_row(rank: 1, userId: 'u1', displayName: 'Andrea Bianco', value: 14.80));
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('renders the ranked list in ascending rank order (top 3 amber, rest below)', (tester) async {
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.addAll([
          _row(rank: 2, userId: 'u2', displayName: 'Sofia Marino', value: 13.20),
          _row(rank: 1, userId: 'u1', displayName: 'Andrea Bianco', value: 14.80),
          _row(rank: 3, userId: 'u3', displayName: 'Kim Larsen', value: 12.95),
        ]);
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      expect(find.text('Andrea Bianco'), findsOneWidget);
      expect(find.text('14.80'), findsOneWidget);
      expect(find.text('Sofia Marino'), findsOneWidget);
      expect(find.text('13.20'), findsOneWidget);
      expect(find.text('Kim Larsen'), findsOneWidget);
      expect(find.text('12.95'), findsOneWidget);

      // Top-3 rows render in ascending order top-to-bottom.
      final double andreaY = tester.getTopLeft(find.text('Andrea Bianco')).dy;
      final double sofiaY = tester.getTopLeft(find.text('Sofia Marino')).dy;
      final double kimY = tester.getTopLeft(find.text('Kim Larsen')).dy;
      expect(andreaY, lessThan(sofiaY));
      expect(sofiaY, lessThan(kimY));
    });

    testWidgets('a genuine rank gap renders the "· · ·" divider; contiguous ranks never do', (tester) async {
      final _FakeLeaderboardApi contiguous = _FakeLeaderboardApi()
        ..rows.addAll([
          _row(rank: 1, userId: 'u1', displayName: 'A', value: 10),
          _row(rank: 2, userId: 'u2', displayName: 'B', value: 9),
          _row(rank: 3, userId: 'u3', displayName: 'C', value: 8),
          _row(rank: 4, userId: 'u4', displayName: 'D', value: 7),
        ]);
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(wrapOnline(prefs, contiguous));
      await tester.pumpAndSettle();
      expect(find.text('· · ·'), findsNothing);

      final _FakeLeaderboardApi gapped = _FakeLeaderboardApi()
        ..rows.addAll([
          _row(rank: 1, userId: 'u1', displayName: 'A', value: 10),
          _row(rank: 2, userId: 'u2', displayName: 'B', value: 9),
          _row(rank: 3, userId: 'u3', displayName: 'C', value: 8),
          _row(rank: 12, userId: 'u12', displayName: 'Giulia Rossi', value: 3),
        ]);
      await tester.pumpWidget(wrapOnline(prefs, gapped));
      await tester.pumpAndSettle();
      expect(find.text('· · ·'), findsOneWidget);
    });

    testWidgets('signed out: shows the sign-in CTA instead of a fabricated You card', (tester) async {
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()..myRankRow = {'rank': 14, 'value': 8.42};
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      // KiteOutlineButton uppercases its label (KiteText.uppercase).
      expect(find.text(_en.loginTitle.toUpperCase()), findsOneWidget);
      expect(find.text(_en.leaderboardSignedOut), findsOneWidget);
      // Never calls get_my_rank while signed out, and never shows a You row.
      expect(api.callLog.any((c) => c.startsWith('fetchMyRank')), isFalse);
      expect(find.text('8.42'), findsNothing);
    });

    testWidgets('signed in: renders the real promoted You card (rank/value from get_my_rank)', (tester) async {
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()..myRankRow = {'rank': 14, 'value': 8.42};
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(
        wrapOnline(
          prefs,
          api,
          extra: [
            authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient(_fakeUser('me')))),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('You'), findsOneWidget);
      expect(find.text('14'), findsOneWidget);
      expect(find.text('8.42'), findsOneWidget);
      expect(find.text(_en.loginTitle.toUpperCase()), findsNothing);
    });

    testWidgets('the signed-in user never appears twice (own row filtered from the ranked list)', (tester) async {
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.addAll([
          _row(rank: 1, userId: 'other', displayName: 'Andrea Bianco', value: 14.80),
          _row(rank: 5, userId: 'me', displayName: 'My Real Name', value: 10),
        ])
        ..myRankRow = {'rank': 5, 'value': 10};
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(
        wrapOnline(
          prefs,
          api,
          extra: [
            authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient(_fakeUser('me')))),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('You'), findsOneWidget);
      expect(find.text('My Real Name'), findsNothing);
    });

    testWidgets('metric chip switching re-queries the server with the new metric', (tester) async {
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.add(_row(rank: 1, userId: 'u1', displayName: 'Andrea Bianco', value: 14.80));
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      KiteChip chipByLabel(String label) =>
          tester.widgetList<KiteChip>(find.byType(KiteChip)).firstWhere((c) => c.label == label);

      expect(chipByLabel('HEIGHT').selected, isTrue);
      expect(chipByLabel('DISTANCE').selected, isFalse);

      await tester.tap(find.text(_en.metricDistance));
      await tester.pumpAndSettle();

      expect(chipByLabel('HEIGHT').selected, isFalse);
      expect(chipByLabel('DISTANCE').selected, isTrue);
      expect(api.callLog.any((c) => c.contains(':distance_m')), isTrue);
    });

    testWidgets('period segmented control re-queries the server with the new period', (tester) async {
      final _FakeLeaderboardApi api = _FakeLeaderboardApi();
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      expect(api.callLog.any((c) => c.contains('fetchLeaderboard:month:')), isTrue);

      await tester.tap(find.text(_en.leaderboardPeriodWeekCaption));
      await tester.pumpAndSettle();

      expect(api.callLog.any((c) => c.contains('fetchLeaderboard:week:')), isTrue);
    });

    testWidgets('scopes the query to the declared sport (kite/wing), no sport selector on this screen', (
      tester,
    ) async {
      final _FakeLeaderboardApi api = _FakeLeaderboardApi();
      final KitePreferences prefs = await _freshPrefs(sport: 'kite');

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      expect(api.callLog.any((c) => c.contains(':kite:')), isTrue);
    });

    testWidgets('renders the verbatim T11 footnote', (tester) async {
      final _FakeLeaderboardApi api = _FakeLeaderboardApi();
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      expect(find.textContaining(_en.leaderboardFootnote), findsOneWidget);
    });

    testWidgets('no ANTEPRIMA mock-preview banner — this screen graduated to real data', (tester) async {
      final _FakeLeaderboardApi api = _FakeLeaderboardApi();
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      expect(find.textContaining('ANTEPRIMA'), findsNothing);
    });

    testWidgets('c\'è un selettore KITE/WING e il tap ri-interroga il server con l\'altro sport (A36)', (tester) async {
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.add(_row(rank: 1, userId: 'u1', displayName: 'Andrea Bianco', value: 14.80));
      // Onboarding "Both": prima si apriva sempre su wing, senza modo di cambiare.
      final KitePreferences prefs = await _freshPrefs(sport: 'both');

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('leaderboard-sport-segmented')), findsOneWidget);
      expect(api.callLog.where((c) => c.contains(':wing:')), isNotEmpty);

      await tester.tap(find.text(_en.sportKite));
      await tester.pumpAndSettle();

      expect(api.callLog.where((c) => c.contains(':kite:')), isNotEmpty);
      // La scelta è persistita per la prossima apertura.
      expect(prefs.leaderboardSport, 'kite');
    });

    testWidgets('CHANGE › opens the scope sheet; "Tutti gli spot" re-queries with p_spot null', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      const String home = _kHomeSpotUuid;
      SharedPreferences.setMockInitialValues({'pref_sport': 'kite', 'pref_home_spot': home});
      final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
      final _FakeLeaderboardApi api = _FakeLeaderboardApi();
      await tester.pumpWidget(_wrap(
        prefs,
        overrides: [
          leaderboardRepositoryProvider.overrideWithValue(LeaderboardRepository(api)),
          spotRepositoryProvider.overrideWithValue(SpotRepository(_FakeSpotApi())),
        ],
      ));
      await tester.pumpAndSettle();
      expect(api.callLog.last, endsWith(':$home'));
      expect(find.text('Lo Stagnone'), findsOneWidget);

      final Finder row = find.byKey(const ValueKey('leaderboard-spot-row'));
      expect(tester.getSemantics(row).flagsCollection.isButton, isTrue);
      await tester.tap(row);
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.leaderboardScopeAllSpots));
      await tester.pumpAndSettle();

      expect(api.callLog.last, endsWith(':-'));
      expect(find.text(_en.leaderboardScopeAllSpots), findsOneWidget); // riga aggiornata
      handle.dispose();
    });

    testWidgets(
      'review finale (finding 4): spot in scope ma nome non risolvibile › la riga dice "—", mai "Tutti gli spot"',
      (tester) async {
        const String home = _kHomeSpotUuid;
        SharedPreferences.setMockInitialValues({'pref_sport': 'kite', 'pref_home_spot': home});
        final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
        final _FakeLeaderboardApi api = _FakeLeaderboardApi();
        await tester.pumpWidget(_wrap(
          prefs,
          overrides: [
            leaderboardRepositoryProvider.overrideWithValue(LeaderboardRepository(api)),
            spotRepositoryProvider.overrideWithValue(SpotRepository(_FailingSpotApi())),
          ],
        ));
        await tester.pumpAndSettle();

        // La query È filtrata sullo spot: la riga non può dichiarare il contrario.
        expect(api.callLog.last, endsWith(':$home'));
        expect(find.text(_en.leaderboardScopeAllSpots), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('leaderboard-spot-row')),
            matching: find.text('—'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('review finale (finding 4): nessuno spot in scope › la riga dice "Tutti gli spot"', (tester) async {
      final _FakeLeaderboardApi api = _FakeLeaderboardApi();
      final KitePreferences prefs = await _freshPrefs(sport: 'kite');

      await tester.pumpWidget(wrapOnline(
        prefs,
        api,
        extra: [spotRepositoryProvider.overrideWithValue(SpotRepository(_FailingSpotApi()))],
      ));
      await tester.pumpAndSettle();

      expect(api.callLog.last, endsWith(':-'));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('leaderboard-spot-row')),
          matching: find.text(_en.leaderboardScopeAllSpots),
        ),
        findsOneWidget,
      );
    });

    testWidgets('pull-to-refresh rifà la fetch (N259)', (tester) async {
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.add(_row(rank: 1, userId: 'u1', displayName: 'Andrea Bianco', value: 14.80));
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();
      final int before = api.callLog.where((c) => c.startsWith('fetchLeaderboard')).length;

      await tester.fling(find.byType(RefreshIndicator), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();

      expect(api.callLog.where((c) => c.startsWith('fetchLeaderboard')).length, greaterThan(before));
    });

    testWidgets('la classifica mostra l\'avatar restituito da get_leaderboard (N67)', (tester) async {
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.add({
          'rank': 1,
          'user_id': 'u1',
          'username': null,
          'display_name': 'Andrea Bianco',
          'avatar_url': 'https://cdn/u1.jpg',
          'value': 14.80,
        });
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      expect(find.byType(KiteAvatar), findsWidgets);
      expect(find.text('A'), findsWidgets);
    });

    testWidgets('A68: la RPC che fallisce mostra errore + RIPROVA, mai una classifica vuota', (
      tester,
    ) async {
      usePhoneSurface(tester);
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()..throwOnFetch = true;
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      expect(find.text(_en.leaderboardError), findsOneWidget);
      expect(find.text(_en.commonRetry.toUpperCase()), findsOneWidget);
      expect(find.text(_en.leaderboardEmpty), findsNothing);

      // Il retry ri-esegue davvero la RPC: dopo il fix del fake la lista appare.
      api
        ..throwOnFetch = false
        ..rows.add(_row(rank: 1, userId: 'u1', displayName: 'Andrea Bianco', value: 14.80));
      await tester.tap(find.text(_en.commonRetry.toUpperCase()));
      await tester.pumpAndSettle();

      expect(find.text(_en.leaderboardError), findsNothing);
      expect(find.text('Andrea Bianco'), findsOneWidget);
    });

    testWidgets('A68: nessuna riga per il periodo → copy di vuoto esplicita, non una lista muta', (
      tester,
    ) async {
      usePhoneSurface(tester);
      final _FakeLeaderboardApi api = _FakeLeaderboardApi();
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      expect(find.text(_en.leaderboardEmpty), findsOneWidget);
    });

    testWidgets('N77: loggato ma senza rank → card "non sei ancora in classifica"', (tester) async {
      usePhoneSurface(tester);
      // `myRankRow` resta null: `get_my_rank` non restituisce righe per chi
      // non ha ancora pubblicato nulla in questo periodo.
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.add(_row(rank: 1, userId: 'other', displayName: 'Andrea Bianco', value: 14.80));
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(
        wrapOnline(
          prefs,
          api,
          extra: [
            authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient(_fakeUser('me')))),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(_en.leaderboardNoRank),
        findsOneWidget,
      );
      expect(find.text(_en.loginTitle.toUpperCase()), findsNothing);
      expect(find.text('You'), findsNothing);
    });

    testWidgets('N78: tap su una riga apre il mini profilo di quel rider', (tester) async {
      usePhoneSurface(tester);
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.add(_row(rank: 1, userId: 'u-andrea', displayName: 'Andrea Bianco', value: 14.80));
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Andrea Bianco'));
      await tester.pumpAndSettle();

      final Finder sheet = find.byType(MiniProfileSheet);
      expect(sheet, findsOneWidget);
      expect(tester.widget<MiniProfileSheet>(sheet).userId, 'u-andrea');
    });

    testWidgets('N314: DISTANCE in KM e AIRTIME in ore, riga e You card formattate allo stesso modo', (
      tester,
    ) async {
      usePhoneSurface(tester);
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.add(_row(rank: 1, userId: 'u1', displayName: 'Andrea Bianco', value: 15230))
        ..myRankRow = {'rank': 7, 'value': 4523};
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(
        wrapOnline(
          prefs,
          api,
          extra: [
            authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient(_fakeUser('me')))),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(_en.metricDistance));
      await tester.pumpAndSettle();

      // 15230 m → 15.2 KM (mai '15230.00' senza unità).
      expect(find.text('15.2'), findsOneWidget);
      expect(find.text('KM'), findsNWidgets(2)); // riga + You card
      expect(find.text('15230.00'), findsNothing);

      await tester.tap(find.text(_en.metricAirtime));
      await tester.pumpAndSettle();

      // 4523 s → 1H15 sulla You card; 15230 s → 4H13 sulla riga.
      expect(find.text('1H15'), findsOneWidget);
      expect(find.text('4H13'), findsOneWidget);
      expect(find.text('4523.00'), findsNothing);
    });
  });
}
