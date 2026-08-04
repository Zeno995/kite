import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kite/data/mock/mock_data.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/screens/feed/feed_screen.dart';
import 'package:kite/ui/screens/feed/post_detail_screen.dart';
import 'package:kite/ui/screens/leaderboard/leaderboard_screen.dart';
import 'package:kite/ui/shell/router.dart';

/// Both screens are pure MOCK (ui-spec §3 5.1/5.2) — every value comes from
/// `data/mock/mock_providers.dart`'s `Provider`s, none of which touch the
/// DB, so (unlike Home/Session Detail's tests) no `kiteDbProvider` override
/// is needed here, just a bare `ProviderScope`. No go_router ancestor
/// either: `context.go`/`context.pop` only run inside `onTap` closures
/// (card tap, back chevron), never during build, and none of these tests
/// tap them.
Widget _wrap(Widget child) {
  return ProviderScope(child: MaterialApp(theme: kiteDarkTheme, home: child));
}

/// A minimal real `GoRouter` (unlike [_wrap]'s bare `MaterialApp`) — only
/// needed by the LEADERBOARDS-link test below, which actually taps a
/// `context.push` navigation and must land on a real pushed route to assert
/// against (and to prove it's a *push*, not a `go`, via `canPop`).
Widget _wrapWithRouter() {
  final GoRouter router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (context, state) => const FeedScreen()),
      GoRoute(
        path: KiteRoutes.leaderboard,
        builder: (context, state) => const LeaderboardScreen(),
      ),
    ],
  );
  return ProviderScope(
    child: MaterialApp.router(theme: kiteDarkTheme, routerConfig: router),
  );
}

void main() {
  group('FeedScreen (ui-spec §3 5.1)', () {
    testWidgets('renders both sample cards with their exact values', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const FeedScreen()));
      await tester.pumpAndSettle();

      // Marco Fadda card — height (7.90), + an IT caption fragment.
      expect(find.text('7.90'), findsOneWidget);
      expect(
        find.textContaining('Finalmente il gybe in toeside'),
        findsOneWidget,
      );

      // Sofia Marino card — hero record variant (13.2, spot record).
      expect(find.text('13.2'), findsOneWidget);
      expect(find.text('M · SPOT RECORD'), findsOneWidget);

      expect(find.text('Marco Fadda'), findsOneWidget);
      expect(find.text('Sofia Marino'), findsOneWidget);
    });

    testWidgets('renders the live-presence strip', (tester) async {
      await tester.pumpWidget(_wrap(const FeedScreen()));
      await tester.pumpAndSettle();

      // mockFeedPresence (data/mock/mock_data.dart): 11 riders · Lo Stagnone.
      expect(
        find.text('11 riders on the water at Lo Stagnone now'),
        findsOneWidget,
      );
    });

    testWidgets('shows the required ANTEPRIMA mock-preview banner', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const FeedScreen()));
      await tester.pumpAndSettle();

      expect(find.text('ANTEPRIMA · COMMUNITY IN ARRIVO'), findsOneWidget);
    });

    testWidgets(
      'LEADERBOARDS link pushes /leaderboard (not a stack-replacing go) — '
      'otherwise /leaderboard is a dead route',
      (tester) async {
        await tester.pumpWidget(_wrapWithRouter());
        await tester.pumpAndSettle();

        expect(find.text('LEADERBOARDS ›'), findsOneWidget);
        expect(find.byType(LeaderboardScreen), findsNothing);

        await tester.tap(find.text('LEADERBOARDS ›'));
        await tester.pumpAndSettle();

        expect(find.byType(LeaderboardScreen), findsOneWidget);
        // A genuine push, not `go` — Feed is still underneath on the stack,
        // so Leaderboard's own back chevron (`context.canPop()`) has
        // somewhere to return to instead of falling back to `/home`.
        final BuildContext leaderboardContext = tester.element(
          find.byType(LeaderboardScreen),
        );
        expect(Navigator.of(leaderboardContext).canPop(), isTrue);
      },
    );
  });

  group('PostDetailScreen (ui-spec §3 5.2)', () {
    // Sofia's post is the only one with sample comments wired up
    // (`postCommentsProvider`) and a spot-record hero value.
    final String postId = mockFeedPostSofia.id;

    testWidgets('renders the spot-record hero numeral', (tester) async {
      await tester.pumpWidget(_wrap(PostDetailScreen(postId: postId)));
      await tester.pumpAndSettle();

      expect(find.text('13.2'), findsOneWidget);
      expect(find.text('METRES ±0.2'), findsOneWidget);
    });

    testWidgets('SEND IT reaction increments the local count on tap', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(PostDetailScreen(postId: postId)));
      await tester.pumpAndSettle();

      expect(find.textContaining('SEND IT · 168'), findsOneWidget);

      await tester.tap(find.textContaining('SEND IT · 168'));
      await tester.pump();

      expect(find.textContaining('SEND IT · 169'), findsOneWidget);
      expect(find.textContaining('SEND IT · 168'), findsNothing);
    });

    testWidgets('renders the sample IT/EN comments', (tester) async {
      await tester.pumpWidget(_wrap(PostDetailScreen(postId: postId)));
      await tester.pumpAndSettle();

      expect(find.text('Mostruoso. Che kite avevi su?'), findsOneWidget);
      expect(
        find.text('9 m North Reach, con 24 nodi era al limite 🙂'),
        findsOneWidget,
      );
      expect(find.text('That landing grade though. Textbook.'), findsOneWidget);
      // Sofia is the post author — her reply carries the AUTHOR badge.
      expect(find.text('AUTHOR'), findsOneWidget);
    });

    testWidgets('composer appends a local, ephemeral comment', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(PostDetailScreen(postId: postId)));
      await tester.pumpAndSettle();

      expect(find.text('Bello davvero, complimenti!'), findsNothing);

      await tester.enterText(
        find.byType(TextField),
        'Bello davvero, complimenti!',
      );
      await tester.tap(find.byKey(const Key('postDetailSendButton')));
      await tester.pump();

      expect(find.text('Bello davvero, complimenti!'), findsOneWidget);
      // The original sample comments are still there — appended, not
      // replaced — and the header count grows to reflect the addition.
      expect(find.text('Mostruoso. Che kite avevi su?'), findsOneWidget);
      expect(find.text('35 COMMENTS'), findsOneWidget);
    });

    testWidgets('shows the required ANTEPRIMA mock-preview banner', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(PostDetailScreen(postId: postId)));
      await tester.pumpAndSettle();

      expect(find.text('ANTEPRIMA · COMMUNITY IN ARRIVO'), findsOneWidget);
    });

    testWidgets('shows a status message for an unknown post id', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(const PostDetailScreen(postId: 'does-not-exist')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Post not found.'), findsOneWidget);
    });
  });
}
