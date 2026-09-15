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
    this.uppercase = true,
  });

  /// Raw text — this widget applies the uppercase transform itself (Dart's
  /// [TextStyle] has no CSS `text-transform` equivalent), so callers pass
  /// natural-case copy (`'Foil time · 71%'` or `'foil time · 71%'`, both
  /// render as `FOIL TIME · 71%`). Con [uppercase] a `false` il testo passa
  /// verbatim.
  final String text;
  final Color color;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  /// N287 — `true` per le *section label* ('LAST SESSION', '30 DAYS',
  /// 'SETTINGS', 'TODAY AT THIS SPOT'): entrano nel rotore "Intestazioni".
  /// Le caption di metrica restano `false`, non sono titoli di sezione.
  final bool isHeader;

  /// Convenzione E7: la forma finale del testo localizzato sta nell'ARB, mai
  /// in un `toUpperCase()` applicato dal codice (la mappa maiuscole dipende
  /// dalla lingua). Chi passa una stringa che arriva da `AppLocalizations` —
  /// e quindi è già nella sua forma caption, chiave `*Caption` — mette
  /// `uppercase: false` e questo widget si limita allo stile.
  ///
  /// Resta `true` in un solo caso (E7.5): quando la *stessa* stringa serve
  /// anche al lettore di schermo in caso naturale e il disegno la vuole
  /// maiuscola — le label sopra i campi di testo (`_EditField`, `_Field`),
  /// dove `Semantics(label:)` legge la forma naturale e la MonoLabel visiva
  /// è `ExcludeSemantics`. Lì due chiavi ARB per la stessa parola sarebbero
  /// solo rumore.
  final bool uppercase;

  @override
  Widget build(BuildContext context) {
    final Widget label = Text(
      uppercase ? KiteText.uppercase(text) : text,
      style: KiteText.label(color: color),
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
    );
    return isHeader ? Semantics(header: true, child: label) : label;
  }
}
