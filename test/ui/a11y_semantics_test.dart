import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/domain/community_models.dart';
import 'package:kite/domain/weather_utils.dart';
import 'package:kite/ui/foundation/tokens.dart';
import 'package:kite/ui/foundation/widgets/delta_chip.dart';
import 'package:kite/ui/foundation/widgets/forecast_bars.dart';
import 'package:kite/ui/foundation/widgets/kite_semantics.dart';
import 'package:kite/ui/foundation/widgets/metric_tile.dart';
import 'package:kite/ui/foundation/widgets/mono_label.dart';
import 'package:kite/ui/foundation/widgets/wind_rose.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

const KiteColors _colors = KiteColors.dark;

Widget _wrap(Widget child) =>
    MaterialApp(home: Scaffold(body: Center(child: child)));

const List<HourlyForecast> _hours = [
  HourlyForecast(hourLabel: '08:00', windKt: 12, isBestWindow: false),
  HourlyForecast(hourLabel: '09:00', windKt: 14, isBestWindow: true),
  HourlyForecast(hourLabel: '10:00', windKt: 16, isBestWindow: true),
];

void main() {
  testWidgets('N272: ForecastBars col riassunto lo espone; senza riassunto sparisce dall\'ordine di lettura', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _wrap(
        SizedBox(
          width: 300,
          child: ForecastBars(
            colors: _colors,
            values: const [0.5, 0.8, 1.0],
            bestWindow: const {1, 2},
            semanticsLabel: hourlyWindSummary(_hours),
          ),
        ),
      ),
    );
    expect(
      find.bySemanticsLabel(
        'Vento orario: 08:00 12 nodi, 09:00 14 nodi, 10:00 16 nodi. '
        'Finestra migliore 09:00–10:00.',
      ),
      findsOneWidget,
    );

    await tester.pumpWidget(
      _wrap(
        const SizedBox(
          width: 300,
          child: ForecastBars(colors: _colors, values: [0.5, 0.8, 1.0]),
        ),
      ),
    );
    expect(find.bySemanticsLabel(RegExp('Vento')), findsNothing);
    handle.dispose();
  });

  testWidgets('N272/N281: WindRose annuncia direzione e gradi, MetricTile.progress non raddoppia label e valore', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _wrap(
        WindRose(
          colors: _colors,
          directionDegrees: 157,
          semanticsLabel: windRoseSummary(dirLabel: 'SSE', dirDeg: 157),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Vento da SSE, 157 gradi.'), findsOneWidget);

    await tester.pumpWidget(
      _wrap(
        MetricTile.progress(
          colors: _colors,
          value: '71',
          fraction: '71%',
          progress: 0.71,
          label: 'Foil time',
        ),
      ),
    );
    // Fix round 1 — N281: il tile progress non si legge due volte. La barra
    // è una ridondanza visiva di numeri già scritti come testo ('71', '71%',
    // 'FOIL TIME'): etichettarla faceva annunciare la caption due volte e il
    // valore due volte ('71%' come testo, '71 per cento' come progressBar).
    // Ora la barra è fuori dall'albero, i suoi dati restano dentro.
    expect(find.bySemanticsLabel(RegExp('foil time', caseSensitive: false)), findsOneWidget);
    expect(find.bySemanticsLabel('71'), findsOneWidget);
    expect(find.bySemanticsLabel('71%'), findsOneWidget);
    final SemanticsNode barNode = tester.getSemantics(find.byType(LinearProgressIndicator));
    expect(barNode.label, isNot(contains('Foil time')));
    expect(barNode.value, isEmpty);
    handle.dispose();
  });

  testWidgets('N282: DeltaChip non si legge "black up-pointing triangle"', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _wrap(const DeltaChip(colors: _colors, value: '1.2', direction: DeltaDirection.up)),
    );
    expect(find.bySemanticsLabel('in aumento di 1.2'), findsOneWidget);
    expect(find.bySemanticsLabel('▲ 1.2'), findsNothing);

    await tester.pumpWidget(
      _wrap(const DeltaChip(colors: _colors, value: '0.4', direction: DeltaDirection.down)),
    );
    expect(find.bySemanticsLabel('in calo di 0.4'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('N287: KiteScreenTitle e MonoLabel(isHeader) sono intestazioni, le caption no', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _wrap(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            KiteScreenTitle('History', color: _colors.textPrimary),
            MonoLabel('Settings', color: _colors.textTertiary, isHeader: true),
            MonoLabel('Foil time', color: _colors.textTertiary),
          ],
        ),
      ),
    );
    expect(tester.getSemantics(find.text(_en.historyTitle)), isSemantics(isHeader: true));
    expect(tester.getSemantics(find.text(_en.profileSettingsCaption)), isSemantics(isHeader: true));
    expect(tester.getSemantics(find.text(_en.metricFoilTime)), isSemantics(isHeader: false));
    handle.dispose();
  });

  testWidgets('N281: SpokenAs sostituisce il contenuto invece di anteporsi, e porta la propria azione', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    bool tapped = false;
    await tester.pumpWidget(
      _wrap(
        SpokenAs(
          label: 'Step back',
          onTap: () => tapped = true,
          child: const Text('◂◂'),
        ),
      ),
    );

    expect(find.bySemanticsLabel('Step back'), findsOneWidget);
    // Il difetto era esattamente questo: label + testo figlio concatenati.
    expect(find.bySemanticsLabel('Step back ◂◂'), findsNothing);

    expect(
      tester.getSemantics(find.text('◂◂')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    tester.semantics.tap(find.semantics.byLabel('Step back'));
    expect(tapped, isTrue);
    handle.dispose();
  });
}
