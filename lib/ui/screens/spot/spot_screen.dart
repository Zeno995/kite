/// S8 Spot page (ui-spec §3 7.1). Real data as of T11 — [SpotInfo] via
/// `data/community/spot_repository.dart`'s `spotInfoRealProvider`, wind/
/// forecast via `data/community/weather_providers.dart`'s `weatherProvider`
/// (the already-deployed `weather` Edge Function). Class name + constructor
/// signature below are frozen (referenced by `router.dart`, route
/// `/spot/:id`).
///
/// No `PreviewBanner` any more (T11: "ANTEPRIMA via da leaderboard e
/// spot"). Spot groups are real as of T12 (`spotGroupProvider`,
/// `data/community/spot_repository.dart`'s `SpotGroupRepository`) — the
/// group card's name is always the spot's own name (contract: "nome = nome
/// spot").
///
/// La card gruppo mostra il nome dello spot, il numero di membri e
/// JOIN/LEAVE: è tutto ciò che il backend sa fare oggi. Avatar dei membri,
/// contatore "on water" e feed di gruppo sono un rinvio deciso, non un
/// pezzo mancante — le ragioni stanno in
/// `docs/notes/2026-09-05-gruppi-spot-scope.md`.
///
/// "OGGI A QUESTO SPOT" è reale da E10.6 (`spotTodaySessionsProvider`, RPC
/// `spot_sessions_today`): sessioni pubbliche di oggi a questo spot, gratis
/// come tutto il resto della community. La sezione "Intelligence" (fascia
/// oraria e mese in cui si va in acqua qui, record dello spot) viene da
/// `spot_stats` e richiede l'entitlement premium **a DB** (gate in
/// `20260912090000_spot_stats_premium_gate.sql`): senza abbonamento la RPC
/// non restituisce righe, e il client non la chiama nemmeno. Sotto i 5 rider
/// pubblici il server non risponde con numeri per privacy: la card lo dice
/// invece di mostrare zeri. ★ SAVED non ha ancora backend e resta nascosto.
///
/// The "BEST TIME TO GO" A+-grade callout is mock-only for the same reason
/// (no grading model exists server-side) —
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

import '../../../core/kite_log.dart';
import '../../../data/alerts/wind_alert_repository.dart';
import '../../../data/community/spot_repository.dart';
import '../../../data/community/spot_stats_repository.dart';
import '../../../data/community/weather_providers.dart';
import '../../../data/iap/iap_providers.dart';
import '../../../domain/community_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/format.dart';
import '../../foundation/l10n_ext.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/back_chevron.dart';
import '../../foundation/widgets/forecast_bars.dart';
import '../../foundation/widgets/kite_card.dart';
import '../../foundation/widgets/kite_chips.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/kite_semantics.dart';
import '../../foundation/widgets/login_sheet.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/wind_rose.dart';
import '../../shell/router.dart';
import 'wind_alert_sheet.dart';

/// Verbatim ODbL attribution (T11 contract) — replaces the mock's
/// "ICON-EU + local station" forecast-provenance footnote, which described a
/// forecast source this screen no longer uses. Resta invariata in ogni
/// lingua: è il testo che la licenza richiede.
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

  /// Fix round 1, Important 1 — [action] era un `_retryScaffold` a parte,
  /// copia verbatim di questo Scaffold con in mezzo solo il TextButton
  /// RIPROVA: la rubrica non assolve la duplicazione anche quando il
  /// pseudocodice del brief la detta alla lettera. Un widget/lista di azioni
  /// opzionale tra il messaggio e il back chevron copre entrambi i casi
  /// (nessuna azione = stato attuale "non trovato"/"offline"; un
  /// `TextButton` RIPROVA = stato di errore recuperabile, audit 9).
  Scaffold _statusScaffold(KiteColors colors, String message, {Widget? action}) {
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
                if (action != null) ...[
                  const SizedBox(height: KiteSpacing.s4),
                  action,
                ],
                const SizedBox(height: KiteSpacing.s4),
                BackChevron(colors: colors, onTap: () => _goBack(context)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Azione RIPROVA passata a [_statusScaffold] dal ramo `error:`: senza di
  /// essa un errore transitorio restava a schermo finché l'utente non
  /// killava l'app (audit 9).
  Widget _retryAction(KiteColors colors) {
    return TextButton(
      onPressed: () {
        ref.read(spotRepositoryProvider)?.invalidateSpot(widget.spotId);
        ref.invalidate(spotInfoRealProvider(widget.spotId));
        ref.invalidate(weatherProvider(widget.spotId));
      },
      style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: colors.textPrimary),
      child: Text(AppLocalizations.of(context).commonRetryCaption),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;

    // `spotRepositoryProvider` (not `supabaseClientProvider` directly) —
    // same reasoning `feed_providers.dart`/`post_detail_screen.dart`
    // document: widget tests force the "online" state via a single
    // repository override, no real `SupabaseClient` needed.
    final bool offline = ref.watch(spotRepositoryProvider) == null;
    if (offline) return _statusScaffold(colors, l10n.spotOffline);

    final AsyncValue<SpotInfo?> spotAsync = ref.watch(spotInfoRealProvider(widget.spotId));

    return spotAsync.when(
      loading: () => Scaffold(
        backgroundColor: colors.bgInk,
        body: SafeArea(child: Center(child: CircularProgressIndicator(color: colors.signal))),
      ),
      error: (Object error, StackTrace stack) =>
          _statusScaffold(colors, l10n.spotLoadError, action: _retryAction(colors)),
      data: (SpotInfo? spot) {
        if (spot == null) return _statusScaffold(colors, l10n.spotNotFound);

        final AsyncValue<WeatherSnapshot?> weatherAsync = ref.watch(weatherProvider(widget.spotId));
        final WeatherSnapshot? weather = weatherAsync.valueOrNull;
        final bool weatherFailed = weatherAsync.hasError;
        final bool weatherLoading = weatherAsync.isLoading;
        final List<List<HourlyForecast>> dayForecasts = weather == null
            ? const [<HourlyForecast>[], <HourlyForecast>[], <HourlyForecast>[]]
            : [weather.hourly, weather.hourlyDay1, weather.hourlyDay2];
        final List<HourlyForecast> activeForecast = dayForecasts[_dayIndex];
        final List<String> dayLabels = dayTabLabels(
          AppLocalizations.of(context),
          Localizations.localeOf(context),
          weather?.today ?? DateTime.now(),
        );

        return Scaffold(
          backgroundColor: colors.bgInk,
          body: SafeArea(
            child: RefreshIndicator(
              color: colors.signal,
              onRefresh: () async {
                ref.read(spotRepositoryProvider)?.invalidateSpot(widget.spotId);
                ref.invalidate(spotInfoRealProvider(widget.spotId));
                ref.invalidate(weatherProvider(widget.spotId));
                ref.invalidate(spotGroupProvider(widget.spotId));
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
                    _Header(colors: colors, spot: spot),
                    const SizedBox(height: KiteSpacing.s5),
                    _NowHeroCard(
                      colors: colors,
                      wind: weather?.now,
                      weatherFailed: weatherFailed,
                      loading: weatherLoading,
                      staleMinutes: weather?.staleMinutes,
                    ),
                    const SizedBox(height: KiteSpacing.s3),
                    _ForecastCard(
                      colors: colors,
                      forecast: activeForecast,
                      dayIndex: _dayIndex,
                      dayLabels: dayLabels,
                      weatherFailed: weatherFailed,
                      loading: weatherLoading,
                      onDayChanged: (int i) => setState(() => _dayIndex = i),
                    ),
                    const SizedBox(height: KiteSpacing.s3),
                    Consumer(
                      builder: (BuildContext context, WidgetRef ref, Widget? child) {
                        final WindAlert? alert =
                            ref.watch(windAlertForSpotProvider(widget.spotId)).valueOrNull;
                        return _WindAlertRow(
                          colors: colors,
                          active: alert != null,
                          minKn: alert?.minKn,
                          onTap: () => showWindAlertSheet(
                            context,
                            ref,
                            spotId: widget.spotId,
                            spotName: spot.name,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: KiteSpacing.s4),
                    _GroupRow(colors: colors, spotId: widget.spotId, spotName: spot.name),
                    Consumer(
                      builder: (BuildContext context, WidgetRef ref, Widget? child) {
                        final List<SpotTodaySession> today =
                            ref.watch(spotTodaySessionsProvider(widget.spotId)).valueOrNull ?? const [];
                        if (today.isEmpty) return const SizedBox.shrink();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: KiteSpacing.s6),
                            MonoLabel(l10n.spotTodayCaption, color: colors.textTertiary, isHeader: true),
                            const SizedBox(height: KiteSpacing.s3),
                            for (int i = 0; i < today.length; i++) ...[
                              if (i > 0) const SizedBox(height: 8),
                              _SpotSessionRow(colors: colors, session: today[i]),
                            ],
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: KiteSpacing.s6),
                    _IntelligenceSection(colors: colors, spotId: widget.spotId),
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
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String eyebrow = spot.isHomeSpot
        ? l10n.spotHomeCaption
        : l10n.spotCaption;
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
                  MonoLabel(
                eyebrow,
                color: colors.textTertiary,
                uppercase: false,
              ),
                ],
              ),
              const SizedBox(height: 6),
              KiteScreenTitle(spot.name, color: colors.textPrimary),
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
          AppLocalizations.of(context).spotSavedCaption,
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
  const _NowHeroCard({
    required this.colors,
    required this.wind,
    required this.loading,
    this.weatherFailed = false,
    this.staleMinutes,
  });

  final KiteColors colors;
  final WindNow? wind;

  /// Fetch meteo in corso (N71) — controllato prima di [weatherFailed]:
  /// mentre la richiesta è in volo non c'è ancora né un dato né un errore.
  final bool loading;

  /// La fetch è fallita (non "non c'è meteo per questo spot"): la caption lo
  /// dice e indirizza al pull-to-refresh invece di lasciar credere che lo
  /// spot non abbia previsioni (A10).
  final bool weatherFailed;

  /// Età del dato quando arriva dalla cache del server (A79): dichiararla è
  /// l'unico modo onesto di mostrarlo.
  final int? staleMinutes;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final WindNow? w = wind;
    final int? stale = staleMinutes;
    final String caption = w != null
        ? [
            l10n.spotWindDetailCaption(w.gustKt),
            if (w.dirDeg != null) '${w.dirLabel} ${w.dirDeg}°' else w.dirLabel,
            if (w.tempC != null) '${w.tempC}°C',
            if (w.tideM != null) l10n.spotTideCaption('${w.tideM}'),
            if (stale != null) l10n.staleWeatherCaption(stale),
          ].join(' · ')
        : (loading
              ? l10n.homeWeatherLoading
              : (weatherFailed
                    ? l10n.spotWeatherError
                    : l10n.homeWeatherUnavailable));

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
                MonoLabel(
                  l10n.spotForecastNowCaption,
                  color: colors.signal,
                  uppercase: false,
                ),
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
                const SizedBox(height: 6),
                // Il numero è l'ora corrente del modello Open-Meteo, non una
                // stazione: dirlo dove si legge il numero (N183).
                Text(
                  l10n.spotForecastProvenance,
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
          if (w != null)
            WindRose(
              colors: colors,
              directionDegrees: w.dirDeg?.toDouble() ?? (_kCompass[w.dirLabel] ?? 0),
              size: 58,
              // N272 — la rosa è disegnata solo con un dato vento reale.
              semanticsLabel: l10n.windRoseSummary(
                dirLabel: w.dirLabel,
                dirDeg: w.dirDeg,
              ),
            )
          else
            const SizedBox(width: 58, height: 58),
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
    required this.dayLabels,
    required this.onDayChanged,
    required this.loading,
    this.weatherFailed = false,
  });

  final KiteColors colors;
  final List<HourlyForecast> forecast;
  final int dayIndex;

  /// TODAY/TOMORROW/il vero giorno della settimana di +2 (A24) — da
  /// `dayTabLabels`, mai fisso.
  final List<String> dayLabels;
  final ValueChanged<int> onDayChanged;

  /// Vedi [_NowHeroCard.loading].
  final bool loading;

  /// Vedi [_NowHeroCard.weatherFailed].
  final bool weatherFailed;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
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
    //
    // Unica fonte della finestra: il flag `isBestWindow` che
    // `WeatherRepository._toForecast` ha già calcolato conoscendo l'ora
    // *allo spot* (audit 45). Ricalcolarla qui con `bestWindow(forecast)`
    // ignorava "adesso" e faceva divergere pill e barre.
    final List<int> bestOrdered = bestIdx.toList()..sort();
    final String? bestLabel = bestOrdered.isEmpty
        ? null
        : l10n.homeBestWindowCaption(
            forecast[bestOrdered.first].hourLabel,
            forecast[bestOrdered.last].hourLabel,
          );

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
            l10n.spotDayKtCaption(dayLabels[dayIndex]),
            color: colors.textTertiary,
            uppercase: false,
          ),
          const SizedBox(height: 12),
          KiteSegmentedControl(
            colors: colors,
            labels: dayLabels,
            selectedIndex: dayIndex,
            onChanged: onDayChanged,
          ),
          const SizedBox(height: 16),
          if (forecast.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                loading
                    ? l10n.homeWeatherLoading
                    : (weatherFailed
                          ? l10n.spotWeatherError
                          : l10n.homeWeatherUnavailable),
                style: KiteText.note(color: colors.textTertiary),
              ),
            )
          else
            ForecastBars(
              colors: colors,
              values: normalized,
              bestWindow: bestIdx,
              hourLabels: hourLabels,
              bestWindowLabel: bestLabel,
              height: 76,
              semanticsLabel: l10n.hourlyWindSummary(forecast),
            ),
        ],
      ),
    );
  }
}

// ── Group card (REAL — T12, `spotGroupProvider`) ────────────────────────
//
// Contract: "card gruppo (nome = nome spot): join/leave, N membri; se il
// gruppo non esiste il primo join lo crea". The header label is always
// [spotName] — never `spot_groups.name` itself (that column can be a
// truncated/padded variant of the spot's own name for pathological
// lengths, see the `join_spot_group` RPC's own doc comment
// (`supabase/migrations/20260804160613_spot_groups_rpc.sql`); the card
// title is the spot's honest display name either way). Hidden entirely
// (`SizedBox.shrink`) when [spotGroupRepositoryProvider] is `null`
// (offline/not configured) — same "offline hides the mutation-only
// section" convention every other real provider in this codebase follows.
// When the group *read* fails (A27) the card is replaced by an error line
// with a RETRY button: the member count is unknown, so nothing is invented,
// but the join/leave action stays reachable after a transient failure.

class _GroupRow extends ConsumerStatefulWidget {
  const _GroupRow({required this.colors, required this.spotId, required this.spotName});

  final KiteColors colors;
  final String spotId;
  final String spotName;

  @override
  ConsumerState<_GroupRow> createState() => _GroupRowState();
}

class _GroupRowState extends ConsumerState<_GroupRow> {
  bool _busy = false;

  // Fix round 1, Important 3 — same `login_sheet.dart`-style sobrio-Italian
  // SnackBar every other unguarded mutation this round gained; previously
  // neither `_handleJoin` nor `_handleLeave` caught anything at all, so a
  // network/RLS failure just left the button silently un-updated.
  void _toast(String text) {
    if (!mounted) return;
    final KiteColors colors = context.kiteColors;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(text, style: KiteText.note(color: colors.textPrimary)),
          backgroundColor: colors.bgRaised,
        ),
      );
  }

  Future<void> _handleJoin() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (_busy) return;
    final bool signedIn = await ensureSignedIn(context, ref);
    if (!signedIn || !mounted) return;
    setState(() => _busy = true);
    try {
      await joinSpotGroupAction(ref, widget.spotId);
    } catch (e, st) {
      KiteLog.w('spot_group', 'join gruppo fallito', error: e, stackTrace: st);
      if (mounted) _toast(l10n.spotJoinFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleLeave(String groupId) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await leaveSpotGroupAction(ref, widget.spotId, groupId: groupId);
    } catch (e, st) {
      KiteLog.w('spot_group', 'leave gruppo fallito', error: e, stackTrace: st);
      if (mounted) _toast(l10n.spotLeaveFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Stato di errore della card gruppo: nessun conteggio inventato, ma
  /// nemmeno un buco muto — il RIPROVA rilegge `spotGroupProvider` (la
  /// family è `autoDispose` e il repository non ha cache, quindi
  /// `invalidate` basta a rifare la query).
  Widget _errorCard(KiteColors colors, AppLocalizations l10n) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l10n.spotGroupLoadError,
              style: KiteText.note(color: colors.textTertiary),
            ),
          ),
          const SizedBox(width: 10),
          TextButton(
            onPressed: () => ref.invalidate(spotGroupProvider(widget.spotId)),
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: colors.textPrimary,
            ),
            child: Text(l10n.commonRetryCaption),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(spotGroupRepositoryProvider) == null) return const SizedBox.shrink();
    final KiteColors colors = widget.colors;
    final AsyncValue<SpotGroupInfo?> groupAsync = ref.watch(spotGroupProvider(widget.spotId));
    // A27: se la lettura è fallita non sappiamo quanti membri ci siano — al
    // posto di "0 MEMBRI / JOIN" (numero inventato) va una riga di errore
    // con RIPROVA. Fix round 1: prima la card spariva del tutto e con essa
    // l'unica via per unirsi al gruppo, finché l'utente non usciva e
    // rientrava nella schermata.
    if (groupAsync.hasError) {
      KiteLog.w(
        'spot_group',
        'gruppo dello spot ${widget.spotId} non leggibile',
        error: groupAsync.error,
        stackTrace: groupAsync.stackTrace,
      );
      return _errorCard(colors, AppLocalizations.of(context));
    }
    final SpotGroupInfo? group = groupAsync.valueOrNull;
    // `0 MEMBRI` era la stessa cosa per "gruppo vuoto" e "sto ancora
    // caricando" (audit 9). Finché il conteggio non è noto si mostra `—` e
    // non si offre l'azione; se la lettura è fallita la card non c'è più.
    final bool countKnown = groupAsync.hasValue;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String memberLabel = countKnown
        ? l10n.spotMembers(group?.memberCount ?? 0)
        : l10n.spotMembersUnknown;
    final bool isMember = group?.isMember ?? false;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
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
                Text(
                  widget.spotName,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  memberLabel,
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
          const SizedBox(width: 10),
          _GroupActionButton(
            colors: colors,
            isMember: isMember,
            // Il conteggio non ancora noto blocca l'azione tanto quanto una
            // mutazione già in corso — join/leave su una card che non sa
            // ancora se il gruppo esiste sarebbe una scommessa (audit 9).
            busy: !countKnown || _busy,
            onTap: isMember
                ? (group == null ? null : () => _handleLeave(group.groupId))
                : _handleJoin,
          ),
        ],
      ),
    );
  }
}

class _GroupActionButton extends StatelessWidget {
  const _GroupActionButton({
    required this.colors,
    required this.isMember,
    required this.busy,
    required this.onTap,
  });

  final KiteColors colors;
  final bool isMember;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String label = isMember
        ? l10n.spotLeaveCaption
        : l10n.spotJoinCaption;
    return Semantics(
      button: true,
      label: label,
      onTap: busy ? null : onTap,
      // N281 — senza escludere il figlio la label del nodo e il testo
      // disegnato si leggono in fila; escludendolo l'azione del figlio
      // sparirebbe, quindi va ridichiarata qui.
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: busy ? null : onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            border: Border.all(color: colors.hairlineStrong),
            borderRadius: BorderRadius.circular(KiteRadii.r1),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w600,
              fontSize: 9,
              letterSpacing: 0.1 * 9,
              color: busy ? colors.textTertiary : colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

// ── Mini session row ─────────────────────────────────────────────────────

class _SpotSessionRow extends StatelessWidget {
  const _SpotSessionRow({required this.colors, required this.session});

  final KiteColors colors;
  final SpotTodaySession session;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String metaCaption = l10n.spotSessionMetaCaption(
      session.sport.label(l10n),
      session.foilTimeLabel ?? '—',
    );
    final String valueStr = session.maxJumpM?.toStringAsFixed(2) ?? '—';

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
                  session.riderName,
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

// ── Intelligence dello spot (premium — RPC `spot_stats`) ────────────────

class _IntelligenceSection extends ConsumerWidget {
  const _IntelligenceSection({required this.colors, required this.spotId});

  final KiteColors colors;
  final String spotId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);

    // L'entitlement si legge PRIMA di `spotStatsProvider`: senza premium la
    // RPC non va nemmeno chiamata, altrimenti il payload venduto con
    // l'abbonamento arriverebbe comunque sul device di ogni utente gratis e
    // basterebbe un proxy per leggerlo. Il gate vero resta a DB
    // (`20260912090000_spot_stats_premium_gate.sql`): questo qui evita la
    // chiamata inutile, non è la difesa.
    final bool premium = ref.watch(premiumEntitlementProvider).valueOrNull ?? false;
    if (!premium) {
      return _IntelligenceUpsell(colors: colors, onTap: () => context.push(KiteRoutes.paywall));
    }

    final SpotStats? stats = ref.watch(spotStatsProvider(spotId)).valueOrNull;
    // Offline o RPC fallita: niente sezione (non c'è nulla di onesto da
    // dire e non è un errore che riguardi l'utente).
    if (stats == null) return const SizedBox.shrink();
    if (stats.suppressed) {
      return _IntelligenceCard(
        colors: colors,
        child: Text(
          l10n.spotIntelligenceSuppressed,
          style: KiteText.note(color: colors.textTertiary),
        ),
      );
    }

    final String? window = stats.bestWindowLabel;
    // Il mese arriva dal server come numero: il nome lo scrive il locale
    // dell'app, non una tabella italiana nel repository (N29/A47).
    final int? bestMonth = stats.bestMonth;
    final String? month = bestMonth == null
        ? null
        : KiteFormat.monthName(Localizations.localeOf(context), bestMonth);
    final int? riders = stats.ridersCount;
    final int? sessions = stats.sessionsCount;
    final int? last30 = stats.sessions30d;
    return _IntelligenceCard(
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MonoLabel(l10n.spotIntelligenceWhenCaption, color: colors.textTertiary, isHeader: true),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _IntelligenceValue(
                  colors: colors,
                  value: window ?? '—',
                  label: l10n.spotIntelligenceBestWindowLabel,
                ),
              ),
              const SizedBox(width: KiteSpacing.s2),
              Expanded(
                child: _IntelligenceValue(
                  colors: colors,
                  value: month ?? '—',
                  label: l10n.spotIntelligenceBestMonthLabel,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          MonoLabel(l10n.spotIntelligenceRecordsCaption, color: colors.textTertiary, isHeader: true),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _IntelligenceValue(
                  colors: colors,
                  value: stats.recordJumpM?.toStringAsFixed(2) ?? '—',
                  label: l10n.spotIntelligenceRecordJumpLabel,
                ),
              ),
              const SizedBox(width: KiteSpacing.s2),
              Expanded(
                child: _IntelligenceValue(
                  colors: colors,
                  value: stats.recordSpeedKn?.toStringAsFixed(1) ?? '—',
                  label: l10n.spotIntelligenceRecordSpeedLabel,
                ),
              ),
            ],
          ),
          // Il riepilogo esiste solo se i tre conteggi ci sono davvero: `?? 0`
          // scriverebbe "0 rider" sotto numeri che invece esistono.
          if (riders != null && sessions != null && last30 != null) ...[
            const SizedBox(height: 12),
            Text(
              l10n.spotIntelligenceSummary(riders, sessions, last30),
              style: KiteText.note(color: colors.textTertiary),
            ),
          ],
        ],
      ),
    );
  }
}

class _IntelligenceCard extends StatelessWidget {
  const _IntelligenceCard({required this.colors, required this.child});

  final KiteColors colors;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r3),
      ),
      child: child,
    );
  }
}

class _IntelligenceValue extends StatelessWidget {
  const _IntelligenceValue({required this.colors, required this.value, required this.label});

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
            fontSize: 15,
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(height: 5),
        Text(label, style: KiteText.note(color: colors.textTertiary)),
      ],
    );
  }
}

class _IntelligenceUpsell extends StatelessWidget {
  const _IntelligenceUpsell({required this.colors, required this.onTap});

  final KiteColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Semantics(
      button: true,
      label: l10n.spotIntelligenceUpsellTitle,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            border: Border.all(color: colors.coach.withValues(alpha: 0.4)),
            borderRadius: BorderRadius.circular(KiteRadii.r2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MonoLabel(l10n.spotProLabel, color: colors.coach),
              const SizedBox(height: 10),
              Text(
                l10n.spotIntelligenceUpsellTitle,
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                l10n.spotIntelligenceUpsellBody,
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w400,
                  fontSize: 11.5,
                  height: 1.5,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Riga d'accesso all'alert vento: dice lo stato reale (attivo a N kt o
/// spento), mai un interruttore che non comanda nulla.
class _WindAlertRow extends StatelessWidget {
  const _WindAlertRow({
    required this.colors,
    required this.active,
    required this.minKn,
    required this.onTap,
  });

  final KiteColors colors;
  final bool active;
  final int? minKn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // `active` implica una soglia: `minKn` arriva da `WindAlert.minKn`, che
    // non è nullable. Il controllo serve solo al type system.
    final int? knots = minKn;
    final String trailing = active && knots != null
        ? l10n.windAlertOnCaption(knots)
        : l10n.windAlertOffCaption;
    return Semantics(
      button: true,
      label: l10n.windAlertRowLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            border: Border.all(color: colors.hairline),
            borderRadius: BorderRadius.circular(KiteRadii.r2),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l10n.windAlertRowLabel,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              // `uppercase: false`: la forma caption la porta già l'ARB (E7).
              MonoLabel(
                trailing,
                color: active ? colors.signal : colors.textTertiary,
                uppercase: false,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
