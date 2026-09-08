/// Toggle switch (permissions) — ui-spec §2: pill 42×26px, `r-full`. On =
/// `ok` green fill with `bg.ink`-coloured knob; off = `bg.raised` fill, 1px
/// border, `text.tertiary` knob.
///
/// The *visual* pill (42×26) is smaller than the binding minimum tap target
/// (ui-spec §1.5: "min tap target 48×48") — this widget keeps the pill's
/// drawn size exactly as specced but pads its actual hit area out to
/// [minTapTarget], centering the pill inside it, rather than shrinking the
/// tappable region to match the artwork.
library;

import 'package:flutter/material.dart';

import '../tokens.dart';

class KiteToggle extends StatelessWidget {
  const KiteToggle({
    super.key,
    required this.colors,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final KiteColors colors;
  final bool value;
  final ValueChanged<bool>? onChanged;

  /// N271 — il pill non ha testo: senza questo, VoiceOver annuncia un nodo
  /// senza nome e l'utente non sa cosa sta accendendo. Il chiamante passa il
  /// titolo della riga che il toggle governa ('Notifications', 'Apple
  /// Health', 'Location').
  final String? semanticLabel;

  /// ui-spec §1.5: "min tap target 48×48".
  static const double minTapTarget = 48;

  @override
  Widget build(BuildContext context) {
    final Color track = value ? colors.ok : colors.bgRaised;
    final Color knob = value ? colors.bgInk : colors.textTertiary;
    // `excludeSemantics` scarta anche l'azione del GestureDetector figlio:
    // l'`onTap` va ridichiarata qui, altrimenti il nodo resta inattivabile
    // da VoiceOver e Switch Control (regola valida in tutto il repo).
    return Semantics(
      label: semanticLabel,
      toggled: value,
      enabled: onChanged != null,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        // Opaque so the full 48×48 box is tappable, not just the smaller
        // pill's own painted pixels.
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: minTapTarget,
          height: minTapTarget,
          child: Center(
            child: AnimatedContainer(
              // Motion per ui-spec §1.7: standard curve everywhere, no
              // springs.
              duration: KiteDurations.tick,
              curve: kiteCurve,
              width: 42,
              height: 26,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: track,
                borderRadius: BorderRadius.circular(KiteRadii.rFull),
                // Control boundary (fix round 1, N292 review): the toggle's
                // own off-state border, not a decorative divider.
                border: value ? null : Border.all(color: colors.hairlineStrong),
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
          ),
        ),
      ),
    );
  }
}
