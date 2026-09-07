import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/dev/dev_seed.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/metrics/speed_stats.dart';
import 'package:kite/metrics/thresholds.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/foundation/tokens.dart';
import 'package:kite/ui/foundation/widgets/grade_badge.dart';
import 'package:kite/ui/screens/session/jump_replay_screen.dart';

/// Same rationale as `session_detail_test.dart` — `JumpReplayScreen` reads
/// `sessionDetailProvider`/`sessionsStreamProvider`, both layered on Drift's
/// `.watch()`, so only `kiteDbProvider` needs overriding. No go_router
/// ancestor: the close button's `context.pop()`/`context.go()` only runs
/// inside its `onTap`, never during build, and none of these tests tap it.
Widget _appWith(
  KiteDb db,
  String sessionId,
  int jumpIndex, {
  ThemeData? theme,
}) {
  return ProviderScope(
    overrides: [kiteDbProvider.overrideWithValue(db)],
    child: MaterialApp(
      theme: theme ?? kiteDarkTheme,
      home: JumpReplayScreen(sessionId: sessionId, jumpIndex: jumpIndex),
    ),
  );
}

/// `JumpReplayScreen` holds a live `sessionsStreamProvider`/
/// `sessionDetailProvider` subscription (Drift's `.watch()` under the hood).
/// See `session_detail_test.dart`'s identical helper for why this explicit
/// teardown pump is required — `flutter_test` asserts no pending `Timer`
/// exists once a test body returns, and the stream's `StreamQueryStore`
/// teardown timer only fires once the widget tree is actually disposed and a
/// frame elapses time afterwards.
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

/// The full immersive screen (90px numeral + 230px chart + scrub/transport
/// + 3-up stats + footnote) is taller than `flutter_test`'s default 800×600
/// surface — without this, widgets below the fold report a valid [Finder]
/// but their centre falls outside the render view, so `tester.tap`/`drag`
/// silently miss (a `warnIfMissed` warning, not a thrown error). A tall
/// logical surface matching an iPhone's own aspect ratio avoids relying on
/// `ensureVisible` scroll-into-view for every interactive widget below the
/// chart.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(402, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

/// Inserts a single-jump session with a hard landing (grade C, `landingPeakG`
/// over `kHardLandingG`) directly via the DAO — bypassing `analyzeSession`
/// entirely, same technique `session_detail_test.dart`'s "no-track-session"
/// case uses for a synthetic edge case the dev seed never produces (none of
/// the 4 seeded sessions land a grade-C jump).
Future<void> _insertGradeCSession(KiteDb db) async {
  await db.sessionDao.insertFullSession(
    summary: SessionSummary(
      id: 'grade-c-session',
      sport: Sport.kite,
      startedAt: DateTime(2026, 1, 1, 10),
      durationS: 600,
    ),
    metrics: SessionMetrics(
      speed: const SpeedStats(
        maxSpeedMs: 0,
        avgMovingSpeedMs: 0,
        distanceM: 0,
        movingTimeS: 0,
      ),
      jumps: [
        Jump(
          tTakeoffMs: 5000,
          airtimeMs: 2000,
          heightM: 5.0,
          landingPeakG: kHardLandingG + 0.5,
        ),
      ],
      maneuvers: const [],
      foil: null,
      issues: const [],
    ),
    cleanedTrack: const [],
    spotName: 'Hard Landing Spot',
  );
}

void main() {
  late KiteDb db;

  setUp(() {
    db = KiteDb(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets('renders the giant numeral + "JUMP N OF M" for a fake session '
      '(provider override)', (tester) async {
    _useTallSurface(tester);
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
    await tester.pumpAndSettle();

    // dev-seed-wing-pb semina il salto campione di ui-spec §3 3.2: uno
    // solo, 2.94 S di airtime (lib/dev/dev_seed.dart). L'altezza mostrata è
    // 8.96 e non gli 8.42 seminati perché `jump_refiner.dart` fonde la
    // stima barometrica con la balistica dei 2940 ms di volo.
    expect(find.text('8.96'), findsOneWidget);
    expect(find.text('JUMP 1 OF 1'), findsOneWidget);

    // Entrance is a fixed 1400ms timeline that runs once and stops — no
    // infinite ticker left behind for `pumpAndSettle` to time out on.
    expect(tester.takeException(), isNull);

    await _settle(tester);
  });

  testWidgets('caption describes the arc as stylised, not a sensor reconstruction (N178)', (tester) async {
    _useTallSurface(tester);
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
    await tester.pumpAndSettle();

    expect(find.textContaining('reconstructed'), findsNothing);
    expect(find.textContaining('Stylised arc from measured height and airtime'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets(
    'shows the previous-best strikethrough + "NEW PB" label only when this '
    'jump is the all-time PB',
    (tester) async {
      _useTallSurface(tester);
      await seedDevDataIfEmpty(db);

      // Case A: dev-seed-wing-pb's 8.96 M jump IS the all-time max across
      // every seeded session (next best is 7.94 M) — an honest PB, so the
      // strikethrough row + "NEW PB +1.03 M" label (§1.7 New-PB sweep, which
      // runs once the entrance settles) must show once fully settled.
      await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
      await tester.pumpAndSettle();

      expect(find.text('7.94 PREVIOUS BEST'), findsOneWidget);
      expect(find.text('NEW PB +1.03 M'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _settle(tester);

      // Case B: dev-seed-kite-1's 6.06 M jump is NOT the all-time max
      // (8.96 M exists in another session) — the row must be hidden
      // entirely, not shown with a wrong/negative delta.
      await tester.pumpWidget(_appWith(db, 'dev-seed-kite-1', 0));
      await tester.pumpAndSettle();

      expect(find.text('6.06'), findsOneWidget);
      expect(find.textContaining('PREVIOUS BEST'), findsNothing);
      expect(find.textContaining('NEW PB'), findsNothing);

      await _settle(tester);
    },
  );

  testWidgets('scrub drag updates the elapsed label', (tester) async {
    _useTallSurface(tester);
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
    await tester.pumpAndSettle();

    // Settled state defaults to fully-drawn (elapsed == total airtime),
    // continuous with where the entrance timeline leaves the arc.
    final Finder elapsed = find.byKey(const Key('jumpReplayElapsedLabel'));
    expect(elapsed, findsOneWidget);
    expect(tester.widget<Text>(elapsed).data, '2.94 S');

    await tester.drag(
      find.byKey(const Key('jumpReplayScrubTrack')),
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();

    expect(tester.widget<Text>(elapsed).data, isNot('2.94 S'));
    expect(tester.takeException(), isNull);

    await _settle(tester);
  });

  testWidgets(
    'grade C jump paints without error and shows the red-tinted grade',
    (tester) async {
      _useTallSurface(tester);
      await _insertGradeCSession(db);
      await tester.pumpWidget(_appWith(db, 'grade-c-session', 0));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(CustomPaint), findsWidgets);

      final Finder badgeFinder = find.byType(GradeBadge);
      expect(badgeFinder, findsOneWidget);
      expect(tester.widget<GradeBadge>(badgeFinder).grade, JumpGrade.c);

      await _settle(tester);
    },
  );

  testWidgets('playback runs to completion and pumpAndSettle terminates '
      '(no infinite tickers)', (tester) async {
    _useTallSurface(tester);
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
    await tester.pumpAndSettle();

    // Step back first so elapsed is no longer at the default "fully
    // drawn" state — proves the play tap below actually re-drives it,
    // rather than the assertion trivially matching the resting value.
    await tester.tap(
      find.byWidgetPredicate((w) => w is Text && w.data == '◂◂'),
    );
    await tester.pump();
    final Finder elapsed = find.byKey(const Key('jumpReplayElapsedLabel'));
    expect(tester.widget<Text>(elapsed).data, isNot('2.94 S'));

    // Tapping the play control starts a one-shot playback controller (arc
    // redraw at the next cycled rate) — must run to completion and stop,
    // never repeat, so `pumpAndSettle` below has to actually terminate.
    await tester.tap(find.textContaining('▶'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(tester.widget<Text>(elapsed).data, '2.94 S');

    await _settle(tester);
  });

  testWidgets(
    'first tap plays at the CURRENTLY displayed rate (0.25×), not the '
    'next one in the cycle',
    (tester) async {
      _useTallSurface(tester);
      await seedDevDataIfEmpty(db);
      await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
      await tester.pumpAndSettle();

      // Confirm the visible rate before tapping — this is the rate the
      // user actually pressed.
      expect(find.text('▶ 0.25× SLOW'), findsOneWidget);

      await tester.tap(find.textContaining('▶'));
      // Apply the tap's setState (rate label advances, scrub resets to 0)
      // without advancing the fake clock yet.
      await tester.pump();

      final Finder elapsed = find.byKey(const Key('jumpReplayElapsedLabel'));

      // dev-seed-wing-pb airtime is exactly 2940ms, so at the correct 0.25×
      // rate the full-playback duration is exactly 2940/0.25 = 11760ms.
      // Pumping exactly half that (5880ms) must land exactly at the arc's
      // halfway point (elapsed == apex == 1.47 S). Were the pre-fix bug
      // still present (playing at the *next* rate, 0.5×, whose duration is
      // only 5880ms total) the same 5880ms would already read the FULL
      // airtime (2.94 S) — a different, distinguishing value.
      await tester.pump(const Duration(milliseconds: 5880));
      expect(tester.widget<Text>(elapsed).data, '1.47 S');

      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.widget<Text>(elapsed).data, '2.94 S');

      await _settle(tester);
    },
  );

  testWidgets(
    'stays on the dark immersive palette even under the app-wide LIGHT '
    'theme — never near-black text on the near-black bg.immersive stage',
    (tester) async {
      _useTallSurface(tester);
      await seedDevDataIfEmpty(db);
      // The regression this guards: `context.kiteColors` resolves off
      // `Theme.of(context).brightness`, so mounting this screen under the
      // device's light theme used to hand back `KiteColors.light` — whose
      // `textPrimary`/`signal` are near-black, rendered on this screen's
      // always-near-black `bgImmersive` stage (#07090B). tokens.dart's own
      // doc comment on `bgImmersive` says this screen must stay dark
      // regardless of app theme, "the same convention video players use".
      await tester.pumpWidget(
        _appWith(db, 'dev-seed-wing-pb', 0, theme: kiteLightTheme),
      );
      await tester.pumpAndSettle();

      // Scaffold itself must still be the dark immersive stage, not the
      // light theme's `bg.ink`.
      final Scaffold scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, KiteColors.dark.bgImmersive);

      // The giant height numeral is styled with `colors.signal` — under the
      // (pre-fix) light palette that's `KiteColors.light.signal`
      // (#B87500, a dark amber meant for a light background), which reads
      // as barely-visible dark-on-near-black here. It must stay the DARK
      // palette's signal (#FFC24B) regardless of the ambient app theme.
      final Text numeral = tester.widget<Text>(find.text('8.96'));
      expect(numeral.style?.color, KiteColors.dark.signal);
      expect(numeral.style?.color, isNot(KiteColors.light.signal));

      await _settle(tester);
    },
  );

  testWidgets(
    'first-ever PB (nothing to compare against) shows the plain "NEW PB" '
    'tag, no strikethrough/delta — same uniform edge-case treatment as '
    'Session Detail',
    (tester) async {
      _useTallSurface(tester);
      // A completely empty DB (no dev seed, no other session anywhere) —
      // this jump is trivially the all-time best since there's nothing else
      // to compare it against (`_previousBestExcludingThisJump` returns
      // `null`). Before the "1d cleanup" fix this rendered no PB indication
      // at all; it must now match Session Detail's plain "New PB" tag.
      await db.sessionDao.insertFullSession(
        summary: SessionSummary(
          id: 'first-ever-pb-session',
          sport: Sport.wing,
          startedAt: DateTime(2026, 1, 1, 10),
          durationS: 600,
        ),
        metrics: const SessionMetrics(
          speed: SpeedStats(
            maxSpeedMs: 0,
            avgMovingSpeedMs: 0,
            distanceM: 0,
            movingTimeS: 0,
          ),
          jumps: [
            Jump(
              tTakeoffMs: 1000,
              airtimeMs: 2000,
              heightM: 5.0,
              landingPeakG: 1.8,
            ),
          ],
          maneuvers: [],
          foil: null,
          issues: [],
        ),
        cleanedTrack: const [],
        spotName: 'First Ever Spot',
      );

      await tester.pumpWidget(_appWith(db, 'first-ever-pb-session', 0));
      await tester.pumpAndSettle();

      expect(find.text('NEW PB'), findsOneWidget);
      expect(find.textContaining('NEW PB +'), findsNothing);
      expect(find.textContaining('PREVIOUS BEST'), findsNothing);
      expect(tester.takeException(), isNull);

      await _settle(tester);
    },
  );
}
