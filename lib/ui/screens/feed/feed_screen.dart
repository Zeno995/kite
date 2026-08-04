/// S6 Community feed (ui-spec §3 5.1). Rewritten in place by the S6
/// screen-agent; class name below is frozen (referenced by `router.dart`).
///
/// MOCK per ui-spec §3 5.1's own classification: the entire community
/// backend (feed, presence, reactions) has no backing code in `lib/` today —
/// every value here comes from `data/mock/mock_providers.dart`, and the
/// SPOT/FOLLOWING chip pair only toggles its own visual selection state
/// (task rule), it never actually re-filters `feedPostsProvider`'s fixed
/// sample list.
///
/// Required self-identification (controller decision, not itself drawn in
/// the mockup): a small `ANTEPRIMA · COMMUNITY IN ARRIVO` mono chip up top
/// so a user landing here never mistakes sample posts for a real feed.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/mock/mock_data.dart';
import '../../../data/mock/mock_providers.dart';
import '../../../domain/sport.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_card.dart';
import '../../foundation/widgets/kite_chips.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/spark_arc.dart';
import '../../shell/router.dart';

/// Required self-identification banner text (controller decision — see this
/// file's library doc comment). Duplicated verbatim in `post_detail_screen.
/// dart` rather than shared, matching this codebase's established
/// per-screen-file duplication convention for small fixed strings/widgets
/// (e.g. `_msToKt`, the dashed-rect painter).
const String _kPreviewBannerText = 'Anteprima · community in arrivo';

final class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({super.key});

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  /// 0 = SPOT (default, matches the mockup's filled chip), 1 = FOLLOWING.
  /// Visual only — ui-spec §3 5.1 task rule: "toggle visual state only",
  /// `feedPostsProvider`'s sample list never actually changes.
  int _filterIndex = 0;

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final List<FeedPost> posts = ref.watch(feedPostsProvider);
    final ({int riderCount, String spotName}) presence = ref.watch(
      feedPresenceProvider,
    );

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            KiteSpacing.s5,
            KiteSpacing.s3,
            KiteSpacing.s5,
            KiteSpacing.s8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Feed', style: KiteText.titleLg(color: colors.textPrimary)),
                  KiteFilterRow(
                    colors: colors,
                    labels: const ['SPOT', 'FOLLOWING'],
                    selectedIndex: _filterIndex,
                    onChanged: (int i) => setState(() => _filterIndex = i),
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
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: _PreviewBanner(colors: colors),
              ),
              const SizedBox(height: 14),
              _PresenceStrip(
                colors: colors,
                riderCount: presence.riderCount,
                spotName: presence.spotName,
              ),
              const SizedBox(height: 12),
              for (int i = 0; i < posts.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                _FeedCard(
                  colors: colors,
                  post: posts[i],
                  // push, not go — preserves the Feed stack so back from
                  // Post Detail returns here.
                  onTap: () => context.push(KiteRoutes.post(posts[i].id)),
                ),
              ],
            ],
          ),
        ),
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

// ── Presence strip ─────────────────────────────────────────────────────────

/// ui-spec §3 5.1: "stacked avatars + text, cyan-tinted border". The mockup
/// itself (~line 543) draws the 3 stacked circles as flat decorative colour
/// blocks with **no** initials/identity (`mockFeedPresence` only carries a
/// rider *count* + spot name, no names to letter) — this reproduces that
/// literally rather than fabricating rider identities the mock model doesn't
/// have.
class _PresenceStrip extends StatelessWidget {
  const _PresenceStrip({
    required this.colors,
    required this.riderCount,
    required this.spotName,
  });

  final KiteColors colors;
  final int riderCount;
  final String spotName;

  /// Decorative avatar-stack placeholder fills — literal mockup hexes for
  /// the 2nd/3rd circles (ui-spec §1.1: "one avatar-stack placeholder fill"
  /// / "a light-mode `measure` token bleeding into a dark composition ...
  /// decorative, not semantic"), so these two intentionally bypass
  /// [KiteColors] rather than reusing a semantic token.
  static const Color _avatar2 = Color(0xFF0E7C88);
  static const Color _avatar3 = Color(0xFF2B3A42);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        border: Border.all(color: colors.measure.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        children: [
          _AvatarStack(colors: colors, avatar2: _avatar2, avatar3: _avatar3),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              '$riderCount riders on the water at $spotName now',
              style: TextStyle(
                fontFamily: 'Archivo',
                fontWeight: FontWeight.w400,
                fontSize: 11.5,
                height: 1.4,
                color: colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 3 overlapping 24px avatar circles — a [Stack] rather than a [Row] with
/// negative spacing: [Container.margin] asserts non-negative, and
/// [Transform.translate] only shifts paint position without reclaiming the
/// layout width the overlap is meant to remove, so neither reproduces the
/// mockup's actual `margin-left:-8px` stacking on its own.
class _AvatarStack extends StatelessWidget {
  const _AvatarStack({
    required this.colors,
    required this.avatar2,
    required this.avatar3,
  });

  final KiteColors colors;
  final Color avatar2;
  final Color avatar3;

  static const double _diameter = 24;
  static const double _step = 16; // 24px circle − 8px overlap.

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _diameter + _step * 2,
      height: _diameter,
      child: Stack(
        children: [
          _AvatarDot(color: colors.bgRaised, borderColor: colors.bgInk),
          Positioned(
            left: _step,
            child: _AvatarDot(color: avatar2, borderColor: colors.bgInk),
          ),
          Positioned(
            left: _step * 2,
            child: _AvatarDot(color: avatar3, borderColor: colors.bgInk),
          ),
        ],
      ),
    );
  }
}

class _AvatarDot extends StatelessWidget {
  const _AvatarDot({required this.color, required this.borderColor});

  final Color color;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        border: Border.all(color: borderColor, width: 2),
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
  const _FeedCard({required this.colors, required this.post, required this.onTap});

  final KiteColors colors;
  final FeedPost post;
  final VoidCallback onTap;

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
                _CardHeader(colors: colors, post: post),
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
  const _CardHeader({required this.colors, required this.post});

  final KiteColors colors;
  final FeedPost post;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.bgRaised,
              border: Border.all(color: colors.hairline),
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          _MetricCell(
            colors: colors,
            value: post.heightM?.toStringAsFixed(2) ?? '—',
            label: 'M MAX',
            valueColor: colors.signal,
          ),
          const SizedBox(width: 18),
          _MetricCell(
            colors: colors,
            value: post.foilTimeLabel ?? '—',
            label: 'FOIL',
          ),
          const SizedBox(width: 18),
          _MetricCell(
            colors: colors,
            value: post.topSpeedKt?.toStringAsFixed(1) ?? '—',
            label: 'KT TOP',
          ),
          const SizedBox(width: 18),
          _MetricCell(
            colors: colors,
            value: post.pumpPerMin?.toString() ?? '—',
            label: 'PUMP/MIN',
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
