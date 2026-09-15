/// Attivazione del Coach: opt-in esplicito richiesto dalla spec §7 r.126 e
/// dagli art. 13(1)(f)/44 GDPR (trasferimento extra-UE). La sheet dice tre
/// cose in modo non equivocabile: chi è il destinatario (DeepSeek), dove
/// sono i server (Cina), cosa esce e cosa non esce mai. Nessun consenso
/// implicito: finché l'utente non tocca ATTIVA IL COACH, la Edge Function
/// risponde 403 e nessuna metrica lascia il telefono.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/kite_log.dart';
import '../../../data/coach/coach_repository.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

/// `true` solo se l'utente ha acconsentito **e** la scrittura è andata a
/// buon fine: un consenso non persistito non è un consenso.
Future<bool> showCoachConsentSheet(BuildContext context, WidgetRef ref) async {
  final bool? granted = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext sheetContext) => const _CoachConsentSheet(),
  );
  if (granted != true) return false;
  try {
    await grantCoachConsentAction(ref);
    return true;
  } catch (e, st) {
    KiteLog.w(
      'coach',
      'salvataggio del consenso fallito',
      error: e,
      stackTrace: st,
    );
    return false;
  }
}

class _CoachConsentSheet extends StatelessWidget {
  const _CoachConsentSheet();

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: colors.bgRaised,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(KiteRadii.r3),
          ),
        ),
        padding: const EdgeInsets.all(KiteSpacing.s5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MonoLabel(l10n.coachConsentEyebrow, color: colors.coach, uppercase: false),
            const SizedBox(height: KiteSpacing.s3),
            Text(
              l10n.coachDisclosureTitle,
              style: KiteText.titleSm(color: colors.textPrimary),
            ),
            const SizedBox(height: KiteSpacing.s3),
            Text(
              l10n.coachDisclosureBody,
              style: KiteText.body(color: colors.textSecondary),
            ),
            const SizedBox(height: KiteSpacing.s3),
            Text(
              l10n.coachDisclosureNever,
              style: KiteText.body(color: colors.textSecondary),
            ),
            const SizedBox(height: KiteSpacing.s3),
            Text(
              l10n.coachConsentRevokeHint,
              // N274: dentro una sheet `bgRaised` il tier più basso
              // leggibile è `textMuted`, non `textTertiary`.
              style: KiteText.note(color: colors.textMuted),
            ),
            const SizedBox(height: KiteSpacing.s5),
            KitePrimaryButton(
              colors: colors,
              label: l10n.coachConsentCta,
              onPressed: () => Navigator.of(context).pop(true),
            ),
            const SizedBox(height: KiteSpacing.s2),
            SizedBox(
              height: 48,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(
                  l10n.coachConsentDismissCta,
                  style: KiteText.label(color: colors.textMuted),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
