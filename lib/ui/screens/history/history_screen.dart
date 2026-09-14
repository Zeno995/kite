/// S5 History (ui-spec §3 4.1 — "History & trends"). Rewritten in place by
/// the S5 screen-agent; class name below is frozen (referenced by
/// `router.dart`, mounted as the STATS tab root).
///
/// AMBIGUOUS resolved per ui-spec §3 4.1's own note: the product brief lists
/// "History + stat trends" as one item and no standalone 4.x trends screen
/// exists in the mockups — this screen combines the session log AND the
/// trend chart/delta tiles, matching what's actually drawn. No separate
/// Trends screen is built.
///
/// REAL, sourced entirely from `sessionsStreamProvider`/`profileStatsProvider`
/// (`data/session_providers.dart`; il flag PB per riga è un confronto diretto
/// con `isPbHeight`, non un `Provider.family` per sessione — A65) — no new
/// shared provider was needed: every period rollup below (chart window, avg
/// foil/pump deltas, month grouping) is computed locally from the already
/// -existing session list, the same "pure helper over the real list" pattern
/// `session_detail_screen.dart` already uses for its own per-screen
/// computations (ordinal, previous-session lookups, ...).
///
/// Segmented filter ("season" choice documented): MONTH = trailing 30 days,
/// SEASON = trailing 6 calendar months (no fixed kite/wing season calendar
/// exists anywhere in this codebase to derive a real one from — 6 months is
/// this screen's own reasonable stand-in, consistent with
/// `thirtyDayStatsProvider`'s existing "naive trailing window, no calendar
/// bucketing" precedent), ALL TIME = every local session. The header's
/// "N SESSIONS · N H ON WATER" caption is deliberately *not* filtered by this
/// control — it's a lifetime total (matches the mockup, which places it
/// above the segmented control), same convention Home's "ALL N ›" link uses.
///
/// Filter icon button (top-right, `KiteIcon.filter`) is visual only per the
/// task brief — no filter sheet exists yet; documented here rather than
/// wired to a no-op just to look interactive.
///
/// Trend avanzati (E10.5): sopra il grafico c'è la riga di chip metrica
/// (`data/trends_providers.dart`'s `TrendMetric`). ALTEZZA è gratis — è il
/// grafico che questa schermata ha sempre avuto; le altre cinque, il
/// breakdown per spot e la timeline dei PB richiedono l'entitlement
/// (`premiumEntitlementProvider`) e per l'utente gratis diventano una chip
/// bloccata che porta al paywall. Nessuna parte dello *storico* è a
/// pagamento: log, segmentato di periodo e delta tile restano invariati.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/iap/iap_providers.dart';
import '../../../data/providers.dart';
import '../../../data/session_providers.dart';
import '../../../data/trends_providers.dart';
import '../../../domain/jump.dart';
import '../../../domain/sport.dart';
import '../../../domain/units.dart';
import '../../../l10n/app_localizations.dart';
import '../../../metrics/foil_metrics.dart';
import '../../../platform/host_platform.dart';
import '../../foundation/format.dart';
import '../../foundation/icons.dart';
import '../../foundation/l10n_ext.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/delta_chip.dart';
import '../../foundation/widgets/kite_chips.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/kite_semantics.dart';
import '../../foundation/widgets/metric_tile.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/spark_arc.dart';
import '../../shell/router.dart';
import '../session/session_more_sheet.dart';

final class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

enum _Period { month, season, allTime }

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  /// Default MONTH — matches the mockup's pre-selected segment.
  _Period _period = _Period.month;

  /// Default altezza: l'unica metrica gratis, quindi l'unica che ogni utente
  /// può davvero vedere al primo frame.
  TrendMetric _metric = TrendMetric.maxHeight;

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final DateTime now = ref.watch(clockProvider)();

    final AsyncValue<List<SessionListItem>> sessionsAsync = ref.watch(
      sessionsStreamProvider,
    );
    final List<SessionListItem> allSessions =
        sessionsAsync.valueOrNull ?? const [];
    final ProfileStats profile = ref.watch(profileStatsProvider);

    final _PeriodRange range = _rangeFor(_period, now);
    final List<SessionListItem> periodSessions = _filterFrom(
      allSessions,
      range.currentStart,
    );

    // Serie della metrica selezionata: le 8 sessioni più recenti del periodo
    // che hanno un valore per quella metrica (le altre non valgono zero).
    final bool premium =
        ref.watch(premiumEntitlementProvider).valueOrNull ?? false;
    final TrendMetric metric = premium ? _metric : TrendMetric.maxHeight;
    final TrendSeries series = buildTrendSeries(periodSessions, metric);
    final List<SpotTrendRow> spotRows = premium
        ? buildSpotBreakdown(periodSessions, metric)
        : const [];
    // La timeline dei PB gira su TUTTE le sessioni, non su `periodSessions`:
    // un record personale è di sempre, come il badge della card qui sopra
    // (`_allTimeBest`/`profile.bestHeightM`). Sul periodo, sotto MONTH, la
    // prima tappa sarebbe stata il massimo di una finestra di 30 giorni
    // chiamato "PB" — cioè il numero che il badge due righe sopra smentisce.
    // La card lo dichiara con la sua caption "DI SEMPRE": è l'unico blocco
    // della schermata che ignora il segmentato, e lo dice.
    final List<PbStep> pbSteps = premium
        ? buildPbTimeline(allSessions, metric)
        : const [];

    // Delta tiles — current period vs the immediately preceding equal
    // period (ALL TIME has no "previous" window; tiles degrade to no-delta).
    final _WingAverages currentAvg = _wingAverages(periodSessions);
    _WingAverages? previousAvg;
    if (range.previousStart != null && range.previousEnd != null) {
      final DateTime pStart = range.previousStart!;
      final DateTime pEnd = range.previousEnd!;
      final List<SessionListItem> previousSlice = allSessions
          .where(
            (s) =>
                !s.startedAt.isBefore(pStart) && s.startedAt.isBefore(pEnd),
          )
          .toList();
      previousAvg = _wingAverages(previousSlice);
    }

    final List<_MonthGroup> groups =
        _groupByMonth(periodSessions, Localizations.localeOf(context));
    final List<_HistoryEntry> entries = _flattenGroups(groups);
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool hasSessionSource =
        ref.watch(hostPlatformProvider).hasSessionSource;

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            KiteSpacing.s5,
            KiteSpacing.s3,
            KiteSpacing.s5,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(
                colors: colors,
                totalSessions: sessionsAsync.valueOrNull?.length,
                totalHours: profile.hoursOnWater,
              ),
              const SizedBox(height: KiteSpacing.s5),
              Expanded(
                child: sessionsAsync.when(
                  // A100: finché il DB non ha risposto, "nessuna sessione"
                  // è un'affermazione che non si può ancora fare.
                  loading: () => const SizedBox.shrink(),
                  error: (Object error, StackTrace stack) => _EmptyState(
                    colors: colors,
                    text: l10n.errorSessionsUnavailable,
                  ),
                  data: (List<SessionListItem> list) => list.isEmpty
                      ? _EmptyState(
                          colors: colors,
                          // N209 — stessa regola di `_emptySessionsNote` in
                          // home_screen.dart: senza un produttore di
                          // sessioni su questa piattaforma, "la prima
                          // uscita arriverà qui" è una promessa che
                          // nessuno manterrà.
                          text: hasSessionSource
                              ? l10n.sessionsEmptyNone
                              : l10n.historyEmptyNoSessionSource,
                        )
                      : CustomScrollView(
                          slivers: [
                            SliverToBoxAdapter(
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.stretch,
                                children: [
                                  KiteSegmentedControl(
                                    colors: colors,
                                    labels: [
                                      l10n.historyPeriodMonthCaption,
                                      l10n.historyPeriodSeasonCaption,
                                      l10n.historyPeriodAllTimeCaption,
                                    ],
                                    selectedIndex: _period.index,
                                    onChanged: (i) => setState(
                                      () => _period = _Period.values[i],
                                    ),
                                  ),
                                  const SizedBox(height: KiteSpacing.s4),
                                  _MetricChips(
                                    colors: colors,
                                    selected: metric,
                                    premium: premium,
                                    onSelect: (TrendMetric m) =>
                                        setState(() => _metric = m),
                                    onLocked: () =>
                                        context.push(KiteRoutes.paywall),
                                  ),
                                  const SizedBox(height: KiteSpacing.s3),
                                  _TrendChartCard(
                                    colors: colors,
                                    metric: metric,
                                    series: series,
                                    pb: metric == TrendMetric.maxHeight
                                        ? profile.bestHeightM
                                        : _allTimeBest(allSessions, metric),
                                  ),
                                  const SizedBox(height: KiteSpacing.s3),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: _foilTile(
                                          l10n,
                                          colors,
                                          currentAvg.avgFoilPct,
                                          previousAvg?.avgFoilPct,
                                        ),
                                      ),
                                      const SizedBox(width: KiteSpacing.s2),
                                      Expanded(
                                        child: _pumpTile(
                                          l10n,
                                          colors,
                                          currentAvg.avgPumpPerMin,
                                          previousAvg?.avgPumpPerMin,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (!premium) ...[
                                    const SizedBox(height: KiteSpacing.s3),
                                    _DeepTrendsUpsell(
                                      colors: colors,
                                      onTap: () =>
                                          context.push(KiteRoutes.paywall),
                                    ),
                                  ] else ...[
                                    if (spotRows.isNotEmpty) ...[
                                      const SizedBox(height: KiteSpacing.s3),
                                      _SpotBreakdownCard(
                                        colors: colors,
                                        metric: metric,
                                        rows: spotRows,
                                      ),
                                    ],
                                    if (pbSteps.isNotEmpty) ...[
                                      const SizedBox(height: KiteSpacing.s3),
                                      _PbTimelineCard(
                                        colors: colors,
                                        metric: metric,
                                        steps: pbSteps,
                                      ),
                                    ],
                                  ],
                                  const SizedBox(height: KiteSpacing.s6),
                                ],
                              ),
                            ),
                            if (entries.isEmpty)
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 24,
                                  ),
                                  child: Center(
                                    child: Text(
                                      l10n.historyNoSessionsInPeriod,
                                      style: KiteText.note(
                                        color: colors.textTertiary,
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            else
                              SliverList.builder(
                                itemCount: entries.length,
                                itemBuilder:
                                    (BuildContext context, int index) {
                                      final _HistoryEntry entry =
                                          entries[index];
                                      switch (entry) {
                                        case _MonthHeaderEntry(:final label):
                                          return Padding(
                                            padding: EdgeInsets.only(
                                              top: index == 0
                                                  ? 0
                                                  : KiteSpacing.s5,
                                              bottom: KiteSpacing.s3,
                                            ),
                                            child: MonoLabel(
                                              label,
                                              color: colors.textTertiary,
                                              uppercase: false,
                                            ),
                                          );
                                        case _SessionEntry(
                                          :final session,
                                          :final isFirstOfMonth,
                                        ):
                                          return Padding(
                                            padding: EdgeInsets.only(
                                              top: isFirstOfMonth
                                                  ? 0
                                                  : KiteSpacing.s2,
                                            ),
                                            child: Dismissible(
                                              key: ValueKey(
                                                'history-dismiss-${session.id}',
                                              ),
                                              direction:
                                                  DismissDirection.endToStart,
                                              background: Container(
                                                alignment:
                                                    Alignment.centerRight,
                                                padding:
                                                    const EdgeInsets.only(
                                                      right: 18,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: colors.alert
                                                      .withValues(alpha: 0.15),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        KiteRadii.r2,
                                                      ),
                                                ),
                                                child: MonoLabel(
                                                  l10n
                                                      .historyDeleteSwipeCaption,
                                                  color: colors.alert,
                                                  uppercase: false,
                                                ),
                                              ),
                                              confirmDismiss: (_) =>
                                                  confirmAndDeleteSession(
                                                    context,
                                                    ref,
                                                    sessionId: session.id,
                                                    published:
                                                        session.publishedAt !=
                                                        null,
                                                    leaveScreen: false,
                                                  ),
                                              child: _SessionRow(
                                                colors: colors,
                                                session: session,
                                                // Un solo confronto per riga
                                                // sul PB già calcolato (A65):
                                                // niente `Provider.family` per
                                                // sessione, che rileggeva
                                                // l'intera lista ogni volta.
                                                isPB: isPbHeight(
                                                  _bestHeight(session),
                                                  profile.bestHeightM,
                                                ),
                                                pbHeightM: profile.bestHeightM,
                                                // push, non go — tiene History
                                                // sullo stack, così il back da
                                                // Session Detail torna qui.
                                                onTap: () => context.push(
                                                  KiteRoutes.sessionDetail(
                                                    session.id,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                      }
                                    },
                              ),
                            const SliverToBoxAdapter(
                              child: SizedBox(height: KiteSpacing.s8),
                            ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Pure helpers ────────────────────────────────────────────────────────

double? _bestHeight(SessionListItem s) {
  final List<Jump> jumps = s.metrics.jumps;
  if (jumps.isEmpty) return null;
  return jumps.map((j) => j.heightM).reduce((a, b) => a > b ? a : b);
}

/// Record di sempre su [metric], su TUTTE le sessioni locali e non sulla
/// finestra disegnata: il badge della card dice "PB", e in questa app PB
/// significa di sempre (`isAllTimePbProvider`). `null` quando nessuna
/// sessione ha un valore per la metrica. Per l'altezza il valore arriva già
/// pronto da `profileStatsProvider.bestHeightM` e questa passata non serve.
double? _allTimeBest(List<SessionListItem> sessions, TrendMetric metric) {
  double? best;
  for (final SessionListItem s in sessions) {
    final double? v = trendValueFor(s, metric);
    if (v == null) continue;
    if (best == null || v > best) best = v;
  }
  return best;
}

/// Altezza dell'apice del glifo relativa al PB (0..1); 0 senza salti o
/// senza PB, così il glifo porta un dato reale o nessuno (N180).
double _apexScale(double? bestHeightM, double? pbHeightM) {
  if (bestHeightM == null || pbHeightM == null || pbHeightM <= 0) return 0;
  return (bestHeightM / pbHeightM).clamp(0.0, 1.0);
}

List<SessionListItem> _filterFrom(List<SessionListItem> sessions, DateTime? cutoff) {
  if (cutoff == null) return sessions;
  return sessions.where((s) => !s.startedAt.isBefore(cutoff)).toList();
}

class _PeriodRange {
  const _PeriodRange({
    required this.currentStart,
    required this.previousStart,
    required this.previousEnd,
  });

  /// `null` = no lower bound (ALL TIME).
  final DateTime? currentStart;

  /// `null` = no comparable "previous" window exists (ALL TIME).
  final DateTime? previousStart;
  final DateTime? previousEnd;
}

_PeriodRange _rangeFor(_Period period, DateTime now) {
  switch (period) {
    case _Period.month:
      final DateTime currentStart = now.subtract(const Duration(days: 30));
      final DateTime previousStart = now.subtract(const Duration(days: 60));
      return _PeriodRange(
        currentStart: currentStart,
        previousStart: previousStart,
        previousEnd: currentStart,
      );
    case _Period.season:
      // `monthsAgo` clampa il giorno all'ultimo del mese di destinazione
      // (A99), quindi il 31 agosto la finestra parte dal 28/29 febbraio e
      // non "scivola" al 3 marzo.
      final DateTime currentStart = monthsAgo(now, 6);
      final DateTime previousStart = monthsAgo(now, 12);
      return _PeriodRange(
        currentStart: currentStart,
        previousStart: previousStart,
        previousEnd: currentStart,
      );
    case _Period.allTime:
      return const _PeriodRange(
        currentStart: null,
        previousStart: null,
        previousEnd: null,
      );
  }
}

class _WingAverages {
  const _WingAverages({this.avgFoilPct, this.avgPumpPerMin});

  final int? avgFoilPct;
  final int? avgPumpPerMin;
}

/// Averaged only across wing sessions whose foil metrics were actually
/// measured (kite sessions never have `foil` populated —
/// `metrics/metrics_engine.dart`). `null` fields mean no such wing/foil data
/// exists in [sessions] at all, not zero.
_WingAverages _wingAverages(List<SessionListItem> sessions) {
  // Solo le sessioni wing il cui foil è stato davvero misurato: una
  // sessione con IMU quasi assente ha foilRatio ~0 per mancanza di dato e
  // trascinerebbe giù la media storica (A50, N319).
  final List<SessionListItem> wing = sessions
      .where((s) =>
          s.sport == Sport.wing &&
          s.metrics.foil != null &&
          s.metrics.foil!.isReliable)
      .toList();
  if (wing.isEmpty) return const _WingAverages();

  double foilSum = 0;
  double pumpSum = 0;
  var pumpCount = 0;
  for (final SessionListItem s in wing) {
    final FoilMetrics foil = s.metrics.foil!;
    foilSum += foil.foilRatio;
    if (foil.measuredMovingS > 0) {
      pumpSum += foil.pumpCount / (foil.measuredMovingS / 60);
      pumpCount++;
    }
  }

  return _WingAverages(
    avgFoilPct: ((foilSum / wing.length) * 100).round(),
    avgPumpPerMin: pumpCount == 0 ? null : (pumpSum / pumpCount).round(),
  );
}

class _MonthGroup {
  _MonthGroup(this.label, SessionListItem first) : sessions = [first];

  final String label;
  final List<SessionListItem> sessions;
}

/// [sessions] must already be sorted newest-first (the DAO's own order) —
/// same-month sessions are always contiguous under that order, so a single
/// sequential pass groups them correctly with no extra sort/bucket map.
List<_MonthGroup> _groupByMonth(List<SessionListItem> sessions, Locale locale) {
  final List<_MonthGroup> groups = [];
  for (final s in sessions) {
    final String label = KiteFormat.monthYear(locale, s.startedAt);
    if (groups.isNotEmpty && groups.last.label == label) {
      groups.last.sessions.add(s);
    } else {
      groups.add(_MonthGroup(label, s));
    }
  }
  return groups;
}

/// Riga della lista: un'intestazione di mese oppure una sessione. Serve a
/// costruire l'archivio con un solo `SliverList.builder` pigro (A65) invece
/// della `Column` che istanziava eagerly una `_SessionRow` (con il suo
/// `CustomPaint`) per ogni sessione a ogni frame.
sealed class _HistoryEntry {
  const _HistoryEntry();
}

final class _MonthHeaderEntry extends _HistoryEntry {
  const _MonthHeaderEntry(this.label);

  final String label;
}

final class _SessionEntry extends _HistoryEntry {
  const _SessionEntry(this.session, {required this.isFirstOfMonth});

  final SessionListItem session;

  /// Prima riga del suo gruppo: non aggiunge la spaziatura fra righe.
  final bool isFirstOfMonth;
}

List<_HistoryEntry> _flattenGroups(List<_MonthGroup> groups) {
  final List<_HistoryEntry> entries = [];
  for (final _MonthGroup group in groups) {
    entries.add(_MonthHeaderEntry(group.label));
    for (var i = 0; i < group.sessions.length; i++) {
      entries.add(_SessionEntry(group.sessions[i], isFirstOfMonth: i == 0));
    }
  }
  return entries;
}

// ── Delta tiles ─────────────────────────────────────────────────────────

Widget _foilTile(
  AppLocalizations l10n,
  KiteColors colors,
  int? current,
  int? previous,
) {
  if (current == null) {
    return MetricTile.plain(
      colors: colors,
      value: '—',
      label: l10n.metricAvgFoilTimeCaption,
    );
  }
  if (previous == null) {
    return MetricTile.plain(
      colors: colors,
      value: '$current%',
      label: l10n.metricAvgFoilTimeCaption,
    );
  }
  final int diff = current - previous;
  return MetricTile.delta(
    colors: colors,
    value: '$current',
    unit: '%',
    label: l10n.metricAvgFoilTimeCaption,
    deltaValue: '${diff.abs()}',
    deltaDirection: diff >= 0 ? DeltaDirection.up : DeltaDirection.down,
  );
}

Widget _pumpTile(
  AppLocalizations l10n,
  KiteColors colors,
  int? current,
  int? previous,
) {
  if (current == null) {
    return MetricTile.plain(
      colors: colors,
      value: '—',
      label: l10n.metricPumpPerMinAvgCaption,
    );
  }
  if (previous == null) {
    return MetricTile.plain(
      colors: colors,
      value: '$current',
      label: l10n.metricPumpPerMinAvgCaption,
    );
  }
  final int diff = current - previous;
  return MetricTile.delta(
    colors: colors,
    value: '$current',
    label: l10n.metricPumpPerMinAvgCaption,
    deltaValue: '${diff.abs()}',
    deltaDirection: diff >= 0 ? DeltaDirection.up : DeltaDirection.down,
  );
}

// ── Header ──────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  const _Header({
    required this.colors,
    required this.totalSessions,
    required this.totalHours,
  });

  final KiteColors colors;

  /// `null` finché `sessionsStreamProvider` non ha emesso: il conteggio (e
  /// quindi le ore) non è ancora noto, e `0` sarebbe un numero inventato
  /// (A100).
  final int? totalSessions;
  final double totalHours;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // N278: titolo e sottotitolo dentro un `Expanded` e su max 2 righe — a
    // Dynamic Type alto la colonna a larghezza intrinseca sfondava la riga.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              KiteScreenTitle(
                l10n.historyTitle,
                color: colors.textPrimary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 8),
              Text(
                totalSessions == null
                    ? l10n.historyCaptionUnknown
                    : l10n.historyCaption(totalSessions!, formatHours(totalHours)),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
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
        const SizedBox(width: KiteSpacing.s2),
        _FilterButton(colors: colors),
      ],
    );
  }
}

/// Visual only — ui-spec 4.1's filter icon has no filter sheet built yet
/// (task brief: "visual only, no filter sheet yet — document"). Deliberately
/// has no `onTap`/`GestureDetector` rather than wiring a no-op just to look
/// interactive.
class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: AppLocalizations.of(context).a11yFilter,
      child: SizedBox(
        width: 48,
        height: 48,
        child: Center(
          child: Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border.all(color: colors.hairline),
              borderRadius: BorderRadius.circular(4),
            ),
            child: KiteIcon.filter(color: colors.textSecondary, size: 17),
          ),
        ),
      ),
    );
  }
}

// ── Empty state (consistent with S2's) ─────────────────────────────────

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.colors, required this.text});

  final KiteColors colors;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: KiteSpacing.s5),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: KiteText.note(color: colors.textTertiary),
        ),
      ),
    );
  }
}

// ── Chip metrica ────────────────────────────────────────────────────────

/// Le chip premium restano visibili e leggibili (l'utente deve sapere che
/// cosa gli manca) ma marcate col simbolo Kite Pro: il tap porta al paywall
/// invece di cambiare il grafico. È lo stesso `KiteChip` della riga metrica
/// della classifica (ui-spec §2 "Chips & filters"), in un `Wrap` perché le
/// sei etichette non stanno su una riga sola a schermo stretto.
class _MetricChips extends StatelessWidget {
  const _MetricChips({
    required this.colors,
    required this.selected,
    required this.premium,
    required this.onSelect,
    required this.onLocked,
  });

  final KiteColors colors;
  final TrendMetric selected;
  final bool premium;
  final ValueChanged<TrendMetric> onSelect;
  final VoidCallback onLocked;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Wrap(
      spacing: 6,
      runSpacing: 0,
      children: [
        for (final TrendMetric metric in TrendMetric.values)
          if (metric.isPremium && !premium)
            KiteChip(
              colors: colors,
              label: l10n.trendLockedChip(metric.chipLabel(l10n)),
              // Il marcatore è un simbolo, non una parola: lo screen reader
              // sente perché la metrica è bloccata, non "stella nera".
              semanticsLabel: l10n.trendLockedChipA11y(metric.chipLabel(l10n)),
              selected: false,
              onTap: onLocked,
            )
          else
            KiteChip(
              colors: colors,
              label: metric.chipLabel(l10n),
              selected: metric == selected,
              onTap: () => onSelect(metric),
            ),
      ],
    );
  }
}

// ── Card grafico della metrica selezionata ──────────────────────────────

class _TrendChartCard extends StatelessWidget {
  const _TrendChartCard({
    required this.colors,
    required this.metric,
    required this.series,
    required this.pb,
  });

  final KiteColors colors;
  final TrendMetric metric;
  final TrendSeries series;

  /// Record di sempre sulla metrica, calcolato su tutte le sessioni locali
  /// (`_allTimeBest`, o `profileStatsProvider.bestHeightM` per l'altezza) —
  /// mai il massimo della sola finestra disegnata: "PB" significa di sempre
  /// in tutto il resto dell'app (`isAllTimePbProvider`).
  final double? pb;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Locale locale = Localizations.localeOf(context);
    final bool hasData = series.points.isNotEmpty;
    final int? pct = series.changePct;
    String? badge;
    if (pb != null) {
      final String pbValue = pb!.toStringAsFixed(metric.decimals);
      badge = pct == null
          ? l10n.historyPbBadge(pbValue)
          : l10n.historyPbBadgeWithDelta('${pct >= 0 ? '+' : ''}$pct%', pbValue);
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.bgMap,
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // N278: a Dynamic Type alto label e badge non stanno affiancati
              // sulla larghezza della card — entrambi cedono e vanno a capo.
              Flexible(
                child: MonoLabel(
                  l10n.trendChartCaption(
                    metric.title(l10n),
                    series.points.length,
                  ),
                  uppercase: false,
                  color: colors.textTertiary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (badge != null) ...[
                const SizedBox(width: KiteSpacing.s2),
                Flexible(
                  child: Text(
                    badge,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w500,
                      fontSize: 9.5,
                      color: colors.signal,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 96,
            child: hasData
                ? CustomPaint(
                    painter: _TrendPainter(
                      values: [for (final TrendPoint p in series.points) p.value],
                      movingAvg: series.movingAvg,
                      unit: metric.unit,
                      lineColor: colors.signal,
                      avgColor: colors.measure,
                      gridColor: colors.hairlineSubtle,
                      strongGridColor: colors.hairline,
                      axisLabelColor: colors.textTertiary,
                      // N280: la label dell'asse passa da `TextPainter`, che
                      // ignora il textScaler dell'albero.
                      textScale: MediaQuery.textScalerOf(context).scale(1),
                    ),
                  )
                : Center(
                    child: Text(
                      l10n.trendNoDataForMetric,
                      textAlign: TextAlign.center,
                      style: KiteText.note(color: colors.textTertiary),
                    ),
                  ),
          ),
          if (hasData) ...[
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  KiteFormat.dayMonth(locale, series.points.first.date),
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: 9,
                    color: colors.textTertiary,
                  ),
                ),
                Text(
                  KiteFormat.dayMonth(locale, series.points.last.date),
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: 9,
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

/// Linea del valore + linea della media mobile — ui-spec §2 "Charts":
/// piatto `bg.map` (dalla card), max 3 gridline, nessuna legenda (la media
/// mobile è la linea sottile ciano, la sola convenzione già usata altrove
/// per "misura derivata"). Statico, niente animazione: un `CustomPainter`
/// che finisce in un frame è banale da testare.
class _TrendPainter extends CustomPainter {
  const _TrendPainter({
    required this.values,
    required this.movingAvg,
    required this.unit,
    required this.lineColor,
    required this.avgColor,
    required this.gridColor,
    required this.strongGridColor,
    required this.axisLabelColor,
    required this.textScale,
  });

  final List<double> values;
  final List<double> movingAvg;
  final String unit;
  final Color lineColor;
  final Color avgColor;
  final Color gridColor;
  final Color strongGridColor;
  final Color axisLabelColor;

  /// Dynamic Type del contesto: `TextPainter` non lo legge da solo (N280).
  final double textScale;

  static const double _padTop = 6;
  static const double _padBottom = 8;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.width <= 0 || size.height <= 0) return;

    final double maxV = values.reduce((a, b) => a > b ? a : b);
    double axisMax = maxV.ceilToDouble();
    if (axisMax <= maxV) axisMax += 1;
    if (axisMax <= 0) axisMax = 1;

    final double plotH = size.height - _padTop - _padBottom;
    final double plotW = size.width;

    // Esattamente 3 gridline (ui-spec §2): 2 sottili + la base più marcata.
    final double y1 = _padTop + plotH * 0.2;
    final double y2 = _padTop + plotH * 0.55;
    final double yBase = _padTop + plotH;
    canvas.drawLine(
      Offset(0, y1),
      Offset(plotW, y1),
      Paint()..color = gridColor..strokeWidth = 1,
    );
    canvas.drawLine(
      Offset(0, y2),
      Offset(plotW, y2),
      Paint()..color = gridColor..strokeWidth = 1,
    );
    canvas.drawLine(
      Offset(0, yBase),
      Offset(plotW, yBase),
      Paint()..color = strongGridColor..strokeWidth = 1,
    );

    Offset pointAt(List<double> series, int i) {
      final double x = series.length == 1
          ? plotW / 2
          : plotW * i / (series.length - 1);
      final double v = series[i].clamp(0, axisMax);
      return Offset(x, _padTop + plotH * (1 - v / axisMax));
    }

    Path pathFor(List<double> series) {
      final Path path = Path();
      for (var i = 0; i < series.length; i++) {
        final Offset o = pointAt(series, i);
        if (i == 0) {
          path.moveTo(o.dx, o.dy);
        } else {
          path.lineTo(o.dx, o.dy);
        }
      }
      return path;
    }

    if (movingAvg.length == values.length && values.length > 1) {
      canvas.drawPath(
        pathFor(movingAvg),
        Paint()
          ..color = avgColor.withValues(alpha: 0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }

    canvas.drawPath(
      pathFor(values),
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    canvas.drawCircle(pointAt(values, values.length - 1), 4, Paint()..color = lineColor);

    // Unità, non copy: il painter non ha un `BuildContext` e i simboli di
    // ui-spec §1.3 non si traducono.
    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: '${axisMax.toInt()} $unit',
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontSize: 9 * textScale,
          color: axisLabelColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, const Offset(4, 2));
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) =>
      !identical(values, oldDelegate.values) ||
      !identical(movingAvg, oldDelegate.movingAvg) ||
      unit != oldDelegate.unit ||
      lineColor != oldDelegate.lineColor ||
      avgColor != oldDelegate.avgColor ||
      gridColor != oldDelegate.gridColor ||
      strongGridColor != oldDelegate.strongGridColor ||
      textScale != oldDelegate.textScale;
}

// ── Upsell (utente gratis) ──────────────────────────────────────────────

class _DeepTrendsUpsell extends StatelessWidget {
  const _DeepTrendsUpsell({required this.colors, required this.onTap});

  final KiteColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Semantics(
      button: true,
      label: l10n.trendUpsellTitle,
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
              MonoLabel(l10n.trendProLabel, color: colors.coach),
              const SizedBox(height: 10),
              Text(
                l10n.trendUpsellTitle,
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                l10n.trendUpsellBody,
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

// ── Breakdown per spot (premium) ────────────────────────────────────────

class _SpotBreakdownCard extends StatelessWidget {
  const _SpotBreakdownCard({
    required this.colors,
    required this.metric,
    required this.rows,
  });

  final KiteColors colors;
  final TrendMetric metric;
  final List<SpotTrendRow> rows;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.trendSpotBreakdownTitle,
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          MonoLabel(
            '${metric.title(l10n).toUpperCase()} · ${metric.unit}',
            color: colors.textTertiary,
          ),
          const SizedBox(height: 12),
          for (final SpotTrendRow row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      row.spot,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontWeight: FontWeight.w500,
                        fontSize: 12.5,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${row.sessions}×',
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w400,
                      fontSize: 9.5,
                      color: colors.textTertiary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    row.best.toStringAsFixed(metric.decimals),
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: colors.textPrimary,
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

// ── Timeline dei PB (premium) ───────────────────────────────────────────

class _PbTimelineCard extends StatelessWidget {
  const _PbTimelineCard({
    required this.colors,
    required this.metric,
    required this.steps,
  });

  final KiteColors colors;
  final TrendMetric metric;
  final List<PbStep> steps;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Locale locale = Localizations.localeOf(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.trendPbTimelineTitle,
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          // Questa card non segue il segmentato di periodo: i record sono di
          // sempre. La caption lo dice, così MONTH non fa credere che le
          // tappe siano solo quelle del mese.
          MonoLabel(l10n.trendPbTimelineCaption, color: colors.textTertiary),
          const SizedBox(height: 12),
          for (final PbStep step in steps)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  Text(
                    KiteFormat.dayMonth(locale, step.at),
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w400,
                      fontSize: 9.5,
                      color: colors.textTertiary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${step.value.toStringAsFixed(metric.decimals)} ${metric.unit}',
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: colors.signal,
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

// ── Session row ─────────────────────────────────────────────────────────

/// ui-spec §2 "List rows w/ sparkline (History)": date block + mini
/// sparkline + title/subtitle + trailing value. Nelle sessioni senza salti
/// solo lo sparkline (vuoto) è attenuato al 55% (N288): data, spot, meta e
/// `NO JUMPS` restano a piena opacità, il valore assente (`—`) usa
/// `textMuted`.
class _SessionRow extends ConsumerWidget {
  const _SessionRow({
    required this.colors,
    required this.session,
    required this.isPB,
    required this.pbHeightM,
    required this.onTap,
  });

  final KiteColors colors;
  final SessionListItem session;
  final bool isPB;
  final double? pbHeightM;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UnitFormat units = ref.watch(unitsProvider);
    final List<Jump> jumps = session.metrics.jumps;
    final bool hasJumps = jumps.isNotEmpty;
    final double? bestHeight = _bestHeight(session);
    final String valueStr = bestHeight == null ? '—' : units.height(bestHeight);
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String unitCaption = !hasJumps
        ? l10n.sessionNoJumpsCaption
        : (isPB ? l10n.sessionPbCaption(units.heightUnit) : units.heightUnit);
    final String dayStr = session.startedAt.day.toString().padLeft(2, '0');
    final String monthAbbrev =
        KiteFormat.monthAbbrev(Localizations.localeOf(context), session.startedAt);
    final String spotLabel = session.spotName ?? l10n.sessionUnnamedSpot;
    final String metaCaption = l10n.sessionSportDurationCaption(
      session.sport.label(l10n),
      l10n.duration(session.durationS),
    );

    // N281/N282 — la riga si leggeva due volte (la label del nodo, poi ogni
    // testo disegnato), e la seconda passava per il '—' di una sessione
    // senza salti, letto "dash". Escludendo i figli la label deve dire tutto
    // quel che la riga mostra, e il valore solo quando esiste davvero.
    final String semanticsLabel = [
      '$dayStr $monthAbbrev',
      spotLabel,
      session.sport.label(l10n),
      l10n.duration(session.durationS),
      if (hasJumps) '$valueStr ${units.heightUnit}' else l10n.a11yNoJumps,
      if (hasJumps && isPB) l10n.a11yPersonalBest,
    ].join(', ');

    // N288: attenuare l'intera riga portava le caption a 8-9px sotto il 2.5:1
    // (ui-spec §1.3 chiede ≥4.5:1) — proprio il rider wing, che non salta
    // mai, si ritrovava tutto lo storico illeggibile. L'attenuazione resta
    // solo sullo sparkline vuoto; i testi restano a piena opacità e il
    // valore assente usa `textMuted`.
    return Semantics(
      button: true,
      label: semanticsLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('history-row-${session.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isPB ? colors.bgSurface : Colors.transparent,
            border: Border.all(
              color: isPB
                  ? colors.signal.withValues(alpha: 0.35)
                  : colors.hairline,
            ),
            borderRadius: BorderRadius.circular(KiteRadii.r2),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 34,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      dayStr,
                      style: TextStyle(
                        fontFamily: 'IBMPlexMono',
                        fontWeight: FontWeight.w600,
                        fontSize: 17,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      monthAbbrev,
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
              const SizedBox(width: 13),
              SizedBox(
                width: 54,
                height: 30,
                child: Opacity(
                  opacity: hasJumps ? 1.0 : 0.55,
                  child: SparkArc(
                    color: colors.measure,
                    progress: hasJumps ? 1.0 : 0.0,
                    showApexDot: hasJumps,
                    strokeWidth: 1.4,
                    apexScale: _apexScale(bestHeight, pbHeightM),
                  ),
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      spotLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      metaCaption,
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
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    valueStr,
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w600,
                      fontSize: 17,
                      color: !hasJumps
                          ? colors.textMuted
                          : (isPB ? colors.signal : colors.textPrimary),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    unitCaption,
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w400,
                      fontSize: 9,
                      color: colors.textTertiary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
