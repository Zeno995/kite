/// The single "one number that matters" on a screen — ui-spec §1.4
/// `metric.hero` (Plex Mono 600, tabular-nums, -0.05em tracking) plus its
/// caption label. Max one per view (§1.4).
library;

import 'package:flutter/material.dart';

import '../tokens.dart';
import '../typography.dart';
import 'mono_label.dart';

/// [fontSize] defaults to the canonical 58 token. Several screens use ad-hoc
/// larger/smaller sizes at the same weight/tracking *ratio* — jump replay's
/// 90px numeral, the jump-card hero's 44–62px, Home's 44px wind numeral
/// (ui-spec §1.4: "treat as valid variants of the same tokens at different
/// screen contexts, not new tokens") — override [fontSize] for those rather
/// than reaching for a different widget.
class HeroNumeral extends StatelessWidget {
  const HeroNumeral({
    super.key,
    required this.colors,
    required this.value,
    this.unit,
    this.label,
    this.color,
    this.fontSize = 58,
    this.crossAxisAlignment = CrossAxisAlignment.start,
  });

  final KiteColors colors;
  final String value;

  /// Inline unit suffix next to the numeral (e.g. `'KT'` on Home's wind
  /// hero) — smaller, `text.tertiary`, matching [MetricTile]'s unit suffix
  /// treatment.
  final String? unit;

  /// Caption below the numeral (e.g. `'HEIGHT M'`), rendered as a
  /// [MonoLabel].
  final String? label;

  /// Numeral colour. Defaults to `colors.signal` — the hero numeral is
  /// almost always the amber "one signal" moment (ui-spec §1.3), but e.g.
  /// Home's wind numeral is plain `text.primary`, so this stays overridable.
  final Color? color;
  final double fontSize;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) {
    final Color numeralColor = color ?? colors.signal;
    // Unità, non copy (ui-spec §1.3): `unit` è un simbolo — `KT`, `M`, `%` —
    // che il chiamante passa già nella forma giusta; qui si aggiunge solo lo
    // spazio che lo stacca dal numerale.
    final String? unitSuffix = unit == null ? null : ' ${unit!}';
    final TextStyle numeralStyle = fontSize == 58
        ? KiteText.metricHero(color: numeralColor)
        : _heroStyleAtSize(numeralColor, fontSize);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: crossAxisAlignment,
      children: [
        Text.rich(
          TextSpan(
            text: value,
            style: numeralStyle,
            children: [
              if (unit != null)
                TextSpan(
                  text: unitSuffix,
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w500,
                    fontSize: fontSize * 0.22,
                    color: colors.textTertiary,
                  ),
                ),
            ],
          ),
        ),
        if (label != null) ...[
          const SizedBox(height: 6),
          MonoLabel(label!, color: colors.textMuted, uppercase: false),
        ],
      ],
    );
  }

  /// Recomputes `metric.hero`'s formula (ui-spec §1.4: Plex Mono 600,
  /// -0.05em, tabular-nums) at a non-canonical [fontSize] — letterSpacing is
  /// an absolute px value in Flutter's [TextStyle], so it doesn't auto-scale
  /// with size the way the line-height *ratio* does; this keeps the -0.05em
  /// proportion intact at ad-hoc sizes instead of reusing the 58px-tuned
  /// value verbatim.
  static TextStyle _heroStyleAtSize(Color color, double fontSize) {
    return TextStyle(
      fontFamily: 'IBMPlexMono',
      fontWeight: FontWeight.w600,
      fontSize: fontSize,
      height: 50 / 58,
      letterSpacing: -0.05 * fontSize,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }
}
