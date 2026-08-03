/// S6 Post detail (ui-spec §3 5.2). Rewritten in place by the S6
/// screen-agent; class name + constructor signature below are frozen
/// (referenced by `router.dart`, route `/post/:id`).
///
/// MOCK per ui-spec §3 5.2's own classification — same community-backend gap
/// as 5.1. Two things on this screen are deliberately *not* wired to any
/// backend, and both say so explicitly rather than pretending otherwise:
/// - `▶ REPLAY THIS JUMP` is non-functional — tapping it surfaces a mono
///   toast explaining replay ships with the real community feature later.
/// - The comment composer appends a comment to local widget state only
///   ("ephemeral" — see `_PostDetailScreenState`'s doc comment); it is never
///   persisted anywhere and is gone the moment this screen is popped.
///
/// Required self-identification (controller decision, not itself drawn in
/// the mockup, duplicated from `feed_screen.dart` — see that file's doc
/// comment for why it isn't shared): the `ANTEPRIMA · COMMUNITY IN ARRIVO`
/// banner chip.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/mock/mock_data.dart';
import '../../../data/mock/mock_providers.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_card.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../shell/router.dart';

/// See `feed_screen.dart`'s identical constant for why this is duplicated
/// rather than shared.
const String _kPreviewBannerText = 'Anteprima · community in arrivo';

const String _kReplayToastText = 'Replay is coming with community.';

void _goBack(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(KiteRoutes.feed);
  }
}

final class PostDetailScreen extends ConsumerStatefulWidget {
  const PostDetailScreen({super.key, required this.postId});

  final String postId;

  @override
  ConsumerState<PostDetailScreen> createState() => _PostDetailScreenState();
}

/// [_comments]/[_localCommentCount]/[_sendItDelta] are all plain widget
/// state, not Riverpod state — nothing here is meant to survive navigating
/// away (ui-spec §3 5.2 is MOCK; there is no backend to persist a comment or
/// a reaction to). Seeded once from `postCommentsProvider`/`FeedPost.
/// sendItCount` in [initState] and mutated locally from then on.
class _PostDetailScreenState extends ConsumerState<PostDetailScreen> {
  late List<Comment> _comments;
  int _localCommentCount = 0;
  int _sendItDelta = 0;
  final TextEditingController _composerController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _comments = List.of(ref.read(postCommentsProvider(widget.postId)));
  }

  @override
  void dispose() {
    _composerController.dispose();
    super.dispose();
  }

  void _handleSendIt() => setState(() => _sendItDelta++);

  /// Appends a local-only ("ephemeral" — see this class's doc comment)
  /// comment from whatever's currently typed. No-ops on empty/whitespace
  /// input.
  void _handleSend() {
    final String text = _composerController.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _comments = [
        ..._comments,
        Comment(
          id: 'local-${DateTime.now().microsecondsSinceEpoch}',
          authorName: 'You',
          isAuthor: false,
          timeAgoLabel: 'NOW',
          bodyText: text,
        ),
      ];
      _localCommentCount++;
    });
    _composerController.clear();
    FocusScope.of(context).unfocus();
  }

  void _showComingSoonToast(BuildContext context, String text) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text, style: KiteText.note(color: context.kiteColors.textPrimary)),
        backgroundColor: context.kiteColors.bgRaised,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final FeedPost? post = ref.watch(feedPostProvider(widget.postId));

    if (post == null) {
      return Scaffold(
        backgroundColor: colors.bgInk,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(KiteSpacing.s5),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Post not found.',
                    style: KiteText.note(color: colors.textTertiary),
                  ),
                  const SizedBox(height: KiteSpacing.s4),
                  _BackChevron(colors: colors, onTap: () => _goBack(context)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final int sendItCount = post.sendItCount + _sendItDelta;
    final int commentCount = post.commentCount + _localCommentCount;

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            KiteSpacing.s5,
            6,
            KiteSpacing.s5,
            KiteSpacing.s8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(
                colors: colors,
                post: post,
                onBack: () => _goBack(context),
                onMore: () => _showComingSoonToast(
                  context,
                  'More actions — coming with community.',
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: _PreviewBanner(colors: colors),
              ),
              const SizedBox(height: 18),
              _RecordCard(
                colors: colors,
                post: post,
                onReplay: () => _showComingSoonToast(context, _kReplayToastText),
              ),
              const SizedBox(height: 14),
              _StatsRow(colors: colors, post: post),
              const SizedBox(height: 16),
              _ReactionBar(
                colors: colors,
                sendItCount: sendItCount,
                commentCount: commentCount,
                onSendIt: _handleSendIt,
              ),
              const SizedBox(height: 22),
              MonoLabel('$commentCount comments', color: colors.textTertiary),
              const SizedBox(height: 14),
              for (int i = 0; i < _comments.length; i++) ...[
                if (i > 0) const SizedBox(height: 14),
                _CommentRow(colors: colors, comment: _comments[i]),
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: _Composer(
          colors: colors,
          controller: _composerController,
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r1),
      ),
      child: MonoLabel(_kPreviewBannerText, color: colors.textTertiary),
    );
  }
}

// ── Header ──────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  const _Header({
    required this.colors,
    required this.post,
    required this.onBack,
    required this.onMore,
  });

  final KiteColors colors;
  final FeedPost post;
  final VoidCallback onBack;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _BackChevron(colors: colors, onTap: onBack),
        const SizedBox(width: 12),
        Expanded(
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.bgRaised,
                  border: Border.all(color: colors.hairline),
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    post.authorName,
                    style: TextStyle(
                      fontFamily: 'Archivo',
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${post.spotName.toUpperCase()} · ${post.timeAgoLabel}',
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w400,
                      fontSize: 9,
                      color: colors.textTertiary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Semantics(
          button: true,
          label: 'More',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onMore,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(child: KiteIcon.more(color: colors.textTertiary, size: 18)),
            ),
          ),
        ),
      ],
    );
  }
}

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

// ── Spot record hero card ──────────────────────────────────────────────────

/// ui-spec §3 5.2: "amber-bordered `SPOT RECORD · HEIGHT` card (giant
/// numeral 62px, arc chart, `▶ REPLAY THIS JUMP` outline button)". This
/// border + numeral + arc is one half of this screen's two permitted amber
/// "signal" instances (task rule: "5.2: SEND IT + record card family") — the
/// replay button itself stays a plain outline per the mockup (never amber;
/// it's not this screen's *primary* action, `SEND IT` is).
class _RecordCard extends StatelessWidget {
  const _RecordCard({required this.colors, required this.post, required this.onReplay});

  final KiteColors colors;
  final FeedPost post;
  final VoidCallback onReplay;

  static TextStyle _heroStyle(Color color) => TextStyle(
    fontFamily: 'IBMPlexMono',
    fontWeight: FontWeight.w600,
    fontSize: 62,
    height: 0.84,
    letterSpacing: -0.05 * 62,
    color: color,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  @override
  Widget build(BuildContext context) {
    return KiteCard(
      colors: colors,
      accentColor: colors.signal.withValues(alpha: 0.4),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MonoLabel('Spot record · height', color: colors.signal),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                post.heightM?.toStringAsFixed(1) ?? '—',
                style: _heroStyle(colors.signal),
              ),
              const SizedBox(width: 14),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'METRES ±0.2',
                      style: TextStyle(
                        fontFamily: 'IBMPlexMono',
                        fontWeight: FontWeight.w500,
                        fontSize: 10,
                        letterSpacing: 0.14 * 10,
                        color: colors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      '${post.airtimeS?.toStringAsFixed(2) ?? '—'} S AIRTIME',
                      style: TextStyle(
                        fontFamily: 'IBMPlexMono',
                        fontWeight: FontWeight.w400,
                        fontSize: 10,
                        color: colors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 92,
            width: double.infinity,
            child: CustomPaint(
              painter: _RecordArcPainter(
                baselineColor: colors.hairline,
                arcColor: colors.signal,
                popColor: colors.measure,
                landColor: colors.ok,
              ),
            ),
          ),
          const SizedBox(height: 12),
          KiteOutlineButton(
            colors: colors,
            label: '▶ replay this jump',
            onPressed: onReplay,
          ),
        ],
      ),
    );
  }
}

/// Transcribed from the mockup's SVG (~line 611, viewBox 330×92): baseline +
/// amber arc + apex dot + a cyan "pop" tick at the take-off end and a green
/// "land" tick at the landing end.
class _RecordArcPainter extends CustomPainter {
  const _RecordArcPainter({
    required this.baselineColor,
    required this.arcColor,
    required this.popColor,
    required this.landColor,
  });

  final Color baselineColor;
  final Color arcColor;
  final Color popColor;
  final Color landColor;

  static const double _viewW = 330;
  static const double _viewH = 92;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final double sx = size.width / _viewW;
    final double sy = size.height / _viewH;
    Offset p(double x, double y) => Offset(x * sx, y * sy);

    canvas.drawLine(
      p(0, 84),
      p(330, 84),
      Paint()
        ..color = baselineColor
        ..strokeWidth = 1,
    );

    final Path arc = Path()
      ..moveTo(p(24, 84).dx, p(24, 84).dy)
      ..quadraticBezierTo(p(165, -14).dx, p(165, -14).dy, p(306, 84).dx, p(306, 84).dy);
    canvas.drawPath(
      arc,
      Paint()
        ..color = arcColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(p(165, 15), 4.5, Paint()..color = arcColor);

    canvas.drawLine(
      p(24, 76),
      p(24, 92),
      Paint()
        ..color = popColor
        ..strokeWidth = 2,
    );
    canvas.drawLine(
      p(306, 76),
      p(306, 92),
      Paint()
        ..color = landColor
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _RecordArcPainter oldDelegate) =>
      baselineColor != oldDelegate.baselineColor ||
      arcColor != oldDelegate.arcColor ||
      popColor != oldDelegate.popColor ||
      landColor != oldDelegate.landColor;
}

// ── 3-up stats ──────────────────────────────────────────────────────────

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.colors, required this.post});

  final KiteColors colors;
  final FeedPost post;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _StatCell(
            colors: colors,
            value: post.jumpsCount?.toString() ?? '—',
            label: 'Jumps',
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatCell(
            colors: colors,
            value: post.topSpeedKt?.toStringAsFixed(1) ?? '—',
            label: 'Kt top',
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatCell(
            colors: colors,
            value: post.ridingTimeLabel ?? '—',
            label: 'Riding',
          ),
        ),
      ],
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({required this.colors, required this.value, required this.label});

  final KiteColors colors;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w600,
              fontSize: 17,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 5),
          MonoLabel(label, color: colors.textTertiary),
        ],
      ),
    );
  }
}

// ── Reaction bar ────────────────────────────────────────────────────────

/// ui-spec §3 5.2: "3-way reaction bar (`▲ SEND IT · 168` amber-filled
/// primary, count-only outline buttons for the other two)". `SEND IT` is
/// this screen's single primary action + the other half of its two
/// permitted amber instances (see `_RecordCard`'s doc comment) — tapping it
/// increments [sendItCount] purely locally (ui-spec task rule), never a real
/// reaction write.
class _ReactionBar extends StatelessWidget {
  const _ReactionBar({
    required this.colors,
    required this.sendItCount,
    required this.commentCount,
    required this.onSendIt,
  });

  final KiteColors colors;
  final int sendItCount;
  final int commentCount;
  final VoidCallback onSendIt;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: KitePrimaryButton(
            colors: colors,
            label: '▲ send it · $sendItCount',
            onPressed: onSendIt,
          ),
        ),
        const SizedBox(width: 8),
        _ReactionCountChip(colors: colors, text: '◻ $commentCount'),
        const SizedBox(width: 8),
        _ReactionCountChip(colors: colors, text: '⤴'),
      ],
    );
  }
}

/// Decorative, non-interactive count display — ui-spec §3 5.2 only calls
/// `SEND IT` out as interactive ("tapping SEND IT increments locally,
/// purely visual"); the other two reaction slots are display-only in this
/// mock, same as the equivalent cells in `feed_screen.dart`'s `_ActionBar`.
class _ReactionCountChip extends StatelessWidget {
  const _ReactionCountChip({required this.colors, required this.text});

  final KiteColors colors;
  final String text;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 15),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border.all(color: colors.hairlineStrong),
          borderRadius: BorderRadius.circular(KiteRadii.r1),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontWeight: FontWeight.w500,
            fontSize: 10,
            color: colors.textSecondary,
          ),
        ),
      ),
    );
  }
}

// ── Comments ────────────────────────────────────────────────────────────

class _CommentRow extends StatelessWidget {
  const _CommentRow({required this.colors, required this.comment});

  final KiteColors colors;
  final Comment comment;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(shape: BoxShape.circle, color: colors.bgRaised),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    comment.authorName,
                    style: TextStyle(
                      fontFamily: 'Archivo',
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                      color: colors.textPrimary,
                    ),
                  ),
                  if (comment.isAuthor) ...[
                    const SizedBox(width: 8),
                    _AuthorBadge(colors: colors),
                  ],
                  const SizedBox(width: 8),
                  Text(
                    comment.timeAgoLabel,
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w400,
                      fontSize: 9,
                      color: colors.textTertiary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                comment.bodyText,
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w400,
                  fontSize: 12.5,
                  height: 1.5,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AuthorBadge extends StatelessWidget {
  const _AuthorBadge({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Text(
        'AUTHOR',
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontWeight: FontWeight.w600,
          fontSize: 7.5,
          letterSpacing: 0.08 * 7.5,
          color: colors.textTertiary,
        ),
      ),
    );
  }
}

// ── Composer ────────────────────────────────────────────────────────────

/// Sticky comment input — ui-spec §3 5.2: "sticky comment composer input +
/// send button". Appends a local-only, ephemeral comment on send (see
/// `_PostDetailScreenState._handleSend`'s doc comment) — nothing here is
/// persisted or sent anywhere.
class _Composer extends StatelessWidget {
  const _Composer({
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
                  hintText: 'Add a comment…',
                  hintStyle: TextStyle(
                    fontFamily: 'Archivo',
                    fontSize: 12.5,
                    color: colors.textTertiary,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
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
              label: 'Send comment',
              child: GestureDetector(
                key: const Key('postDetailSendButton'),
                behavior: HitTestBehavior.opaque,
                onTap: onSend,
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: colors.bgRaised,
                    borderRadius: BorderRadius.circular(KiteRadii.r1),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '↑',
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w500,
                      fontSize: 14,
                      color: colors.textTertiary,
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
