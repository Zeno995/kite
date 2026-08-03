import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/ui/foundation/widgets/kite_toggle.dart';
import 'package:kite/ui/shell/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Same harness as `router_test.dart`: `kiteDbProvider` is now overridden
/// too — S2 made `HomeScreen` (where onboarding lands on completion) real,
/// and it reads `sessionsStreamProvider` transitively, which throws unless
/// `kiteDbProvider` is wired. Every *other* route the onboarding flow can
/// reach stays DB-free. A fresh in-memory DB (no dev seed) is enough: the
/// one test here that reaches Home only asserts on its always-present
/// greeting header, not on session data.
Widget _appWith(KitePreferences prefs, KiteDb db) {
  return ProviderScope(
    overrides: [
      preferencesProvider.overrideWithValue(prefs),
      kiteDbProvider.overrideWithValue(db),
    ],
    child: Consumer(
      builder: (context, ref, _) =>
          MaterialApp.router(routerConfig: ref.watch(routerProvider)),
    ),
  );
}

Future<KitePreferences> _freshPrefs() async {
  SharedPreferences.setMockInitialValues({});
  return KitePreferences(await SharedPreferences.getInstance());
}

KiteDb _freshDb() => KiteDb(NativeDatabase.memory());

/// `HomeScreen` (reached by the last test below, once onboarding completes)
/// holds a live `sessionsStreamProvider` subscription (Drift's `.watch()`).
/// Tearing that down triggers Drift's `StreamQueryStore` to schedule a
/// zero-duration `Timer` — fine in real usage, but `flutter_test`'s binding
/// asserts *no* pending `Timer` exists once a test body returns, and that
/// teardown only happens when the widget tree is disposed, normally *after*
/// the test callback already returned (too late to flush it). So that test
/// explicitly swaps in an empty tree and `pumpAndSettle`s once more before
/// returning — a bare `pump()` isn't enough since with no explicit duration
/// it never advances the fake clock, so the zero-duration timer never fires.
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'step 1 renders 3 sport cards, Wingfoil pre-selected, CONTINUE enabled',
    (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_appWith(prefs, _freshDb()));
      await tester.pumpAndSettle();

      expect(find.text('STEP 1 OF 4'), findsOneWidget);
      expect(find.text('What do you ride?'), findsOneWidget);
      expect(find.text('Wingfoil'), findsOneWidget);
      expect(find.text('Kitesurf'), findsOneWidget);
      expect(find.text('Both'), findsOneWidget);

      // ui-spec §3 1.1: "first selected item shown is Wingfoil" — its
      // checkbox is filled with a check mark, unlike Kitesurf/Both.
      expect(find.text('✓'), findsOneWidget);

      // Sport is the one required step (ui-spec §4): no SKIP anywhere.
      expect(find.text('SKIP'), findsNothing);

      // CONTINUE is already enabled — Wingfoil ships pre-selected, not an
      // empty/disabled state the user has to first act on.
      final ElevatedButton button = tester.widget(find.byType(ElevatedButton));
      expect(button.onPressed, isNotNull);
    },
  );

  testWidgets('tapping a different sport card re-selects it', (tester) async {
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(_appWith(prefs, _freshDb()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Kitesurf'));
    await tester.pumpAndSettle();

    // Still exactly one checked card — Kitesurf now, not Wingfoil.
    expect(find.text('✓'), findsOneWidget);

    await tester.tap(find.text('CONTINUE'));
    await tester.pumpAndSettle();
    expect(find.text('Where are you now?'), findsOneWidget);
  });

  testWidgets('back chevron on step 2 returns to step 1', (tester) async {
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(_appWith(prefs, _freshDb()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('CONTINUE'));
    await tester.pumpAndSettle();
    expect(find.text('Where are you now?'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('What do you ride?'), findsOneWidget);
  });

  testWidgets('SKIP on step 2 and step 3 advances without a selection change', (
    tester,
  ) async {
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(_appWith(prefs, _freshDb()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('CONTINUE')); // step 1 -> 2
    await tester.pumpAndSettle();
    expect(find.text('Where are you now?'), findsOneWidget);

    await tester.tap(find.text('SKIP')); // step 2 -> 3
    await tester.pumpAndSettle();
    expect(find.text('Your home spot'), findsOneWidget);

    await tester.tap(find.text('SKIP')); // step 3 -> 4
    await tester.pumpAndSettle();
    expect(find.text('Three permissions, three reasons'), findsOneWidget);

    // Step 4 has no SKIP (matches the mockup, which draws none there).
    expect(find.text('SKIP'), findsNothing);
  });

  testWidgets('permissions step renders 3 toggles, location locked on', (
    tester,
  ) async {
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(_appWith(prefs, _freshDb()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('CONTINUE')); // 1 -> 2
    await tester.pumpAndSettle();
    await tester.tap(find.text('SKIP')); // 2 -> 3
    await tester.pumpAndSettle();
    await tester.tap(find.text('SET AS HOME SPOT')); // 3 -> 4
    await tester.pumpAndSettle();

    final List<KiteToggle> toggles = tester
        .widgetList<KiteToggle>(find.byType(KiteToggle))
        .toList();
    expect(toggles, hasLength(3));
    expect(toggles[0].value, isTrue); // Location — always on.
    expect(toggles[0].onChanged, isNull); // Required, not user-toggleable.
    expect(toggles[1].value, isTrue); // Notifications — on by default.
    expect(toggles[1].onChanged, isNotNull);
    expect(toggles[2].value, isFalse); // Apple Health — off by default.
    expect(toggles[2].onChanged, isNotNull);

    // Toggling the optional Apple Health switch doesn't throw. It's the
    // 3rd/last card, so scroll it into view first — the default test
    // surface is shorter than the full permissions step content.
    final Finder healthToggle = find.byType(KiteToggle).at(2);
    await tester.ensureVisible(healthToggle);
    await tester.pumpAndSettle();
    await tester.tap(healthToggle);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'completing all 4 steps sets onboardingDone + preferences and lands on '
    'the home shell',
    (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_appWith(prefs, _freshDb()));
      await tester.pumpAndSettle();

      // Step 1 — Wingfoil ships pre-selected.
      await tester.tap(find.text('CONTINUE'));
      await tester.pumpAndSettle();
      expect(find.text('Where are you now?'), findsOneWidget);

      // Step 2 — Intermediate ships pre-selected.
      expect(find.text('Intermediate'), findsOneWidget);
      await tester.tap(find.text('CONTINUE'));
      await tester.pumpAndSettle();
      expect(find.text('Your home spot'), findsOneWidget);

      // Step 3 — Lo Stagnone ships pre-selected as the default home spot.
      expect(find.text('Lo Stagnone'), findsOneWidget);
      await tester.tap(find.text('SET AS HOME SPOT'));
      await tester.pumpAndSettle();
      expect(find.text('Three permissions, three reasons'), findsOneWidget);

      // Step 4 — finish.
      await tester.tap(find.text('START RIDING'));
      await tester.pumpAndSettle();

      expect(prefs.onboardingDone, isTrue);
      expect(prefs.sport, 'wing');
      expect(prefs.level, 'intermediate');
      expect(prefs.homeSpot, 'lo-stagnone');

      // The router's own redirect (onboardingDone == true) now lands us
      // inside the tab shell — Home is real now (ui-spec §3 2.1), same
      // greeting header router_test.dart asserts on.
      expect(find.text("Wind's up, Rider"), findsOneWidget);
      expect(find.text('HOME'), findsOneWidget);
      expect(find.text('What do you ride?'), findsNothing);

      await _settle(tester);
    },
  );
}
