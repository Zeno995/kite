/// S9 Coach — insight reali (ui-spec §3 8.1), fase 3.
///
/// REAL: ogni card viene da [coachInsightsProvider] (Edge Function `coach`,
/// E10.2) sulle sessioni locali degli ultimi 30 giorni. Niente mock, niente
/// banner ANTEPRIMA: quando manca un ingrediente (rete, login, entitlement,
/// consenso, sessioni) la schermata dice *quale* e offre l'azione per
/// risolverlo — mai un insight di esempio.
///
/// Il badge PRO compare solo con un entitlement attivo
/// (`premiumEntitlementProvider`, E10.10+): prima era stampato a chiunque.
///
/// Rispetto al mockup spariscono la barra di confronto HEELSIDE/TOESIDE, il
/// grafico della card Progression e le azioni `SEE THE N CLIPS`/`DISMISS`:
/// il contratto della Edge Function porta solo `kind`/`headline`/`body`, e
/// disegnare un grafico non correlato all'insight sarebbe un numero
/// inventato. I trend con i loro grafici vivono in History (E10.5).
///
/// Colore: violetto (`coach`) possiede la schermata; l'unico amber è la
/// label della card "Prossimo traguardo" (target di PB), stessa eccezione
/// documentata prima di questa riscrittura.
///
/// Copy: costanti italiane in questo file, non chiavi ARB — stessa
/// convenzione di `coach_consent_sheet.dart` (E10.3) per le stringhe nuove
/// del piano; E7 le sposterà nell'ARB tutte insieme.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/coach/coach_providers.dart';
import '../../../data/coach/coach_repository.dart';
import '../../../data/iap/iap_providers.dart';
import '../../../domain/coach_models.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_card.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/kite_semantics.dart';
import '../../foundation/widgets/login_sheet.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../shell/router.dart';
import 'coach_consent_sheet.dart';

/// Copy degli stati, una costante per messaggio così i test puntano a
/// queste e non a stringhe duplicate.
const String kCoachTitleText = 'Coach';
const String kCoachProBadgeText = 'PRO';
const String kCoachOfflineText = 'Il Coach ha bisogno di una connessione.';
const String kCoachSignedOutText = 'Accedi per far leggere al Coach le tue sessioni.';
const String kCoachPremiumText = 'Il Coach è parte di Kite Pro.';
const String kCoachConsentText =
    'Il Coach analizza le tue metriche con un modello esterno. Serve il tuo consenso esplicito.';
const String kCoachEmptyText = 'Nessun insight per gli ultimi 30 giorni.';
const String kCoachErrorText = 'Il Coach non risponde. Riprova tra poco.';
const String kCoachQuotaText = 'Hai raggiunto il limite di richieste di oggi.';
const String kCoachAskCtaText = 'Chiedi al Coach';

const String _kSignInLabel = 'ACCEDI';
const String _kPaywallLabel = 'SCOPRI KITE PRO';
const String _kConsentLabel = 'ATTIVA IL COACH';
const String _kRetryLabel = 'RIPROVA';

String kCoachNotEnoughText(int have) =>
    'Servono almeno $kCoachMinSessions sessioni negli ultimi 30 giorni. Ne hai $have.';

String kCoachHeaderCaption({required int? insightCount, required int sessionCount}) =>
    insightCount == null
    ? '$sessionCount SESSIONI (30 GIORNI)'
    : '$insightCount INSIGHT · $sessionCount SESSIONI (30 GIORNI)';

final class CoachScreen extends ConsumerWidget {
  const CoachScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final KiteColors colors = context.kiteColors;
    final CoachGate gate = ref.watch(coachGateProvider);
    final int sessionCount = ref.watch(coachSessionCountProvider);
    // Il badge dichiara un entitlement *verificato* sul server: senza
    // backend raggiungibile e senza login non c'è verifica possibile,
    // quindi non c'è badge — un PRO stampato al buio è un dato inventato.
    final bool showProBadge =
        (ref.watch(premiumEntitlementProvider).valueOrNull ?? false) &&
        gate != CoachGate.offline &&
        gate != CoachGate.signedOut;

    final AsyncValue<CoachResult>? insightsAsync =
        gate == CoachGate.ready ? ref.watch(coachInsightsProvider) : null;
    final List<CoachInsight> insights = insightsAsync?.valueOrNull?.insights ?? const [];

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            KiteSpacing.s5,
            KiteSpacing.s3,
            KiteSpacing.s5,
            110,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(
                colors: colors,
                insightCount: insightsAsync?.hasValue == true ? insights.length : null,
                sessionCount: sessionCount,
                showProBadge: showProBadge,
              ),
              const SizedBox(height: KiteSpacing.s5),
              ..._bodyFor(context, ref, colors, gate, sessionCount, insightsAsync),
            ],
          ),
        ),
      ),
      bottomNavigationBar: gate != CoachGate.ready
          ? null
          : SafeArea(
              top: false,
              child: _StickyAskCoach(
                colors: colors,
                onTap: () => context.push(KiteRoutes.coachChat),
              ),
            ),
    );
  }

  List<Widget> _bodyFor(
    BuildContext context,
    WidgetRef ref,
    KiteColors colors,
    CoachGate gate,
    int sessionCount,
    AsyncValue<CoachResult>? insightsAsync,
  ) {
    switch (gate) {
      case CoachGate.offline:
        return [CoachStateCard(colors: colors, message: kCoachOfflineText)];
      case CoachGate.signedOut:
        return [
          CoachStateCard(
            colors: colors,
            message: kCoachSignedOutText,
            actionLabel: _kSignInLabel,
            onAction: () => ensureSignedIn(context, ref),
          ),
        ];
      case CoachGate.notPremium:
        return [
          CoachStateCard(
            colors: colors,
            message: kCoachPremiumText,
            actionLabel: _kPaywallLabel,
            onAction: () => context.push(KiteRoutes.paywall),
          ),
        ];
      case CoachGate.noConsent:
        return [
          CoachStateCard(
            colors: colors,
            message: kCoachConsentText,
            actionLabel: _kConsentLabel,
            onAction: () => showCoachConsentSheet(context, ref),
          ),
        ];
      case CoachGate.notEnoughSessions:
        return [CoachStateCard(colors: colors, message: kCoachNotEnoughText(sessionCount))];
      case CoachGate.ready:
        final AsyncValue<CoachResult> async = insightsAsync!;
        return async.when(
          loading: () => [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator(color: colors.coach)),
            ),
          ],
          error: (Object error, StackTrace stack) => [
            CoachStateCard(
              colors: colors,
              message: error is CoachQuotaExceededException ? kCoachQuotaText : kCoachErrorText,
              actionLabel: error is CoachQuotaExceededException ? null : _kRetryLabel,
              onAction: error is CoachQuotaExceededException
                  ? null
                  : () => ref.invalidate(coachInsightsProvider),
            ),
          ],
          data: (CoachResult result) {
            // Difesa, non stato raggiungibile oggi: `CoachRepository` tratta
            // una risposta senza insight come errore (E10.3), quindi qui la
            // lista è sempre piena. Se quel contratto si allentasse, la
            // schermata direbbe comunque la verità invece di restare vuota.
            if (result.insights.isEmpty) {
              return [CoachStateCard(colors: colors, message: kCoachEmptyText)];
            }
            return [
              for (int i = 0; i < result.insights.length; i++) ...[
                if (i > 0) const SizedBox(height: KiteSpacing.s3),
                _InsightCard(colors: colors, insight: result.insights[i]),
              ],
            ];
          },
        );
    }
  }
}

// ── Header (icona + titolo + caption reale + badge PRO) ────────────────────

class _Header extends StatelessWidget {
  const _Header({
    required this.colors,
    required this.insightCount,
    required this.sessionCount,
    required this.showProBadge,
  });

  final KiteColors colors;

  /// `null` finché gli insight non sono caricati: la caption non annuncia un
  /// numero che ancora non esiste.
  final int? insightCount;
  final int sessionCount;
  final bool showProBadge;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  KiteIcon.coach(color: colors.coach, size: 19),
                  const SizedBox(width: 9),
                  KiteScreenTitle(kCoachTitleText, color: colors.textPrimary),
                ],
              ),
              const SizedBox(height: 9),
              Text(
                kCoachHeaderCaption(
                  insightCount: insightCount,
                  sessionCount: sessionCount,
                ),
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w400,
                  fontSize: 10.5,
                  color: colors.textTertiary,
                ),
              ),
            ],
          ),
        ),
        if (showProBadge) _ProBadge(colors: colors),
      ],
    );
  }
}

class _ProBadge extends StatelessWidget {
  const _ProBadge({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        border: Border.all(color: colors.coach.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(KiteRadii.r1),
      ),
      child: Text(
        kCoachProBadgeText,
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontWeight: FontWeight.w600,
          // 9 e non 8.5: il pavimento tipografico di ui-spec §1.4 (fuori
          // dalla tab bar) è 9px, e `font_floor_test.dart` lo fa rispettare.
          fontSize: 9,
          letterSpacing: 0.1 * 9,
          color: colors.coach,
        ),
      ),
    );
  }
}

// ── Card di stato (riusata anche dalla chat) ───────────────────────────────

class CoachStateCard extends StatelessWidget {
  const CoachStateCard({
    super.key,
    required this.colors,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final KiteColors colors;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final String? label = actionLabel;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message,
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w400,
              fontSize: 13,
              height: 1.5,
              color: colors.textSecondary,
            ),
          ),
          if (label != null) ...[
            const SizedBox(height: 14),
            Semantics(
              button: true,
              label: label,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onAction,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    border: Border.all(color: colors.coach.withValues(alpha: 0.5)),
                    borderRadius: BorderRadius.circular(KiteRadii.r1),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w600,
                      fontSize: 9.5,
                      letterSpacing: 0.1 * 9.5,
                      color: colors.coach,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Card insight (una sola anatomia, la label cambia col kind) ─────────────

class _InsightCard extends StatelessWidget {
  const _InsightCard({required this.colors, required this.insight});

  final KiteColors colors;
  final CoachInsight insight;

  @override
  Widget build(BuildContext context) {
    final bool isPattern = insight.kind == CoachInsightKind.pattern;
    final Color labelColor = switch (insight.kind) {
      CoachInsightKind.pattern => colors.coach,
      CoachInsightKind.progression => colors.ok,
      // L'unico amber della schermata: è un target di PB (eccezione già
      // documentata a ui-spec §1.3 per questa card).
      CoachInsightKind.milestone => colors.signal,
      CoachInsightKind.answer => colors.coach,
    };
    final String label = switch (insight.kind) {
      CoachInsightKind.pattern => 'PATTERN RILEVATO',
      CoachInsightKind.progression => 'PROGRESSIONE · 30 GIORNI',
      CoachInsightKind.milestone => 'PROSSIMO TRAGUARDO',
      CoachInsightKind.answer => 'COACH',
    };

    final Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MonoLabel(label, color: labelColor),
        const SizedBox(height: 12),
        Text(
          insight.headline,
          style: TextStyle(
            fontFamily: 'Archivo',
            fontWeight: FontWeight.w600,
            fontSize: isPattern ? 17 : 15,
            height: 1.28,
            letterSpacing: -0.015 * (isPattern ? 17 : 15),
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(height: 11),
        Text(
          insight.body,
          style: TextStyle(
            fontFamily: 'Archivo',
            fontWeight: FontWeight.w400,
            fontSize: 12.5,
            height: 1.6,
            color: colors.textSecondary,
          ),
        ),
      ],
    );

    if (isPattern) {
      return KiteCard(
        colors: colors,
        accentColor: colors.coach.withValues(alpha: 0.45),
        child: content,
      );
    }
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r3),
      ),
      child: content,
    );
  }
}

// ── CTA "Chiedi al Coach" ──────────────────────────────────────────────────

class _StickyAskCoach extends StatelessWidget {
  const _StickyAskCoach({required this.colors, required this.onTap});

  final KiteColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, 14, KiteSpacing.s5, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [colors.bgInk.withValues(alpha: 0), colors.bgInk],
          stops: const [0, 0.3],
        ),
      ),
      child: KiteCoachButton(
        colors: colors,
        label: kCoachAskCtaText,
        onPressed: onTap,
      ),
    );
  }
}
