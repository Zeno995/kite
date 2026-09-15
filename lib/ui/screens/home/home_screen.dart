/// S2 Home (ui-spec §3 2.1: "wind / last session / progression"). Rewritten
/// in place by the S2 screen-agent; class name below is frozen (referenced
/// by `router.dart`).
///
/// MIXED per ui-spec §3 2.1: LAST SESSION and 30 DAYS are REAL, sourced
/// from `sessionsStreamProvider`/`profileStatsProvider`/
/// `thirtyDayStatsProvider` in `data/session_providers.dart`. The two mock
/// secondary spot tiles (fake wind, no marker, navigating to a non-uuid mock
/// id that `spotInfoRealProvider` can never resolve — "Spot non trovato"
/// dead-end) were removed in the fase 2 final fix wave rather than wired to
/// real data (no "nearby spots" backend exists yet); the decorative
/// "+ aggiungi spot" placeholder that survived that wave was itself removed
/// in N312 — it had no `onTap` and no route, and the only real way to set
/// or change the home spot is the "Set your home spot" CTA (E4.2) and
/// Profile → Home spot. The home-spot hero itself is REAL as of T11:
/// wind/forecast via `data/community/weather_providers.dart`'s
/// `weatherProvider`, the spot's own name via
/// `data/community/spot_repository.dart`'s `spotInfoRealProvider`, both
/// keyed off `homeSpotIdProvider` (the uuid-validated
/// `KitePreferences.homeSpot`).
///
/// Header name: `KitePreferences.displayName` (onboarding step 4), fallback
/// `kRiderFallbackName`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/community/spot_repository.dart';
import '../../../data/community/weather_providers.dart';
import '../../../data/providers.dart';
import '../../../data/session_providers.dart';
import '../../../domain/community_models.dart';
import '../../../domain/jump.dart';
import '../../../domain/sport.dart';
import '../../../domain/track_point.dart';
import '../../../domain/units.dart';
import '../../../l10n/app_localizations.dart';
import '../../../metrics/foil_metrics.dart';
import '../../../platform/host_platform.dart';
import '../../../platform/watch_status.dart';
import '../../foundation/format.dart';
import '../../foundation/l10n_ext.dart';
import '../../foundation/tokens.dart';
import '../../foundation/track_geometry.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/forecast_bars.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_card.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/metric_tile.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/spot_picker_sheet.dart';
import '../../foundation/widgets/wind_rose.dart';
import '../../shell/router.dart';

/// Sotto questa soglia il saluto non afferma "Wind's up": 12 kt è il
/// minimo di pianata per un'ala/kite medio (N182). Senza forecast (nessun
/// home spot, offline) il saluto resta neutro.
const int kWindsUpMinKt = 12;

final class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    final DateTime now = ref.watch(appClockProvider);

    // REAL — home-spot hero (T11). `null` homeSpotId (unset, or a legacy
    // non-uuid mock pref) short-circuits both watches to a constant
    // `AsyncData(null)` rather than creating a family provider instance
    // keyed on garbage input.
    final String? homeSpotId = ref.watch(homeSpotIdProvider);
    final AsyncValue<SpotInfo?> homeSpotAsync = homeSpotId == null
        ? const AsyncValue.data(null)
        : ref.watch(spotInfoRealProvider(homeSpotId));
    final AsyncValue<WeatherSnapshot?> weatherAsync = homeSpotId == null
        ? const AsyncValue.data(null)
        : ref.watch(weatherProvider(homeSpotId));
    final SpotInfo? homeSpot = homeSpotAsync.valueOrNull;
    final WeatherSnapshot? weather = weatherAsync.valueOrNull;
    final bool weatherLoading = weatherAsync.isLoading;

    final String riderName = riderDisplayName(
      ref.watch(preferencesProvider).displayName,
    );

    // REAL — last session + 30-day rollups.
    final AsyncValue<List<SessionListItem>> sessionsAsync = ref.watch(
      sessionsStreamProvider,
    );
    final List<SessionListItem> sessions = sessionsAsync.valueOrNull ?? const [];
    final ThirtyDayStats thirtyDay = ref.watch(thirtyDayStatsProvider);

    final SessionListItem? lastSession = sessions.isEmpty
        ? null
        : sessions.first; // already sorted desc by startedAt (DAO-side).
    final AsyncValue<List<TrackPoint>> lastSessionTrackAsync = lastSession == null
        ? const AsyncValue.data(<TrackPoint>[])
        : ref.watch(lastSessionTrackProvider(lastSession.id));
    final List<TrackPoint> lastSessionTrack =
        lastSessionTrackAsync.valueOrNull ?? const [];

    // Same epsilon-equality PB check `isAllTimePbProvider` performs
    // (data/session_providers.dart) — watching the provider directly here
    // instead of re-deriving it inline from `lastMaxHeight`/
    // `profile.bestHeightM`.
    final bool isPB =
        lastSession != null && ref.watch(isAllTimePbProvider(lastSession.id));

    // C1 — stato reale del Watch: senza di esso l'empty state qui sotto non
    // saprebbe distinguere "nessuna sessione ancora" da "non hai un Apple
    // Watch" o "la watch app non è installata".
    final WatchPairing pairing = ref.watch(watchStatusProvider).when<WatchPairing>(
      data: (WatchStatus? s) => s?.pairing ?? WatchPairing.unknown,
      loading: () => WatchPairing.unknown,
      error: (_, _) => WatchPairing.unknown,
    );

    // N209 — su una piattaforma senza produttore di sessioni nessun ramo
    // del Watch è pertinente: non c'è niente da abbinare e nessuna "prima
    // uscita" da promettere.
    final bool hasSessionSource =
        ref.watch(hostPlatformProvider).hasSessionSource;

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: RefreshIndicator(
          color: colors.signal,
          onRefresh: () async {
            if (homeSpotId == null) return;
            ref.read(spotRepositoryProvider)?.invalidateSpot(homeSpotId);
            ref.invalidate(spotInfoRealProvider(homeSpotId));
            ref.invalidate(weatherProvider(homeSpotId));
          },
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
                _Header(
                  colors: colors,
                  riderName: riderName,
                  now: now,
                  windKt: weather?.now.speedKt,
                  onProfileTap: () => context.go(KiteRoutes.profile),
                ),
                // No home spot set: the whole spot band collapses. Showing it
                // would mean a full first screen of '—' for a name, a wind
                // numeral and a caption that no data will ever fill, plus a
                // dashed '+' tile with no picker behind it. Honesty by
                // omission, not by placeholder — with a home spot set the
                // hero keeps its own '—' fallback for a missing forecast.
                if (homeSpotId != null) ...[
                  const SizedBox(height: KiteSpacing.s5),
                  _HomeSpotHero(
                    colors: colors,
                    homeSpot: homeSpot,
                    weather: weather,
                    loading: weatherLoading,
                    // push, not go — keeps Home on the stack so back from
                    // Spot returns here.
                    onFullForecastTap: () => context.push(KiteRoutes.spot(homeSpotId)),
                  ),
                  // Onestà: la hero mostra "—" sia quando il forecast non
                  // esiste sia quando la richiesta è fallita. Solo qui si dice
                  // che c'è stato un errore, con l'azione per rimediare
                  // (A10). E1.9: lo stesso vale per lo spot stesso, non solo
                  // per il meteo (A9) — un errore di rete su
                  // `spotInfoRealProvider` non deve restare silenzioso.
                  if (homeSpotAsync.hasError || weatherAsync.hasError) ...[
                    const SizedBox(height: KiteSpacing.s2),
                    Text(
                      l10n.homeSpotErrorNote,
                      style: KiteText.note(color: colors.textTertiary),
                    ),
                  ],
                  // N312: il tile tratteggiato "+" sotto la hero non aveva né
                  // handler né rotta (nessun flusso multi-spot esiste): via.
                  // La scelta dello spot vive nella CTA "Set your home spot"
                  // (E4.2) e in Profilo → Home spot.
                ] else ...[
                  // Nessun placeholder al posto della fascia (vedi sopra), ma
                  // una via per impostarlo davvero: finora lo spot di casa si
                  // sceglieva solo in onboarding (A17).
                  const SizedBox(height: KiteSpacing.s5),
                  KiteOutlineButton(
                    key: const ValueKey('home-set-spot-cta'),
                    colors: colors,
                    label: l10n.homeSetSpotCta,
                    onPressed: () async {
                      final SpotInfo? spot = await showSpotPickerSheet(context, ref);
                      if (spot == null) return;
                      await ref.read(preferencesProvider).setHomeSpot(spot.id);
                      ref.invalidate(preferencesProvider);
                    },
                  ),
                ],
                const SizedBox(height: KiteSpacing.s6),
                _SectionHeader(
                  colors: colors,
                  title: l10n.homeLastSessionCaption,
                  // `null` until the stream's first emission lands — avoids a
                  // one-frame "ALL 0 ›" flash on a fresh app start, before the
                  // real count (possibly non-zero) is known.
                  actionLabel: sessionsAsync.when<String?>(
                    data: (list) => l10n.homeAllSessionsLink(list.length),
                    loading: () => null,
                    error: (_, _) => null,
                  ),
                  onTap: () => context.go(KiteRoutes.history),
                ),
                const SizedBox(height: KiteSpacing.s3),
                sessionsAsync.when(
                  // Nessun placeholder "No sessions yet" finché il DB non ha
                  // risposto: sarebbe indistinguibile da "sessione persa"
                  // (A100).
                  loading: () => const SizedBox.shrink(),
                  error: (Object error, StackTrace stack) => _NoteCard(
                    colors: colors,
                    text: l10n.errorSessionsUnavailable,
                  ),
                  data: (List<SessionListItem> list) => list.isEmpty
                      ? _NoteCard(
                          colors: colors,
                          text: _emptySessionsNote(
                            l10n,
                            pairing,
                            hasSessionSource: hasSessionSource,
                          ),
                        )
                      : _LastSessionCard(
                          colors: colors,
                          session: list.first,
                          track: lastSessionTrack,
                          isPB: isPB,
                          now: now,
                        ),
                ),
                const SizedBox(height: KiteSpacing.s6),
                _SectionHeader(
                  colors: colors,
                  title: l10n.homeThirtyDaysCaption,
                  actionLabel: l10n.homeTrendsLink,
                  onTap: () => context.go(KiteRoutes.history),
                ),
                const SizedBox(height: KiteSpacing.s3),
                _ThirtyDayTiles(colors: colors, stats: thirtyDay),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Header ──────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  const _Header({
    required this.colors,
    required this.riderName,
    required this.now,
    required this.windKt,
    required this.onProfileTap,
  });

  final KiteColors colors;
  final String riderName;
  final DateTime now;

  /// Vento del forecast dello spot di casa, `null` quando non c'è forecast
  /// (nessuno spot impostato, offline, richiesta fallita).
  final int? windKt;

  /// N294: l'avatar era solo un'etichetta semantica senza `onTap` — ora
  /// porta al Profilo (`go`, non `push`: è un'altra tab, non uno stack).
  final VoidCallback onProfileTap;

  /// "Wind's up" solo quando c'è un forecast reale sopra [kWindsUpMinKt];
  /// altrimenti un saluto che non afferma nulla sul vento (N182).
  String _greeting(AppLocalizations l10n) {
    final int? kt = windKt;
    return kt != null && kt >= kWindsUpMinKt
        ? l10n.homeGreeting(riderName)
        : l10n.homeGreetingCalm(riderName);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String initial = riderName.isEmpty ? '?' : riderName[0].toUpperCase();
    final String dateLabel = KiteFormat.dateHeader(Localizations.localeOf(context), now);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                dateLabel,
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w400,
                  fontSize: 11,
                  color: colors.textTertiary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _greeting(l10n),
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w700,
                  fontSize: 24,
                  letterSpacing: -0.03 * 24,
                  color: colors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        Semantics(
          button: true,
          label: l10n.a11yProfile,
          excludeSemantics: true,
          // `excludeSemantics` merges the GestureDetector's own tap
          // semantics away (N294 regression check: without this, the node
          // reports `button: true` to VoiceOver but advertises no tap
          // action) — declared again here so the merged node exposes it.
          onTap: onProfileTap,
          child: GestureDetector(
            key: const ValueKey('home-profile-avatar'),
            behavior: HitTestBehavior.opaque,
            onTap: onProfileTap,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.bgRaised,
                    border: Border.all(color: colors.hairline),
                  ),
                  child: Text(
                    initial,
                    style: TextStyle(
                      fontFamily: 'Archivo',
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: colors.textPrimary,
                    ),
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

// ── Home spot hero (REAL as of T11 — live wind + forecast) ─────────────────

/// `homeSpot`/`weather` both `null` when: no real home spot is configured
/// (unset, or a legacy non-uuid mock pref), the app is offline, or the
/// weather fetch failed — every one of those renders the same honest
/// placeholder (T11 contract: "senza homeSpot o senza dato → '—' e caption
/// 'Meteo non disponibile'"), never a fabricated number. When both resolve,
/// the eyebrow reads plain "HOME SPOT" (the mock's "· DEMO" qualifier and
/// its ANTEPRIMA-family inline note both drop — this hero graduated out of
/// ui-spec §3 2.1's MOCK classification).
class _HomeSpotHero extends StatelessWidget {
  const _HomeSpotHero({
    required this.colors,
    required this.homeSpot,
    required this.weather,
    required this.loading,
    required this.onFullForecastTap,
  });

  final KiteColors colors;
  final SpotInfo? homeSpot;
  final WeatherSnapshot? weather;

  /// Fetch meteo in corso: caption "Caricamento…" e nessuna rosa dei venti
  /// (una freccia a Nord senza dato è un numero inventato in forma grafica).
  final bool loading;
  final VoidCallback onFullForecastTap;

  /// 16-point compass → degrees, 0 = N clockwise — [WindNow.dirLabel] only
  /// carries the sigla (`SSE`) on Home, not degrees, so [WindRose] needs
  /// this local lookup.
  static const Map<String, double> _compass = {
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

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final WindNow? wind = weather?.now;
    // Non-null solo se il server ha servito la propria cache: la caption lo
    // dichiara invece di spacciare il dato per fresco (A79).
    final int? staleMinutes = weather?.staleMinutes;
    final List<HourlyForecast> forecast = weather?.hourly ?? const [];

    final List<int> bestIdx = [
      for (int i = 0; i < forecast.length; i++)
        if (forecast[i].isBestWindow) i,
    ];
    final int maxKt = forecast.map((h) => h.windKt).fold(0, (a, b) => a > b ? a : b);
    final List<double> normalized = [
      for (final h in forecast) maxKt == 0 ? 0.0 : h.windKt / maxKt,
    ];
    final String windowLabel = bestIdx.isEmpty
        ? l10n.homeNoWindowTodayCaption
        : l10n.homeBestWindowCaption(
            forecast[bestIdx.first].hourLabel,
            forecast[bestIdx.last].hourLabel,
          );

    return KiteCard(
      colors: colors,
      accentColor: colors.signal.withValues(alpha: 0.4),
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MonoLabel(
                        l10n.homeSpotCaption,
                        color: colors.signal,
                        uppercase: false,
                      ),
                      const SizedBox(height: 11),
                      Text(
                        homeSpot?.name ?? '—',
                        style: TextStyle(
                          fontFamily: 'Archivo',
                          fontWeight: FontWeight.w600,
                          fontSize: 17,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      // N275: a Dynamic Type alto il numerale a 44px e la
                      // caption ("Meteo non disponibile" è la stringa più
                      // lunga) sfondavano la card. Il numerale rimpicciolisce
                      // con `FittedBox`, la caption va a capo su 2 righe.
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.bottomLeft,
                              child: Text(
                                wind == null ? '—' : '${wind.speedKt}',
                                style: TextStyle(
                                  fontFamily: 'IBMPlexMono',
                                  fontWeight: FontWeight.w600,
                                  fontSize: 44,
                                  height: 0.86,
                                  letterSpacing: -0.04 * 44,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                          if (wind != null) ...[
                            const SizedBox(width: 5),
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
                          const SizedBox(width: 8),
                          Flexible(
                            flex: 2,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Text(
                                wind != null
                                    ? [
                                        l10n.homeGustCaption(
                                          wind.gustKt,
                                          wind.dirLabel,
                                        ),
                                        if (staleMinutes != null)
                                          l10n.staleWeatherCaption(staleMinutes),
                                      ].join(' · ')
                                    : (loading
                                          ? l10n.homeWeatherLoading
                                          : l10n.homeWeatherUnavailable),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'IBMPlexMono',
                                  fontWeight: FontWeight.w400,
                                  fontSize: 11,
                                  color: colors.textTertiary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (wind != null) ...[
                        const SizedBox(height: 8),
                        MonoLabel(
                          l10n.homeForecastSourceCaption,
                          color: colors.textTertiary,
                          uppercase: false,
                        ),
                      ],
                    ],
                  ),
                ),
                if (wind != null)
                  WindRose(
                    colors: colors,
                    directionDegrees: _compass[wind.dirLabel] ?? 0,
                    size: 56,
                    // N272 — la rosa è disegnata solo con un dato vento
                    // reale, quindi qui il riassunto esiste sempre.
                    semanticsLabel: l10n.windRoseSummary(
                      dirLabel: wind.dirLabel,
                      dirDeg: wind.dirDeg,
                    ),
                  )
                else
                  const SizedBox(width: 56, height: 56),
              ],
            ),
          ),
          if (forecast.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ForecastBars(
                    colors: colors,
                    values: normalized,
                    bestWindow: bestIdx.toSet(),
                    height: 40,
                    semanticsLabel: l10n.hourlyWindSummary(forecast),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Flexible so a longer localized label (e.g. IT
                      // strings run ~35% longer) shrinks/ellipsizes instead
                      // of overflowing the row alongside the fixed-width
                      // "FULL FORECAST ›" link.
                      Flexible(
                        child: Text(
                          windowLabel,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'IBMPlexMono',
                            fontWeight: FontWeight.w500,
                            fontSize: 9.5,
                            letterSpacing: 0.1 * 9.5,
                            color: colors.signal,
                          ),
                        ),
                      ),
                      _TapLink(
                        text: l10n.homeFullForecastLink,
                        color: colors.textTertiary,
                        onTap: onFullForecastTap,
                      ),
                    ],
                  ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Align(
                alignment: Alignment.centerRight,
                child: _TapLink(
                  text: l10n.homeFullForecastLink,
                  color: colors.textTertiary,
                  onTap: onFullForecastTap,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Section header ("LAST SESSION" / "30 DAYS" + trailing link) ───────────

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.colors,
    required this.title,
    required this.actionLabel,
    required this.onTap,
  });

  final KiteColors colors;
  final String title;

  /// `null` hides the trailing link entirely — used while its count is
  /// still unknown (see the "Last session" call site's comment) rather than
  /// showing a momentarily-wrong value.
  final String? actionLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // N275: a Dynamic Type alto titolo + link non stanno su una riga da
    // 335pt — il titolo cede lo spazio e va a capo, il link resta intero
    // (è un tap target).
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: MonoLabel(
            title,
            uppercase: false,
            color: colors.textTertiary,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            // N287 — titolo di sezione: entra nel rotore "Intestazioni".
            isHeader: true,
          ),
        ),
        if (actionLabel != null)
          _TapLink(text: actionLabel!, color: colors.textTertiary, onTap: onTap),
      ],
    );
  }
}

/// A small mono text link (`ALL 214 ›`, `TRENDS ›`, `FULL FORECAST ›`) —
/// ui-spec §1.5's global 48×48 minimum tap target applies to these too, even
/// though the mockup draws them as plain 9.5px text, so this pads the hit
/// area out to 48×48 around the (right-aligned) visible glyph.
class _TapLink extends StatelessWidget {
  const _TapLink({
    required this.text,
    required this.color,
    required this.onTap,
  });

  final String text;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: text,
      onTap: onTap,
      // N281 — senza escludere il figlio la label del nodo e il testo
      // disegnato si leggono in fila; escludendolo l'azione del figlio
      // sparirebbe, quindi va ridichiarata qui.
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              text,
              style: TextStyle(
                fontFamily: 'IBMPlexMono',
                fontWeight: FontWeight.w400,
                fontSize: 9.5,
                color: color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Last session (REAL) ─────────────────────────────────────────────────

/// C1: senza sessioni, il motivo conta più del fatto. Quattro rami reali
/// — nessun Watch, device che non può abbinarne uno, watch app da
/// installare, tutto pronto — e un quinto (`unknown`) che non diagnostica
/// nulla perché non sa nulla.
String _emptySessionsNote(
  AppLocalizations l10n,
  WatchPairing pairing, {
  required bool hasSessionSource,
}) {
  // N209 — dove non esiste un produttore di sessioni (Android) promettere
  // "la tua prima uscita atterrerà qui" è una bugia: quell'uscita non
  // arriverà mai finché il founder non sceglie una sorgente
  // (`docs/notes/2026-09-05-android-fase-successiva.md`). Precede ogni ramo
  // del Watch, che lì non ha senso.
  if (!hasSessionSource) return l10n.homeEmptyNoSessionSource;
  switch (pairing) {
    case WatchPairing.notPaired:
      return l10n.homeEmptyWatchNotPaired;
    // Il target Runner è "1,2": l'app gira anche su iPad, dove
    // `WCSession.isSupported()` è false e nessun Watch è abbinabile.
    // Dire "pair one" lì sarebbe un'istruzione inattuabile.
    case WatchPairing.unsupported:
      return l10n.homeEmptyWatchUnsupported;
    case WatchPairing.appNotInstalled:
      return l10n.homeEmptyWatchAppNotInstalled;
    case WatchPairing.ready:
      return l10n.homeEmptyWatchReady;
    case WatchPairing.unknown:
      return l10n.sessionsEmptyNone;
  }
}

/// Card della sezione "Last session" quando non c'è una sessione da
/// mostrare: empty state (testo secondo [_emptySessionsNote]) o errore di
/// lettura. Il testo arriva dal chiamante, la card non decide nulla.
class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.colors, required this.text});

  final KiteColors colors;
  final String text;

  @override
  Widget build(BuildContext context) {
    return KiteCard(
      colors: colors,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 22),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: KiteText.note(color: colors.textTertiary),
          ),
        ),
      ),
    );
  }
}

class _LastSessionCard extends ConsumerWidget {
  const _LastSessionCard({
    required this.colors,
    required this.session,
    required this.track,
    required this.isPB,
    required this.now,
  });

  final KiteColors colors;
  final SessionListItem session;

  /// Decoded and downsampled by `lastSessionTrackProvider(session.id)` —
  /// empty while that `FutureProvider` is still loading (decodifica in
  /// `Isolate.run`) o se fallisce; the map plate just renders its grid with
  /// no track/dots then.
  final List<TrackPoint> track;
  final bool isPB;
  final DateTime now;

  static String _foilTimeLabel(int seconds) {
    final int m = seconds ~/ 60;
    final int s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final UnitFormat units = ref.watch(unitsProvider);
    final List<Jump> jumps = session.metrics.jumps;
    final bool hasJumps = jumps.isNotEmpty;
    final double? heroHeight = hasJumps
        ? jumps.map((j) => j.heightM).reduce((a, b) => a > b ? a : b)
        : null;
    final String heightStr = heroHeight == null ? '—' : units.height(heroHeight);
    final String unitCaption = !hasJumps
        ? l10n.sessionNoJumpsCaption
        : (isPB ? l10n.sessionPbCaption(units.heightUnit) : units.heightUnit);
    final String spotLabel = (session.spotName ?? '—').toUpperCase();
    final String metaCaption = l10n.sessionMetaCaption(
      spotLabel,
      l10n.duration(session.durationS),
      l10n.sessionJumps(jumps.length),
    );
    final FoilMetrics? foil = session.metrics.foil;
    // Foil time esiste solo per il wing (metrics_engine.dart:21-23): per il
    // kite la mini-stat mostra il miglior airtime, mai "0:00 FOIL" (A66).
    final String primaryValue;
    final String primaryLabel;
    if (foil != null) {
      primaryValue = _foilTimeLabel(foil.foilTimeS);
      primaryLabel = l10n.metricFoilCaption;
    } else {
      final int? bestAirtimeMs = hasJumps
          ? jumps.map((j) => j.airtimeMs).reduce((a, b) => a > b ? a : b)
          : null;
      primaryValue = bestAirtimeMs == null
          ? '—'
          : (bestAirtimeMs / 1000).toStringAsFixed(2);
      primaryLabel = l10n.metricAirtimeSecondsCaption;
    }
    final String topSpeedStr = units.speedMs(session.metrics.speed.maxSpeedMs);

    return Semantics(
      button: true,
      label: l10n.a11yLastSession(spotLabel),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // push, not go — keeps Home on the stack so back from Session
        // Detail returns here.
        onTap: () => context.push(KiteRoutes.sessionDetail(session.id)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(KiteRadii.r3),
          child: KiteCard(
            colors: colors,
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 88,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        // N254: come il plate di Session detail — senza
                        // questo confine il painter riesegue `paint()` a
                        // ogni frame di scroll della Home.
                        child: RepaintBoundary(
                          key: const ValueKey('homeTrackPlate'),
                          child: CustomPaint(
                            isComplex: true,
                            willChange: false,
                            painter: _SessionMapPainter(
                              // Plate da 88px: 200 punti sono già più dei
                              // pixel di larghezza disponibili.
                              track: subsampleTrack(track, maxPoints: 200),
                              // I marker restano ancorati al takeoff reale:
                              // cercati sulla traccia intera, non sui 200
                              // punti disegnati (fix round 1).
                              jumpPoints: jumpTakeoffPoints(track, jumps),
                              trackColor: colors.measure,
                              jumpColor: colors.signal,
                              gridColor: colors.hairlineSubtle,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 10,
                        top: 10,
                        child: _SportBadge(
                          colors: colors,
                          sport: session.sport,
                          dayLabel: AppLocalizations.of(
                            context,
                          ).relativeDay(session.startedAt, now),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  heightStr,
                                  style: TextStyle(
                                    fontFamily: 'IBMPlexMono',
                                    fontWeight: FontWeight.w600,
                                    fontSize: 34,
                                    height: 0.9,
                                    letterSpacing: -0.04 * 34,
                                    color: hasJumps && isPB
                                        ? colors.signal
                                        : colors.textPrimary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(
                                    unitCaption,
                                    style: TextStyle(
                                      fontFamily: 'IBMPlexMono',
                                      fontWeight: FontWeight.w500,
                                      fontSize: 9,
                                      letterSpacing: 0.12 * 9,
                                      color: colors.textMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 9),
                            Text(
                              metaCaption,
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
                      Row(
                        children: [
                          _MiniStat(
                            colors: colors,
                            value: primaryValue,
                            label: primaryLabel,
                          ),
                          const SizedBox(width: 14),
                          _MiniStat(
                            colors: colors,
                            value: topSpeedStr,
                            label: units.speedUnit,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.colors,
    required this.value,
    required this.label,
  });

  final KiteColors colors;
  final String value;
  final String label;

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
            fontSize: 17,
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(height: 5),
        MonoLabel(label, color: colors.textTertiary, uppercase: false),
      ],
    );
  }
}

class _SportBadge extends StatelessWidget {
  const _SportBadge({
    required this.colors,
    required this.sport,
    required this.dayLabel,
  });

  final KiteColors colors;
  final Sport sport;
  final String dayLabel;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: colors.bgInk.withValues(alpha: 0.82),
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r1),
      ),
      child: Text(
        '${sport.label(l10n)} · $dayLabel',
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontWeight: FontWeight.w500,
          fontSize: 9,
          letterSpacing: 0.1 * 9,
          color: colors.measure,
        ),
      ),
    );
  }
}

/// Session-track sparkline — ui-spec §3 2.1's "map sparkline w/ jump dots"
/// task rule, su `lastSessionTrackProvider` (traccia sottocampionata a 240
/// punti dal `trackJson` della riga, vedi `session_providers.dart`).
/// Deliberately simplified
/// (ui-spec §2 "Map overlays" calls for a full compass/scale/pill overlay
/// set on the dedicated Session Detail map — S3's job): here it's just the
/// route polyline + amber jump-takeoff dots, normalized to the card's own
/// bounding box rather than true geographic projection (a 60–90px card
/// plate has no room for a scale-accurate map anyway).
class _SessionMapPainter extends CustomPainter {
  const _SessionMapPainter({
    required this.track,
    required this.jumpPoints,
    required this.trackColor,
    required this.jumpColor,
    required this.gridColor,
  });

  /// Sottocampionata: serve solo alla polilinea.
  final List<TrackPoint> track;

  /// Punti di stacco già risolti sulla traccia **intera**
  /// (`jumpTakeoffPoints`): il marker sta dove il salto è avvenuto, non sul
  /// punto disegnato più vicino.
  final List<TrackPoint> jumpPoints;
  final Color trackColor;
  final Color jumpColor;

  // Parity with Session Detail's `_GridPainter` (`colors.hairlineSubtle`,
  // theme-aware) instead of a fixed white alpha invisible in light theme.
  final Color gridColor;

  static const double _gridCell = 22;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += _gridCell) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y < size.height; y += _gridCell) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (track.length < 2) return;

    double minLat = track.first.lat, maxLat = track.first.lat;
    double minLon = track.first.lon, maxLon = track.first.lon;
    // I punti di stacco entrano nel bounding box: vengono dalla traccia
    // intera e potrebbero cadere appena fuori da quella disegnata.
    for (final TrackPoint p in track.followedBy(jumpPoints)) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }
    final double latSpan = (maxLat - minLat).abs() < 1e-9 ? 1 : maxLat - minLat;
    final double lonSpan = (maxLon - minLon).abs() < 1e-9 ? 1 : maxLon - minLon;
    const double pad = 10;

    Offset project(TrackPoint p) {
      final double nx = (p.lon - minLon) / lonSpan;
      final double ny = (p.lat - minLat) / latSpan;
      return Offset(
        pad + nx * (size.width - 2 * pad),
        // North (higher lat) is up.
        pad + (1 - ny) * (size.height - 2 * pad),
      );
    }

    final Path path = Path();
    for (var i = 0; i < track.length; i++) {
      final Offset o = project(track[i]);
      if (i == 0) {
        path.moveTo(o.dx, o.dy);
      } else {
        path.lineTo(o.dx, o.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    final Paint jumpPaint = Paint()..color = jumpColor;
    for (final TrackPoint p in jumpPoints) {
      canvas.drawCircle(project(p), 3.4, jumpPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _SessionMapPainter oldDelegate) =>
      !identical(track, oldDelegate.track) ||
      !identical(jumpPoints, oldDelegate.jumpPoints) ||
      trackColor != oldDelegate.trackColor ||
      jumpColor != oldDelegate.jumpColor ||
      gridColor != oldDelegate.gridColor;
}

// ── 30 days (REAL) ───────────────────────────────────────────────────────

class _ThirtyDayTiles extends StatelessWidget {
  const _ThirtyDayTiles({required this.colors, required this.stats});

  final KiteColors colors;
  final ThirtyDayStats stats;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final int? deltaPct = stats.foilTimeDeltaPct;
    final String deltaValue = deltaPct == null
        ? '—'
        : '${deltaPct > 0 ? '+' : ''}$deltaPct%';
    final Color deltaColor = deltaPct == null
        ? colors.textTertiary
        : (deltaPct >= 0 ? colors.ok : colors.alert);

    return Row(
      children: [
        Expanded(
          child: MetricTile.plain(
            colors: colors,
            value: '${stats.sessionCount}',
            label: l10n.metricSessionsCaption,
          ),
        ),
        const SizedBox(width: KiteSpacing.s2),
        Expanded(
          child: MetricTile.plain(
            colors: colors,
            value: formatHours(stats.hoursOnWater),
            label: l10n.metricOnWaterCaption,
          ),
        ),
        const SizedBox(width: KiteSpacing.s2),
        Expanded(
          child: _ColoredStatTile(
            colors: colors,
            value: deltaValue,
            valueColor: deltaColor,
            label: l10n.metricFoilTime,
          ),
        ),
      ],
    );
  }
}

/// Same shell as `MetricTile.plain` (hairline border, `r-2`, 12px padding,
/// min-height 64, value → label) but with a colourable value — needed only
/// here for the foil-time delta's ok/alert tint (up green, down red, per
/// the same convention `DeltaChip` uses elsewhere); `MetricTile.plain`
/// hardcodes `text.primary` for its value colour and has no override.
class _ColoredStatTile extends StatelessWidget {
  const _ColoredStatTile({
    required this.colors,
    required this.value,
    required this.valueColor,
    required this.label,
  });

  final KiteColors colors;
  final String value;
  final Color valueColor;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: KiteText.metricMd(color: valueColor)),
          const SizedBox(height: 5),
          MonoLabel(label, color: colors.textTertiary, uppercase: false),
        ],
      ),
    );
  }
}
