import 'dart:collection';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/session_providers.dart';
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
import 'package:kite/ui/foundation/widgets/kite_chips.dart';
import 'package:kite/ui/screens/session/jump_replay_screen.dart';

import 'harness/phone.dart';

import '../support/pump_localized.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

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
    child: localizedHome(
      theme: theme,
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
const Size _tallSurface = Size(402, 1400);

void _useTallSurface(WidgetTester tester) =>
    usePhoneSurface(tester, logical: _tallSurface, dpr: 1.0);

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

    // Tapping the play control starts a one-shot playback controller — must
    // run to completion and stop, never repeat, so `pumpAndSettle` below has
    // to actually terminate.
    await tester.tap(find.byKey(const Key('jumpReplayPlayButton')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(tester.widget<Text>(elapsed).data, '2.94 S');
    // Tornato in pausa a fine corsa: l'etichetta dice di nuovo cosa fa il
    // prossimo tocco.
    expect(find.text('▶ PLAY'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('il playback usa il rate selezionato nel controllo, non quello successivo', (
    tester,
  ) async {
    _useTallSurface(tester);
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<KiteSegmentedControl>(
            find.byKey(const Key('jumpReplayRateControl')),
          )
          .selectedIndex,
      0,
    );

    await tester.tap(find.byKey(const Key('jumpReplayPlayButton')));
    await tester.pump();

    // 2940ms a 0.25× = 11760ms totali: metà corsa = apice, 1.47 S.
    await tester.pump(const Duration(milliseconds: 5880));
    expect(
      tester.widget<Text>(find.byKey(const Key('jumpReplayElapsedLabel'))).data,
      '1.47 S',
    );

    await tester.pumpAndSettle();
    await _settle(tester);
  });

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

  testWidgets('A104: scrub durante l\'entrance prende subito il comando dell\'arco', (
    tester,
  ) async {
    _useTallSurface(tester);
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
    // Solo 400ms: l'entrance (1400ms) è ancora in corso.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.drag(
      find.byKey(const Key('jumpReplayScrubTrack')),
      const Offset(-400, 0),
    );
    await tester.pump();

    final Finder elapsed = find.byKey(const Key('jumpReplayElapsedLabel'));
    expect(tester.widget<Text>(elapsed).data, '0.00 S');

    // L'entrance ha ceduto il comando all'istante: numerale e arco sono già
    // fuori dal ramo "reveal automatico" (il numerale, che ne condivide la
    // curva, è al valore finale invece che a metà count-up).
    expect(find.text('8.96'), findsOneWidget);

    // E NON continua per conto suo fino a fine entrance.
    await tester.pump(const Duration(milliseconds: 1200));
    expect(tester.widget<Text>(elapsed).data, '0.00 S');
    expect(find.text('8.96'), findsOneWidget);

    await tester.pumpAndSettle();
    await _settle(tester);
  });

  testWidgets('A105: il pulsante mette in pausa e i rate sono un controllo separato', (
    tester,
  ) async {
    _useTallSurface(tester);
    final SemanticsHandle handle = tester.ensureSemantics();
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
    await tester.pumpAndSettle();

    final Finder play = find.byKey(const Key('jumpReplayPlayButton'));
    final Finder rates = find.byKey(const Key('jumpReplayRateControl'));
    final Finder elapsed = find.byKey(const Key('jumpReplayElapsedLabel'));

    expect(tester.widget<KiteSegmentedControl>(rates).selectedIndex, 0); // 0.25×
    expect(find.text('▶ PLAY'), findsOneWidget);

    expect(find.bySemanticsLabel('Play'), findsOneWidget);

    await tester.tap(play);
    await tester.pump();
    expect(find.text(_en.jumpReplayPauseCta), findsOneWidget);
    // VoiceOver deve annunciare cosa fa il prossimo tocco, non lo stato.
    expect(find.bySemanticsLabel('Pause'), findsOneWidget);

    // 2940ms di airtime a 0.25× = 11760ms totali: a metà siamo all'apice.
    await tester.pump(const Duration(milliseconds: 5880));
    expect(tester.widget<Text>(elapsed).data, '1.47 S');

    // Secondo tap = PAUSA (prima ripartiva al rate successivo).
    await tester.tap(play);
    await tester.pump();
    expect(find.text('▶ PLAY'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 3000));
    expect(tester.widget<Text>(elapsed).data, '1.47 S');

    // Il rate si sceglie, non si cicla: resta quello selezionato.
    await tester.tap(find.text('1×'));
    await tester.pump();
    expect(tester.widget<KiteSegmentedControl>(rates).selectedIndex, 2);

    handle.dispose();
    await tester.pumpAndSettle();
    await _settle(tester);
  });

  testWidgets(
    'ui-spec §1.7: la ripresa oltre l\'apice non fa scattare un tick aptico fantasma',
    (tester) async {
      _useTallSurface(tester);
      final List<String> haptics = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add('${call.arguments}');
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      await seedDevDataIfEmpty(db);
      await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
      await tester.pumpAndSettle();

      final Finder play = find.byKey(const Key('jumpReplayPlayButton'));

      await tester.tap(play);
      await tester.pump();
      // 2940ms a 0.25× = 11760ms di corsa: a 7000ms l'apice (5880ms) è
      // passato e il tick aptico è già scattato una volta sola.
      await tester.pump(const Duration(milliseconds: 7000));
      expect(haptics, <String>['HapticFeedbackType.lightImpact']);

      // Pausa dopo l'apice, poi PLAY: la ripresa NON è un apice, quindi il
      // primo callback del controller non deve vibrare.
      await tester.tap(play);
      await tester.pump();
      haptics.clear();
      await tester.tap(play);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        haptics,
        isEmpty,
        reason: 'il tick aptico deve stare all\'apice, non alla ripresa',
      );

      await tester.pumpAndSettle();
      await _settle(tester);
    },
  );

  testWidgets('A106: Share è disabilitato, non un handler vuoto che finge', (
    tester,
  ) async {
    _useTallSurface(tester);
    final SemanticsHandle handle = tester.ensureSemantics();
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.bySemanticsLabel('Share')),
      matchesSemantics(
        label: 'Share',
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
      ),
    );
    handle.dispose();
    await _settle(tester);
  });

  testWidgets('N70: "Jump not found." ha comunque un Close', (tester) async {
    _useTallSurface(tester);
    final SemanticsHandle handle = tester.ensureSemantics();
    await seedDevDataIfEmpty(db);
    // dev-seed-wing-pb ha 1 salto: l'indice 7 non esiste.
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 7));
    await tester.pumpAndSettle();

    expect(find.text(_en.jumpNotFound), findsOneWidget);
    expect(find.byKey(const Key('jumpReplayCloseButton')), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Close')),
      matchesSemantics(
        label: 'Close',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
    await _settle(tester);
  });

  testWidgets('N279: numerale a due cifre con 1.6× resta intero, nessun overflow', (
    tester,
  ) async {
    usePhoneSurface(tester, logical: kSmallPhoneLogicalSize, dpr: 2.0);
    useTextScale(tester, 1.6);
    await db.sessionDao.insertFullSession(
      summary: SessionSummary(
        id: 'big-jump',
        sport: Sport.kite,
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
            airtimeMs: 3200,
            heightM: 12.40,
            landingPeakG: 1.8,
          ),
        ],
        maneuvers: [],
        foil: null,
        issues: [],
      ),
      cleanedTrack: const [],
      spotName: 'Big Air Spot',
    );
    await tester.pumpWidget(_appWith(db, 'big-jump', 0));
    await tester.pumpAndSettle();

    // N279: il numerale da 90px non veniva rimpicciolito. A 1.6× "12.40"
    // andava a capo su 3 righe e lo `Stack(clipBehavior: Clip.hardEdge)`
    // ne nascondeva due — nessuna eccezione, solo cifre sparite. `getRect`
    // applica la trasformazione del FittedBox, quindi misura il rettangolo
    // davvero dipinto.
    expect(find.text('12.40'), findsOneWidget);
    final Rect numeral = tester.getRect(find.text('12.40'));
    // Una riga sola: `fontSize` × `TextStyle.height` × text scale.
    expect(numeral.height, lessThanOrEqualTo(90 * 0.82 * 1.6 + 1));
    expect(numeral.left, greaterThanOrEqualTo(20.0 - 0.5));
    expect(
      numeral.right,
      lessThanOrEqualTo(kSmallPhoneLogicalSize.width - 20.0 + 0.5),
    );
    expectNoOverflow(tester);
    await _settle(tester);
  });

  testWidgets('N289: con Reduce Motion il valore finale è già lì al primo frame', (
    tester,
  ) async {
    _useTallSurface(tester);
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [kiteDbProvider.overrideWithValue(db)],
        child: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: localizedHome(
            home: const JumpReplayScreen(
              sessionId: 'dev-seed-wing-pb',
              jumpIndex: 0,
            ),
          ),
        ),
      ),
    );
    // Pump a durata zero: il tempo del clock di test non avanza, quindi
    // nessun controller di animazione può ticchettare. Se il numerale è già
    // al valore finale è perché Reduce Motion lo ha piazzato lì, non perché
    // un count-up è arrivato in fondo.
    for (int i = 0; i < 10 && find.text('METRES').evaluate().isEmpty; i++) {
      await tester.pump();
    }
    expect(find.text('METRES'), findsOneWidget, reason: 'dati risolti');

    expect(find.text('8.96'), findsOneWidget);
    expect(find.text('0.00'), findsNothing);
    await tester.pumpAndSettle();
    await _settle(tester);
  });

  testWidgets('N283: lo scrub è un vero slider VoiceOver (value + increase/decrease)', (
    tester,
  ) async {
    _useTallSurface(tester);
    final SemanticsHandle handle = tester.ensureSemantics();
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.bySemanticsLabel('Scrub jump replay')).value,
      _en.a11yScrubValue('2.94', '2.94'),
    );

    tester.semantics.decrease(
      find.semantics.byLabel('Scrub jump replay'),
    );
    await tester.pumpAndSettle();

    // 1/30 di 2.94 s indietro.
    expect(
      tester.widget<Text>(find.byKey(const Key('jumpReplayElapsedLabel'))).data,
      '2.84 S',
    );
    handle.dispose();
    await _settle(tester);
  });

  testWidgets('N255: i tick di animazione non riscandiscono le sessioni', (
    tester,
  ) async {
    _useTallSurface(tester);
    await seedDevDataIfEmpty(db);
    // Archivio sintetico ma realistico (200 sessioni × 5 salti): la
    // scansione di `previousBestExcludingJump` deve girare una volta sola.
    final _CountingSessions counting = _CountingSessions([
      for (int s = 0; s < 200; s++)
        SessionListItem(
          id: 'archive-$s',
          sport: Sport.wing,
          startedAt: DateTime(2026, 1, 1).add(Duration(days: s)),
          durationS: 3600,
          spotName: null,
          spotId: null,
          feeling: null,
          metrics: SessionMetrics(
            speed: const SpeedStats(
              maxSpeedMs: 0,
              avgMovingSpeedMs: 0,
              distanceM: 0,
              movingTimeS: 0,
            ),
            jumps: [
              for (int j = 0; j < 5; j++)
                Jump(
                  tTakeoffMs: j * 60000,
                  airtimeMs: 2000,
                  heightM: 5.0 + j * 0.1,
                  landingPeakG: 1.8,
                ),
            ],
            maneuvers: const [],
            foil: null,
            issues: const [],
          ),
          visibility: 'private',
          syncStatus: 'local',
          syncError: null,
          publishedAt: null,
          fingerprint: s,
        ),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          kiteDbProvider.overrideWithValue(db),
          sessionsStreamProvider.overrideWith(
            (Ref ref) => Stream<List<SessionListItem>>.value(counting),
          ),
        ],
        child: localizedHome(
          home: const JumpReplayScreen(
            sessionId: 'dev-seed-wing-pb',
            jumpIndex: 0,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final int afterLoad = counting.reads;
    expect(
      afterLoad,
      greaterThan(0),
      reason: 'le stats derivate girano almeno una volta',
    );

    // 30 frame di scrub: nessuna nuova scansione dell'archivio.
    for (int i = 0; i < 30; i++) {
      await tester.drag(
        find.byKey(const Key('jumpReplayScrubTrack')),
        const Offset(-4, 0),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(counting.reads, afterLoad);

    await tester.pumpAndSettle();
    await _settle(tester);
  });
}

/// Lista che conta gli accessi per elemento: se le stats derivate
/// (`previousBestExcludingJump`) venissero ricalcolate a ogni tick, questo
/// contatore crescerebbe a ogni frame (N255).
class _CountingSessions extends ListBase<SessionListItem> {
  _CountingSessions(this._inner);

  final List<SessionListItem> _inner;
  int reads = 0;

  @override
  int get length => _inner.length;

  @override
  set length(int value) => throw UnsupportedError('read-only');

  @override
  SessionListItem operator [](int index) {
    reads++;
    return _inner[index];
  }

  @override
  void operator []=(int index, SessionListItem value) =>
      throw UnsupportedError('read-only');
}
