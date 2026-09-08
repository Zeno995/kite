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
/// this screen is open. `▶ REPLAY THIS JUMP` is gone (N81) — it promised a
/// replay that could never play (published metrics don't include the
/// track); a signed-in author sees "Apri la sessione" (their own local
/// detail) instead, everyone else sees no CTA there at all.
///
/// Card layout/anatomy below is unchanged from fase 1c (ui-spec §2/§3 5.2)
/// — only the data source moved, so the `ANTEPRIMA` mock-preview banner is
/// gone (global-constraints.md: "Le schermate che passano a dati reali
/// PERDONO il banner ANTEPRIMA").
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/kite_log.dart';
import '../../../data/community/feed_providers.dart';
import '../../../data/community/feed_repository.dart';
import '../../../data/providers.dart' show clockProvider;
import '../../../data/remote/supabase_providers.dart';
import '../../../domain/community_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/icons.dart';
import '../../foundation/l10n_ext.dart';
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
  // N293 — l'unico modo per raggiungere i commenti dal chip `◻` della
  // reaction bar è scorrerci sopra: non c'è una sezione separata da aprire.
  final GlobalKey _commentsKey = GlobalKey();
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
    final AppLocalizations l10n = AppLocalizations.of(context);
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
      if (mounted) _showToast(context, l10n.feedReactionError);
    } finally {
      if (mounted) setState(() => _reacting = false);
    }
  }

  Future<void> _handleLoadOlderComments() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // Fix round 1, Important 1: `loadOlder` ora torna l'errore invece di
    // lanciarlo senza handler — qui lo si mostra con lo stesso toast usato
    // per gli altri fallimenti di questa schermata.
    final Object? error = await ref.read(postCommentsProvider(widget.postId).notifier).loadOlder();
    if (error != null && mounted) _showToast(context, l10n.postOlderCommentsError);
  }

  Future<void> _handleSend() async {
    final String raw = _composerController.text;
    final String text = raw.trim();
    if (text.isEmpty || _sending) return;
    final bool signedIn = await ensureSignedIn(context, ref);
    if (!signedIn || !mounted) return;
    setState(() => _sending = true);
    try {
      await addFeedComment(_container, widget.postId, text);
      // Fix round 1 — il campo resta scrivibile durante l'invio: si svuota
      // solo se contiene ancora esattamente il testo appena inviato, così
      // quello digitato nel frattempo non sparisce.
      if (_composerController.text == raw) _composerController.clear();
      if (mounted) FocusScope.of(context).unfocus();
    } on FeedValidationException catch (e) {
      if (mounted) _showToast(context, AppLocalizations.of(context).feedError(e.code));
    } catch (e, st) {
      // Prima esisteva solo il ramo di validazione: una rete caduta lasciava
      // un'eccezione async non gestita e nessun segnale all'utente (N297).
      // A62: il testo resta nel composer (nessuna `clear` in questo ramo) per
      // un nuovo tentativo.
      KiteLog.w('feed', 'invio commento fallito su ${widget.postId}', error: e, stackTrace: st);
      if (mounted) {
        _showToast(context, AppLocalizations.of(context).postCommentError);
      }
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
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    // See `feed_screen.dart`'s identical comment — `feedRepositoryProvider`
    // (not `supabaseClientProvider` directly) so widget tests can force the
    // "online" state via a single override.
    final bool offline = ref.watch(feedRepositoryProvider) == null;
    if (offline) return _statusScaffold(colors, l10n.postOffline);

    final AsyncValue<PostDetail?> postAsync = ref.watch(feedPostProvider(widget.postId));

    return postAsync.when(
      loading: () => Scaffold(
        backgroundColor: colors.bgInk,
        body: SafeArea(
          child: Center(child: CircularProgressIndicator(color: colors.signal)),
        ),
      ),
      error: (Object error, StackTrace stack) => _statusScaffold(colors, l10n.postLoadError),
      data: (PostDetail? detail) {
        if (detail == null) return _statusScaffold(colors, l10n.postNotFound);

        // A63: loading ed errore restano distinti da "nessun commento" — la
        // lista ha i suoi stati sotto, e il contatore qui sopra è sempre
        // quello del server (embed `comments(count)`), mai la lunghezza di
        // una pagina che non ha caricato (N257).
        final AsyncValue<CommentsState> commentsAsync = ref.watch(
          postCommentsProvider(widget.postId),
        );
        final FeedPost post = detail.post;
        // Un solo istante per l'intero albero: header e commenti mostrano il
        // "tempo fa" coerente fra loro (N12, orologio iniettabile).
        final DateTime now = ref.watch(clockProvider)();
        final String? myId = ref.watch(authUserProvider).valueOrNull?.id;
        final bool isMine = myId != null && myId == post.authorId;

        return Scaffold(
          backgroundColor: colors.bgInk,
          body: SafeArea(
            // N320: il composer vive nel body, ultimo figlio della Column,
            // non nel `bottomNavigationBar` — così il resize del body per
            // `viewInsets` lo porta *sopra* la tastiera invece di lasciarlo
            // sotto, e si vede quel che si sta scrivendo.
            child: Column(
              children: [
                Expanded(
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
                          // "2H AGO" calcolato al build da `post.startedAt`
                          // (E7.3); l'orologio arriva da [clockProvider].
                          now: now,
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
                          //
                          // N80: mai segnalare/bloccare sé stessi — `null`
                          // nasconde del tutto il "⋯" sul proprio post.
                          onMore: isMine
                              ? null
                              : () => showReportOrBlockSheet(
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
                          // N81: nessun replay remoto (le metriche pubblicate
                          // non includono la traccia) — per una propria
                          // sessione si apre il dettaglio locale, altrimenti
                          // niente CTA promessa a vuoto.
                          onOpenSession: isMine ? () => context.push(KiteRoutes.sessionDetail(post.id)) : null,
                        ),
                        const SizedBox(height: 14),
                        _StatsRow(colors: colors, post: post),
                        const SizedBox(height: 16),
                        _ReactionBar(
                          colors: colors,
                          sendItCount: post.sendItCount,
                          commentCount: post.commentCount,
                          reacted: detail.reacted,
                          onSendIt: _reacting ? null : () => _handleSendIt(detail.reacted),
                          // N293: unico modo per raggiungere i commenti dal
                          // chip `◻` — non c'è una sezione da aprire altrove.
                          onComments: () {
                            final BuildContext? target = _commentsKey.currentContext;
                            if (target != null) {
                              unawaited(
                                Scrollable.ensureVisible(
                                  target,
                                  duration: KiteDurations.tick,
                                  curve: kiteCurve,
                                ),
                              );
                            }
                          },
                        ),
                        const SizedBox(height: 22),
                        MonoLabel(
                          l10n.postCommentsCaption(post.commentCount),
                          key: _commentsKey,
                          color: colors.textTertiary,
                          uppercase: false,
                        ),
                        const SizedBox(height: 14),
                        commentsAsync.when(
                          // Un refresh (nuovo commento, evento realtime) non
                          // deve far sparire la lista dietro lo scheletro:
                          // quello è per la *prima* lettura.
                          skipLoadingOnReload: true,
                          loading: () => _CommentsSkeleton(colors: colors),
                          error: (Object error, StackTrace stack) => _CommentsError(
                            colors: colors,
                            onRetry: () => ref.invalidate(postCommentsProvider(widget.postId)),
                          ),
                          data: (CommentsState comments) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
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
                                        l10n.postOlderCommentsCaption,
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
                                  now: now,
                                  // N79 — il nome (e l'avatar) del
                                  // commentatore aprono il suo mini profilo,
                                  // come già l'header del post.
                                  onAuthorTap: () => showMiniProfileSheet(
                                    context,
                                    ref,
                                    userId: comments.comments[i].authorId,
                                  ),
                                  // N80: mai segnalare/bloccare sé stessi —
                                  // `null` nasconde il "⋯" sul proprio
                                  // commento. Same centralized
                                  // `blockUserAndRefreshFeed` as the
                                  // post-level "⋯" above, plus this open
                                  // post's own comment list — the commenter's
                                  // own visibility rule (`comments_select` RLS,
                                  // `blocked_users`-aware) means the server
                                  // already stops returning their comments here
                                  // once blocked; the local
                                  // `postCommentsProvider` cache just needs
                                  // telling to re-fetch.
                                  onMore: myId == comments.comments[i].authorId
                                      ? null
                                      : () => showReportOrBlockSheet(
                                          context,
                                          ref,
                                          targetKind: 'comment',
                                          targetId: comments.comments[i].id,
                                          targetUserId: comments.comments[i].authorId,
                                          onBlock: () async {
                                            await blockUserAndRefreshFeed(
                                              ref,
                                              comments.comments[i].authorId,
                                            );
                                            ref.invalidate(postCommentsProvider(widget.postId));
                                          },
                                        ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                _Composer(
                  colors: colors,
                  controller: _composerController,
                  sending: _sending,
                  onSend: _handleSend,
                ),
              ],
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
    required this.now,
    required this.onBack,
    required this.onAvatarTap,
    required this.onMore,
  });

  final KiteColors colors;
  final FeedPost post;

  /// Istante di riferimento del "2H AGO" — iniettato dal parent
  /// ([clockProvider]) invece di leggere `DateTime.now()` qui dentro.
  final DateTime now;
  final VoidCallback onBack;

  /// T12 — tap avatar → mini profile sheet.
  final VoidCallback onAvatarTap;

  /// N80 — `null` nasconde del tutto il "⋯": mai segnalare/bloccare sé
  /// stessi (il post di cui questo header è l'header è il proprio).
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Row(
      children: [
        BackChevron(colors: colors, onTap: onBack),
        const SizedBox(width: 12),
        Expanded(
          child: Row(
            children: [
              Semantics(
                button: true,
                label: l10n.a11yOpenProfileOf(post.authorName),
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
              // N66: autore e spot lunghissimi non devono sforare — questa
              // colonna era senza `Expanded`/ellissi, quindi un nome o uno
              // spot lunghi finivano in `RenderFlex overflowed`.
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      post.authorName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      l10n.feedPostMetaCaption(
                        post.spotName.toUpperCase(),
                        l10n.timeAgo(post.startedAt, now),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'IBMPlexMono',
                        fontWeight: FontWeight.w400,
                        fontSize: 9,
                        color: colors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (onMore != null)
          Semantics(
            button: true,
            label: l10n.a11yMore,
            excludeSemantics: true,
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
/// border + numeral is one half of this screen's two permitted amber
/// "signal" instances (task rule: "5.2: SEND IT + record card family"). No
/// arc chart: no per-jump altitude profile is published (N179).
///
/// N81 — `▶ REPLAY THIS JUMP` promised an action that didn't exist (a toast
/// saying so, forever): the published metrics never included the track, so
/// no replay could ever play. [onOpenSession] replaces it with the one
/// honest affordance available — opening *your own* session's local detail,
/// where the real track lives — and is `null` (no CTA at all) for anyone
/// else's post.
class _RecordCard extends StatelessWidget {
  const _RecordCard({required this.colors, required this.post, required this.onOpenSession});

  final KiteColors colors;
  final FeedPost post;
  final VoidCallback? onOpenSession;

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
    // `isSpotRecord` è sempre false per i post reali (feed_repository.dart:
    // 545): l'etichetta lo dice, invece di dichiarare un record inesistente.
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String label = post.isSpotRecord
        ? l10n.postSpotRecordCaption
        : l10n.postBestJumpCaption;
    final double? airtimeS = post.airtimeS;
    return KiteCard(
      colors: colors,
      accentColor: colors.signal.withValues(alpha: 0.4),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MonoLabel(label, color: colors.signal, uppercase: false),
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
                      l10n.jumpReplayMetresCaption,
                      style: TextStyle(
                        fontFamily: 'IBMPlexMono',
                        fontWeight: FontWeight.w500,
                        fontSize: 10,
                        letterSpacing: 0.14 * 10,
                        color: colors.textMuted,
                      ),
                    ),
                    // Riga airtime solo quando il dato esiste (mai "— S
                    // AIRTIME"): `feed_repository.dart:551` lo lascia null.
                    if (airtimeS != null) ...[
                      const SizedBox(height: 7),
                      Text(
                        l10n.postAirtimeCaption(airtimeS.toStringAsFixed(2)),
                        style: TextStyle(
                          fontFamily: 'IBMPlexMono',
                          fontWeight: FontWeight.w400,
                          fontSize: 10,
                          color: colors.textTertiary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (onOpenSession != null) ...[
            const SizedBox(height: 16),
            KiteOutlineButton(colors: colors, label: l10n.postOpenSession, onPressed: onOpenSession),
          ],
        ],
      ),
    );
  }
}

// ── 3-up stats ──────────────────────────────────────────────────────────

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.colors, required this.post});

  final KiteColors colors;
  final FeedPost post;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Row(
      children: [
        Expanded(
          child: _StatCell(
            colors: colors,
            value: post.jumpsCount?.toString() ?? '—',
            label: l10n.metricJumpsCaption,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatCell(
            colors: colors,
            value: post.topSpeedKt?.toStringAsFixed(1) ?? '—',
            label: l10n.metricKtTopCaption,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatCell(
            colors: colors,
            value: post.durationS == null
                ? '—'
                : l10n.duration(post.durationS!),
            label: l10n.metricRidingCaption,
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
          MonoLabel(label, color: colors.textTertiary, uppercase: false),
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
///
/// N322: con [reacted] a `true` il bottone diventa un outline "▲ sent it",
/// non più il primario ambra "△ send it" — prima erano indistinguibili, così
/// non si sapeva se si aveva già reagito e un secondo tap toglieva la
/// reazione a sorpresa. L'ambra resta quindi su un solo elemento per
/// schermata anche da reagiti (ui-spec §1.3).
///
/// N293: solo 2 celle ora, non 3 — `⤴` era un terzo slot puramente
/// decorativo (nessuna azione dietro, mai un condivisione reale) ed è
/// stato rimosso invece di restare un bottone finto.
class _ReactionBar extends StatelessWidget {
  const _ReactionBar({
    required this.colors,
    required this.sendItCount,
    required this.commentCount,
    required this.reacted,
    required this.onSendIt,
    required this.onComments,
  });

  final KiteColors colors;
  final int sendItCount;
  final int commentCount;
  final bool reacted;
  final VoidCallback? onSendIt;

  /// N293 — il chip `◻` era decorativo pur promettendo un conteggio dei
  /// commenti: ora scorre alla sezione commenti, l'unico posto dove
  /// raggiungerli da questa schermata.
  final VoidCallback onComments;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Row(
      children: [
        Expanded(
          // N282 — '△ send it · 168' letto alla lettera diventa "white
          // up-pointing triangle send it middle dot 168". Non è [SpokenAs]
          // perché qui serve anche lo stato: `onSendIt` è `null` mentre la
          // reazione è in volo, e senza `enabled` l'esclusione dei figli
          // porterebbe via il "disattivato" che l'ElevatedButton annuncia.
          child: Semantics(
            button: true,
            enabled: onSendIt != null,
            label: reacted
                ? l10n.a11ySentIt(sendItCount)
                : l10n.a11ySendIt(sendItCount),
            onTap: onSendIt,
            excludeSemantics: true,
            child: reacted
                ? KiteOutlineButton(
                    colors: colors,
                    label: l10n.postSentItCta(sendItCount),
                    onPressed: onSendIt,
                  )
                : KitePrimaryButton(
                    colors: colors,
                    label: l10n.postSendItCta(sendItCount),
                    onPressed: onSendIt,
                  ),
          ),
        ),
        const SizedBox(width: 8),
        _ReactionCountChip(
          colors: colors,
          text: l10n.feedCommentsCaption(commentCount),
          semanticLabel: l10n.postComments(commentCount),
          onTap: onComments,
        ),
      ],
    );
  }
}

/// N293 — era un display puramente decorativo (`⤴` non portava da nessuna
/// parte ed è stato rimosso; `◻` prometteva un conteggio senza essere mai
/// tappabile). Ora è un bottone reale che scorre ai commenti — l'unica
/// azione onesta disponibile da questa schermata.
class _ReactionCountChip extends StatelessWidget {
  const _ReactionCountChip({
    required this.colors,
    required this.text,
    required this.semanticLabel,
    required this.onTap,
  });

  final KiteColors colors;
  final String text;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      // `excludeSemantics` swallows the `GestureDetector`'s own tap action
      // below (it's a descendant) — set here too so VoiceOver's activate
      // gesture, not just a raw touch, reaches [onTap].
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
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
        ),
      ),
    );
  }
}

// ── Comments ────────────────────────────────────────────────────────────

/// A63 — tre righe placeholder mentre `postCommentsProvider` è alla prima
/// lettura: una lista che sta caricando non deve sembrare una lista vuota.
class _CommentsSkeleton extends StatelessWidget {
  const _CommentsSkeleton({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < 3; i++) ...[
          if (i > 0) const SizedBox(height: 14),
          Container(
            height: 30,
            decoration: BoxDecoration(
              color: colors.bgRaised,
              borderRadius: BorderRadius.circular(KiteRadii.r2),
            ),
          ),
        ],
      ],
    );
  }
}

/// A63 — la lettura dei commenti è fallita (rete/RLS): lo si dice, con un
/// retry, invece di lasciare lo spazio vuoto che si legge come "nessun
/// commento".
class _CommentsError extends StatelessWidget {
  const _CommentsError({required this.colors, required this.onRetry});

  final KiteColors colors;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          AppLocalizations.of(context).postCommentsUnavailable,
          style: KiteText.note(color: colors.textTertiary),
        ),
        const SizedBox(height: KiteSpacing.s3),
        KiteOutlineButton(
          colors: colors,
          label: AppLocalizations.of(context).commonRetry,
          onPressed: onRetry,
        ),
      ],
    );
  }
}

class _CommentRow extends StatelessWidget {
  const _CommentRow({
    required this.colors,
    required this.comment,
    required this.now,
    required this.onAuthorTap,
    required this.onMore,
  });

  final KiteColors colors;
  final Comment comment;

  /// Istante di riferimento del "4H AGO" del commento — iniettato dal parent
  /// ([clockProvider]), come per l'header del post.
  final DateTime now;

  /// N79 — tap sull'avatar o sul nome apre il mini profilo di chi ha
  /// commentato, come già l'avatar dell'header del post.
  final VoidCallback onAuthorTap;

  /// T12 — "⋯" → report/block sheet for this comment. N80: `null` nasconde
  /// del tutto il "⋯" — mai segnalare/bloccare sé stessi.
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          label: l10n.a11yOpenProfileOf(comment.authorName),
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onAuthorTap,
            child: KiteAvatar(
              colors: colors,
              avatarUrl: comment.avatarUrl,
              name: comment.authorName,
              size: 30,
            ),
          ),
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
                  // N66: un nome di commentatore lunghissimo (o su un
                  // telefono stretto) andava in overflow, non essendo mai
                  // limitato — questa `Row` non poteva restringerlo.
                  Flexible(
                    child: GestureDetector(
                      onTap: onAuthorTap,
                      child: Text(
                        comment.authorName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Archivo',
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  if (comment.isAuthor) ...[
                    const SizedBox(width: 8),
                    _AuthorBadge(colors: colors),
                  ],
                  const SizedBox(width: 8),
                  Text(
                    AppLocalizations.of(context).timeAgo(comment.createdAt, now),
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
        // N277 — 40×40 era sotto il tap target minimo di 48×48 (ui-spec
        // §1.3); ora il tocco raggiunge l'intera area, l'icona resta 14px.
        if (onMore != null)
          Semantics(
            button: true,
            label: l10n.a11yMore,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onMore,
              child: SizedBox(
                width: 48,
                height: 48,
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
        AppLocalizations.of(context).postAuthorBadge,
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontWeight: FontWeight.w600,
          fontSize: 9,
          letterSpacing: 0.08 * 9,
          color: colors.textTertiary,
        ),
      ),
    );
  }
}

// ── Composer ────────────────────────────────────────────────────────────

/// Sticky comment input — ui-spec §3 5.2: "sticky comment composer input +
/// send button". Il commento va davvero su `comments` (T10), via
/// `_PostDetailScreenState._handleSend`.
///
/// N82: [sending] è `true` per tutta la durata della scrittura — il bottone
/// ↑ si disabilita e mostra lo spinner al posto della freccia, così un invio
/// lento non sembra un tap ignorato (né si manda due volte lo stesso
/// commento).
class _Composer extends StatelessWidget {
  const _Composer({
    required this.colors,
    required this.controller,
    required this.sending,
    required this.onSend,
  });

  final KiteColors colors;
  final TextEditingController controller;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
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
                // Fix round 1 — il campo resta abilitato durante l'invio: con
                // `enabled: !sending` il TextField perde il fuoco per tutta la
                // durata di `addFeedComment`, quindi su rete lenta la tastiera
                // si chiude e si riapre da sola mentre si manda il proprio
                // commento. Il doppio invio è già impedito dal bottone
                // disabilitato e dalla guardia `_sending` in `_handleSend`.
                onSubmitted: (_) => onSend(),
                textInputAction: TextInputAction.send,
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontSize: 12.5,
                  color: colors.textPrimary,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: l10n.postComposerHint,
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
              enabled: !sending,
              label: sending ? l10n.a11ySendingComment : l10n.a11ySendComment,
              excludeSemantics: true,
              child: GestureDetector(
                key: const Key('postDetailSendButton'),
                behavior: HitTestBehavior.opaque,
                onTap: sending ? null : onSend,
                child: Opacity(
                  opacity: sending ? 0.5 : 1,
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: colors.bgRaised,
                      borderRadius: BorderRadius.circular(KiteRadii.r1),
                    ),
                    alignment: Alignment.center,
                    child: sending
                        ? SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colors.textTertiary,
                            ),
                          )
                        : Text(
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
            ),
          ],
        ),
      ),
    );
  }
}
