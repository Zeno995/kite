/// Toggle switch (permissions) — ui-spec §2: pill 42×26px, `r-full`. On =
/// `ok` green fill with `bg.ink`-coloured knob; off = `bg.raised` fill, 1px
/// border, `text.tertiary` knob.
library;

import 'package:flutter/material.dart';

import '../tokens.dart';

class KiteToggle extends StatelessWidget {
  const KiteToggle({
    super.key,
    required this.colors,
    required this.value,
    required this.onChanged,
  });

  final KiteColors colors;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final Color track = value ? colors.ok : colors.bgRaised;
    final Color knob = value ? colors.bgInk : colors.textTertiary;
    return GestureDetector(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      child: AnimatedContainer(
        // Motion per ui-spec §1.7: standard curve everywhere, no springs.
        duration: KiteDurations.tick,
        curve: kiteCurve,
        width: 42,
        height: 26,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: track,
          borderRadius: BorderRadius.circular(KiteRadii.rFull),
          border: value ? null : Border.all(color: colors.hairline),
        ),
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        child: AnimatedContainer(
          duration: KiteDurations.tick,
          curve: kiteCurve,
          width: 18,
          height: 18,
          decoration: BoxDecoration(color: knob, shape: BoxShape.circle),
        ),
      ),
    );
  }
}
