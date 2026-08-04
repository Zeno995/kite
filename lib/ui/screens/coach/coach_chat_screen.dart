/// S9 Coach — conversation (ui-spec §3 8.2). Rewritten in place by the S9
/// screen-agent; class name below is frozen (referenced by `router.dart`,
/// route `/coach/chat`).
///
/// MOCK per ui-spec §3 8.2's own classification — no LLM/coach backend, UI
/// shell only. Seed messages/suggested replies/privacy note all come from
/// `data/mock/mock_providers.dart` (`coachChatProvider`,
/// `coachChatSessionCountProvider`, `coachSuggestedRepliesProvider`,
/// `coachPrivacyNoteProvider`), which wrap `data/mock/mock_data.dart`'s
/// const sample data — no network calls.
///
/// Additive mock data (`data/mock/mock_data.dart`, per the task brief):
/// `CoachMessage.postChartText` was added so the Coach's reply can carry
/// prose *after* the embedded chart too, matching the mockup's exact
/// anatomy (prose → chart → more prose) — the field didn't exist before this
/// screen needed it. The Coach message's `text`/`postChartText` were also
/// corrected to the mockup's verbatim IT copy (the previous single-string
/// value was a paraphrase, not the exact sample text the task requires) —
/// see that field's doc comment.
///
/// Ephemeral chat: tapping a suggested-reply chip, or sending whatever's
/// typed in the input field, appends a local user bubble + a canned
/// "Coach is thinking… (arrivo in fase 3)" Coach bubble to plain widget
/// state ([_CoachChatScreenState._messages]) — same "ephemeral, local-only,
/// never persisted" convention `post_detail_screen.dart`'s comment composer
/// documents. Gone the moment this screen is popped.
///
/// Required self-identification banner (established pattern, duplicated
/// locally per this codebase's per-screen-file convention).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/mock/mock_data.dart';
import '../../../data/mock/mock_providers.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/tolerance_note.dart';
import '../../shell/router.dart';

/// See `feed_screen.dart`'s identical constant for why this is duplicated
/// rather than shared.
const String _kPreviewBannerText = 'Anteprima · coach in arrivo';

/// Canned Coach reply for any ephemeral exchange (chip tap or free-text
/// send) — task-specified literal copy signalling the real backend lands in
/// fase 3.
const String _kThinkingReply = 'Coach is thinking… (arrivo in fase 3)';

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

/// [_messages] is plain widget state, not Riverpod state — nothing here is
/// meant to survive navigating away (see this file's library doc comment on
/// "Ephemeral chat"). Seeded once from `coachChatProvider` in [initState].
class _CoachChatScreenState extends ConsumerState<CoachChatScreen> {
  late List<CoachMessage> _messages;
  final TextEditingController _inputController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _messages = List.of(ref.read(coachChatProvider));
  }

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  /// Appends a local-only ("ephemeral" — see class doc comment) user bubble
  /// with [text] plus a canned Coach reply. No-ops on empty/whitespace
  /// input.
  void _appendExchange(String text) {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) return;
    setState(() {
      _messages = [
        ..._messages,
        CoachMessage(role: CoachMessageRole.user, text: trimmed),
        const CoachMessage(role: CoachMessageRole.coach, text: _kThinkingReply),
      ];
    });
  }

  void _handleChipTap(String label) => _appendExchange(label);

  void _handleSend() {
    _appendExchange(_inputController.text);
    _inputController.clear();
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final int sessionCount = ref.watch(coachChatSessionCountProvider);
    final List<String> suggestedReplies = ref.watch(
      coachSuggestedRepliesProvider,
    );
    final String privacyNote = ref.watch(coachPrivacyNoteProvider);

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _Header(
              colors: colors,
              sessionCount: sessionCount,
              onBack: () => _goBack(context),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  KiteSpacing.s5,
                  16,
                  KiteSpacing.s5,
                  KiteSpacing.s6,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _PreviewBanner(colors: colors),
                    const SizedBox(height: KiteSpacing.s4),
                    for (int i = 0; i < _messages.length; i++) ...[
                      if (i > 0) const SizedBox(height: 14),
                      _MessageBubble(colors: colors, message: _messages[i]),
                    ],
                    const SizedBox(height: 14),
                    _SuggestedChips(
                      colors: colors,
                      labels: suggestedReplies,
                      onTap: _handleChipTap,
                    ),
                    const SizedBox(height: KiteSpacing.s5),
                    ToleranceNote(colors: colors, headline: null, body: privacyNote),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: _InputBar(
          colors: colors,
          controller: _inputController,
          onSend: _handleSend,
        ),
      ),
    );
  }
}

// ── Preview banner (required self-identification) ─────────────────────────

class _PreviewBanner extends StatelessWidget {
  const _PreviewBanner({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          border: Border.all(color: colors.hairline),
          borderRadius: BorderRadius.circular(KiteRadii.r1),
        ),
        child: MonoLabel(_kPreviewBannerText, color: colors.textTertiary),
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
          _BackChevron(colors: colors, onTap: onBack),
          const SizedBox(width: 12),
          KiteIcon.coach(color: colors.coach, size: 17),
          const SizedBox(width: 9),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Coach',
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 5),
              MonoLabel(
                'READING YOUR LAST $sessionCount SESSIONS',
                color: colors.textTertiary,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Same anatomy as `spot_screen.dart`/`leaderboard_screen.dart`'s identical
/// private widget — duplicated locally per this codebase's established
/// per-screen-file convention for this exact component.
class _BackChevron extends StatelessWidget {
  const _BackChevron({required this.colors, required this.onTap});

  final KiteColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Back',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: colors.hairlineStrong),
                borderRadius: BorderRadius.circular(4),
              ),
              child: KiteIcon.chevronBack(color: colors.textSecondary, size: 14),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Chat bubbles ─────────────────────────────────────────────────────────

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.colors, required this.message});

  final KiteColors colors;
  final CoachMessage message;

  @override
  Widget build(BuildContext context) {
    final bool isUser = message.role == CoachMessageRole.user;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: isUser ? 280 : 320),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
          decoration: BoxDecoration(
            color: isUser ? colors.bgRaised : colors.bgSurface,
            border: isUser
                ? null
                : Border.all(color: colors.coach.withValues(alpha: 0.35)),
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
              Text(
                message.text,
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w400,
                  fontSize: 13,
                  height: 1.5,
                  color: colors.textPrimary,
                ),
              ),
              if (message.embeddedChartValues != null) ...[
                const SizedBox(height: 13),
                _FoilTimeChart(colors: colors, values: message.embeddedChartValues!),
              ],
              if (message.postChartText != null) ...[
                const SizedBox(height: 12),
                Text(
                  message.postChartText!,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w400,
                    fontSize: 13,
                    height: 1.6,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// "FOIL TIME PER 15 MIN" embedded bar chart — ui-spec §3 8.2: declining
/// bars, the last ones turning `alert` red. `bg.map` plate, per §2 "Charts".
class _FoilTimeChart extends StatelessWidget {
  const _FoilTimeChart({required this.colors, required this.values});

  final KiteColors colors;
  final List<double> values;

  /// Bars from this index onward render `alert` red — matches the mockup's
  /// "declining bars turning red toward the end" (last two of its 8 bars are
  /// red); this app's sample data has 5 bars, so the last two stay the same
  /// proportion of the series.
  static const int _redFromEnd = 2;

  @override
  Widget build(BuildContext context) {
    final double maxV = values.isEmpty
        ? 1
        : values.reduce((a, b) => a > b ? a : b);
    final int redFromIndex = (values.length - _redFromEnd).clamp(
      0,
      values.length,
    );

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.bgMap,
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MonoLabel('FOIL TIME PER 15 MIN', color: colors.textTertiary),
          const SizedBox(height: 10),
          SizedBox(
            height: 44,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (int i = 0; i < values.length; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Expanded(
                    child: FractionallySizedBox(
                      heightFactor: maxV == 0 ? 0 : (values[i] / maxV).clamp(0, 1),
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        color: i >= redFromIndex ? colors.alert : colors.measure,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          // Session start/end (matches the same Lo Stagnone session's
          // `15:10–17:31` window shown on Session Detail 3.1's sample data)
          // — decorative axis labels, not modelled in `CoachMessage`.
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('15:10', style: _axisLabelStyle(colors)),
              Text('17:31', style: _axisLabelStyle(colors)),
            ],
          ),
        ],
      ),
    );
  }

  TextStyle _axisLabelStyle(KiteColors colors) => TextStyle(
    fontFamily: 'IBMPlexMono',
    fontWeight: FontWeight.w400,
    fontSize: 8,
    color: colors.textTertiary,
  );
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
                  hintText: 'Ask about a session…',
                  hintStyle: TextStyle(
                    fontFamily: 'Archivo',
                    fontSize: 12.5,
                    color: colors.textTertiary,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 15,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(KiteRadii.r1),
                    borderSide: BorderSide(color: colors.hairline),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(KiteRadii.r1),
                    borderSide: BorderSide(color: colors.hairline),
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
              label: 'Send',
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
