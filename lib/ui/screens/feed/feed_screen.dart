/// S6 Community feed (ui-spec §3 5.1) — real Supabase-backed feed (T10).
/// Class name below is frozen (referenced by `router.dart`).
///
/// REAL per T10: every post comes from `data/community/feed_providers.dart`
/// (`feedPostsProvider`), itself backed by `sessions`/`profiles`/
/// `session_metrics`/`spots`/`reactions`/`comments` via
/// `FeedRepository`/`SupabaseFeedApi` — RLS is the *visibility* filter (own
/// + public + followers), never a client-side one. The card layout/anatomy
/// below is unchanged from fase 1c (ui-spec §2 "Feed card") — only the data
/// source moved, so the `ANTEPRIMA` mock-preview banner and the (never-real,
/// data-honesty) live-presence strip are both gone (global-constraints.md:
/// "Le schermate che passano a dati reali PERDONO il banner ANTEPRIMA").
///
/// ALL/SPOT/FOLLOWING (A60): the chip row is a real query-time scope on top
/// of that RLS stream, not a client-side toggle — see `feed_providers.dart`'s
/// `feedFilterProvider`/`FeedPostsNotifier._resolveScope` for how each chip
/// maps to `FeedRepository.fetchFeed`'s `spotId`/`authorIds`.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/community/feed_providers.dart';
import '../../../data/community/spot_repository.dart' show homeSpotIdProvider;
import '../../../data/remote/supabase_providers.dart';
import '../../../domain/community_models.dart';
import '../../../domain/sport.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_avatar.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_card.dart';
import '../../foundation/widgets/kite_chips.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/login_sheet.dart';
import '../../foundation/widgets/mini_profile_sheet.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/spark_arc.dart';
import '../../shell/router.dart';

/// Contract's exact empty-feed copy — same text whether signed in or out,
/// only the CTA below it changes.
const String _kEmptyFeedText = 'Il feed è vuoto — segui altri rider o pubblica una sessione';

const String _kOfflineText =
    'Serve una connessione per il feed — il tracking resta libero offline.';

const String _kLoadErrorText = 'Non è stato possibile caricare il feed.';

/// Copia unica per un refresh/loadMore fallito — l'errore si racconta con una
/// SnackBar, mai svuotando la lista già a schermo (audit 35).
const String _kRefreshErrorText = 'Aggiornamento non riuscito. Riprova.';

/// Copia mostrata quando si tocca SPOT senza uno spot di casa impostato — il
/// filtro resta su ALL invece di applicarsi silenziosamente a nulla (A60).
const String _kNoHomeSpotText = 'Imposta uno spot di casa in Profilo per filtrare per spot.';

/// Chip → [FeedFilter], nell'ordine in cui compaiono in [KiteFilterRow].
const List<(FeedFilter, String)> _kFilters = [
  (FeedFilter.all, 'ALL'),
  (FeedFilter.spot, 'SPOT'),
  (FeedFilter.following, 'FOLLOWING'),
];

final class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({super.key});

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  bool _loadingMoreTap = false;

  /// Tap su una chip ALL/SPOT/FOLLOWING. SPOT senza uno spot di casa e
  /// FOLLOWING da sloggati non passano in silenzio — il primo mostra una
  /// SnackBar e resta sul filtro corrente, il secondo apre il login sheet
  /// prima di applicare il filtro (A60).
  Future<void> _selectFilter(int i) async {
    final FeedFilter filter = _kFilters[i].$1;
    if (filter == FeedFilter.spot && ref.read(homeSpotIdProvider) == null) {
      _showToast(_kNoHomeSpotText);
      return;
    }
    if (filter == FeedFilter.following && !ref.read(isSignedInProvider)) {
      final bool signedIn = await ensureSignedIn(context, ref);
      if (!signedIn) return;
    }
    ref.read(feedFilterProvider.notifier).state = filter;
  }

  Future<void> _handleSignIn() async {
    // Nessuna `refresh()` esplicita: `FeedPostsNotifier.build` osserva già
    // `authUserProvider` e riparte da sola al login. Chiamarle entrambe
    // faceva due fetch concorrenti della prima pagina (N325).
    await ensureSignedIn(context, ref);
  }

  Future<void> _handleRefresh() async {
    final Object? error = await ref.read(feedPostsProvider.notifier).refresh();
    if (error != null && mounted) _showToast(_kRefreshErrorText);
  }

  Future<void> _handleLoadMore() async {
    setState(() => _loadingMoreTap = true);
    try {
      final Object? error = await ref.read(feedPostsProvider.notifier).loadMore();
      if (error != null && mounted) _showToast(_kRefreshErrorText);
    } finally {
      if (mounted) setState(() => _loadingMoreTap = false);
    }
  }

  void _showToast(String text) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(text, style: KiteText.note(color: context.kiteColors.textPrimary)),
          backgroundColor: context.kiteColors.bgRaised,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    // `feedRepositoryProvider` is `null` exactly when the backend isn't
    // configured (mirrors `supabaseClientProvider`) — checked here rather
    // than `supabaseClientProvider` directly so a widget test can put this
    // screen in its "online" state with a `feedRepositoryProvider` override
    // alone, without needing a real/fake `SupabaseClient`.
    final bool offline = ref.watch(feedRepositoryProvider) == null;
    final bool isSignedIn = ref.watch(isSignedInProvider);
    final AsyncValue<FeedPostsState> feedAsync = ref.watch(feedPostsProvider);
    final FeedFilter filter = ref.watch(feedFilterProvider);

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: RefreshIndicator(
          color: colors.signal,
          onRefresh: _handleRefresh,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              KiteSpacing.s5,
              KiteSpacing.s3,
              KiteSpacing.s5,
              KiteSpacing.s8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // `Wrap`, non `Row`: con l'icona di ricerca in più titolo e
                // chip non ci stanno sempre su una riga sola (schermi
                // stretti, testo ingrandito) — lì i filtri vanno a capo
                // invece di traboccare.
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: KiteSpacing.s2,
                  children: [
                    // Ricerca rider (N53): il feed era l'unico posto da cui
                    // si incrociavano altri rider, ma solo quelli già
                    // seguiti. Dietro `ensureSignedIn` come ogni altra
                    // superficie community che porta a una mutazione
                    // (il Follow vive nella mini-sheet che le righe aprono).
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('Feed', style: KiteText.titleLg(color: colors.textPrimary)),
                      const SizedBox(width: 8),
                      Semantics(
                        button: true,
                        label: 'Cerca rider',
                        child: InkWell(
                          key: const ValueKey('feed-search-button'),
                          onTap: () async {
                            if (await ensureSignedIn(context, ref) && context.mounted) {
                              unawaited(context.push(KiteRoutes.riderSearch));
                            }
                          },
                          child: SizedBox(
                            width: 48,
                            height: 48,
                            child: Center(child: KiteIcon.search(color: colors.textSecondary, size: 18)),
                          ),
                        ),
                      ),
                    ]),
                    KiteFilterRow(
                      colors: colors,
                      labels: [for (final f in _kFilters) f.$2],
                      selectedIndex: _kFilters.indexWhere((f) => f.$1 == filter),
                      onChanged: _selectFilter,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                // Entry point into `/leaderboard` — otherwise a dead route
                // (nothing else in the app navigates there). Right-aligned
                // under the filter chips, matching the mockup's own
                // Feed↔Leaderboards association; `text.secondary`, not amber
                // — this is chrome navigation, not the screen's one signal
                // moment.
                Align(
                  alignment: Alignment.centerRight,
                  child: _LeaderboardLink(
                    colors: colors,
                    onTap: () => context.push(KiteRoutes.leaderboard),
                  ),
                ),
                const SizedBox(height: 18),
                if (offline)
                  _FeedMessage(colors: colors, text: _kOfflineText)
                else
                  feedAsync.when(
                    // Con `copyWithPrevious` in `refresh()` questi due tengono
                    // i post a schermo mentre la richiesta è in volo e anche
                    // se fallisce: l'errore lo racconta la SnackBar, non uno
                    // schermo svuotato (audit 35).
                    skipLoadingOnRefresh: true,
                    skipError: feedAsync.hasValue,
                    loading: () => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Center(child: CircularProgressIndicator(color: colors.signal)),
                    ),
                    error: (Object error, StackTrace stack) =>
                        _FeedMessage(colors: colors, text: _kLoadErrorText),
                    data: (FeedPostsState state) {
                      if (state.posts.isEmpty) {
                        return _EmptyFeed(
                          colors: colors,
                          isSignedIn: isSignedIn,
                          onSignIn: _handleSignIn,
                          onGoToSessions: () => context.push(KiteRoutes.history),
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (int i = 0; i < state.posts.length; i++) ...[
                            if (i > 0) const SizedBox(height: 12),
                            _FeedCard(
                              colors: colors,
                              post: state.posts[i],
                              // push, not go — preserves the Feed stack so
                              // back from Post Detail returns here.
                              onTap: () => context.push(KiteRoutes.post(state.posts[i].id)),
                              onAvatarTap: () => showMiniProfileSheet(
                                context,
                                ref,
                                userId: state.posts[i].authorId,
                              ),
                            ),
                          ],
                          if (state.hasMore) ...[
                            const SizedBox(height: 14),
                            KiteOutlineButton(
                              colors: colors,
                              label: _loadingMoreTap ? 'Caricamento…' : 'Carica altri',
                              onPressed: _loadingMoreTap ? null : _handleLoadMore,
                            ),
                          ],
                        ],
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Offline / empty / error states ─────────────────────────────────────────

class _FeedMessage extends StatelessWidget {
  const _FeedMessage({required this.colors, required this.text});

  final KiteColors colors;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: KiteText.note(color: colors.textTertiary),
      ),
    );
  }
}

/// Contract: constant copy either way, only the CTA changes — "Vai alle
/// sessioni" (signed in, closest real flow to "publish a session": History
/// is where an existing local session gets published) vs "Accedi" (signed
/// out).
class _EmptyFeed extends StatelessWidget {
  const _EmptyFeed({
    required this.colors,
    required this.isSignedIn,
    required this.onSignIn,
    required this.onGoToSessions,
  });

  final KiteColors colors;
  final bool isSignedIn;
  final VoidCallback onSignIn;
  final VoidCallback onGoToSessions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Text(
            _kEmptyFeedText,
            textAlign: TextAlign.center,
            style: KiteText.note(color: colors.textTertiary),
          ),
          const SizedBox(height: KiteSpacing.s4),
          KiteOutlineButton(
            colors: colors,
            label: isSignedIn ? 'Vai alle sessioni' : 'Accedi',
            onPressed: isSignedIn ? onGoToSessions : onSignIn,
          ),
        ],
      ),
    );
  }
}

// ── Leaderboards entry link ─────────────────────────────────────────────

/// `LEADERBOARDS ›` — a small mono text link, same 48×48 minimum tap-target
/// padding technique `home_screen.dart`'s `_TapLink` uses for its own
/// trailing links (duplicated locally rather than shared/exported from a
/// screen file, matching this codebase's established per-screen-file
/// convention for this exact component).
class _LeaderboardLink extends StatelessWidget {
  const _LeaderboardLink({required this.colors, required this.onTap});

  final KiteColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Leaderboards',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Align(
            alignment: Alignment.centerRight,
            child: MonoLabel('Leaderboards ›', color: colors.textSecondary),
          ),
        ),
      ),
    );
  }
}

// ── Feed card ────────────────────────────────────────────────────────────

/// ui-spec §2 "Feed card" anatomy + §3 5.1's two sample cards. Marco's card
/// (`isSpotRecord == false`) uses the 4-metric grid + map sparkline variant;
/// Sofia's (`isSpotRecord == true`) swaps in the inline "hero jump card"
/// variant instead of the metric row/sparkline.
class _FeedCard extends StatelessWidget {
  const _FeedCard({
    required this.colors,
    required this.post,
    required this.onTap,
    required this.onAvatarTap,
  });

  final KiteColors colors;
  final FeedPost post;
  final VoidCallback onTap;

  /// T12 — tap avatar → mini profile sheet (contract: "tap avatar → mini
  /// profilo con follow"). Independent tap target from [onTap] (the card's
  /// own "open post" tap) — `_CardHeader`'s avatar circle wraps its own
  /// `GestureDetector` so a tap there never also opens the post.
  final VoidCallback onAvatarTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${post.authorName} — open post',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(KiteRadii.r3),
          child: KiteCard(
            colors: colors,
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CardHeader(colors: colors, post: post, onAvatarTap: onAvatarTap),
                if (post.isSpotRecord)
                  _HeroRecordInline(colors: colors, post: post)
                else ...[
                  _MapSparklineStrip(colors: colors),
                  _MetricRow(colors: colors, post: post),
                  if (post.captionIt != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 13),
                      child: Text(
                        post.captionIt!,
                        style: TextStyle(
                          fontFamily: 'Archivo',
                          fontWeight: FontWeight.w400,
                          fontSize: 12.5,
                          height: 1.5,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                ],
                _ActionBar(colors: colors, post: post),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CardHeader extends StatelessWidget {
  const _CardHeader({required this.colors, required this.post, required this.onAvatarTap});

  final KiteColors colors;
  final FeedPost post;
  final VoidCallback onAvatarTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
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
                size: 32,
                borderColor: colors.hairline,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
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
          ),
          _SportBadge(colors: colors, sport: post.sport),
        ],
      ),
    );
  }
}

class _SportBadge extends StatelessWidget {
  const _SportBadge({required this.colors, required this.sport});

  final KiteColors colors;
  final Sport sport;

  @override
  Widget build(BuildContext context) {
    final bool isWing = sport == Sport.wing;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(
          color: isWing
              ? colors.measure.withValues(alpha: 0.5)
              : colors.hairlineStrong,
        ),
        borderRadius: BorderRadius.circular(KiteRadii.r1),
      ),
      child: Text(
        sport.name.toUpperCase(),
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontWeight: FontWeight.w600,
          fontSize: 8,
          letterSpacing: 0.1 * 8,
          color: isWing ? colors.measure : colors.textSecondary,
        ),
      ),
    );
  }
}

/// Track/route sparkline strip on `bg.map` — ui-spec §2 "Feed card": "Optional
/// track sparkline strip (84–88px tall, `bg.map`)". Reproduces the mockup's
/// exact SVG path (~line 554, viewBox 372×84) rather than a generic squiggle,
/// since this is a fixed mock post with a fixed illustrative path, not real
/// track telemetry.
class _MapSparklineStrip extends StatelessWidget {
  const _MapSparklineStrip({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 84,
      decoration: BoxDecoration(
        color: colors.bgMap,
        border: Border(
          top: BorderSide(color: colors.hairlineSubtle),
          bottom: BorderSide(color: colors.hairlineSubtle),
        ),
      ),
      child: CustomPaint(
        painter: _TrackSparklinePainter(
          trackColor: colors.measure,
          dotColor: colors.signal,
        ),
        size: Size.infinite,
      ),
    );
  }
}

/// Exact control points transcribed from the mockup's SVG path
/// `M14,68 C52,58 60,24 96,32 S152,64 182,44 S244,16 274,30 S340,60 358,42`
/// (viewBox 372×84) — the `S` (smooth cubic) commands' implicit first
/// control points are the reflection of the previous segment's second
/// control point about the shared endpoint, resolved by hand here since
/// [Path] only has explicit cubic-to.
class _TrackSparklinePainter extends CustomPainter {
  const _TrackSparklinePainter({required this.trackColor, required this.dotColor});

  final Color trackColor;
  final Color dotColor;

  static const double _viewW = 372;
  static const double _viewH = 84;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final double sx = size.width / _viewW;
    final double sy = size.height / _viewH;
    Offset p(double x, double y) => Offset(x * sx, y * sy);

    final Path path = Path()
      ..moveTo(p(14, 68).dx, p(14, 68).dy)
      ..cubicTo(
        p(52, 58).dx,
        p(52, 58).dy,
        p(60, 24).dx,
        p(60, 24).dy,
        p(96, 32).dx,
        p(96, 32).dy,
      )
      ..cubicTo(
        p(132, 40).dx,
        p(132, 40).dy,
        p(152, 64).dx,
        p(152, 64).dy,
        p(182, 44).dx,
        p(182, 44).dy,
      )
      ..cubicTo(
        p(212, 24).dx,
        p(212, 24).dy,
        p(244, 16).dx,
        p(244, 16).dy,
        p(274, 30).dx,
        p(274, 30).dy,
      )
      ..cubicTo(
        p(304, 44).dx,
        p(304, 44).dy,
        p(340, 60).dx,
        p(340, 60).dy,
        p(358, 42).dx,
        p(358, 42).dy,
      );

    canvas.drawPath(
      path,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );

    final Paint dot = Paint()..color = dotColor;
    canvas.drawCircle(p(96, 32), 3.2, dot);
    canvas.drawCircle(p(274, 30), 3.8, dot);
  }

  @override
  bool shouldRepaint(covariant _TrackSparklinePainter oldDelegate) =>
      trackColor != oldDelegate.trackColor || dotColor != oldDelegate.dotColor;
}

/// Marco's card — 4-stacked value/label pairs (ui-spec §2 "Feed card":
/// "Metric row: 3–4 stacked value/label pairs"). Only the first
/// (`M MAX`, the height) is amber — this card is not the screen's one
/// "signal" moment (that's Sofia's record card below), so every other value
/// here stays `text.primary`.
class _MetricRow extends StatelessWidget {
  const _MetricRow({required this.colors, required this.post});

  final KiteColors colors;
  final FeedPost post;

  @override
  Widget build(BuildContext context) {
    // Flexible (loose fit, not Expanded/tight) around each cell: a cell
    // whose content already fits its quarter-share renders at its own
    // natural width exactly as before (no visual change for the current
    // English labels), but a longer localized label (e.g. IT strings run
    // ~35% longer) is bounded to that share and wraps instead of forcing a
    // Row overflow.
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          Flexible(
            child: _MetricCell(
              colors: colors,
              value: post.heightM?.toStringAsFixed(2) ?? '—',
              label: 'M MAX',
              valueColor: colors.signal,
            ),
          ),
          const SizedBox(width: 18),
          Flexible(
            child: _MetricCell(
              colors: colors,
              value: post.foilTimeLabel ?? '—',
              label: 'FOIL',
            ),
          ),
          const SizedBox(width: 18),
          Flexible(
            child: _MetricCell(
              colors: colors,
              value: post.topSpeedKt?.toStringAsFixed(1) ?? '—',
              label: 'KT TOP',
            ),
          ),
          const SizedBox(width: 18),
          Flexible(
            child: _MetricCell(
              colors: colors,
              value: post.pumpPerMin?.toString() ?? '—',
              label: 'PUMP/MIN',
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  const _MetricCell({
    required this.colors,
    required this.value,
    required this.label,
    this.valueColor,
  });

  final KiteColors colors;
  final String value;
  final String label;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontWeight: FontWeight.w600,
            fontSize: 21,
            height: 1,
            color: valueColor ?? colors.textPrimary,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontWeight: FontWeight.w500,
            fontSize: 8,
            letterSpacing: 0.1 * 8,
            color: colors.textTertiary,
          ),
        ),
      ],
    );
  }
}

/// Sofia's card — inline "hero jump card" variant (ui-spec §3 5.1: "card 2 —
/// Sofia Marino ... `13.2 M · SPOT RECORD` hero jump card"), same amber-
/// bordered anatomy as §2's hero numeral component, scaled down to sit
/// inside a feed card rather than filling a whole screen (that's 5.2's job).
/// This border + numeral is the screen's one permitted amber "signal"
/// moment (task rule) — the action bar below stays `text.secondary` even
/// though the mockup itself renders that `▲ 168` in amber, since letting a
/// second, visually separate element (below a hairline divider) also read
/// amber would violate the "one signal" rule this codebase enforces
/// elsewhere (see `session_detail_screen.dart`'s identical reasoning).
class _HeroRecordInline extends StatelessWidget {
  const _HeroRecordInline({required this.colors, required this.post});

  final KiteColors colors;
  final FeedPost post;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 13),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: colors.signal.withValues(alpha: 0.4)),
          borderRadius: BorderRadius.circular(KiteRadii.r2),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  post.heightM?.toStringAsFixed(1) ?? '—',
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w600,
                    fontSize: 30,
                    height: 0.9,
                    color: colors.signal,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'M · SPOT RECORD',
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w500,
                    fontSize: 8,
                    letterSpacing: 0.12 * 8,
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 60,
              height: 40,
              child: SparkArc(
                color: colors.signal,
                baselineColor: colors.hairline,
                showApexDot: false,
                strokeWidth: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 3-way action bar (ui-spec §2 "Feed card": "Footer: 3-way action bar
/// (send-it/hype count, comment count, share), hairline-divided"). Marco's
/// glyph is the hollow `△` (not yet sent-it), Sofia's is the filled `▲`
/// (community already piled on her record) — matching the mockup's literal
/// glyph choice per card even though the colour stays uniform (see
/// `_HeroRecordInline`'s doc comment for why).
class _ActionBar extends StatelessWidget {
  const _ActionBar({required this.colors, required this.post});

  final KiteColors colors;
  final FeedPost post;

  @override
  Widget build(BuildContext context) {
    final String sendItGlyph = post.isSpotRecord ? '▲' : '△';
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.hairlineSubtle)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _ActionCell(
              colors: colors,
              text: '$sendItGlyph ${post.sendItCount}',
            ),
          ),
          _ActionDivider(colors: colors),
          Expanded(
            child: _ActionCell(colors: colors, text: '◻ ${post.commentCount}'),
          ),
          _ActionDivider(colors: colors),
          Expanded(child: _ActionCell(colors: colors, text: '⤴')),
        ],
      ),
    );
  }
}

class _ActionDivider extends StatelessWidget {
  const _ActionDivider({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: 44, color: colors.hairlineSubtle);
  }
}

class _ActionCell extends StatelessWidget {
  const _ActionCell({required this.colors, required this.text});

  final KiteColors colors;
  final String text;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Center(
        child: Text(
          text,
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontWeight: FontWeight.w500,
            fontSize: 9.5,
            letterSpacing: 0.1 * 9.5,
            color: colors.textSecondary,
          ),
        ),
      ),
    );
  }
}
