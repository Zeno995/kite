/// The ▲/▼ delta indicator — ui-spec §2 "Metric tile" (variant 2) and §1.7
/// "trend tick". Used both inside [MetricTile]'s delta variant and standalone
/// wherever a screen shows a change against a previous value (History rows,
/// live wind trend ticks, ...).
library;

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../tokens.dart';
import 'kite_semantics.dart';

/// Direction drives both the glyph and the semantic colour:
/// [DeltaDirection.up] → `ok` (green), [DeltaDirection.down] → `alert` (red)
/// — matching the mockups, which only ever draw upward deltas as positive
/// (green). Callers pick the direction that matches what actually happened
/// (the sign of the change), not a "this is good for the metric" judgement —
/// a screen where a decrease is the desired outcome should still pass
/// [DeltaDirection.down] and accept the red tint, per the mockups' literal
/// colour usage.
enum DeltaDirection { up, down }

class DeltaChip extends StatelessWidget {
  const DeltaChip({
    super.key,
    required this.colors,
    required this.value,
    required this.direction,
  });

  final KiteColors colors;

  /// Magnitude only — no arrow, no sign (e.g. `'1.2'`). The glyph and colour
  /// already carry the direction.
  final String value;
  final DeltaDirection direction;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool up = direction == DeltaDirection.up;
    final Color color = up ? colors.ok : colors.alert;
    final String glyph = up ? '▲' : '▼';
    return SpokenAs(
      // N282 — '▲ 1.2' letto letteralmente diventa "black up-pointing
      // triangle 1.2"; la direzione la porta solo il glifo (e il colore).
      // A47/fix round 1 — la frase esce dall'ARB: era italiana anche con
      // l'app in inglese.
      label: up ? l10n.a11yDeltaUp(value) : l10n.a11yDeltaDown(value),
      child: Text(
        '$glyph $value',
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontWeight: FontWeight.w500,
          fontSize: 9,
          height: 1,
          color: color,
        ),
      ),
    );
  }
}
