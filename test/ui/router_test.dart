import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/ui/shell/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// `kiteDbProvider` is now overridden too: S2 made `HomeScreen` (the tab
/// shell's initial route) real, and it reads `sessionsStreamProvider` (via
/// `profileStatsProvider`/`thirtyDayStatsProvider`), which throws unless
/// `kiteDbProvider` is wired — every other route these tests exercise is
/// still a DB-free stub. A fresh in-memory DB (no dev seed) is enough: these
/// tests only assert on chrome that's present regardless of session data.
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

/// `HomeScreen` holds a live `sessionsStreamProvider` subscription (Drift's
/// `.watch()` under the hood). Tearing that down triggers Drift's
/// `StreamQueryStore` to schedule a zero-duration `Timer` to mark the query
/// closed — fine in real usage, but `flutter_test`'s binding asserts *no*
/// pending `Timer` exists once a test body returns, and that teardown only
/// actually happens when the widget tree is disposed, which normally occurs
/// *after* the test callback already returned (too late to flush it). So
/// every test that reaches Home explicitly swaps in an empty tree and
/// `pumpAndSettle`s once more before returning, forcing that teardown (and
/// the timer it schedules) to happen — and fully flush — while still inside
/// the test body. A bare `pump()` isn't enough: with no explicit duration it
/// never advances the fake clock, so the zero-duration timer never actually
/// fires.
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

void main() {
  late KiteDb db;

  setUp(() {
    db = KiteDb(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets('redirects to onboarding when onboarding_done pref is unset', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(_appWith(KitePreferences(prefs), db));
    await tester.pumpAndSettle();

    // Onboarding is real now (ui-spec §3 1.1) — step 1's H1, not the old
    // stub's `MonoLabel('OnboardingFlow')` placeholder.
    expect(find.text('What do you ride?'), findsOneWidget);
    expect(find.text("Wind's up, Rider"), findsNothing);

    await _settle(tester);
  });

  testWidgets('goes straight to the tab shell when onboarding_done is true', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(_appWith(KitePreferences(prefs), db));
    await tester.pumpAndSettle();

    // Home is real now (ui-spec §3 2.1) — the greeting header, not the old
    // stub's `MonoLabel('HomeScreen')` placeholder.
    expect(find.text("Wind's up, Rider"), findsOneWidget);
    // Tab bar (ui-spec §2): 5 items, mono labels uppercased.
    expect(find.text('HOME'), findsOneWidget);
    expect(find.text('STATS'), findsOneWidget);
    expect(find.text('FEED'), findsOneWidget);
    expect(find.text('COACH'), findsOneWidget);
    expect(find.text('YOU'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('tapping a tab navigates to that branch', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(_appWith(KitePreferences(prefs), db));
    await tester.pumpAndSettle();

    await tester.tap(find.text('STATS'));
    await tester.pumpAndSettle();

    // History is real now (ui-spec §3 4.1) — the quiet empty-state copy
    // (fresh, unseeded db), not the old stub's `MonoLabel('HistoryScreen')`
    // placeholder.
    expect(
      find.text('No sessions yet — your first ride will land here'),
      findsOneWidget,
    );

    await _settle(tester);
  });
}
