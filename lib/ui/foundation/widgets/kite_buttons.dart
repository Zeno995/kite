/// Buttons — ui-spec §2 "Buttons": min height 48, `r-1` radius, mono
/// 600 11–12px +.14em uppercase label.
library;

import 'package:flutter/material.dart';

import '../tokens.dart';
import '../typography.dart';

const double _kMinHeight = 48;

TextStyle _labelStyle(Color color) => TextStyle(
  fontFamily: 'IBMPlexMono',
  fontWeight: FontWeight.w600,
  fontSize: 11,
  letterSpacing: 0.14 * 11,
  color: color,
);

/// Primary action button — amber fill, `bg.ink` text. One per screen
/// (ui-spec §1.3 "one signal" — amber is reserved for jumps/PB/the single
/// primary action). Disabled: `bg.raised` fill, `text.tertiary` text (§2;
/// the spec's literal disabled-text hex `#5C6E75` is the pre-contrast-fix
/// "faint" tier tokens.dart deliberately removed — see tokens.dart's
/// [KiteColors] doc — so this uses the promoted `textTertiary` instead).
class KitePrimaryButton extends StatelessWidget {
  const KitePrimaryButton({
    super.key,
    required this.colors,
    required this.label,
    required this.onPressed,
  });

  final KiteColors colors;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: _kMinHeight,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.signal,
          foregroundColor: colors.onSignal,
          disabledBackgroundColor: colors.bgRaised,
          disabledForegroundColor: colors.textTertiary,
          elevation: 0,
          minimumSize: const Size.fromHeight(_kMinHeight),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KiteRadii.r1),
          ),
        ),
        child: Text(
          KiteText.uppercase(label),
          style: _labelStyle(
            onPressed == null ? colors.textTertiary : colors.onSignal,
          ),
        ),
      ),
    );
  }
}

/// Secondary/outline button — `1px solid rgba(255,255,255,.24)` border
/// (`colors.hairlineStrong`), transparent bg, `text.primary` text.
class KiteOutlineButton extends StatelessWidget {
  const KiteOutlineButton({
    super.key,
    required this.colors,
    required this.label,
    required this.onPressed,
  });

  final KiteColors colors;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: _kMinHeight,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: colors.hairlineStrong),
          foregroundColor: colors.textPrimary,
          disabledForegroundColor: colors.textTertiary,
          minimumSize: const Size.fromHeight(_kMinHeight),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KiteRadii.r1),
          ),
        ),
        child: Text(
          KiteText.uppercase(label),
          style: _labelStyle(
            onPressed == null ? colors.textTertiary : colors.textPrimary,
          ),
        ),
      ),
    );
  }
}

/// Coach/premium button — `1px solid rgba(181,123,255,.55)` border +
/// `rgba(181,123,255,.1)` fill, violet text, prefixed `✦` by default (ui-spec
/// §2: "often prefixed ✦"). Never used to lock a core metric (ui-spec §1.3).
class KiteCoachButton extends StatelessWidget {
  const KiteCoachButton({
    super.key,
    required this.colors,
    required this.label,
    required this.onPressed,
    this.showSparkPrefix = true,
  });

  final KiteColors colors;
  final String label;
  final VoidCallback? onPressed;
  final bool showSparkPrefix;

  @override
  Widget build(BuildContext context) {
    final String text = showSparkPrefix
        ? '✦ ${KiteText.uppercase(label)}'
        : KiteText.uppercase(label);
    return SizedBox(
      width: double.infinity,
      height: _kMinHeight,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: colors.coach.withValues(alpha: 0.1),
          side: BorderSide(color: colors.coach.withValues(alpha: 0.55)),
          foregroundColor: colors.coach,
          disabledForegroundColor: colors.textTertiary,
          minimumSize: const Size.fromHeight(_kMinHeight),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KiteRadii.r1),
          ),
        ),
        child: Text(
          text,
          style: _labelStyle(
            onPressed == null ? colors.textTertiary : colors.coach,
          ),
        ),
      ),
    );
  }
}
