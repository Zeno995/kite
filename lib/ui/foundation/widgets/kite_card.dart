/// Themed content container — ui-spec §1.5 elevation rules applied to every
/// card-shaped surface in the app: `r-3` radius, `bg.surface` fill,
/// hairline-only border in dark mode (**no** drop shadow), a real
/// `0 1px 2px rgba(0,0,0,.08)` shadow in light mode instead (§1.5: "No drop
/// shadows on cards in dark mode — hairlines only. Light mode uses
/// `0 1px 2px rgba(0,0,0,.08)`.").
library;

import 'package:flutter/material.dart';

import '../tokens.dart';

class KiteCard extends StatelessWidget {
  const KiteCard({
    super.key,
    required this.colors,
    required this.child,
    this.accentColor,
    this.padding = const EdgeInsets.all(KiteSpacing.s4),
    this.brightness,
  });

  final KiteColors colors;
  final Widget child;

  /// Overrides the border colour — for "signal" cards like the PB-amber
  /// jump-card border (`rgba(255,194,75,.4)`) or Coach's violet insight-card
  /// border (`rgba(181,123,255,.4)`). Still just a 1px border in dark mode;
  /// light mode keeps its shadow *and* this border.
  final Color? accentColor;
  final EdgeInsetsGeometry padding;

  /// Which elevation treatment to use. Defaults to the ambient
  /// [ThemeData.brightness] — screens don't need to thread this through by
  /// hand, but tests (or a screen deliberately rendering the opposite mode's
  /// card style) can override it.
  final Brightness? brightness;

  @override
  Widget build(BuildContext context) {
    final bool isDark =
        (brightness ?? Theme.of(context).brightness) == Brightness.dark;
    final Color borderColor = accentColor ?? colors.hairline;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: colors.bgSurface,
        borderRadius: BorderRadius.circular(KiteRadii.r3),
        border: Border.all(color: borderColor),
        boxShadow: isDark
            ? null
            : const [
                BoxShadow(
                  color: Color.fromRGBO(0, 0, 0, 0.08),
                  offset: Offset(0, 1),
                  blurRadius: 2,
                ),
              ],
      ),
      child: child,
    );
  }
}
