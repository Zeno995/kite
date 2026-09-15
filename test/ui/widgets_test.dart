import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/ui/foundation/icons.dart';
import 'package:kite/ui/foundation/tokens.dart';
import 'package:kite/ui/foundation/widgets/back_chevron.dart';
import 'package:kite/ui/foundation/widgets/delta_chip.dart';
import 'package:kite/ui/foundation/widgets/grade_badge.dart';
import 'package:kite/ui/foundation/widgets/kite_buttons.dart';
import 'package:kite/ui/foundation/widgets/kite_chips.dart';
import 'package:kite/ui/foundation/widgets/kite_toggle.dart';
import 'package:kite/ui/foundation/widgets/metric_tile.dart';
import 'package:kite/ui/foundation/widgets/spark_arc.dart';
import 'package:kite/ui/foundation/widgets/step_indicator.dart';
import 'package:kite/ui/foundation/widgets/tolerance_note.dart';

import '../support/pump_localized.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

const KiteColors _colors = KiteColors.dark;

Widget _wrap(Widget child) =>
    localizedHome(home: Scaffold(body: Center(child: child)));

void main() {
  group('MetricTile', () {
    testWidgets('plain variant renders value + label, min-height >= 64', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          MetricTile.plain(
            colors: _colors,
            value: '42:10',
            label: 'FOIL TIME · 71%',
          ),
        ),
      );

      expect(find.text('42:10'), findsOneWidget);
      expect(find.text('FOIL TIME · 71%'), findsOneWidget);
      final Size size = tester.getSize(find.byType(MetricTile));
      expect(size.height, greaterThanOrEqualTo(64));
    });

    testWidgets(
      'delta variant renders value+unit, delta, and label, min-height >= 64',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            MetricTile.delta(
              colors: _colors,
              value: '27.4',
              unit: 'KT',
              label: 'TOP SPEED',
              deltaValue: '1.2',
              deltaDirection: DeltaDirection.up,
            ),
          ),
        );

        expect(find.text('27.4KT', findRichText: true), findsOneWidget);
        expect(find.text('▲ 1.2'), findsOneWidget);
        expect(find.text('TOP SPEED'), findsOneWidget);
        final Size size = tester.getSize(find.byType(MetricTile));
        expect(size.height, greaterThanOrEqualTo(64));
      },
    );

    testWidgets(
      'progress variant renders value, fraction, and label, min-height >= 64',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            MetricTile.progress(
              colors: _colors,
              value: '86',
              unit: '%',
              fraction: '12/14',
              progress: 0.86,
              label: 'GYBES LANDED',
            ),
          ),
        );

        expect(find.text('86%', findRichText: true), findsOneWidget);
        expect(find.text('12/14'), findsOneWidget);
        expect(find.text('GYBES LANDED'), findsOneWidget);
        final Size size = tester.getSize(find.byType(MetricTile));
        expect(size.height, greaterThanOrEqualTo(64));
      },
    );
  });

  testWidgets('KiteSegmentedControl invokes onChanged with the tapped index', (
    tester,
  ) async {
    int? selected;
    await tester.pumpWidget(
      _wrap(
        KiteSegmentedControl(
          colors: _colors,
          labels: const ['WEEK', 'MONTH', 'SEASON'],
          selectedIndex: 0,
          onChanged: (i) => selected = i,
        ),
      ),
    );

    expect(find.text('WEEK'), findsOneWidget);
    await tester.tap(find.text('MONTH'));
    await tester.pump();

    expect(selected, 1);
  });

  group('ToleranceNote', () {
    testWidgets('box variant shows the canonical copy', (tester) async {
      await tester.pumpWidget(_wrap(const ToleranceNote(colors: _colors)));

      expect(
        find.text(
          '${toleranceNoteHeadline(_en)}\n${toleranceNoteBody(_en)}',
          findRichText: true,
        ),
        findsOneWidget,
      );
    });

    testWidgets('inline variant shows the canonical inline copy', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(const ToleranceNote.inline(colors: _colors)),
      );

      expect(find.text(toleranceNoteInline(_en)), findsOneWidget);
    });
  });

  testWidgets(
    'GradeBadge grade C is a solid alert fill with onSignal text, never signal',
    (tester) async {
      // Fix round 1 (N274/N292 review): grade C moved from an alert@10%
      // tint (foreground `alert`) to an opaque `alert` fill (foreground
      // `onSignal`) — a translucent wash over `bgRaised`/`bgImmersive`
      // could not reach 4.5:1 in the light theme at any alpha; an opaque
      // fill is surface-independent and reaches 5.36:1 (light) / 6.36:1
      // (dark). See `grade_badge.dart`'s own comment on the `c` branch.
      await tester.pumpWidget(
        _wrap(const GradeBadge(colors: _colors, grade: JumpGrade.c)),
      );

      final Text text = tester.widget(find.text('C'));
      expect(text.style?.color, _colors.onSignal);
      expect(text.style?.color, isNot(_colors.signal));

      final Container container = tester.widget(find.byType(Container));
      final BoxDecoration decoration = container.decoration! as BoxDecoration;
      expect(decoration.color, _colors.alert);
      expect(decoration.color, isNot(_colors.signal));
    },
  );

  testWidgets('StepIndicator fills bars 1..currentStep amber, rest bg.raised', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const SizedBox(
          width: 320,
          child: StepIndicator(colors: _colors, stepCount: 4, currentStep: 2),
        ),
      ),
    );

    final List<Container> bars = tester
        .widgetList<Container>(
          find.descendant(
            of: find.byType(StepIndicator),
            matching: find.byType(Container),
          ),
        )
        .toList();

    expect(bars, hasLength(4));
    for (var i = 0; i < bars.length; i++) {
      final BoxDecoration decoration = bars[i].decoration! as BoxDecoration;
      final Color expected = i < 2 ? _colors.signal : _colors.bgRaised;
      expect(decoration.color, expected, reason: 'bar #$i');
    }
  });

  group('SparkArc', () {
    for (final progress in [0.0, 0.5, 1.0]) {
      testWidgets('paints without error at progress $progress', (tester) async {
        await tester.pumpWidget(
          _wrap(
            SizedBox(
              width: 80,
              height: 50,
              child: SparkArc(
                color: _colors.signal,
                progress: progress,
                showToleranceBand: true,
              ),
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.byType(CustomPaint), findsWidgets);
      });
    }

    testWidgets('SparkArc.apexScale scales the arc: 0 paints flat, 1 full height', (tester) async {
      for (final double scale in [0.0, 0.5, 1.0]) {
        await tester.pumpWidget(
          _wrap(SizedBox(width: 80, height: 50, child: SparkArc(color: _colors.measure, apexScale: scale))),
        );
        expect(tester.takeException(), isNull);
        expect(tester.widget<SparkArc>(find.byType(SparkArc)).apexScale, scale);
      }
    });
  });

  testWidgets('KitePrimaryButton has min height >= 48', (tester) async {
    await tester.pumpWidget(
      _wrap(
        SizedBox(
          width: 200,
          child: KitePrimaryButton(
            colors: _colors,
            label: 'Continue',
            onPressed: () {},
          ),
        ),
      ),
    );

    expect(find.text('CONTINUE'), findsOneWidget);
    final Size size = tester.getSize(find.byType(KitePrimaryButton));
    expect(size.height, greaterThanOrEqualTo(48));
  });

  testWidgets(
    'KiteToggle has a >= 48x48 tap target even though the pill is 42x26, and toggles on tap',
    (tester) async {
      bool? newValue;
      await tester.pumpWidget(
        _wrap(
          KiteToggle(
            colors: _colors,
            value: false,
            onChanged: (v) => newValue = v,
          ),
        ),
      );

      final Size size = tester.getSize(find.byType(KiteToggle));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));

      await tester.tap(find.byType(KiteToggle));
      await tester.pump();
      expect(newValue, true);
    },
  );

  testWidgets('KiteIcon renders every required icon without error', (
    tester,
  ) async {
    final List<Widget> icons = [
      KiteIcon.kiteLogo(),
      KiteIcon.kiteMark(),
      KiteIcon.wing(),
      KiteIcon.foil(),
      KiteIcon.jump(),
      KiteIcon.wind(),
      KiteIcon.speed(),
      KiteIcon.spot(),
      KiteIcon.trends(),
      KiteIcon.leaderboard(),
      KiteIcon.community(),
      KiteIcon.coach(),
      KiteIcon.quiver(),
      KiteIcon.gpsLock(),
      KiteIcon.waterLock(),
      KiteIcon.airtime(),
      KiteIcon.pumpRate(),
      KiteIcon.chevronBack(),
      KiteIcon.chevronRight(),
      KiteIcon.close(),
      KiteIcon.search(),
      KiteIcon.filter(),
      KiteIcon.gear(),
      KiteIcon.share(),
      KiteIcon.send(),
      KiteIcon.plus(),
      KiteIcon.more(),
    ];

    await tester.pumpWidget(_wrap(Wrap(children: icons)));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(KiteIcon), findsNWidgets(icons.length));
  });

  testWidgets('KitePrimaryButton light usa onSignal (bianco) sul fondo ambra', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        KitePrimaryButton(
          colors: KiteColors.light,
          label: 'Continue',
          onPressed: () {},
        ),
      ),
    );
    final Text label = tester.widget<Text>(find.text('CONTINUE'));
    expect(label.style?.color, KiteColors.light.onSignal);
    expect(KiteColors.light.onSignal, const Color(0xFFFFFFFF));
  });

  group('a11y dei controlli condivisi (E6.16)', () {
    testWidgets('N271: KiteToggle ha label, stato toggled e azione di tap', (
      tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      bool value = false;
      await tester.pumpWidget(
        _wrap(
          StatefulBuilder(
            builder: (BuildContext context, StateSetter setState) => KiteToggle(
              colors: _colors,
              value: value,
              semanticLabel: 'Apple Health',
              onChanged: (bool v) => setState(() => value = v),
            ),
          ),
        ),
      );

      expect(
        tester.getSemantics(find.byType(KiteToggle)),
        isSemantics(
          label: 'Apple Health',
          isToggled: false,
          isEnabled: true,
          hasEnabledState: true,
          hasToggledState: true,
          hasTapAction: true,
        ),
      );

      await tester.tap(find.byType(KiteToggle));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.byType(KiteToggle)),
        isSemantics(label: 'Apple Health', isToggled: true),
      );
      handle.dispose();
    });

    testWidgets('N271: un KiteToggle bloccato (onChanged null) si annuncia disabilitato', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _wrap(
          const KiteToggle(colors: _colors, value: true, onChanged: null, semanticLabel: 'Location'),
        ),
      );
      expect(
        tester.getSemantics(find.byType(KiteToggle)),
        isSemantics(label: 'Location', isToggled: true, isEnabled: false, hasEnabledState: true),
      );
      handle.dispose();
    });

    testWidgets('N276/N284: KiteChip è alto >= 48 e dichiara selected, non solo il colore', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 320,
            child: KiteFilterRow(
              colors: _colors,
              labels: const ['HEIGHT', 'AIRTIME'],
              selectedIndex: 1,
              onChanged: (_) {},
            ),
          ),
        ),
      );

      expect(tester.getSize(find.byType(KiteChip).first).height, greaterThanOrEqualTo(48));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));

      expect(
        tester.getSemantics(find.byType(KiteChip).at(1)),
        isSemantics(label: 'AIRTIME', isButton: true, isSelected: true, hasTapAction: true),
      );
      expect(
        tester.getSemantics(find.byType(KiteChip).first),
        isSemantics(label: 'HEIGHT', isSelected: false),
      );
      // Il chip resta disegnato 28px: cresce solo l'area toccabile.
      expect(find.text('HEIGHT'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('N284: il segmento attivo di KiteSegmentedControl si annuncia selected', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 320,
            child: KiteSegmentedControl(
              colors: _colors,
              labels: const ['WEEK', 'MONTH'],
              selectedIndex: 0,
              onChanged: (_) {},
            ),
          ),
        ),
      );

      expect(
        tester.getSemantics(find.text('WEEK')),
        isSemantics(label: 'WEEK', isButton: true, isSelected: true, hasTapAction: true),
      );
      expect(
        tester.getSemantics(find.text('MONTH')),
        isSemantics(label: 'MONTH', isSelected: false),
      );
      handle.dispose();
    });

    testWidgets('N286: StepIndicator annuncia a che passo siamo', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _wrap(
          const SizedBox(
            width: 300,
            child: StepIndicator(colors: _colors, stepCount: 4, currentStep: 2),
          ),
        ),
      );
      expect(find.bySemanticsLabel('Step 2 of 4'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('N28: BackChevron semantics label follows the locale', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await pumpLocalized(
        tester,
        locale: const Locale('it'),
        home: Scaffold(body: BackChevron(colors: _colors, onTap: () {})),
      );
      expect(find.bySemanticsLabel('Indietro'), findsOneWidget);
      handle.dispose();
    });
  });
}
