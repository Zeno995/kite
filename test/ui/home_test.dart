import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/session_providers.dart';
import 'package:kite/dev/dev_seed.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/screens/home/home_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Only `kiteDbProvider` needs overriding — Home has no dependency on
/// `sessionRepositoryProvider` (that's the watch-ingest path, not read). No
/// `go_router` ancestor either: none of these tests tap a nav link/card, and
/// `context.go(...)` calls only run inside `onTap` closures, never during
/// build.
Widget _appWith(KiteDb db) {
  return ProviderScope(
    overrides: [kiteDbProvider.overrideWithValue(db)],
    child: MaterialApp(theme: kiteDarkTheme, home: const HomeScreen()),
  );
}

/// `HomeScreen` holds a live `sessionsStreamProvider` subscription (Drift's
/// `.watch()` under the hood). Tearing that down triggers Drift's
/// `StreamQueryStore` to schedule a zero-duration `Timer` to mark the query
/// closed — fine in real usage, but `flutter_test`'s binding asserts *no*
/// pending `Timer` exists once a test body returns. `ProviderScope`/the
/// stream only actually gets disposed when the widget tree is torn down,
/// which normally happens *after* the test callback has already returned
/// (too late to `pump()` again) — so every test here explicitly swaps in an
/// empty tree and pumps once more, forcing that teardown (and the timer it
/// schedules) to happen, and flush, while still inside the test body.
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  // A bare `pump()` (no duration) never advances the fake clock, so a
  // zero-duration `Timer` scheduled synchronously by the swap above (see
  // this function's doc comment) never actually fires — `pumpAndSettle`
  // repeatedly elapses time until no frames/timers remain pending, which
  // does.
  await tester.pumpAndSettle();
}

void main() {
  late KiteDb db;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = KiteDb(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets('renders the live wind hero (22 KT) + gust caption', (
    tester,
  ) async {
    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    // ui-spec §3 2.1 sample: `22 KT`, `GUST 27 · SSE` — mock
    // `windNowProvider` (data/mock/mock_providers.dart).
    expect(find.text('22'), findsOneWidget);
    expect(find.text('GUST 27 · SSE'), findsOneWidget);
    expect(find.text('Lo Stagnone'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets(
    'wind hero self-identifies as DEMO mock data, never claims LIVE',
    (tester) async {
      await tester.pumpWidget(_appWith(db));
      await tester.pumpAndSettle();

      // The wind/forecast values are MOCK (no forecast API exists yet) —
      // the eyebrow label must say so rather than implying a real live
      // reading, matching every other mock surface's ANTEPRIMA
      // self-identification.
      expect(find.text('HOME SPOT · DEMO'), findsOneWidget);
      expect(find.text('HOME SPOT · LIVE'), findsNothing);
      expect(
        find.textContaining('dati demo, non live'),
        findsOneWidget,
      );

      await _settle(tester);
    },
  );

  testWidgets('renders last session hero 8.42 with a PB tag from seeded data', (
    tester,
  ) async {
    // dev-seed-wing-pb (lib/dev/dev_seed.dart) is the most recent seeded
    // session (1 day ago) *and* the all-time-best height (8.42 M) across
    // all 4 seeded sessions — exactly ui-spec §3 2.1's sample last-session
    // card, so no ad-hoc fixture is needed to exercise the PB path.
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    expect(find.text('8.42'), findsOneWidget);
    expect(find.text('M · PB'), findsOneWidget);
    expect(find.textContaining('LO STAGNONE'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('renders the 30-day tile row', (tester) async {
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    // All 4 seed sessions land within the last ~8 days, so the tile row is
    // populated (non-empty-state numbers) — exact values aren't sample'd by
    // the spec for the dev seed, only the tile labels are asserted here.
    expect(find.text('SESSIONS'), findsOneWidget);
    expect(find.text('ON WATER'), findsOneWidget);
    expect(find.text('FOIL TIME'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('shows the quiet empty-state placeholder with no sessions', (
    tester,
  ) async {
    // No seed call — fresh, empty in-memory DB.
    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    expect(
      find.text('No sessions yet — your first ride will land here'),
      findsOneWidget,
    );
    expect(find.text('ALL 0 ›'), findsOneWidget);
    // 30-day tiles still render (all zeros), not hidden alongside the
    // last-session empty state.
    expect(find.text('0'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets(
    'hides the "ALL N ›" link until sessionsStreamProvider has actually '
    'emitted — no "ALL 0" flash before the real count is known',
    (tester) async {
      // A real in-memory Drift DB resolves its first `.watch()` emission
      // fast enough that a plain `pump()` can't reliably observe the
      // pre-emission frame — so `sessionsStreamProvider` is overridden here
      // with a `StreamController` this test drives by hand, giving full
      // control over exactly when (if ever) the first emission lands.
      final controller = StreamController<List<SessionListItem>>();
      addTearDown(controller.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            kiteDbProvider.overrideWithValue(db),
            sessionsStreamProvider.overrideWith((ref) => controller.stream),
          ],
          child: MaterialApp(theme: kiteDarkTheme, home: const HomeScreen()),
        ),
      );
      await tester.pump();

      // Still loading — no emission yet. Before the fix, `sessions.length`
      // defaulted to 0 here and rendered a briefly-wrong "ALL 0 ›".
      expect(find.text('ALL 0 ›'), findsNothing);
      expect(find.textContaining('ALL '), findsNothing);

      // First (genuinely empty) emission lands — the link must now appear
      // showing the confirmed count. Two pumps: one to let the
      // `StreamController` event reach the provider via a microtask, one to
      // rebuild the widget tree off the now-updated `AsyncValue`.
      controller.add(const []);
      await tester.pump();
      await tester.pump();
      expect(find.text('ALL 0 ›'), findsOneWidget);

      await _settle(tester);
    },
  );
}
