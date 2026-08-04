import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/mock/mock_data.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/foundation/widgets/forecast_bars.dart';
import 'package:kite/ui/screens/spot/spot_screen.dart';

/// Pure MOCK (ui-spec §3 7.1) — every value comes from
/// `data/mock/mock_providers.dart`'s `Provider`s, none of which touch the
/// DB, so (same reasoning as `leaderboard_test.dart`/`feed_test.dart`) a
/// bare `ProviderScope` is enough, no `kiteDbProvider` override and no
/// go_router ancestor needed: `context.pop`/`context.go` only run inside
/// `onTap` closures (back chevron, "ALL ›"), never during build, and none of
/// these tests tap them.
Widget _wrap(Widget child) {
  return ProviderScope(
    child: MaterialApp(theme: kiteDarkTheme, home: child),
  );
}

void main() {
  group('SpotScreen (ui-spec §3 7.1)', () {
    testWidgets('renders the 22 KT NOW hero numeral + gust caption', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(SpotScreen(spotId: mockSpotLoStagnone.id)));
      await tester.pumpAndSettle();

      expect(find.text('22'), findsOneWidget);
      expect(find.text('KT'), findsOneWidget);
      expect(
        find.text('GUST 27 · SSE 152° · 28°C · 1.2 M TIDE'),
        findsOneWidget,
      );
    });

    testWidgets('renders the best-window pill and A+ grade badge', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(SpotScreen(spotId: mockSpotLoStagnone.id)));
      await tester.pumpAndSettle();

      expect(find.text('15:00–18:00 · 20–26 KT · SSE STEADY'), findsOneWidget);
      expect(find.text('A+'), findsOneWidget);
    });

    testWidgets('switching the TUE day tab swaps the forecast bar data', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(SpotScreen(spotId: mockSpotLoStagnone.id)));
      await tester.pumpAndSettle();

      final ForecastBars before = tester.widget<ForecastBars>(
        find.byType(ForecastBars),
      );

      await tester.tap(find.text('TUE'));
      await tester.pump();

      final ForecastBars after = tester.widget<ForecastBars>(
        find.byType(ForecastBars),
      );

      expect(after.values, isNot(equals(before.values)));
    });

    testWidgets('renders the local group row + visual-only JOIN button', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(SpotScreen(spotId: mockSpotLoStagnone.id)));
      await tester.pumpAndSettle();

      expect(find.text('Stagnone Riders'), findsOneWidget);
      expect(find.text('840 MEMBERS · 11 ON WATER'), findsOneWidget);
      expect(find.text('+8'), findsOneWidget);
      expect(find.text('JOIN'), findsOneWidget);
    });

    testWidgets('renders the mini TODAY AT THIS SPOT session rows', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(SpotScreen(spotId: mockSpotLoStagnone.id)));
      await tester.pumpAndSettle();

      expect(find.text('Marco Fadda'), findsOneWidget);
      expect(find.text('WING · 31:02 FOIL'), findsOneWidget);
      expect(find.text('7.90'), findsOneWidget);

      expect(find.text('Giulia Rossi'), findsOneWidget);
      expect(find.text('WING · 22:40 FOIL'), findsOneWidget);
      expect(find.text('5.60'), findsOneWidget);
    });

    testWidgets('renders the verbatim forecast provenance footnote', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(SpotScreen(spotId: mockSpotLoStagnone.id)));
      await tester.pumpAndSettle();

      expect(
        find.textContaining(
          'Forecast: ICON-EU + local station, refreshed hourly. Reported '
          'wind is the median of live sessions.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows the required ANTEPRIMA mock-preview banner', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(SpotScreen(spotId: mockSpotLoStagnone.id)));
      await tester.pumpAndSettle();

      expect(find.text('ANTEPRIMA · SPOT IN ARRIVO'), findsOneWidget);
    });

    testWidgets('renders the title, HOME SPOT eyebrow and ★ SAVED badge', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(SpotScreen(spotId: mockSpotLoStagnone.id)));
      await tester.pumpAndSettle();

      expect(find.text('Lo Stagnone'), findsOneWidget);
      expect(find.text('HOME SPOT'), findsOneWidget);
      expect(find.text('★ SAVED'), findsOneWidget);
      // ui-spec §3 8.1's mockup literal is `MARSALA, SICILIA` (region name),
      // not the shared `SpotInfo.cityRegion` value `Marsala, IT` (country
      // code, also used by onboarding step 3) — this header applies a
      // spot-screen-local display override, see `_headerCityRegion`'s doc
      // comment in `spot_screen.dart`.
      expect(find.text('MARSALA, SICILIA · FLAT · SSE BEST'), findsOneWidget);
    });

    testWidgets('falls back to the home spot for an unknown spot id', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(const SpotScreen(spotId: 'does-not-exist')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Lo Stagnone'), findsOneWidget);
    });
  });
}
