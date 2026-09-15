/// S9 Coach — conversazione reale (ui-spec §3 8.2), fase 3.
///
/// REAL: ogni risposta viene dalla Edge Function `coach` via
/// [coachAnswerAction] (E10.4/E10.3), sulle sole sessioni locali degli
/// ultimi 30 giorni. Sparita la risposta finta "Il coach sta pensando…
/// (arriva in fase 3)", spariti i messaggi di esempio e il banner ANTEPRIMA.
///
/// La conversazione resta effimera (stato di widget, non persistita): il
/// server salva solo l'insight in cache, non la cronologia della chat.
/// Uscendo dalla schermata la conversazione sparisce — comportamento
/// invariato e dichiarato in UI dall'empty state.
///
/// La nota privacy è `coachDisclosureShort` (E10.3), l'unica formulazione
/// che nomina il trasferimento delle metriche pseudonimizzate al fornitore
/// del modello.
///
/// Invarianti ereditate da E6.7 e mantenute qui: la barra di input vive nel
/// body, ultimo figlio della `Column` (N320 — il resize per `viewInsets` la
/// porta sopra la tastiera), e dopo ogni turno la vista scorre in fondo
/// (A97).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/kite_log.dart';
import '../../../data/coach/coach_providers.dart';
import '../../../data/coach/coach_repository.dart';
import '../../../domain/coach_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/widgets/back_chevron.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/tolerance_note.dart';
import '../../shell/router.dart';
import 'coach_screen.dart';

/// Domande suggerite: sono *prompt*, non contenuti — restano fisse e
/// oneste (nessuna promette una feature che non c'è: niente "mostra le mie
/// clip", che richiederebbe un video che non registriamo). Vivono nell'ARB
/// come tutto il resto della copy (review finale, rilievo 3).
List<String> coachSuggestedPrompts(AppLocalizations l10n) => [
  l10n.coachPromptProgress,
  l10n.coachPromptWeakness,
  l10n.coachPromptNextSession,
];

enum _BubbleRole { user, coach, error }

class _ChatBubble {
  const _ChatBubble({required this.role, required this.text, this.headline});

  final _BubbleRole role;
  final String text;

  /// Solo per le risposte del Coach: `CoachInsight.headline`, reso in
  /// grassetto sopra il corpo. `null` per le bolle utente/errore.
  final String? headline;
}

void _goBack(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(KiteRoutes.coach);
  }
}

final class CoachChatScreen extends ConsumerStatefulWidget {
  const CoachChatScreen({super.key});

  @override
  ConsumerState<CoachChatScreen> createState() => _CoachChatScreenState();
}

class _CoachChatScreenState extends ConsumerState<CoachChatScreen> {
  final List<_ChatBubble> _messages = [];
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scroll = ScrollController();
  bool _sending = false;

  @override
  void dispose() {
    _inputController.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// A97: a layout avvenuto, scorri in fondo — la bolla appena inviata (e la
  /// risposta) devono essere visibili senza che sia l'utente a scorrere.
  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      unawaited(
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: KiteDurations.tick,
          curve: kiteCurve,
        ),
      );
    });
  }

  /// Traduce le eccezioni del repository in copy leggibile. Mai un
  /// `catch (_)` muto: ogni ramo inatteso finisce in `KiteLog.w` con
  /// stacktrace prima di diventare una bolla d'errore.
  String _errorTextFor(AppLocalizations l10n, Object error, StackTrace stack) {
    if (error is CoachQuotaExceededException) return l10n.coachStateQuota;
    if (error is CoachConsentRequiredException) return l10n.coachStateConsent;
    if (error is CoachPremiumRequiredException) return l10n.coachStatePremium;
    if (error is CoachUnavailableException) return l10n.coachStateError;
    KiteLog.w('coach.chat', 'errore inatteso dalla richiesta Coach', error: error, stackTrace: stack);
    return l10n.coachStateError;
  }

  Future<void> _send(AppLocalizations l10n, String raw) async {
    final String question = raw.trim();
    if (question.isEmpty || _sending) return;
    setState(() {
      _messages.add(_ChatBubble(role: _BubbleRole.user, text: question));
      _sending = true;
    });
    _scrollToBottom();
    try {
      final CoachInsight answer = await coachAnswerAction(ref, question);
      if (!mounted) return;
      setState(() {
        _messages.add(
          _ChatBubble(role: _BubbleRole.coach, text: answer.body, headline: answer.headline),
        );
      });
    } catch (e, st) {
      if (!mounted) return;
      setState(() {
        _messages.add(
          _ChatBubble(role: _BubbleRole.error, text: _errorTextFor(l10n, e, st)),
        );
      });
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _scrollToBottom();
      }
    }
  }

  void _handleSend(AppLocalizations l10n) {
    final String text = _inputController.text;
    _inputController.clear();
    FocusScope.of(context).unfocus();
    unawaited(_send(l10n, text));
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    final int sessionCount = ref.watch(coachSessionCountProvider);
    final CoachGate gate = ref.watch(coachGateProvider);

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: Column(
          children: [
            _Header(
              colors: colors,
              sessionCount: sessionCount,
              onBack: () => _goBack(context),
            ),
            Expanded(
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(
                  KiteSpacing.s5,
                  16,
                  KiteSpacing.s5,
                  KiteSpacing.s6,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (gate != CoachGate.ready)
                      CoachStateCard(
                        colors: colors,
                        message: switch (gate) {
                          CoachGate.offline => l10n.coachStateOffline,
                          CoachGate.signedOut => l10n.coachStateSignedOut,
                          CoachGate.notPremium => l10n.coachStatePremium,
                          CoachGate.noConsent => l10n.coachStateConsent,
                          CoachGate.notEnoughSessions => l10n.coachStateNotEnough(
                            kCoachMinSessions,
                            sessionCount,
                          ),
                          CoachGate.ready => l10n.coachChatEmpty,
                        },
                      )
                    else ...[
                      if (_messages.isEmpty)
                        Text(
                          l10n.coachChatEmpty,
                          style: TextStyle(
                            fontFamily: 'Archivo',
                            fontWeight: FontWeight.w400,
                            fontSize: 13,
                            color: colors.textTertiary,
                          ),
                        ),
                      for (int i = 0; i < _messages.length; i++) ...[
                        if (i > 0) const SizedBox(height: 14),
                        _MessageBubble(colors: colors, message: _messages[i]),
                      ],
                      if (_sending) ...[
                        const SizedBox(height: 14),
                        MonoLabel(
                          l10n.coachChatThinking,
                          color: colors.textTertiary,
                          uppercase: false,
                        ),
                      ],
                      const SizedBox(height: 14),
                      _SuggestedChips(
                        colors: colors,
                        labels: coachSuggestedPrompts(l10n),
                        onTap: (String label) => unawaited(_send(l10n, label)),
                      ),
                    ],
                    const SizedBox(height: KiteSpacing.s5),
                    ToleranceNote(
                      colors: colors,
                      headline: null,
                      body: l10n.coachDisclosureShort,
                    ),
                  ],
                ),
              ),
            ),
            // Come in `post_detail_screen.dart` (N320): la barra di input sta
            // nel body, non nel `bottomNavigationBar`, così il resize per
            // `viewInsets` la porta sopra la tastiera. Senza gate aperto non
            // c'è niente da chiedere, quindi non compare affatto.
            if (gate == CoachGate.ready)
              _InputBar(
                colors: colors,
                controller: _inputController,
                onSend: () => _handleSend(l10n),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Header (back + coach icon + title + caption) ────────────────────────────

class _Header extends StatelessWidget {
  const _Header({
    required this.colors,
    required this.sessionCount,
    required this.onBack,
  });

  final KiteColors colors;
  final int sessionCount;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(
        KiteSpacing.s5,
        KiteSpacing.s2,
        KiteSpacing.s5,
        KiteSpacing.s4,
      ),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.hairline)),
      ),
      child: Row(
        children: [
          BackChevron(colors: colors, onTap: onBack),
          const SizedBox(width: 12),
          KiteIcon.coach(color: colors.coach, size: 17),
          const SizedBox(width: 9),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.coachTitle,
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 5),
              MonoLabel(
                l10n.coachChatReadingCaption(sessionCount),
                color: colors.textTertiary,
                uppercase: false,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Chat bubbles ─────────────────────────────────────────────────────────

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.colors, required this.message});

  final KiteColors colors;
  final _ChatBubble message;

  @override
  Widget build(BuildContext context) {
    final bool isUser = message.role == _BubbleRole.user;
    final bool isError = message.role == _BubbleRole.error;
    final Color borderColor = isError
        ? colors.alert.withValues(alpha: 0.45)
        : colors.coach.withValues(alpha: 0.35);
    final String? headline = message.headline;

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: isUser ? 280 : 320),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
          decoration: BoxDecoration(
            color: isUser ? colors.bgRaised : colors.bgSurface,
            border: isUser ? null : Border.all(color: borderColor),
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(8),
              topRight: const Radius.circular(8),
              bottomLeft: Radius.circular(isUser ? 8 : 3),
              bottomRight: Radius.circular(isUser ? 3 : 8),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (headline != null) ...[
                Text(
                  headline,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    height: 1.4,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Text(
                message.text,
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w400,
                  fontSize: 13,
                  height: 1.5,
                  color: isError ? colors.alert : colors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Suggested-reply chips ────────────────────────────────────────────────

class _SuggestedChips extends StatelessWidget {
  const _SuggestedChips({
    required this.colors,
    required this.labels,
    required this.onTap,
  });

  final KiteColors colors;
  final List<String> labels;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final label in labels)
          Semantics(
            button: true,
            label: label,
            child: InkWell(
              onTap: () => onTap(label),
              borderRadius: BorderRadius.circular(KiteRadii.r1),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 11,
                ),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border.all(color: colors.hairline),
                  borderRadius: BorderRadius.circular(KiteRadii.r1),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w500,
                    fontSize: 10.5,
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ── Sticky input bar ─────────────────────────────────────────────────────

class _InputBar extends StatelessWidget {
  const _InputBar({
    required this.colors,
    required this.controller,
    required this.onSend,
  });

  final KiteColors colors;
  final TextEditingController controller;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgInk,
        border: Border(top: BorderSide(color: colors.hairline)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          KiteSpacing.s5,
          14,
          KiteSpacing.s5,
          14,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                onSubmitted: (_) => onSend(),
                textInputAction: TextInputAction.send,
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontSize: 12.5,
                  color: colors.textPrimary,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: AppLocalizations.of(context).coachChatHint,
                  hintStyle: TextStyle(
                    fontFamily: 'Archivo',
                    fontSize: 12.5,
                    color: colors.textTertiary,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 15,
                  ),
                  // Control boundary (fix round 1, N292 review): the
                  // composer's own field border, not a decorative divider.
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(KiteRadii.r1),
                    borderSide: BorderSide(color: colors.hairlineStrong),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(KiteRadii.r1),
                    borderSide: BorderSide(color: colors.hairlineStrong),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(KiteRadii.r1),
                    borderSide: BorderSide(color: colors.textTertiary),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Semantics(
              button: true,
              label: AppLocalizations.of(context).a11ySendMessage,
              child: GestureDetector(
                key: const Key('coachChatSendButton'),
                behavior: HitTestBehavior.opaque,
                onTap: onSend,
                child: Container(
                  width: 50,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.coach.withValues(alpha: 0.12),
                    border: Border.all(color: colors.coach.withValues(alpha: 0.55)),
                    borderRadius: BorderRadius.circular(KiteRadii.r1),
                  ),
                  child: Text(
                    '↑',
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w500,
                      fontSize: 14,
                      color: colors.coach,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
