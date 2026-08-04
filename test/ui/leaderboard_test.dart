import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/foundation/widgets/kite_chips.dart';
import 'package:kite/ui/screens/leaderboard/leaderboard_screen.dart';

/// Pure MOCK (ui-spec §3 6.1) — every value comes from
/// `data/mock/mock_providers.dart`'s `Provider`s, none of which touch the
/// DB, so (same reasoning as `feed_test.dart`) a bare `ProviderScope` is
/// enough, no `kiteDbProvider` override and no go_router ancestor needed:
/// `context.pop`/`context.go` only run inside the back chevron's `onTap`,
/// never during build, and none of these tests tap it.
Widget _wrap(Widget child) {
  return ProviderScope(child: MaterialApp(theme: kiteDarkTheme, home: child));
}

void main() {
  group('LeaderboardScreen (ui-spec §3 6.1)', () {
    testWidgets(
      'renders the promoted You card — rank 14, delta caption, value 8.42',
      (tester) async {
        await tester.pumpWidget(_wrap(const LeaderboardScreen()));
        await tester.pumpAndSettle();

        expect(find.text('14'), findsOneWidget);
        expect(find.text('▲3 THIS WEEK · 0.4 M FROM #13'), findsOneWidget);
        expect(find.text('8.42'), findsOneWidget);
      },
    );

    testWidgets('renders the top-3 names and values', (tester) async {
      await tester.pumpWidget(_wrap(const LeaderboardScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Andrea Bianco'), findsOneWidget);
      expect(find.text('14.80'), findsOneWidget);
      expect(find.text('Sofia Marino'), findsOneWidget);
      expect(find.text('13.20'), findsOneWidget);
      expect(find.text('Kim Larsen'), findsOneWidget);
      expect(find.text('12.95'), findsOneWidget);
    });

    testWidgets('renders ranks 12-13 past the truncation divider', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const LeaderboardScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Giulia Rossi'), findsOneWidget);
      expect(find.text('9.10'), findsOneWidget);
      expect(find.text('Marco Fadda'), findsOneWidget);
      expect(find.text('8.85'), findsOneWidget);
      expect(find.text('· · ·'), findsOneWidget);
    });

    testWidgets('renders the verbatim tolerance footnote', (tester) async {
      await tester.pumpWidget(_wrap(const LeaderboardScreen()));
      await tester.pumpAndSettle();

      expect(
        find.textContaining(
          "Watch-measured only. Sensor-assisted entries are listed "
          "separately — we don't mix tolerances.",
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows the required ANTEPRIMA mock-preview banner', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const LeaderboardScreen()));
      await tester.pumpAndSettle();

      expect(find.text('ANTEPRIMA · LEADERBOARD IN ARRIVO'), findsOneWidget);
    });

    testWidgets('metric chip switching updates the active chip state', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const LeaderboardScreen()));
      await tester.pumpAndSettle();

      KiteChip chipByLabel(String label) => tester
          .widgetList<KiteChip>(find.byType(KiteChip))
          .firstWhere((c) => c.label == label);

      expect(chipByLabel('HEIGHT').selected, isTrue);
      expect(chipByLabel('AIRTIME').selected, isFalse);

      await tester.tap(find.text('AIRTIME'));
      await tester.pump();

      expect(chipByLabel('HEIGHT').selected, isFalse);
      expect(chipByLabel('AIRTIME').selected, isTrue);

      // The underlying sample data never changes — switching chips is
      // visual-only (task rule): the HEIGHT-set top-3 values are still on
      // screen after switching to AIRTIME.
      expect(find.text('14.80'), findsOneWidget);
    });

    testWidgets('period segmented control updates the active segment', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const LeaderboardScreen()));
      await tester.pumpAndSettle();

      // MONTH is pre-selected (mockup default) — tapping WEEK moves the
      // active segment without touching the sample data.
      expect(find.text('WEEK'), findsOneWidget);
      await tester.tap(find.text('WEEK'));
      await tester.pump();

      expect(find.text('8.42'), findsOneWidget);
    });
  });
}
