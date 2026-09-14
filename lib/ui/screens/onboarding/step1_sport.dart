/// 1.1 Sport (ui-spec §3 1.1) — first onboarding choice, which sport(s) to
/// track. The only *required* step (ui-spec §4: "every step skippable
/// except sport") — no back/skip chrome, hence no `onBack`/`onSkip` here.
library;

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/mono_label.dart';
import 'onboarding_common.dart';

/// Sport ids as stored via `KitePreferences.setSport` (`'kite'` / `'wing'` /
/// `'both'` — see providers.dart's doc comment on that setter).
class SportStep extends StatelessWidget {
  const SportStep({
    super.key,
    required this.colors,
    required this.hasWatch,
    required this.selectedSport,
    required this.onSelect,
    required this.onContinue,
  });

  final KiteColors colors;

  /// `false` dove non esiste una sorgente di sessioni (N209/N214): la copy
  /// non può promettere un Apple Watch che l'utente non userà.
  final bool hasWatch;
  final String selectedSport;
  final ValueChanged<String> onSelect;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return OnboardingScaffold(
      colors: colors,
      step: 1,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // N286 — il progresso è già annunciato dallo StepIndicator in cima
          // allo scaffold: qui il testo resta a schermo (è nel mockup) ma
          // smette di duplicare l'annuncio.
          ExcludeSemantics(
            child: MonoLabel(
              l10n.onboardingStepCaption(1, 4),
              color: colors.textTertiary,
              uppercase: false,
            ),
          ),
          const SizedBox(height: KiteSpacing.s3 + 2),
          Text(
            l10n.onboardingSportTitle,
            style: onboardingH1(color: colors.textPrimary),
          ),
          const SizedBox(height: KiteSpacing.s3),
          Text(
            l10n.onboardingSportSubtitle,
            style: onboardingBody(color: colors.textMuted),
          ),
          const SizedBox(height: KiteSpacing.s8),
          _SportCard(
            colors: colors,
            selected: selectedSport == 'wing',
            icon: KiteIcon.wing(
              color: selectedSport == 'wing'
                  ? colors.measure
                  : colors.textSecondary,
              size: 30,
            ),
            title: l10n.onboardingSportWing,
            caption: l10n.onboardingSportWingCaption,
            onTap: () => onSelect('wing'),
          ),
          const SizedBox(height: KiteSpacing.s3),
          _SportCard(
            colors: colors,
            selected: selectedSport == 'kite',
            icon: OnboardingIcons.kitesurf(
              color: selectedSport == 'kite'
                  ? colors.measure
                  : colors.textSecondary,
              size: 30,
            ),
            title: l10n.onboardingSportKite,
            caption: l10n.onboardingSportKiteCaption,
            onTap: () => onSelect('kite'),
          ),
          const SizedBox(height: KiteSpacing.s3),
          _SportCard(
            colors: colors,
            selected: selectedSport == 'both',
            // Two mini icons side by side (ui-spec §3 1.1 "Both" option) —
            // sized to fit the same 30px slot every other card's single
            // icon occupies (13 + 2 + 13 = 28 <= 30), rather than the
            // mockup's literal 16px each (16+2+16 = 34, which would
            // overflow that slot).
            icon: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                KiteIcon.kiteMark(
                  color: selectedSport == 'both'
                      ? colors.measure
                      : colors.textSecondary,
                  size: 13,
                ),
                const SizedBox(width: 2),
                KiteIcon.wing(
                  color: selectedSport == 'both'
                      ? colors.measure
                      : colors.textSecondary,
                  size: 13,
                ),
              ],
            ),
            title: l10n.onboardingSportBoth,
            caption: hasWatch
                ? l10n.onboardingSportBothCaption
                : l10n.onboardingSportBothCaptionNoWatch,
            onTap: () => onSelect('both'),
          ),
        ],
      ),
      footer: Column(
        children: [
          KitePrimaryButton(
            colors: colors,
            label: l10n.onboardingContinue,
            onPressed: onContinue,
          ),
          const SizedBox(height: KiteSpacing.s3 + 2),
          Text(
            hasWatch
                ? l10n.onboardingSportFootnote
                : l10n.onboardingSportFootnoteNoWatch,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w400,
              fontSize: 10,
              height: 1.5,
              color: colors.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SportCard extends StatelessWidget {
  const _SportCard({
    required this.colors,
    required this.selected,
    required this.icon,
    required this.title,
    required this.caption,
    required this.onTap,
  });

  final KiteColors colors;
  final bool selected;
  final Widget icon;
  final String title;
  final String caption;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OnboardingSelectableCard(
      colors: colors,
      selected: selected,
      accentColor: colors.measure,
      onTap: onTap,
      child: Row(
        children: [
          SizedBox(width: 30, height: 30, child: Center(child: icon)),
          const SizedBox(width: KiteSpacing.s4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 17,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  caption,
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: 11,
                    height: 1.4,
                    color: selected ? colors.textMuted : colors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          OnboardingCheckbox(
            colors: colors,
            selected: selected,
            accentColor: colors.measure,
          ),
        ],
      ),
    );
  }
}
