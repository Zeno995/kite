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
/// spot"), never [SpotInfo.groupName] (still always `null` for a real spot,
/// unused by `_GroupRow` since T12). "TODAY AT THIS SPOT" / ★ SAVED still
/// have no backend in fase 2 — [SpotInfo]'s corresponding fields stay at
/// their default (`null`/`false`/empty), so those sections render nothing
/// rather than a fabricated value. The "BEST TIME TO GO" A+-grade callout is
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

import '../../../core/kite_log.dart';
import '../../../data/community/spot_repository.dart';
import '../../../data/community/weather_providers.dart';
import '../../../domain/community_models.dart';
import '../../../domain/weather_utils.dart';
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

const String _kOfflineText = 'Serve una connessione per questo spot.';
const String _kNotFoundText = 'Spot non trovato.';

/// Distinto da [_kNotFoundText]: lo spot potrebbe esistere, la richiesta è
/// fallita — e RIPROVA è il modo per ritentarla, non un backchevron muto
/// (audit 9).
const String _kLoadErrorText = 'Impossibile caricare lo spot.';
const String _kNoWeatherCaption = 'Meteo non disponibile';

/// Fetch ancora in corso — distinto dall'assenza di dato e dall'errore
/// (N71): senza questo stato la hero e la card previsioni mostravano
/// "Meteo non disponibile" fin dal primo frame, come se il fetch fosse già
/// fallito. Stessa stringa di `home_screen.dart`'s `kWeatherLoadingCaption`,
/// ridefinita qui (non importata) per non incrociare le due schermate.
const String _kWeatherLoadingCaption = 'Caricamento…';

/// Distinto da [_kNoWeatherCaption]: il meteo non manca, la richiesta è
/// fallita — e il pull-to-refresh è il modo per riprovare (A10).
const String _kWeatherErrorCaption = 'Meteo non caricato — trascina per riprovare.';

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
      child: const Text('RIPROVA'),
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
      error: (Object error, StackTrace stack) =>
          _statusScaffold(colors, _kLoadErrorText, action: _retryAction(colors)),
      data: (SpotInfo? spot) {
        if (spot == null) return _statusScaffold(colors, _kNotFoundText);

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
                    const SizedBox(height: KiteSpacing.s4),
                    _GroupRow(colors: colors, spotId: widget.spotId, spotName: spot.name),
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
  const _NowHeroCard({
    required this.colors,
    required this.wind,
    required this.loading,
    this.weatherFailed = false,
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

  @override
  Widget build(BuildContext context) {
    final WindNow? w = wind;
    final String caption = w != null
        ? [
            'GUST ${w.gustKt}',
            if (w.dirDeg != null) '${w.dirLabel} ${w.dirDeg}°' else w.dirLabel,
            if (w.tempC != null) '${w.tempC}°C',
            if (w.tideM != null) '${w.tideM} M TIDE',
          ].join(' · ')
        : (loading
              ? _kWeatherLoadingCaption
              : (weatherFailed ? _kWeatherErrorCaption : _kNoWeatherCaption));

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
                MonoLabel('Forecast now', color: colors.signal),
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
                  'Open-Meteo model · not a live station',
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
              semanticsLabel: windRoseSummary(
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
        : 'BEST WINDOW ${forecast[bestOrdered.first].hourLabel}–${forecast[bestOrdered.last].hourLabel}';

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
          MonoLabel('${dayLabels[dayIndex]} · KT', color: colors.textTertiary),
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
                    ? _kWeatherLoadingCaption
                    : (weatherFailed ? _kWeatherErrorCaption : _kNoWeatherCaption),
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
              semanticsLabel: hourlyWindSummary(forecast),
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
    if (_busy) return;
    final bool signedIn = await ensureSignedIn(context, ref);
    if (!signedIn || !mounted) return;
    setState(() => _busy = true);
    try {
      await joinSpotGroupAction(ref, widget.spotId);
    } catch (e, st) {
      KiteLog.w('spot_group', 'join gruppo fallito', error: e, stackTrace: st);
      if (mounted) _toast('Impossibile unirsi al gruppo. Riprova.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleLeave(String groupId) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await leaveSpotGroupAction(ref, widget.spotId, groupId: groupId);
    } catch (e, st) {
      KiteLog.w('spot_group', 'leave gruppo fallito', error: e, stackTrace: st);
      if (mounted) _toast('Impossibile lasciare il gruppo. Riprova.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(spotGroupRepositoryProvider) == null) return const SizedBox.shrink();
    final KiteColors colors = widget.colors;
    final AsyncValue<SpotGroupInfo?> groupAsync = ref.watch(spotGroupProvider(widget.spotId));
    final SpotGroupInfo? group = groupAsync.valueOrNull;
    // `0 MEMBRI` era la stessa cosa per "gruppo vuoto", "sto ancora
    // caricando" e "la richiesta è fallita" (audit 9). Finché il conteggio
    // non è noto si mostra `—` e non si offre l'azione.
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
    final String label = isMember ? 'LEAVE' : 'JOIN';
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
        // N287 — titolo di sezione ('TODAY AT THIS SPOT').
        MonoLabel(title, color: colors.textTertiary, isHeader: true),
        Semantics(
          button: true,
          label: 'All sessions',
          onTap: onTap,
          // N281/N282 — il figlio disegna 'ALL ›': letto letteralmente
          // aggiungeva "single right-pointing angle quotation mark" dopo la
          // label. Escluso il figlio, l'azione torna qui.
          excludeSemantics: true,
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
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String metaCaption =
        '${session.sport.label(l10n)} · ${session.foilTimeLabel ?? '—'} FOIL';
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
