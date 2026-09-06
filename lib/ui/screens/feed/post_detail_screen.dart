/// S6 Post detail (ui-spec §3 5.2) — real Supabase-backed post (T10). Class
/// name + constructor signature below are frozen (referenced by
/// `router.dart`, route `/post/:id`).
///
/// REAL per T10: post + comments + reactions all come from
/// `data/community/feed_providers.dart`, itself backed by
/// `FeedRepository`/`SupabaseFeedApi`. `SEND IT` toggles a real per-user
/// reaction row (insert/delete on `reactions`) and the comment composer
/// posts a real row to `comments` — both gated behind `ensureSignedIn`
/// (contract: "Mutazioni passano da ensureSignedIn") and both refresh via
/// realtime (`subscribePostRealtime`, `comments`/`reactions` filtered to
/// this post) so a comment/reaction from another device shows up live while
/// this screen is open. `▶ REPLAY THIS JUMP` stays non-functional (out of
/// this task's contract) — tapping it surfaces a toast saying so.
///
/// Card layout/anatomy below is unchanged from fase 1c (ui-spec §2/§3 5.2)
/// — only the data source moved, so the `ANTEPRIMA` mock-preview banner is
/// gone (global-constraints.md: "Le schermate che passano a dati reali
/// PERDONO il banner ANTEPRIMA").
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/kite_log.dart';
import '../../../data/community/feed_providers.dart';
import '../../../data/community/feed_repository.dart';
import '../../../data/remote/supabase_providers.dart';
import '../../../domain/community_models.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/back_chevron.dart';
import '../../foundation/widgets/kite_avatar.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_card.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/login_sheet.dart';
import '../../foundation/widgets/mini_profile_sheet.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/report_block_sheet.dart';
import '../../shell/router.dart';

const String _kReplayToastText = 'Il replay dei salti arriva con la community.';

const String _kOfflineText =
    'Serve una connessione per questo post — il tracking resta libero offline.';

const String _kLoadErrorText = 'Non è stato possibile caricare il post.';

const String _kNotFoundText = 'Post non trovato.';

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

class _PostDetailScreenState extends ConsumerState<PostDetailScreen> {
  final TextEditingController _composerController = TextEditingController();
  late final ProviderContainer _container;
  VoidCallback? _unsubscribeRealtime;
  bool _sending = false;
  bool _reacting = false;

  @override
  void initState() {
    super.initState();
    // Catturato una volta sola: sopravvive allo smontaggio di questo widget,
    // quindi le `invalidate`/`patch` che atterrano dopo un `await` non
    // lanciano più (audit 33, N297). `listen: false` è obbligatorio in
    // initState.
    _container = ProviderScope.containerOf(context, listen: false);
    // Realtime only for *this* open post (contract: "solo nel post
    // aperto") — subscribed once here, unsubscribed in [dispose]. A no-op
    // callback when offline/not configured (see `subscribePostRealtime`'s
    // own doc comment).
    _unsubscribeRealtime = subscribePostRealtime(
      _container,
      widget.postId,
      currentUserId: _container.read(authRepositoryProvider)?.currentUser?.id,
    );
  }

  @override
  void dispose() {
    _unsubscribeRealtime?.call();
    _composerController.dispose();
    super.dispose();
  }

  Future<void> _handleSendIt(bool currentlyReacted) async {
    if (_reacting) return;
    final bool signedIn = await ensureSignedIn(context, ref);
    if (!signedIn || !mounted) return;
    setState(() => _reacting = true);
    try {
      await toggleReaction(_container, widget.postId, currentlyReacted: currentlyReacted);
    } catch (e, st) {
      // Fix round 1, Important 3 — was silently swallowed before (no
      // catch at all): a network/RLS failure just left the button looking
      // like nothing happened, with the state reloading on the next
      // provider refresh to reveal it never actually toggled.
      KiteLog.w('reaction', 'toggle reazione fallito su ${widget.postId}', error: e, stackTrace: st);
      if (mounted) _showToast(context, 'Non è stato possibile aggiornare la reazione. Riprova.');
    } finally {
      if (mounted) setState(() => _reacting = false);
    }
  }

  Future<void> _handleLoadOlderComments() async {
    // Fix round 1, Important 1: `loadOlder` ora torna l'errore invece di
    // lanciarlo senza handler — qui lo si mostra con lo stesso toast usato
    // per gli altri fallimenti di questa schermata.
    final Object? error = await ref.read(postCommentsProvider(widget.postId).notifier).loadOlder();
    if (error != null && mounted) _showToast(context, 'Commenti precedenti non caricati. Riprova.');
  }

  Future<void> _handleSend() async {
    final String text = _composerController.text.trim();
    if (text.isEmpty || _sending) return;
    final bool signedIn = await ensureSignedIn(context, ref);
    if (!signedIn || !mounted) return;
    setState(() => _sending = true);
    try {
      await addFeedComment(_container, widget.postId, text);
      _composerController.clear();
      if (mounted) FocusScope.of(context).unfocus();
    } on FeedValidationException catch (e) {
      if (mounted) _showToast(context, e.message);
    } catch (e, st) {
      // Prima esisteva solo il ramo di validazione: una rete caduta lasciava
      // un'eccezione async non gestita e nessun segnale all'utente (N297).
      KiteLog.w('feed', 'invio commento fallito su ${widget.postId}', error: e, stackTrace: st);
      if (mounted) _showToast(context, 'Commento non inviato. Riprova.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _showToast(BuildContext context, String text) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text, style: KiteText.note(color: context.kiteColors.textPrimary)),
        backgroundColor: context.kiteColors.bgRaised,
      ),
    );
  }

  Scaffold _statusScaffold(KiteColors colors, String message) {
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
                  message,
                  textAlign: TextAlign.center,
                  style: KiteText.note(color: colors.textTertiary),
                ),
                const SizedBox(height: KiteSpacing.s4),
                BackChevron(colors: colors, onTap: () => _goBack(context)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    // See `feed_screen.dart`'s identical comment — `feedRepositoryProvider`
    // (not `supabaseClientProvider` directly) so widget tests can force the
    // "online" state via a single override.
    final bool offline = ref.watch(feedRepositoryProvider) == null;
    if (offline) return _statusScaffold(colors, _kOfflineText);

    final AsyncValue<PostDetail?> postAsync = ref.watch(feedPostProvider(widget.postId));

    return postAsync.when(
      loading: () => Scaffold(
        backgroundColor: colors.bgInk,
        body: SafeArea(
          child: Center(child: CircularProgressIndicator(color: colors.signal)),
        ),
      ),
      error: (Object error, StackTrace stack) => _statusScaffold(colors, _kLoadErrorText),
      data: (PostDetail? detail) {
        if (detail == null) return _statusScaffold(colors, _kNotFoundText);

        final CommentsState comments =
            ref.watch(postCommentsProvider(widget.postId)).valueOrNull ?? CommentsState.empty;
        final FeedPost post = detail.post;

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
                    onAvatarTap: () => showMiniProfileSheet(context, ref, userId: post.authorId),
                    // `blockUserAndRefreshFeed` is the one centralized
                    // "block" entry point (fix round 1, Critical 1) — it
                    // performs the remote block *and* invalidates every
                    // cache the block affects (`blockedUserIdsProvider` +
                    // `feedPostsProvider`), so the blocked author's posts
                    // are actually gone once the rider goes back to the
                    // feed list, not just superficially refreshed against
                    // the same stale blocked set. Deliberately no
                    // navigation here — `_goBack` depends on a `GoRouter`
                    // ancestor, which every real route into this screen has,
                    // but nothing about "refresh feed" requires leaving the
                    // post the rider is currently looking at.
                    onMore: () => showReportOrBlockSheet(
                      context,
                      ref,
                      targetKind: 'session',
                      targetId: post.id,
                      targetUserId: post.authorId,
                      onBlock: () => blockUserAndRefreshFeed(ref, post.authorId),
                    ),
                  ),
                  const SizedBox(height: 18),
                  _RecordCard(
                    colors: colors,
                    post: post,
                    onReplay: () => _showToast(context, _kReplayToastText),
                  ),
                  const SizedBox(height: 14),
                  _StatsRow(colors: colors, post: post),
                  const SizedBox(height: 16),
                  _ReactionBar(
                    colors: colors,
                    sendItCount: post.sendItCount,
                    commentCount: post.commentCount,
                    onSendIt: _reacting ? null : () => _handleSendIt(detail.reacted),
                  ),
                  const SizedBox(height: 22),
                  MonoLabel('${post.commentCount} comments', color: colors.textTertiary),
                  const SizedBox(height: 14),
                  if (comments.hasOlder) ...[
                    Semantics(
                      button: true,
                      child: InkWell(
                        key: const ValueKey('post-load-older-comments'),
                        onTap: _handleLoadOlderComments,
                        child: Container(
                          alignment: Alignment.center,
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Text(
                            'COMMENTI PRECEDENTI',
                            style: TextStyle(
                              fontFamily: 'IBMPlexMono',
                              fontWeight: FontWeight.w500,
                              fontSize: 10,
                              color: colors.textTertiary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  for (int i = 0; i < comments.comments.length; i++) ...[
                    if (i > 0) const SizedBox(height: 14),
                    _CommentRow(
                      colors: colors,
                      comment: comments.comments[i],
                      // Same centralized `blockUserAndRefreshFeed` as the
                      // post-level "⋯" above, plus this open post's own
                      // comment list — the commenter's own visibility rule
                      // (`comments_select` RLS, `blocked_users`-aware) means
                      // the server already stops returning their comments
                      // here once blocked; the local `postCommentsProvider`
                      // cache just needs telling to re-fetch.
                      onMore: () => showReportOrBlockSheet(
                        context,
                        ref,
                        targetKind: 'comment',
                        targetId: comments.comments[i].id,
                        targetUserId: comments.comments[i].authorId,
                        onBlock: () async {
                          await blockUserAndRefreshFeed(ref, comments.comments[i].authorId);
                          ref.invalidate(postCommentsProvider(widget.postId));
                        },
                      ),
                    ),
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
      },
    );
  }
}

// ── Header ──────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  const _Header({
    required this.colors,
    required this.post,
    required this.onBack,
    required this.onAvatarTap,
    required this.onMore,
  });

  final KiteColors colors;
  final FeedPost post;
  final VoidCallback onBack;

  /// T12 — tap avatar → mini profile sheet.
  final VoidCallback onAvatarTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        BackChevron(colors: colors, onTap: onBack),
        const SizedBox(width: 12),
        Expanded(
          child: Row(
            children: [
              Semantics(
                button: true,
                label: '${post.authorName} — open profile',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onAvatarTap,
                  child: KiteAvatar(
                    colors: colors,
                    avatarUrl: post.avatarUrl,
                    name: post.authorName,
                    size: 30,
                    borderColor: colors.hairline,
                  ),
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
/// toggles a real reaction row (T10: `toggleReaction`) and [sendItCount]
/// reflects the server's count after that mutation invalidates the post.
/// [onSendIt] is `null` while a reaction request is already in flight
/// (disables the button — no double-toggle from a fast double tap).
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
  final VoidCallback? onSendIt;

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
  const _CommentRow({required this.colors, required this.comment, required this.onMore});

  final KiteColors colors;
  final Comment comment;

  /// T12 — "⋯" → report/block sheet for this comment.
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KiteAvatar(
          colors: colors,
          avatarUrl: comment.avatarUrl,
          name: comment.authorName,
          size: 30,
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
        Semantics(
          button: true,
          label: 'More',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onMore,
            child: SizedBox(
              width: 40,
              height: 40,
              child: Center(child: KiteIcon.more(color: colors.textTertiary, size: 14)),
            ),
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
