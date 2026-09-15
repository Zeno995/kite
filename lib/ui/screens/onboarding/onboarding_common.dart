/// Shared building blocks for the S1 onboarding flow (ui-spec §3 1.1-1.4 +
/// §2 shared components). Kept local to `lib/ui/screens/onboarding/` rather
/// than touching the frozen `lib/ui/foundation/` set: everything here either
/// composes existing tokens/widgets into onboarding-specific shapes, or
/// covers a documented "additional size, not a new token" variant (ui-spec
/// §1.4: "onboarding H1 Archivo 700 30/1.08 -.03em" is called out explicitly
/// as one such variant, not part of `typography.dart`'s canonical 8-style
/// table), or draws the 3 sport-language icons (kitesurf diamond+bridle,
/// notification bell, Apple Health heart) that the frozen `icons.dart` set
/// doesn't include.
library;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../l10n/app_localizations.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/step_indicator.dart';

// ── Type variants (documented in ui-spec §1.4 as valid variants of the
// existing tokens at different screen contexts, not new tokens) ───────────

/// Onboarding H1 — Archivo 700 30/1.08 -.03em.
TextStyle onboardingH1({required Color color}) => TextStyle(
  fontFamily: 'Archivo',
  fontWeight: FontWeight.w700,
  fontSize: 30,
  height: 1.08,
  letterSpacing: -0.03 * 30,
  color: color,
);

/// Body copy under the H1 — Archivo 400 13.5/1.55 (same numbers as the
/// canonical `body` style, just not re-declared here since typography.dart
/// is frozen).
TextStyle onboardingBody({required Color color}) => TextStyle(
  fontFamily: 'Archivo',
  fontWeight: FontWeight.w400,
  fontSize: 13.5,
  height: 1.55,
  color: color,
);

// ── Screen chrome ───────────────────────────────────────────────────────

/// Step chrome shared by all 4 screens: step indicator, an optional
/// back/skip row (absent on 1.1 — sport is required, and absent-but-for-back
/// on 1.4, matching the mockup which draws no back/skip row there either),
/// a scrollable body, and a sticky footer holding the one primary action.
class OnboardingScaffold extends StatelessWidget {
  const OnboardingScaffold({
    super.key,
    required this.colors,
    required this.step,
    required this.body,
    required this.footer,
    this.onBack,
    this.onSkip,
  });

  final KiteColors colors;
  final int step;
  final Widget body;
  final Widget footer;
  final VoidCallback? onBack;
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KiteSpacing.s5,
                KiteSpacing.s5,
                KiteSpacing.s5,
                0,
              ),
              child: StepIndicator(
                colors: colors,
                stepCount: 4,
                currentStep: step,
              ),
            ),
            if (onBack != null || onSkip != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  KiteSpacing.s5,
                  KiteSpacing.s3,
                  KiteSpacing.s5,
                  0,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (onBack != null)
                      _BackButton(colors: colors, onTap: onBack!)
                    else
                      const SizedBox(width: 48, height: 48),
                    if (onSkip != null)
                      _SkipButton(colors: colors, onTap: onSkip!)
                    else
                      const SizedBox.shrink(),
                  ],
                ),
              ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  KiteSpacing.s5,
                  KiteSpacing.s6,
                  KiteSpacing.s5,
                  KiteSpacing.s6,
                ),
                child: body,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KiteSpacing.s5,
                KiteSpacing.s3,
                KiteSpacing.s5,
                KiteSpacing.s5,
              ),
              child: footer,
            ),
          ],
        ),
      ),
    );
  }
}

class _BackButton extends StatelessWidget {
  const _BackButton({required this.colors, required this.onTap});

  final KiteColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: AppLocalizations.of(context).a11yBack,
      child: SizedBox(
        width: 48,
        height: 48,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(KiteRadii.r2),
            child: Center(
              child: Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border.all(color: colors.hairlineStrong),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: KiteIcon.chevronBack(
                  color: colors.textSecondary,
                  size: 16,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SkipButton extends StatelessWidget {
  const _SkipButton({required this.colors, required this.onTap});

  final KiteColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: KiteSpacing.s3),
            child: Center(
              child: MonoLabel(
                AppLocalizations.of(context).onboardingSkipCaption,
                color: colors.textTertiary,
                uppercase: false,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Selection primitives (sport cards 1.1, level rows 1.2, spot rows 1.3
// all share this exact "selected = accent border + surface fill, unselected
// = hairline border + transparent" pattern) ────────────────────────────────

class OnboardingSelectableCard extends StatelessWidget {
  const OnboardingSelectableCard({
    super.key,
    required this.colors,
    required this.selected,
    required this.accentColor,
    required this.onTap,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  final KiteColors colors;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    // `MergeSemantics` sta *fuori*: il confine di merge deve essere il nodo
    // più esterno, altrimenti lo stato annotato qui sotto finisce su un nodo
    // padre distinto da quello che porta il testo della card, e VoiceOver
    // annuncia le due cose separatamente.
    return MergeSemantics(
      child: Semantics(
        // N284 — nessuna `label` qui: il contenuto della card (sport, caption
        // metriche, nome dello spot) è informativo e va letto com'è. Si
        // aggiunge solo lo stato, che il bordo colorato da solo non comunica.
        checked: selected,
        inMutuallyExclusiveGroup: true,
        container: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(KiteRadii.r3),
            child: Container(
              padding: padding,
              decoration: BoxDecoration(
                color: selected ? colors.bgSurface : Colors.transparent,
                borderRadius: BorderRadius.circular(KiteRadii.r3),
                border: Border.all(
                  color: selected
                      ? accentColor.withValues(alpha: 0.5)
                      : colors.hairline,
                ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// The small square selection indicator reused by sport cards (cyan) and
/// level rows (amber) — filled + `✓` when selected, outline when not.
class OnboardingCheckbox extends StatelessWidget {
  const OnboardingCheckbox({
    super.key,
    required this.colors,
    required this.selected,
    required this.accentColor,
    this.size = 22,
  });

  final KiteColors colors;
  final bool selected;
  final Color accentColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    // N284 — decorativo: lo stato lo porta OnboardingSelectableCard, e il
    // '✓' letterale verrebbe letto "check mark".
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? accentColor : null,
          borderRadius: BorderRadius.circular(3),
          border: selected ? null : Border.all(color: colors.hairlineStrong),
        ),
        child: selected
            ? Text(
                '✓',
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                  color: colors.bgInk,
                ),
              )
            : null,
      ),
    );
  }
}

/// 1.4's green-tinted reliability note — ui-spec §3 1.4 verbatim copy.
/// Distinct from [ToleranceNote] (dashed border, always mono text): this one
/// is a solid green-tinted box with a checkmark, matching the mockup exactly
/// (`border-color: rgba(70,217,138,.35)`, `background: rgba(70,217,138,.06)`).
class OnboardingReliabilityNote extends StatelessWidget {
  const OnboardingReliabilityNote({super.key, required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: KiteSpacing.s4,
        vertical: KiteSpacing.s3,
      ),
      decoration: BoxDecoration(
        color: colors.ok.withValues(alpha: 0.06),
        border: Border.all(color: colors.ok.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '✓',
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w600,
              fontSize: 12,
              color: colors.ok,
            ),
          ),
          const SizedBox(width: KiteSpacing.s2 + 3),
          Expanded(
            child: Text(
              l10n.onboardingReliabilityNote,
              style: TextStyle(
                fontFamily: 'Archivo',
                fontWeight: FontWeight.w400,
                fontSize: 11.5,
                height: 1.5,
                color: colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Local icons — not in the frozen `icons.dart` set. Paths transcribed
// verbatim from kite-iphone-screens.dc.html's 1.1/1.4 markup, same
// 24×24/1.6px-stroke language as every other icon (ui-spec §5: "unlimited
// extension of the same 1.6px-stroke language"). ──────────────────────────

abstract final class OnboardingIcons {
  /// Kitesurf option icon (1.1): diamond canopy + vertical bridle line —
  /// mockup ~line 54.
  static Widget kitesurf({required Color color, double size = 24}) =>
      SvgPicture.string(_kitesurfSvg(color), width: size, height: size);

  /// Notifications permission icon (1.4): bell — mockup ~line 170.
  static Widget bell({required Color color, double size = 24}) =>
      SvgPicture.string(_bellSvg(color), width: size, height: size);

  /// Apple Health permission icon (1.4): heart — mockup ~line 178.
  static Widget heart({required Color color, double size = 24}) =>
      SvgPicture.string(_heartSvg(color), width: size, height: size);
}

String _rgba(Color color) {
  int channel(double v) => (v * 255).round().clamp(0, 255);
  return 'rgba(${channel(color.r)},${channel(color.g)},${channel(color.b)},'
      '${color.a.toStringAsFixed(3)})';
}

String _kitesurfSvg(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M12 2 L21 12 L12 22 L3 12 Z" fill="none" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '<path d="M12 2 V22" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _bellSvg(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M12 3 C8 3 6 6 6 10 V15 L4 18 H20 L18 15 V10 C18 6 16 3 12 3 Z" fill="none" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '<path d="M10 18 A2 2 0 0 0 14 18" fill="none" stroke="$c" stroke-width="1.6"/>'
      '</svg>';
}

String _heartSvg(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M12 20 C12 20 5 15 5 10 A4 4 0 0 1 12 7 A4 4 0 0 1 19 10 C19 15 12 20 12 20 Z" fill="none" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}
