/// S8 Spot page (ui-spec §3 7.1). Real data as of T11 — [SpotInfo] via
/// `data/community/spot_repository.dart`'s `spotInfoRealProvider`, wind/
/// forecast via `data/community/weather_providers.dart`'s `weatherProvider`
/// (the already-deployed `weather` Edge Function). Class name + constructor
/// signature below are frozen (referenced by `router.dart`, route
/// `/spot/:id`).
///
/// No `PreviewBanner` any more (T11: "ANTEPRIMA via da leaderboard e
/// spot"). Community/group data (local group row, "TODAY AT THIS SPOT" mini
/// list, ★ SAVED) has no backend in fase 2 — [SpotInfo]'s corresponding
/// fields simply stay at their default (`null`/`false`/empty) for every real
/// spot, so those sections render nothing rather than a fabricated value
/// (`_GroupRow` was already null-guarded; the "TODAY AT THIS SPOT" section
/// is now guarded the same way). The "BEST TIME TO GO" A+-grade callout is
/// mock-only for the same reason (no grading model exists server-side) —
/// [SpotInfo.bestWindowGrade] stays `null` for real spots, so
/// `_ForecastCard` never renders that callout; the forecast bars' own
/// amber best-window highlighting (driven by [HourlyForecast.isBestWindow],
/// computed via `domain/weather_utils.dart`'s `bestWindow`) is the real
/// substitute.
///
/// "One amber" (task rule): amber is reserved on this screen for the NOW /
/// forecast family (hero numeral, forecast bars' best-window fill).
///
/// Pushed route, not a tab: carries its own back chevron (`BackChevron`),
/// falling back to `/home` when there's nothing to pop.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/community/spot_repository.dart';
import '../../../data/community/weather_providers.dart';
import '../../../domain/community_models.dart';
import '../../../domain/weather_utils.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/back_chevron.dart';
import '../../foundation/widgets/forecast_bars.dart';
import '../../foundation/widgets/kite_card.dart';
import '../../foundation/widgets/kite_chips.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/wind_rose.dart';
import '../../shell/router.dart';

const List<String> _kDayTabLabels = ['TODAY', 'TUE', 'WED'];

const String _kOfflineText = 'Serve una connessione per questo spot.';
const String _kNotFoundText = 'Spot non trovato.';
const String _kNoWeatherCaption = 'Meteo non disponibile';

/// Verbatim ODbL attribution (T11 contract) — replaces the mock's
/// "ICON-EU + local station" forecast-provenance footnote, which described a
/// forecast source this screen no longer uses.
const String _kAttributionText = 'Spot data © OpenStreetMap contributors (ODbL)';

/// 16-point compass → degrees, 0 = N clockwise. Duplicated locally from
/// `home_screen.dart`'s identical private table — see that file's own doc
/// comment for why both screens keep their own copy.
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
  /// 0 = TODAY (mockup default).
  int _dayIndex = 0;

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

    // `spotRepositoryProvider` (not `supabaseClientProvider` directly) —
    // same reasoning `feed_providers.dart`/`post_detail_screen.dart`
    // document: widget tests force the "online" state via a single
    // repository override, no real `SupabaseClient` needed.
    final bool offline = ref.watch(spotRepositoryProvider) == null;
    if (offline) return _statusScaffold(colors, _kOfflineText);

    final AsyncValue<SpotInfo?> spotAsync = ref.watch(spotInfoRealProvider(widget.spotId));

    return spotAsync.when(
      loading: () => Scaffold(
        backgroundColor: colors.bgInk,
        body: SafeArea(child: Center(child: CircularProgressIndicator(color: colors.signal))),
      ),
      error: (Object error, StackTrace stack) => _statusScaffold(colors, _kNotFoundText),
      data: (SpotInfo? spot) {
        if (spot == null) return _statusScaffold(colors, _kNotFoundText);

        final AsyncValue<WeatherSnapshot?> weatherAsync = ref.watch(weatherProvider(widget.spotId));
        final WeatherSnapshot? weather = weatherAsync.valueOrNull;
        final List<List<HourlyForecast>> dayForecasts = weather == null
            ? const [<HourlyForecast>[], <HourlyForecast>[], <HourlyForecast>[]]
            : [weather.hourly, weather.hourlyTue, weather.hourlyWed];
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
                  const SizedBox(height: KiteSpacing.s5),
                  _NowHeroCard(colors: colors, wind: weather?.now),
                  const SizedBox(height: KiteSpacing.s3),
                  _ForecastCard(
                    colors: colors,
                    forecast: activeForecast,
                    dayIndex: _dayIndex,
                    onDayChanged: (int i) => setState(() => _dayIndex = i),
                  ),
                  const SizedBox(height: KiteSpacing.s4),
                  _GroupRow(colors: colors, spot: spot),
                  if (spot.todaySessions.isNotEmpty) ...[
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
                  ],
                  const SizedBox(height: KiteSpacing.s5),
                  Text(
                    _kAttributionText,
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w400,
                      fontSize: 9.5,
                      color: colors.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// ── Header (back + HOME SPOT + title + caption) ─────────────────────────

class _Header extends StatelessWidget {
  const _Header({required this.colors, required this.spot});

  final KiteColors colors;
  final SpotInfo spot;

  @override
  Widget build(BuildContext context) {
    final String eyebrow = spot.isHomeSpot ? 'HOME SPOT' : 'SPOT';
    final List<String> captionParts = [
      spot.cityRegion.toUpperCase(),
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
                  BackChevron(colors: colors, onTap: () => _goBack(context)),
                  const SizedBox(width: 4),
                  MonoLabel(eyebrow, color: colors.textTertiary),
                ],
              ),
              const SizedBox(height: 6),
              Text(spot.name, style: KiteText.titleLg(color: colors.textPrimary)),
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

/// `wind == null` — offline weather fetch, no data yet, or the upstream
/// request failed — renders the honest "—" placeholder (T11 contract: never
/// a fabricated wind number).
class _NowHeroCard extends StatelessWidget {
  const _NowHeroCard({required this.colors, required this.wind});

  final KiteColors colors;
  final WindNow? wind;

  @override
  Widget build(BuildContext context) {
    final WindNow? w = wind;
    final String caption = w == null
        ? _kNoWeatherCaption
        : [
            'GUST ${w.gustKt}',
            if (w.dirDeg != null) '${w.dirLabel} ${w.dirDeg}°' else w.dirLabel,
            if (w.tempC != null) '${w.tempC}°C',
            if (w.tideM != null) '${w.tideM} M TIDE',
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
                      w == null ? '—' : '${w.speedKt}',
                      style: TextStyle(
                        fontFamily: 'IBMPlexMono',
                        fontWeight: FontWeight.w600,
                        fontSize: 46,
                        height: 0.86,
                        letterSpacing: -0.04 * 46,
                        color: colors.textPrimary,
                      ),
                    ),
                    if (w != null) ...[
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
            directionDegrees: w?.dirDeg?.toDouble() ?? (w != null ? (_kCompass[w.dirLabel] ?? 0) : 0),
            size: 58,
          ),
        ],
      ),
    );
  }
}

// ── Hourly forecast card (bg.map plate, day tabs) ───────────────────────

class _ForecastCard extends StatelessWidget {
  const _ForecastCard({
    required this.colors,
    required this.forecast,
    required this.dayIndex,
    required this.onDayChanged,
  });

  final KiteColors colors;
  final List<HourlyForecast> forecast;
  final int dayIndex;
  final ValueChanged<int> onDayChanged;

  @override
  Widget build(BuildContext context) {
    final int maxKt = forecast.map((h) => h.windKt).fold(0, (a, b) => a > b ? a : b);
    final List<double> normalized = [
      for (final h in forecast) maxKt == 0 ? 0.0 : h.windKt / maxKt,
    ];
    final Set<int> bestIdx = {
      for (int i = 0; i < forecast.length; i++)
        if (forecast[i].isBestWindow) i,
    };
    // Every 3rd hour, matching the mockup's sparser (~4-label) axis instead
    // of crowding all hour labels under thin bars.
    final List<String> hourLabels = [
      for (int i = 0; i < forecast.length; i += 3) forecast[i].hourLabel.split(':').first,
    ];
    // Real "best window" label (T11 contract) — the mock's A+-graded "Best
    // Time To Go" callout doesn't apply to real data (no grading model
    // exists server-side, see this file's own library doc comment), but the
    // window itself is still real: `ForecastBars`' own optional pill under
    // the bars carries the identical `BEST WINDOW HH–HH` wording
    // `home_screen.dart`'s hero uses for the same computed window.
    final BestWindowResult? best = bestWindow(forecast);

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
          MonoLabel('${_kDayTabLabels[dayIndex]} · KT', color: colors.textTertiary),
          const SizedBox(height: 12),
          KiteSegmentedControl(
            colors: colors,
            labels: _kDayTabLabels,
            selectedIndex: dayIndex,
            onChanged: onDayChanged,
          ),
          const SizedBox(height: 16),
          if (forecast.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(_kNoWeatherCaption, style: KiteText.note(color: colors.textTertiary)),
            )
          else
            ForecastBars(
              colors: colors,
              values: normalized,
              bestWindow: bestIdx,
              hourLabels: hourLabels,
              bestWindowLabel: best?.label,
              height: 76,
            ),
        ],
      ),
    );
  }
}

// ── Local group row (no backend in fase 2 — hidden unless populated) ──────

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

/// 4 overlapping 28px avatar circles ending in a `+8` overflow chip. No
/// member-name data exists in the model, so these reproduce the mockup's
/// literal blank decorative circles rather than fabricating rider
/// identities.
class _GroupAvatarStack extends StatelessWidget {
  const _GroupAvatarStack({required this.overflowLabel});

  final String overflowLabel;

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
          Positioned(left: _step, child: _AvatarDot(color: _avatar2, borderColor: colors.bgInk)),
          Positioned(left: _step * 2, child: _AvatarDot(color: _avatar3, borderColor: colors.bgInk)),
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
  const _AvatarDot({required this.color, required this.borderColor, this.label, this.labelColor});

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

/// Visual-only outline pill — no route/state to wire it to yet (no
/// group-membership backend in fase 2).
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
  const _SectionHeader({required this.colors, required this.title, required this.onTap});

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
    final String metaCaption = '${session.sport.name.toUpperCase()} · ${session.foilTimeLabel ?? '—'} FOIL';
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
            decoration: BoxDecoration(shape: BoxShape.circle, color: colors.bgRaised),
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
              color: colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
