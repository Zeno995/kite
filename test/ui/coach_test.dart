import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:kite/data/coach/coach_repository.dart';
import 'package:kite/data/mock/mock_data.dart';
import 'package:kite/ui/screens/coach/coach_chat_screen.dart';
import 'package:kite/ui/screens/coach/coach_screen.dart';
import 'package:kite/ui/shell/router.dart';

import '../support/pump_localized.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

/// Pure MOCK (ui-spec §3 8.1/8.2) — every value comes from
/// `data/mock/mock_providers.dart`'s `Provider`s, none of which touch the
/// DB, so (same reasoning as `leaderboard_test.dart`/`spot_test.dart`) a
/// bare `ProviderScope` is enough for most tests, no `kiteDbProvider`
/// override needed. `CoachScreen`'s CTA does call `context.push` though
/// (unlike those screens' back-chevron-only navigation), so the one test
/// that taps it uses a real (minimal) `GoRouter` instead of a bare
/// `MaterialApp`.
Widget _wrap(Widget child) {
  return ProviderScope(child: localizedHome(home: child));
}

Widget _wrapWithRouter() {
  final GoRouter router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (context, state) => const CoachScreen()),
      GoRoute(
        path: KiteRoutes.coachChat,
        builder: (context, state) => const CoachChatScreen(),
      ),
    ],
  );
  return ProviderScope(
    child: localizedRouterHome(routerConfig: router),
  );
}

void main() {
  group('CoachScreen (ui-spec §3 8.1)', () {
    testWidgets('renders the header caption + PRO badge', (tester) async {
      await tester.pumpWidget(_wrap(const CoachScreen()));
      await tester.pumpAndSettle();

      expect(find.text(_en.coachTitle), findsOneWidget);
      expect(find.text('3 NEW INSIGHTS FROM 14 SESSIONS'), findsOneWidget);
      expect(find.text(_en.coachProBadge), findsOneWidget);
    });

    testWidgets('renders the Detected Pattern card headline + comparison bars', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const CoachScreen()));
      await tester.pumpAndSettle();

      expect(
        find.text('You land 40% harder coming out of toeside gybes'),
        findsOneWidget,
      );
      expect(find.text('HEELSIDE'), findsOneWidget);
      expect(find.text('A · 1.7G'), findsOneWidget);
      expect(find.text('TOESIDE'), findsOneWidget);
      expect(find.text('C · 2.9G'), findsOneWidget);
      expect(find.text('SEE THE 6 CLIPS'), findsOneWidget);
      expect(find.text(_en.coachDismissCta), findsOneWidget);
    });

    testWidgets('renders the Progression card headline', (tester) async {
      await tester.pumpWidget(_wrap(const CoachScreen()));
      await tester.pumpAndSettle();

      expect(
        find.text('Foil time up 18%, but only in 18–22 kt'),
        findsOneWidget,
      );
    });

    testWidgets(
      'renders the Next Milestone card headline, current/target values and '
      'the comparison + progress bars at their exact ratios',
      (tester) async {
        await tester.pumpWidget(_wrap(const CoachScreen()));
        await tester.pumpAndSettle();

        expect(find.text('9 m is two sessions away'), findsOneWidget);
        expect(find.text('8.42 M NOW'), findsOneWidget);
        expect(find.text('9.00 M TARGET'), findsOneWidget);

        final List<FractionallySizedBox> bars = tester
            .widgetList<FractionallySizedBox>(
              find.byType(FractionallySizedBox),
            )
            .toList();
        final List<double?> ratios = [
          for (final bar in bars) bar.widthFactor,
        ];
        // Pattern card: HEELSIDE 88%, TOESIDE 38%. Milestone card: 78%.
        expect(ratios, containsAll(<double>[0.88, 0.38, 0.78]));
      },
    );

    testWidgets('shows the required ANTEPRIMA mock-preview banner', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const CoachScreen()));
      await tester.pumpAndSettle();

      expect(find.text(_en.coachPreviewBanner), findsOneWidget);
    });

    testWidgets('the sticky ASK THE COACH CTA pushes the chat screen', (
      tester,
    ) async {
      await tester.pumpWidget(_wrapWithRouter());
      await tester.pumpAndSettle();

      expect(find.text('✦ ASK THE COACH'), findsOneWidget);
      await tester.tap(find.text('✦ ASK THE COACH'));
      await tester.pumpAndSettle();

      expect(find.text(_en.coachChatReadingCaption(14)), findsOneWidget);
      expect(
        find.text('Perché ieri il foil time è calato nel finale?'),
        findsOneWidget,
      );
    });
  });

  group('CoachChatScreen (ui-spec §3 8.2)', () {
    testWidgets('renders the header caption + IT user question', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const CoachChatScreen()));
      await tester.pumpAndSettle();

      expect(find.text(_en.coachChatReadingCaption(14)), findsOneWidget);
      expect(
        find.text('Perché ieri il foil time è calato nel finale?'),
        findsOneWidget,
      );
    });

    testWidgets('renders the embedded FOIL TIME PER 15 MIN chart + follow-up prose', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const CoachChatScreen()));
      await tester.pumpAndSettle();

      expect(find.text(_en.coachChatFoilPer15Caption), findsOneWidget);
      expect(
        find.textContaining('un\'ala più grande o un foil con più portanza'),
        findsOneWidget,
      );
    });

    testWidgets('renders the 3 suggested-reply chips', (tester) async {
      await tester.pumpWidget(_wrap(const CoachChatScreen()));
      await tester.pumpAndSettle();

      for (final label in mockCoachSuggestedReplies) {
        expect(find.text(label), findsOneWidget);
      }
    });

    testWidgets('la footnote dichiara DeepSeek e cosa non esce dal telefono', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const CoachChatScreen()));
      await tester.pumpAndSettle();

      expect(find.text(kCoachDisclosureShort), findsOneWidget);
      expect(find.textContaining('DeepSeek'), findsWidgets);
    });

    testWidgets('shows the required ANTEPRIMA mock-preview banner', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const CoachChatScreen()));
      await tester.pumpAndSettle();

      expect(find.text(_en.coachPreviewBanner), findsOneWidget);
    });

    testWidgets('tapping a suggested chip appends an ephemeral exchange', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const CoachChatScreen()));
      await tester.pumpAndSettle();

      const String chip = 'Which wing should I buy?';
      expect(find.text(chip), findsOneWidget);
      expect(find.text(_en.coachChatThinking), findsNothing);

      // The chip row sits below the fold at `flutter_test`'s default 800×600
      // surface (same reasoning `jump_replay_test.dart` documents for its
      // own tall-surface helper) — scroll it into view before tapping.
      await tester.ensureVisible(find.text(chip));
      await tester.tap(find.text(chip));
      await tester.pumpAndSettle();

      // The chip itself is still on screen, plus a new user bubble with the
      // same text — 2 instances total.
      expect(find.text(chip), findsNWidgets(2));
      expect(
        find.text(_en.coachChatThinking),
        findsOneWidget,
      );
    });

    testWidgets('typing + tapping send appends an ephemeral exchange', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const CoachChatScreen()));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Test question?');
      await tester.tap(find.byKey(const Key('coachChatSendButton')));
      await tester.pumpAndSettle();

      expect(find.text('Test question?'), findsOneWidget);
      expect(
        find.text(_en.coachChatThinking),
        findsOneWidget,
      );
    });

    testWidgets('A97: dopo l\'invio la vista scorre in fondo (bolla utente visibile)', (
      tester,
    ) async {
      // Superficie corta apposta (larghezza di default): la conversazione
      // seminata deborda già in verticale, così `maxScrollExtent` è davvero
      // > 0 e "in fondo" significa qualcosa. La larghezza resta 800 perché a
      // 402 l'header di questa schermata va in overflow — difetto suo, fuori
      // da E6.7, che qui maschererebbe l'asserzione.
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(_wrap(const CoachChatScreen()));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Perché atterro duro?');
      await tester.tap(find.byKey(const Key('coachChatSendButton')));
      await tester.pumpAndSettle();

      final ScrollableState scrollable = tester.state(
        find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(Scrollable),
        ),
      );
      expect(scrollable.position.maxScrollExtent, greaterThan(0));
      expect(scrollable.position.pixels, scrollable.position.maxScrollExtent);
    });
  });
}
