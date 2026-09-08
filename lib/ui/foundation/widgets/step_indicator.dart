/// Onboarding step indicator — ui-spec §2: N equal-width 2px-tall bars with
/// gaps between them; completed/current = signal amber, upcoming = bg.raised.
library;

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../tokens.dart';

/// The spec prose annotates the gap as "s-2 (6px)", but ui-spec §1.5's own
/// canonical token table defines `s-2` = 8, matching [KiteSpacing.s2] — this
/// widget uses the canonical token value rather than the inline "6px" note,
/// which reads as a spec transcription slip (the doc itself flags similar
/// inconsistencies elsewhere).
class StepIndicator extends StatelessWidget {
  const StepIndicator({
    super.key,
    required this.colors,
    required this.stepCount,
    required this.currentStep,
  });

  final KiteColors colors;
  final int stepCount;

  /// 1-based. Bars `1..currentStep` render as completed/current (amber);
  /// the rest render as upcoming (`bg.raised`).
  final int currentStep;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Semantics(
      // N286 — le barre ambra sono l'unico indizio di progresso e sono mute.
      // La label sta qui una volta sola: gli step non ripetono più il testo
      // "Step N of 4" nell'albero semantico (vedi step1_sport.dart).
      label: l10n.a11yStepProgress(currentStep, stepCount),
      excludeSemantics: true,
      child: Row(
        children: [
          for (int i = 1; i <= stepCount; i++) ...[
            if (i > 1) const SizedBox(width: KiteSpacing.s2),
            Expanded(
              child: Container(
                height: 2,
                decoration: BoxDecoration(
                  color: i <= currentStep ? colors.signal : colors.bgRaised,
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
