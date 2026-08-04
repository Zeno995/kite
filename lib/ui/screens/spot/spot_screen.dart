/// S8 Spot page (ui-spec §3 7.1). Rewritten in place by the S8 screen-agent;
/// class name + constructor signature below are frozen (referenced by
/// `router.dart`, route `/spot/:id`).
///
/// MOCK per ui-spec §3 7.1's own classification — forecast integration
/// (ICON-EU) and the community group/live-session-median data are both fase
/// 2/3, no backend exists. Every value comes from
/// `data/mock/mock_providers.dart`'s `spotInfoProvider(id)` /
/// `homeSpotInfoProvider` (fallback for an unknown id).
///
/// Additive mock data (`data/mock/mock_data.dart`, per the task brief):
/// `SpotInfo` only carried a single (TODAY) `forecast` list before this
/// screen — `forecastTue`/`forecastWed` were added so the TODAY/TUE/WED
/// day-tabs have something distinct to switch to (no exact sample values
/// exist for TUE/WED in the spec, so those two are plausible-but-invented
/// profiles, documented as such at the declaration site). `todaySessions`
/// (reusing `FeedPost`'s shape) was added for the "TODAY AT THIS SPOT" mini
/// list — row 1 (Marco Fadda) reuses the existing Feed sample verbatim, row
/// 2 (Giulia Rossi) is new but matches ui-spec's exact `WING · 22:40 FOIL ·
/// 5.60 M` sample for that row.
///
/// "One amber" (task rule): amber is reserved on this screen for the NOW /
/// forecast family (hero numeral, forecast bars' best-window fill, the
/// BEST TIME TO GO callout + A+ grade, the ★ SAVED badge). The mockup's own
/// markup also colours the top "TODAY AT THIS SPOT" row's height value
/// (`7.90`) amber — reproduced here as `text.primary` instead, matching this
/// codebase's established precedent for the same conflict (see
/// `feed_screen.dart`'s `_HeroRecordInline` doc comment).
///
/// Pushed route, not a tab (same pattern as `leaderboard_screen.dart` /
/// `session_detail_screen.dart`): carries its own back chevron
/// (`_BackChevron`/`_goBack`), falling back to `/home` when there's nothing
/// to pop.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/mock/mock_data.dart';
import '../../../data/mock/mock_providers.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/forecast_bars.dart';
import '../../foundation/widgets/kite_card.dart';
import '../../foundation/widgets/kite_chips.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/tolerance_note.dart';
import '../../foundation/widgets/wind_rose.dart';
import '../../shell/router.dart';

/// Required self-identification banner text (controller decision — same
/// pattern as `feed_screen.dart`/`leaderboard_screen.dart`'s identical
/// per-screen-file-private banners).
const String _kPreviewBannerText = 'Anteprima · spot in arrivo';

const List<String> _kDayTabLabels = ['TODAY', 'TUE', 'WED'];

/// 16-point compass → degrees, 0 = N clockwise. Duplicated locally from
/// `home_screen.dart`'s identical private table — that one isn't exported,
/// and only `dirLabel` (not `dirDeg`) is guaranteed non-null across every
/// `WindNow` instance, so both screens need their own fallback lookup.
const Map<String, double> _kCompass = {
  'N': 0,
  'NNE': 22.5,
  'NE': 45,
  'ENE': 67.5,
  'E': 90,
  'ESE': 112.5,
  'SE': 135,
  'SSE': 157.5,
  'S': 180,
  'SSW': 202.5,
  'SW': 225,
  'WSW': 247.5,
  'W': 270,
  'WNW': 292.5,
  'NW': 315,
  'NNW': 337.5,
};

void _goBack(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(KiteRoutes.home);
  }
}

final class SpotScreen extends ConsumerStatefulWidget {
  const SpotScreen({super.key, required this.spotId});

  final String spotId;

  @override
  ConsumerState<SpotScreen> createState() => _SpotScreenState();
}

class _SpotScreenState extends ConsumerState<SpotScreen> {
  /// 0 = TODAY (mockup default) — visual/data switch, matching TODAY's
  /// segment being the mockup's filled/active one.
  int _dayIndex = 0;

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final SpotInfo? found = ref.watch(spotInfoProvider(widget.spotId));
    final SpotInfo spot = found ?? ref.watch(homeSpotInfoProvider);
    final WindNow wind = spot.now ?? mockSpotWindNow;

    final List<List<HourlyForecast>> dayForecasts = [
      spot.forecast,
      spot.forecastTue,
      spot.forecastWed,
    ];
    final List<HourlyForecast> activeForecast = dayForecasts[_dayIndex];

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
              _Header(colors: colors, spot: spot),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerLeft,
                child: _PreviewBanner(colors: colors),
              ),
              const SizedBox(height: KiteSpacing.s5),
              _NowHeroCard(colors: colors, wind: wind),
              const SizedBox(height: KiteSpacing.s3),
              _ForecastCard(
                colors: colors,
                spot: spot,
                forecast: activeForecast,
                dayIndex: _dayIndex,
                onDayChanged: (int i) => setState(() => _dayIndex = i),
              ),
              const SizedBox(height: KiteSpacing.s4),
              _GroupRow(colors: colors, spot: spot),
              const SizedBox(height: KiteSpacing.s6),
              _SectionHeader(
                colors: colors,
                title: 'Today at this spot',
                onTap: () => context.go(KiteRoutes.history),
              ),
              const SizedBox(height: KiteSpacing.s3),
              for (int i = 0; i < spot.todaySessions.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                _SpotSessionRow(colors: colors, session: spot.todaySessions[i]),
              ],
              const SizedBox(height: KiteSpacing.s3),
              if (spot.forecastFootnote != null)
                ToleranceNote.inline(
                  colors: colors,
                  text: spot.forecastFootnote!,
                ),
            ],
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

// ── Back chevron (pushed-route affordance) ─────────────────────────────────

/// Same anatomy as `leaderboard_screen.dart`/`session_detail_screen.dart`'s
/// identical private widget — duplicated locally per this codebase's
/// established per-screen-file convention for this exact component.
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
              child: KiteIcon.chevronBack(
                color: colors.textSecondary,
                size: 14,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Header (back + HOME SPOT + title + caption + ★ SAVED) ──────────────────

/// ui-spec §3 8.1's header caption mockup literal reads `MARSALA, SICILIA`
/// (region name), but the shared `SpotInfo.cityRegion` field carries
/// `'Marsala, IT'` (country code) — that's onboarding step 3's own sample
/// row literal (ui-spec's onboarding caption), so it can't simply be
/// changed without breaking that screen's fidelity. This is a spot-screen
/// -local display override keyed by spot id, used only for this header's
/// caption; the underlying `SpotInfo.cityRegion` data (and onboarding's use
/// of it) is untouched.
String _headerCityRegion(SpotInfo spot) {
  if (spot.id == mockSpotLoStagnone.id) return 'Marsala, Sicilia';
  return spot.cityRegion;
}

class _Header extends StatelessWidget {
  const _Header({required this.colors, required this.spot});

  final KiteColors colors;
  final SpotInfo spot;

  @override
  Widget build(BuildContext context) {
    final String eyebrow = spot.isHomeSpot ? 'HOME SPOT' : 'SPOT';
    final List<String> captionParts = [
      _headerCityRegion(spot).toUpperCase(),
      if (spot.flatDescriptor != null) spot.flatDescriptor!,
      if (spot.bestDir != null) spot.bestDir!,
    ];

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
                  _BackChevron(colors: colors, onTap: () => _goBack(context)),
                  const SizedBox(width: 4),
                  MonoLabel(eyebrow, color: colors.textTertiary),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                spot.name,
                style: KiteText.titleLg(color: colors.textPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                captionParts.join(' · '),
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w400,
                  fontSize: 10.5,
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
        ),
        if (spot.isSaved) _SavedBadge(colors: colors),
      ],
    );
  }
}

class _SavedBadge extends StatelessWidget {
  const _SavedBadge({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          border: Border.all(color: colors.signal.withValues(alpha: 0.5)),
          borderRadius: BorderRadius.circular(KiteRadii.r1),
        ),
        child: Text(
          '★ SAVED',
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontWeight: FontWeight.w600,
            fontSize: 9,
            letterSpacing: 0.1 * 9,
            color: colors.signal,
          ),
        ),
      ),
    );
  }
}

// ── NOW hero card (amber — "one amber" family) ─────────────────────────────

class _NowHeroCard extends StatelessWidget {
  const _NowHeroCard({required this.colors, required this.wind});

  final KiteColors colors;
  final WindNow wind;

  @override
  Widget build(BuildContext context) {
    final String caption = [
      'GUST ${wind.gustKt}',
      if (wind.dirDeg != null)
        '${wind.dirLabel} ${wind.dirDeg}°'
      else
        wind.dirLabel,
      if (wind.tempC != null) '${wind.tempC}°C',
      if (wind.tideM != null) '${wind.tideM} M TIDE',
    ].join(' · ');

    return KiteCard(
      colors: colors,
      accentColor: colors.signal.withValues(alpha: 0.4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                MonoLabel('Now', color: colors.signal),
                const SizedBox(height: 11),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${wind.speedKt}',
                      style: TextStyle(
                        fontFamily: 'IBMPlexMono',
                        fontWeight: FontWeight.w600,
                        fontSize: 46,
                        height: 0.86,
                        letterSpacing: -0.04 * 46,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        'KT',
                        style: TextStyle(
                          fontFamily: 'IBMPlexMono',
                          fontWeight: FontWeight.w500,
                          fontSize: 12,
                          color: colors.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                Text(
                  caption,
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: 10.5,
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          WindRose(
            colors: colors,
            directionDegrees:
                wind.dirDeg?.toDouble() ?? _kCompass[wind.dirLabel] ?? 0,
            size: 58,
          ),
        ],
      ),
    );
  }
}

// ── Hourly forecast card (bg.map plate, day tabs, best-window callout) ─────

class _ForecastCard extends StatelessWidget {
  const _ForecastCard({
    required this.colors,
    required this.spot,
    required this.forecast,
    required this.dayIndex,
    required this.onDayChanged,
  });

  final KiteColors colors;
  final SpotInfo spot;
  final List<HourlyForecast> forecast;
  final int dayIndex;
  final ValueChanged<int> onDayChanged;

  @override
  Widget build(BuildContext context) {
    final int maxKt = forecast
        .map((h) => h.windKt)
        .fold(0, (a, b) => a > b ? a : b);
    final List<double> normalized = [
      for (final h in forecast) maxKt == 0 ? 0.0 : h.windKt / maxKt,
    ];
    final Set<int> bestIdx = {
      for (int i = 0; i < forecast.length; i++)
        if (forecast[i].isBestWindow) i,
    };
    // Every 3rd hour, matching the mockup's sparser (~4-label) axis instead
    // of crowding all 12 hour labels under 12 thin bars.
    final List<String> hourLabels = [
      for (int i = 0; i < forecast.length; i += 3)
        forecast[i].hourLabel.split(':').first,
    ];

    return Container(
      padding: const EdgeInsets.all(KiteSpacing.s4),
      decoration: BoxDecoration(
        color: colors.bgMap,
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MonoLabel(
            '${_kDayTabLabels[dayIndex]} · KT',
            color: colors.textTertiary,
          ),
          const SizedBox(height: 12),
          KiteSegmentedControl(
            colors: colors,
            labels: _kDayTabLabels,
            selectedIndex: dayIndex,
            onChanged: onDayChanged,
          ),
          const SizedBox(height: 16),
          ForecastBars(
            colors: colors,
            values: normalized,
            bestWindow: bestIdx,
            hourLabels: hourLabels,
            height: 76,
          ),
          if (spot.bestWindowLabel != null && spot.bestWindowGrade != null) ...[
            const SizedBox(height: 14),
            _BestTimeToGoRow(
              colors: colors,
              label: spot.bestWindowLabel!,
              grade: spot.bestWindowGrade!,
            ),
          ],
        ],
      ),
    );
  }
}

class _BestTimeToGoRow extends StatelessWidget {
  const _BestTimeToGoRow({
    required this.colors,
    required this.label,
    required this.grade,
  });

  final KiteColors colors;
  final String label;
  final String grade;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      decoration: BoxDecoration(
        border: Border.all(color: colors.signal.withValues(alpha: 0.4)),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                MonoLabel('Best time to go', color: colors.signal),
                const SizedBox(height: 7),
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: 10.5,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            grade,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w600,
              fontSize: 20,
              color: colors.signal,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Local group row ──────────────────────────────────────────────────────

class _GroupRow extends StatelessWidget {
  const _GroupRow({required this.colors, required this.spot});

  final KiteColors colors;
  final SpotInfo spot;

  @override
  Widget build(BuildContext context) {
    if (spot.groupName == null) return const SizedBox.shrink();
    final String stats = [
      if (spot.memberCount != null) '${spot.memberCount} MEMBERS',
      if (spot.onWaterCount != null) '${spot.onWaterCount} ON WATER',
    ].join(' · ');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const _GroupAvatarStack(overflowLabel: '+8'),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  spot.groupName!,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: colors.textPrimary,
                  ),
                ),
                if (stats.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    stats,
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w400,
                      fontSize: 9.5,
                      color: colors.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          _JoinButton(colors: colors),
        ],
      ),
    );
  }
}

/// 4 overlapping 28px avatar circles ending in a `+8` overflow chip — ui-spec
/// §3 7.1's "stacked avatars incl. +8 overflow chip". No member-name data
/// exists in the mock model (`SpotInfo` only carries a member *count*), so
/// (same reasoning as `feed_screen.dart`'s `_PresenceStrip`/`_AvatarStack`)
/// these reproduce the mockup's literal blank decorative circles rather than
/// fabricating rider identities to letter.
class _GroupAvatarStack extends StatelessWidget {
  const _GroupAvatarStack({required this.overflowLabel});

  final String overflowLabel;

  /// Decorative avatar-stack placeholder fills — same literal mockup hexes
  /// `feed_screen.dart`'s `_PresenceStrip` documents (ui-spec §1.1: "one
  /// avatar-stack placeholder fill" / "a light-mode `measure` token bleeding
  /// into a dark composition ... decorative, not semantic") — duplicated
  /// locally rather than shared, per this codebase's established
  /// per-screen-file convention for small fixed constants.
  static const Color _avatar2 = Color(0xFF0E7C88);
  static const Color _avatar3 = Color(0xFF2B3A42);

  static const double _diameter = 28;
  static const double _step = 19; // 28px circle − 9px overlap.

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    return SizedBox(
      width: _diameter + _step * 3,
      height: _diameter,
      child: Stack(
        children: [
          _AvatarDot(color: colors.bgRaised, borderColor: colors.bgInk),
          Positioned(
            left: _step,
            child: _AvatarDot(color: _avatar2, borderColor: colors.bgInk),
          ),
          Positioned(
            left: _step * 2,
            child: _AvatarDot(color: _avatar3, borderColor: colors.bgInk),
          ),
          Positioned(
            left: _step * 3,
            child: _AvatarDot(
              color: colors.bgRaised,
              borderColor: colors.bgInk,
              label: overflowLabel,
              labelColor: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _AvatarDot extends StatelessWidget {
  const _AvatarDot({
    required this.color,
    required this.borderColor,
    this.label,
    this.labelColor,
  });

  final Color color;
  final Color borderColor;
  final String? label;
  final Color? labelColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        border: Border.all(color: borderColor, width: 2),
      ),
      child: label == null
          ? null
          : Text(
              label!,
              style: TextStyle(
                fontFamily: 'IBMPlexMono',
                fontWeight: FontWeight.w500,
                fontSize: 8.5,
                color: labelColor,
              ),
            ),
    );
  }
}

/// Visual-only outline pill (ui-spec §3 7.1 task rule: "JOIN outline button
/// (visual only)") — no route/state to wire it to yet, matching
/// `home_screen.dart`'s identical "decorative, no route" convention for
/// `_AddSpotTile`/the spot selector "CHANGE ›" in `leaderboard_screen.dart`.
class _JoinButton extends StatelessWidget {
  const _JoinButton({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairlineStrong),
        borderRadius: BorderRadius.circular(KiteRadii.r1),
      ),
      child: Text(
        'JOIN',
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontWeight: FontWeight.w600,
          fontSize: 9,
          letterSpacing: 0.1 * 9,
          color: colors.textPrimary,
        ),
      ),
    );
  }
}

// ── Section header ("TODAY AT THIS SPOT" + "ALL ›") ─────────────────────────

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.colors,
    required this.title,
    required this.onTap,
  });

  final KiteColors colors;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        MonoLabel(title, color: colors.textTertiary),
        Semantics(
          button: true,
          label: 'All sessions',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'ALL ›',
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: 9.5,
                    color: colors.textTertiary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ── Mini session row ─────────────────────────────────────────────────────

class _SpotSessionRow extends StatelessWidget {
  const _SpotSessionRow({required this.colors, required this.session});

  final KiteColors colors;
  final FeedPost session;

  @override
  Widget build(BuildContext context) {
    final String metaCaption =
        '${session.sport.name.toUpperCase()} · ${session.foilTimeLabel ?? '—'} FOIL';
    final String valueStr = session.heightM?.toStringAsFixed(2) ?? '—';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.bgRaised,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  session.authorName,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  metaCaption,
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: 9,
                    color: colors.measure,
                  ),
                ),
              ],
            ),
          ),
          Text(
            valueStr,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w600,
              fontSize: 16,
              // "One amber" rule (this file's own doc comment): the mockup
              // colours this amber, kept `text.primary` instead so the
              // screen's one signal stays the NOW/forecast family.
              color: colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
