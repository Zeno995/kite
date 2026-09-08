/// S11 Paywall (ui-spec §3 11.1). Rewritten in place by the S11
/// screen-agent; class name below is frozen (referenced by `router.dart`,
/// route `/paywall`, pushed as a fullscreen-dialog `MaterialPage` — see
/// that route's own comment on why: reached from `profile_screen.dart`'s
/// subscription card).
///
/// MOCK per ui-spec §3 11.1's own classification — no billing/subscription
/// system exists anywhere in `lib/`; every value here comes from
/// `data/mock/mock_providers.dart` (`paywallFreeFeaturesProvider`,
/// `paywallBenefitsProvider`, `paywallPricingProvider`), all of which
/// already carried the exact sample copy/values this screen needs — no new
/// mock model fields were needed. "Soft, value-based, free core stated
/// first" (ui-spec's own screen label): the free-tier reassurance banner is
/// literally the first thing under the close button, ahead of any Pro pitch.
///
/// Required self-identification banner (`PreviewBanner`,
/// `foundation/widgets/preview_banner.dart`): `ANTEPRIMA · BILLING IN
/// ARRIVO`.
///
/// The `TRY PRO FREE FOR N DAYS` CTA is visual-only — tapping it shows a
/// mono snack ("Fase 2 — billing in arrivo"), same "ephemeral toast,
/// documented as a stub" convention `post_detail_screen.dart`'s
/// `_showComingSoonToast` and `coach_chat_screen.dart`'s canned reply both
/// use. No purchase flow exists to wire it to.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/mock/mock_data.dart';
import '../../../data/mock/mock_providers.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/format.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/preview_banner.dart';
import '../../shell/router.dart';

/// Titolo e corpo di un beneficio, e il nome di una feature gratuita,
/// arrivano dall'ARB: le stringhe di `mock_data.dart` sono l'identità della
/// riga (e la chiave con cui [_benefitVisual] sceglie icona e colore), non
/// la copy che si legge a schermo (E7.5).
String _benefitTitle(AppLocalizations l10n, String id) => switch (id) {
  'AI Coach' => l10n.paywallBenefitCoachTitle,
  'Deep trends' => l10n.paywallBenefitTrendsTitle,
  'Spot intelligence' => l10n.paywallBenefitSpotTitle,
  'GPX export' => l10n.paywallBenefitExportTitle,
  _ => id,
};

String _benefitBody(AppLocalizations l10n, String id) => switch (id) {
  'AI Coach' => l10n.paywallBenefitCoachBody,
  'Deep trends' => l10n.paywallBenefitTrendsBody,
  'Spot intelligence' => l10n.paywallBenefitSpotBody,
  'GPX export' => l10n.paywallBenefitExportBody,
  _ => '',
};

String _freeFeature(AppLocalizations l10n, String id) => switch (id) {
  'Jumps' => l10n.paywallFeatureJumps,
  'Height' => l10n.paywallFeatureHeight,
  'Airtime' => l10n.paywallFeatureAirtime,
  'Foil time' => l10n.paywallFeatureFoilTime,
  'Speed' => l10n.paywallFeatureSpeed,
  'Full history' => l10n.paywallFeatureFullHistory,
  _ => id,
};

void _goBack(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(KiteRoutes.profile);
  }
}

void _showBillingSnack(BuildContext context, KiteColors colors) {
  ScaffoldMessenger.of(context).clearSnackBars();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        AppLocalizations.of(context).paywallBillingComingSoon,
        style: KiteText.note(color: colors.textPrimary),
      ),
      backgroundColor: colors.bgRaised,
    ),
  );
}

final class PaywallScreen extends ConsumerWidget {
  const PaywallScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    final List<String> freeFeatures = ref.watch(paywallFreeFeaturesProvider);
    final List<PaywallBenefit> benefits = ref.watch(paywallBenefitsProvider);
    final PaywallPricing pricing = ref.watch(paywallPricingProvider);

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, KiteSpacing.s1, KiteSpacing.s5, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // `Flexible` + the banner's own ellipsis (not drawn in the
                  // mockup — this whole banner is an additive
                  // self-identification requirement, see the library doc
                  // comment) so it shrinks instead of overflowing at the
                  // narrow end of ui-spec §1.6's 402px reference width,
                  // where "ANTEPRIMA · BILLING IN ARRIVO" + the close button
                  // don't both fit at full size.
                  Flexible(
                    child: PreviewBanner(
                      colors: colors,
                      text: l10n.paywallPreviewBanner,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _CloseButton(colors: colors, onTap: () => _goBack(context)),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  KiteSpacing.s5,
                  KiteSpacing.s2,
                  KiteSpacing.s5,
                  KiteSpacing.s4,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _FreeBanner(colors: colors, features: freeFeatures),
                    const SizedBox(height: 22),
                    Text(
                      l10n.paywallHeadline,
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontWeight: FontWeight.w700,
                        fontSize: 27,
                        height: 1.14,
                        letterSpacing: -0.03 * 27,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      l10n.paywallSubhead,
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontWeight: FontWeight.w400,
                        fontSize: 12.5,
                        height: 1.55,
                        color: colors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 18),
                    _BenefitGrid(colors: colors, benefits: benefits),
                  ],
                ),
              ),
            ),
            _Footer(colors: colors, pricing: pricing),
          ],
        ),
      ),
    );
  }
}

// ── Close button ─────────────────────────────────────────────────────────

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.colors, required this.onTap});

  final KiteColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: AppLocalizations.of(context).a11yClose,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: colors.hairlineStrong),
                borderRadius: BorderRadius.circular(4),
              ),
              child: KiteIcon.close(color: colors.textSecondary, size: 15),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Free-tier reassurance banner ────────────────────────────────────────

/// `feature[0]` is `true`-uppercase when it looks like an acronym (both of
/// its first two letters are uppercase, e.g. `GPX`) — used by
/// [_sentenceCaseFeature] to leave acronyms untouched while still
/// lowercasing ordinary title-cased words.
bool _looksLikeAcronymStart(String s) {
  if (s.length < 2) return false;
  bool isUpper(String ch) => ch.toUpperCase() == ch && ch.toLowerCase() != ch;
  return isUpper(s[0]) && isUpper(s[1]);
}

/// Lowercases a feature name's leading letter for mid-sentence use, unless
/// it looks like an acronym (`GPX export` stays `GPX export`, not
/// `gPX export`) — matches ui-spec §3 11.1's literal sample sentence
/// ("Jumps, height, airtime, foil time, speed, full history, GPX export.")
/// exactly, while still deriving the sentence from
/// `paywallFreeFeaturesProvider`'s list (`mock_data.dart`'s
/// `mockPaywallFreeFeatures`, each entry individually Title Cased) instead
/// of hand-duplicating the whole sentence as a second literal string.
String _sentenceCaseFeature(String feature) {
  if (feature.isEmpty || _looksLikeAcronymStart(feature)) return feature;
  return feature[0].toLowerCase() + feature.substring(1);
}

String _freeFeaturesSentence(AppLocalizations l10n, List<String> features) {
  if (features.isEmpty) return '';
  final List<String> localized = [
    for (final String f in features) _freeFeature(l10n, f),
  ];
  final String first = localized.first;
  final String rest = localized.skip(1).map(_sentenceCaseFeature).join(', ');
  return rest.isEmpty ? '$first.' : '$first, $rest.';
}

class _FreeBanner extends StatelessWidget {
  const _FreeBanner({required this.colors, required this.features});

  final KiteColors colors;
  final List<String> features;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: colors.ok.withValues(alpha: 0.07),
        border: Border.all(color: colors.ok.withValues(alpha: 0.45)),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '✓',
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: colors.ok,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.paywallFreeTitle,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                    height: 1.3,
                    color: colors.ok,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  l10n.paywallFreeFeaturesSentence(
                    _freeFeaturesSentence(l10n, features),
                  ),
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w400,
                    fontSize: 12,
                    height: 1.5,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── 2×2 benefit grid ────────────────────────────────────────────────────

class _BenefitVisual {
  const _BenefitVisual(this.icon, this.borderColor);

  final Widget icon;
  final Color borderColor;
}

/// Maps each benefit (by title) to an icon + colour for that exact card
/// (ui-spec §3 11.1's 2×2 grid: violet AI-Coach spark, cyan for the other
/// three). All 4 SVG paths already exist verbatim in `foundation/icons.dart`
/// (`KiteIcon.coach`/`.trends`/`.wind`/`.jump`), so this is a lookup, not a
/// new icon. E5.1 realigned the grid's titles to spec §9 (AI Coach, Deep
/// trends, Spot intelligence, GPX export — dropping the invented "10-day
/// forecast"/"Replay export" pair) while keeping this same icon mapping.
///
/// **One-amber rule**: ui-spec §1.3 reserves amber for exactly one element
/// per screen — here that's the sticky-footer CTA (see `_Footer`'s comment
/// below). Every benefit card therefore renders in `colors.measure` (cyan)
/// or `colors.coach` (violet, AI Coach only), never amber.
_BenefitVisual _benefitVisual(String title, KiteColors colors) {
  switch (title) {
    case 'AI Coach':
      return _BenefitVisual(
        KiteIcon.coach(color: colors.coach, size: 19),
        colors.coach.withValues(alpha: 0.35),
      );
    case 'Deep trends':
      return _BenefitVisual(KiteIcon.trends(color: colors.measure, size: 19), colors.hairline);
    case 'Spot intelligence':
      return _BenefitVisual(KiteIcon.wind(color: colors.measure, size: 19), colors.hairline);
    case 'GPX export':
      return _BenefitVisual(KiteIcon.jump(color: colors.measure, size: 19), colors.hairline);
    default:
      return _BenefitVisual(
        KiteIcon.coach(color: colors.textSecondary, size: 19),
        colors.hairline,
      );
  }
}

class _BenefitGrid extends StatelessWidget {
  const _BenefitGrid({required this.colors, required this.benefits});

  final KiteColors colors;
  final List<PaywallBenefit> benefits;

  @override
  Widget build(BuildContext context) {
    final List<Widget> cards = [
      for (final b in benefits) _BenefitCard(colors: colors, benefit: b),
    ];
    final List<Widget> rows = [];
    for (var i = 0; i < cards.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: 8));
      final bool hasSecond = i + 1 < cards.length;
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: cards[i]),
            const SizedBox(width: 8),
            Expanded(child: hasSecond ? cards[i + 1] : const SizedBox.shrink()),
          ],
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

class _BenefitCard extends StatelessWidget {
  const _BenefitCard({required this.colors, required this.benefit});

  final KiteColors colors;
  final PaywallBenefit benefit;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final _BenefitVisual visual = _benefitVisual(benefit.title, colors);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      decoration: BoxDecoration(
        border: Border.all(color: visual.borderColor),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          visual.icon,
          const SizedBox(height: 11),
          Text(
            _benefitTitle(l10n, benefit.title),
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w600,
              fontSize: 13.5,
              height: 1.2,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            _benefitBody(l10n, benefit.title),
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w400,
              fontSize: 11.5,
              height: 1.45,
              color: colors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Sticky footer: pricing cards + CTA ──────────────────────────────────

class _Footer extends StatelessWidget {
  const _Footer({required this.colors, required this.pricing});

  final KiteColors colors;
  final PaywallPricing pricing;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Locale locale = Localizations.localeOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgInk,
        border: Border(top: BorderSide(color: colors.hairline)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, 14, KiteSpacing.s5, KiteSpacing.s2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _PriceCard(
                    colors: colors,
                    label: l10n.paywallMonthlyCaption,
                    price: KiteFormat.euro(locale, pricing.monthlyPriceEur),
                    highlighted: false,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: _PriceCard(
                    colors: colors,
                    label: l10n.paywallYearlyCaption(pricing.yearlyDiscountPct),
                    price: KiteFormat.euro(locale, pricing.yearlyPriceEur),
                    highlighted: true,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // The one amber element on this screen (ui-spec §1.3 "one
            // signal"). Nessuna promessa di trial: non esiste un'offerta
            // introduttiva configurata (C3).
            KitePrimaryButton(
              colors: colors,
              label: l10n.paywallGoProCta,
              onPressed: () => _showBillingSnack(context, colors),
            ),
            const SizedBox(height: 10),
            Text(
              l10n.paywallCancelNote,
              textAlign: TextAlign.center,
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
    );
  }
}

class _PriceCard extends StatelessWidget {
  const _PriceCard({
    required this.colors,
    required this.label,
    required this.price,
    required this.highlighted,
  });

  final KiteColors colors;
  final String label;
  final String price;

  /// Yearly plan only — violet-highlighted as the recommended plan
  /// (ui-spec §3 11.1).
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final Color accent = highlighted ? colors.coach : colors.textTertiary;
    return Container(
      key: ValueKey(highlighted ? 'paywall-yearly-card' : 'paywall-monthly-card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: highlighted ? colors.coach.withValues(alpha: 0.1) : colors.bgSurface,
        border: Border.all(color: highlighted ? colors.coach.withValues(alpha: 0.55) : colors.hairline),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w500,
              fontSize: 9,
              letterSpacing: 0.12 * 9,
              color: accent,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            price,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w600,
              fontSize: 19,
              color: highlighted ? colors.coach : colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
