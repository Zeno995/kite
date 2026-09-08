/// 1.2 Level (ui-spec §3 1.2) — "self-declared, no quiz". Not a skill gate;
/// only shapes Coach tone. Skippable.
library;

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../foundation/l10n_ext.dart';
import '../../foundation/tokens.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/tolerance_note.dart';
import 'onboarding_common.dart';

/// Level ids as stored via `KitePreferences.setLevel`. Wire values, not
/// copy: le label escono dall'ARB via [KiteL10n.levelLabel] /
/// [KiteL10n.levelCaption] (E7.5 — mai una mappa const di stringhe).
const List<String> _levelIds = ['learning', 'intermediate', 'advanced'];

class LevelStep extends StatelessWidget {
  const LevelStep({
    super.key,
    required this.colors,
    required this.selectedLevel,
    required this.onSelect,
    required this.onContinue,
    required this.onSkip,
    required this.onBack,
  });

  final KiteColors colors;
  final String selectedLevel;
  final ValueChanged<String> onSelect;
  final VoidCallback onContinue;
  final VoidCallback onSkip;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return OnboardingScaffold(
      colors: colors,
      step: 2,
      onBack: onBack,
      onSkip: onSkip,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.onboardingLevelTitle,
            style: onboardingH1(color: colors.textPrimary),
          ),
          const SizedBox(height: KiteSpacing.s3),
          Text(
            l10n.onboardingLevelSubtitle,
            style: onboardingBody(color: colors.textMuted),
          ),
          const SizedBox(height: KiteSpacing.s8 - 2),
          for (int i = 0; i < _levelIds.length; i++) ...[
            _LevelRow(
              colors: colors,
              selected: selectedLevel == _levelIds[i],
              title: l10n.levelLabel(_levelIds[i]),
              caption: l10n.levelDescription(_levelIds[i]),
              onTap: () => onSelect(_levelIds[i]),
            ),
            if (i < _levelIds.length - 1)
              const SizedBox(height: KiteSpacing.s2 + 2),
          ],
          const SizedBox(height: KiteSpacing.s6 + 4),
          ToleranceNote(
            colors: colors,
            headline: null,
            body: l10n.onboardingLevelNote,
          ),
        ],
      ),
      footer: KitePrimaryButton(
        colors: colors,
        label: l10n.onboardingContinue,
        onPressed: onContinue,
      ),
    );
  }
}

class _LevelRow extends StatelessWidget {
  const _LevelRow({
    required this.colors,
    required this.selected,
    required this.title,
    required this.caption,
    required this.onTap,
  });

  final KiteColors colors;
  final bool selected;
  final String title;
  final String caption;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OnboardingSelectableCard(
      colors: colors,
      selected: selected,
      accentColor: colors.signal,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                  color: colors.textPrimary,
                ),
              ),
              OnboardingCheckbox(
                colors: colors,
                selected: selected,
                accentColor: colors.signal,
                size: 20,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            caption,
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w400,
              fontSize: 11.5,
              height: 1.45,
              color: selected ? colors.textSecondary : colors.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}
