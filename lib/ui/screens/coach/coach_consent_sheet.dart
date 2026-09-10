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
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';

// Copy di chrome della sheet. Costanti, non letterali inline, per la stessa
// ragione delle `kCoachDisclosure*` di `coach_repository.dart`: la copy di
// questa superficie nasce in italiano qui e la guardia di `lib/ui` resta
// vera (nessun letterale copy-shaped fra gli argomenti). E7 la sposterà
// nell'ARB insieme al resto delle stringhe nuove del piano.
const String _kConsentEyebrow = 'COACH · CONSENSO';
const String _kConsentGrantLabel = 'ATTIVA IL COACH';
const String _kConsentDismissLabel = 'NON ORA';
const String _kConsentRevokeHint =
    'Puoi revocare il consenso quando vuoi da Profilo → Coach.';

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
            MonoLabel(_kConsentEyebrow, color: colors.coach),
            const SizedBox(height: KiteSpacing.s3),
            Text(
              kCoachDisclosureTitle,
              style: KiteText.titleSm(color: colors.textPrimary),
            ),
            const SizedBox(height: KiteSpacing.s3),
            Text(
              kCoachDisclosureBody,
              style: KiteText.body(color: colors.textSecondary),
            ),
            const SizedBox(height: KiteSpacing.s3),
            Text(
              kCoachDisclosureNever,
              style: KiteText.body(color: colors.textSecondary),
            ),
            const SizedBox(height: KiteSpacing.s3),
            Text(
              _kConsentRevokeHint,
              // N274: dentro una sheet `bgRaised` il tier più basso
              // leggibile è `textMuted`, non `textTertiary`.
              style: KiteText.note(color: colors.textMuted),
            ),
            const SizedBox(height: KiteSpacing.s5),
            KitePrimaryButton(
              colors: colors,
              label: _kConsentGrantLabel,
              onPressed: () => Navigator.of(context).pop(true),
            ),
            const SizedBox(height: KiteSpacing.s2),
            SizedBox(
              height: 48,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(
                  _kConsentDismissLabel,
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
