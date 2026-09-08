/// Tracked uppercase label helper — ui-spec §1.4 `label` (Plex Mono 500,
/// 9/9, +0.16em, UPPERCASE). "Every metric caption" (§1.4) reuses this exact
/// look, so every other shared widget below that shows a caption (MetricTile,
/// ForecastBars best-window pill, gear row usage stats, ...) is built on top
/// of this instead of re-declaring the style.
library;

import 'package:flutter/material.dart';

import '../typography.dart';

class MonoLabel extends StatelessWidget {
  const MonoLabel(
    this.text, {
    super.key,
    required this.color,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.isHeader = false,
  });

  /// Raw text — this widget applies the uppercase transform itself (Dart's
  /// [TextStyle] has no CSS `text-transform` equivalent), so callers pass
  /// natural-case copy (`'Foil time · 71%'` or `'foil time · 71%'`, both
  /// render as `FOIL TIME · 71%`).
  final String text;
  final Color color;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  /// N287 — `true` per le *section label* ('LAST SESSION', '30 DAYS',
  /// 'SETTINGS', 'TODAY AT THIS SPOT'): entrano nel rotore "Intestazioni".
  /// Le caption di metrica restano `false`, non sono titoli di sezione.
  final bool isHeader;

  @override
  Widget build(BuildContext context) {
    final Widget label = Text(
      KiteText.uppercase(text),
      style: KiteText.label(color: color),
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
    );
    return isHeader ? Semantics(header: true, child: label) : label;
  }
}
