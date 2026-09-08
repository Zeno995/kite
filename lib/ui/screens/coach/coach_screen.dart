/// S9 Coach — insight cards (ui-spec §3 8.1). Rewritten in place by the S9
/// screen-agent; class name below is frozen (referenced by `router.dart`).
///
/// MOCK per ui-spec §3 8.1's own classification — AI Coach doesn't exist;
/// every value comes from `data/mock/mock_providers.dart`'s
/// `coachInsightsProvider`/`coachInsightsSessionCountProvider`, both of
/// which wrap `data/mock/mock_data.dart`'s const sample data, no network
/// calls.
///
/// Additive mock data (`data/mock/mock_data.dart`, per the task brief):
/// `CoachInsight` only carried [CoachInsight.chartAnnotation] (the "20 KT
/// PEAK" text) before this screen — [CoachInsight.chartSeries] was added so
/// the Progression card's line chart has point data to draw, reproducing the
/// mockup's 7-point SVG path shape (no exact per-point sample values exist
/// in the spec, only the annotation + headline — see that field's doc
/// comment).
///
/// Colour: violet (`coach`) owns this screen (ui-spec §1.3 "premium" rule) —
/// the Detected Pattern card's border/label, the PRO badge, and the sticky
/// CTA. The one amber on screen is the Next Milestone card's label, which
/// the task brief calls out as a legitimate exception ("it's a PB-target").
/// Green (`ok`) marks the Progression card's label/line/dot, matching its
/// positive-trend semantics elsewhere in the app.
///
/// "SEE THE 6 CLIPS" / "DISMISS" are **visual only** (task rule) — same
/// "no route/state to wire it to yet" convention as `spot_screen.dart`'s
/// `_JoinButton`/"CHANGE ›": no `onTap` at all, purely decorative containers
/// matching the mockup.
///
/// Required self-identification banner (`PreviewBanner`,
/// `foundation/widgets/preview_banner.dart` — this screen's own text below).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/mock/mock_data.dart';
import '../../../data/mock/mock_providers.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_card.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/kite_semantics.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/preview_banner.dart';
import '../../shell/router.dart';

final class CoachScreen extends ConsumerWidget {
  const CoachScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final KiteColors colors = context.kiteColors;
    final List<CoachInsight> insights = ref.watch(coachInsightsProvider);
    final int sessionCount = ref.watch(coachInsightsSessionCountProvider);

    CoachInsight? byKind(CoachInsightKind kind) {
      for (final insight in insights) {
        if (insight.kind == kind) return insight;
      }
      return null;
    }

    final CoachInsight? pattern = byKind(CoachInsightKind.pattern);
    final CoachInsight? progression = byKind(CoachInsightKind.progression);
    final CoachInsight? milestone = byKind(CoachInsightKind.milestone);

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
                insightCount: insights.length,
                sessionCount: sessionCount,
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerLeft,
                child: PreviewBanner(
                  colors: colors,
                  text: AppLocalizations.of(context).coachPreviewBanner,
                ),
              ),
              const SizedBox(height: KiteSpacing.s5),
              if (pattern != null) _PatternCard(colors: colors, insight: pattern),
              if (progression != null) ...[
                const SizedBox(height: KiteSpacing.s3),
                _ProgressionCard(colors: colors, insight: progression),
              ],
              if (milestone != null) ...[
                const SizedBox(height: KiteSpacing.s3),
                _MilestoneCard(colors: colors, insight: milestone),
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: _StickyAskCoach(
          colors: colors,
          onTap: () => context.push(KiteRoutes.coachChat),
        ),
      ),
    );
  }
}

// ── Header (coach icon + title + caption + PRO badge) ──────────────────────

class _Header extends StatelessWidget {
  const _Header({
    required this.colors,
    required this.insightCount,
    required this.sessionCount,
  });

  final KiteColors colors;
  final int insightCount;
  final int sessionCount;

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
                  KiteScreenTitle(
                    AppLocalizations.of(context).coachTitle,
                    color: colors.textPrimary,
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Text(
                AppLocalizations.of(context).coachCaption(insightCount, sessionCount),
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
        _ProBadge(colors: colors),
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
        AppLocalizations.of(context).coachProBadge,
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontWeight: FontWeight.w600,
          fontSize: 9,
          letterSpacing: 0.1 * 9,
          color: colors.coach,
        ),
      ),
    );
  }
}

// ── Type variants (additional sizes observed in the mockup, not in
// typography.dart's canonical 8-style table — same "valid variant" license
// `onboarding_common.dart` documents for its own H1/body helpers). ─────────

TextStyle _patternHeadline({required Color color}) => TextStyle(
  fontFamily: 'Archivo',
  fontWeight: FontWeight.w600,
  fontSize: 17,
  height: 1.28,
  letterSpacing: -0.015 * 17,
  color: color,
);

TextStyle _cardHeadline({required Color color}) => TextStyle(
  fontFamily: 'Archivo',
  fontWeight: FontWeight.w600,
  fontSize: 15,
  height: 1.3,
  letterSpacing: -0.01 * 15,
  color: color,
);

TextStyle _cardBody({required Color color, double fontSize = 12.5}) =>
    TextStyle(
      fontFamily: 'Archivo',
      fontWeight: FontWeight.w400,
      fontSize: fontSize,
      height: 1.6,
      color: color,
    );

// ── Detected Pattern card (violet, ui-spec §2 "Coach insight card") ────────

class _PatternCard extends StatelessWidget {
  const _PatternCard({required this.colors, required this.insight});

  final KiteColors colors;
  final CoachInsight insight;

  @override
  Widget build(BuildContext context) {
    return KiteCard(
      colors: colors,
      accentColor: colors.coach.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.coach,
                ),
              ),
              const SizedBox(width: 8),
              MonoLabel(
                AppLocalizations.of(context).coachDetectedPatternCaption,
                color: colors.coach,
                uppercase: false,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(insight.headline, style: _patternHeadline(color: colors.textPrimary)),
          const SizedBox(height: 11),
          Text(insight.body, style: _cardBody(color: colors.textSecondary)),
          if (insight.comparisonBars.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: colors.bgMap,
                borderRadius: BorderRadius.circular(KiteRadii.r2),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (int i = 0; i < insight.comparisonBars.length; i++) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(
                      child: _ComparisonBar(
                        colors: colors,
                        bar: insight.comparisonBars[i],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          _PatternActions(
            colors: colors,
            primaryLabel:
                insight.primaryActionLabel ??
                AppLocalizations.of(context).coachSeeTheClipsCta,
          ),
        ],
      ),
    );
  }
}

class _ComparisonBar extends StatelessWidget {
  const _ComparisonBar({required this.colors, required this.bar});

  final KiteColors colors;
  final CoachComparisonBar bar;

  @override
  Widget build(BuildContext context) {
    final Color fill = bar.isPositive ? colors.ok : colors.alert;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          bar.label,
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontWeight: FontWeight.w500,
            fontSize: 9,
            letterSpacing: 0.12 * 9,
            color: colors.textTertiary,
          ),
        ),
        const SizedBox(height: 7),
        SizedBox(
          height: 5,
          child: Stack(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: colors.bgRaised,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              FractionallySizedBox(
                widthFactor: bar.ratio.clamp(0, 1),
                child: Container(
                  decoration: BoxDecoration(
                    color: fill,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          bar.gradeLabel,
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontWeight: FontWeight.w600,
            fontSize: 11,
            color: fill,
          ),
        ),
      ],
    );
  }
}

/// `SEE THE N CLIPS` (violet-outline) + `DISMISS` (plain) — visual only, no
/// `onTap` (task rule — see this file's library doc comment).
class _PatternActions extends StatelessWidget {
  const _PatternActions({required this.colors, required this.primaryLabel});

  final KiteColors colors;
  final String primaryLabel;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              border: Border.all(color: colors.coach.withValues(alpha: 0.5)),
              borderRadius: BorderRadius.circular(KiteRadii.r1),
            ),
            child: Text(
              primaryLabel,
              textAlign: TextAlign.center,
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
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Text(
            AppLocalizations.of(context).coachDismissCta,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w500,
              fontSize: 9.5,
              letterSpacing: 0.1 * 9.5,
              color: colors.textTertiary,
            ),
          ),
        ),
      ],
    );
  }
}

// ── Progression card (green, line chart on a bg.map plate) ─────────────────

class _ProgressionCard extends StatelessWidget {
  const _ProgressionCard({required this.colors, required this.insight});

  final KiteColors colors;
  final CoachInsight insight;

  @override
  Widget build(BuildContext context) {
    final List<double> series = insight.chartSeries ?? const [];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MonoLabel(
            AppLocalizations.of(context).coachProgressionCaption,
            color: colors.ok,
            uppercase: false,
          ),
          const SizedBox(height: 11),
          Text(insight.headline, style: _cardHeadline(color: colors.textPrimary)),
          if (series.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              height: 68,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: colors.bgMap,
                borderRadius: BorderRadius.circular(KiteRadii.r2),
              ),
              child: CustomPaint(
                painter: _ProgressionChartPainter(
                  series: series,
                  annotation: insight.chartAnnotation ?? '',
                  lineColor: colors.ok,
                  dotColor: colors.ok,
                  gridColor: colors.hairlineSubtle,
                  strongGridColor: colors.hairline,
                  labelColor: colors.textTertiary,
                  // N280: l'annotazione passa da `TextPainter`, che ignora
                  // il textScaler dell'albero.
                  textScale: MediaQuery.textScalerOf(context).scale(1),
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text(insight.body, style: _cardBody(color: colors.textSecondary, fontSize: 12)),
        ],
      ),
    );
  }
}

/// Line chart — ui-spec §2 "Charts": `bg.map` plate (handled by the
/// container above), max 3 gridlines, no legend (annotated directly with
/// [_ProgressionChartPainter.annotation] above the peak point, matching the
/// mockup's inline `20 KT PEAK` SVG text). Deliberately static/immediate (no
/// `kx-draw` animation controller), same "keep it simple/test-safe" choice
/// `history_screen.dart`'s `_MaxHeightPainter` documents.
class _ProgressionChartPainter extends CustomPainter {
  const _ProgressionChartPainter({
    required this.series,
    required this.annotation,
    required this.lineColor,
    required this.dotColor,
    required this.gridColor,
    required this.strongGridColor,
    required this.labelColor,
    required this.textScale,
  });

  final List<double> series;
  final String annotation;
  final Color lineColor;
  final Color dotColor;
  final Color gridColor;
  final Color strongGridColor;
  final Color labelColor;

  /// Dynamic Type del contesto: `TextPainter` non lo legge da solo.
  final double textScale;

  static const double _padTop = 13;
  static const double _padBottom = 6;

  @override
  void paint(Canvas canvas, Size size) {
    if (series.isEmpty || size.width <= 0 || size.height <= 0) return;

    final double plotH = size.height - _padTop - _padBottom;
    final double plotW = size.width;

    // Exactly 3 gridlines total (ui-spec §2: "max 3 gridlines") — 2 subtle
    // + 1 stronger baseline, same convention as history_screen.dart's chart.
    final double y1 = _padTop + plotH * 0.2;
    final double y2 = _padTop + plotH * 0.55;
    final double yBase = _padTop + plotH;
    final Paint gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, y1), Offset(plotW, y1), gridPaint);
    canvas.drawLine(Offset(0, y2), Offset(plotW, y2), gridPaint);
    canvas.drawLine(
      Offset(0, yBase),
      Offset(plotW, yBase),
      Paint()
        ..color = strongGridColor
        ..strokeWidth = 1,
    );

    Offset pointAt(int i) {
      final double x = series.length == 1
          ? plotW / 2
          : plotW * i / (series.length - 1);
      final double v = series[i].clamp(0, 1);
      final double y = _padTop + plotH * (1 - v);
      return Offset(x, y);
    }

    final Path path = Path()..moveTo(pointAt(0).dx, pointAt(0).dy);
    for (int i = 1; i < series.length; i++) {
      final Offset p = pointAt(i);
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );

    int peakIndex = 0;
    for (int i = 1; i < series.length; i++) {
      if (series[i] > series[peakIndex]) peakIndex = i;
    }
    final Offset peak = pointAt(peakIndex);
    canvas.drawCircle(peak, 3.5, Paint()..color = dotColor);

    if (annotation.isNotEmpty) {
      final TextPainter textPainter = TextPainter(
        text: TextSpan(
          text: annotation,
          style: TextStyle(
            color: labelColor,
            fontFamily: 'IBMPlexMono',
            fontSize: 9 * textScale,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final double tx = (peak.dx - textPainter.width / 2).clamp(
        0,
        (plotW - textPainter.width).clamp(0, plotW),
      );
      textPainter.paint(canvas, Offset(tx, 0));
    }
  }

  @override
  bool shouldRepaint(covariant _ProgressionChartPainter oldDelegate) =>
      oldDelegate.series != series ||
      oldDelegate.annotation != annotation ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.textScale != textScale;
}

// ── Next Milestone card (amber — legitimate PB-target exception) ───────────

class _MilestoneCard extends StatelessWidget {
  const _MilestoneCard({required this.colors, required this.insight});

  final KiteColors colors;
  final CoachInsight insight;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final double ratio = (insight.progressRatio ?? 0).clamp(0, 1);
    final String? nowLabel = insight.currentValue == null
        ? null
        : l10n.coachMilestoneNowCaption(
            insight.currentValue!.toStringAsFixed(2),
          );
    final String? targetLabel = insight.targetValue == null
        ? null
        : l10n.coachMilestoneTargetCaption(
            insight.targetValue!.toStringAsFixed(2),
          );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MonoLabel(
            l10n.coachNextMilestoneCaption,
            color: colors.signal,
            uppercase: false,
          ),
          const SizedBox(height: 11),
          Text(insight.headline, style: _cardHeadline(color: colors.textPrimary)),
          const SizedBox(height: 12),
          SizedBox(
            height: 5,
            child: Stack(
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: colors.bgRaised,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                FractionallySizedBox(
                  widthFactor: ratio,
                  child: Container(
                    decoration: BoxDecoration(
                      color: colors.signal,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (nowLabel != null || targetLabel != null) ...[
            const SizedBox(height: 9),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  nowLabel ?? '',
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: 9.5,
                    color: colors.textTertiary,
                  ),
                ),
                Text(
                  targetLabel ?? '',
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: 9.5,
                    color: colors.textTertiary,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ── Sticky "ASK THE COACH" CTA ──────────────────────────────────────────────

class _StickyAskCoach extends StatelessWidget {
  const _StickyAskCoach({required this.colors, required this.onTap});

  final KiteColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(
        KiteSpacing.s5,
        14,
        KiteSpacing.s5,
        16,
      ),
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
        label: AppLocalizations.of(context).coachAskCta,
        onPressed: onTap,
      ),
    );
  }
}
