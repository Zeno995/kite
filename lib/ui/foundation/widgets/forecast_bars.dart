/// Forecast bar — ui-spec §2: bar-chart of hourly wind, inactive hours
/// `bg.raised`, "best window" hours in `signal` amber, hour labels below in
/// `text.tertiary` (promoted from the removed `text.faint` tier — see
/// tokens.dart's [KiteColors] doc). Below the chart, an optional
/// amber-bordered pill states the window verbally
/// (`BEST 15:00–18:00 · 20–26 KT`).
library;

import 'package:flutter/material.dart';

import '../tokens.dart';
import 'kite_semantics.dart';
import 'mono_label.dart';

class ForecastBars extends StatelessWidget {
  const ForecastBars({
    super.key,
    required this.colors,
    required this.values,
    this.bestWindow = const {},
    this.hourLabels,
    this.bestWindowLabel,
    this.height = 48,
    this.semanticsLabel,
  });

  final KiteColors colors;

  /// Normalized bar heights, 0..1, one per hour.
  final List<double> values;

  /// Indices into [values] that fall in the "best window" — rendered amber.
  final Set<int> bestWindow;
  final List<String>? hourLabels;

  /// e.g. `'BEST 15:00–18:00 · 20–26 KT'`.
  final String? bestWindowLabel;
  final double height;

  /// N272 — riassunto parlato della striscia, di norma `hourlyWindSummary`.
  /// `null` = grafico decorativo: viene escluso del tutto dall'albero
  /// semantico invece di restare un nodo muto nell'ordine di lettura.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final Widget chart = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (int i = 0; i < values.length; i++) ...[
                if (i > 0) const SizedBox(width: 3),
                Expanded(
                  child: FractionallySizedBox(
                    heightFactor: values[i].clamp(0, 1),
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      color: bestWindow.contains(i)
                          ? colors.signal
                          : colors.bgRaised,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (hourLabels != null) ...[
          const SizedBox(height: 9),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final label in hourLabels!)
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontSize: 9,
                    color: colors.textTertiary,
                  ),
                ),
            ],
          ),
        ],
        if (bestWindowLabel != null) ...[
          const SizedBox(height: 9),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              border: Border.all(color: colors.signal.withValues(alpha: 0.4)),
              borderRadius: BorderRadius.circular(KiteRadii.r1),
            ),
            child: MonoLabel(
                bestWindowLabel!,
                color: colors.signal,
                uppercase: false,
              ),
          ),
        ],
      ],
    );
    final String? label = semanticsLabel;
    return label == null
        ? ExcludeSemantics(child: chart)
        : SpokenAs(label: label, child: chart);
  }
}
