/// S3 Session detail (ui-spec §3 3.1). Rewritten in place by the S3
/// screen-agent; class name + constructor signature below are frozen
/// (referenced by `router.dart`, route `/session/:id`).
///
/// REAL, sourced entirely from `sessionDetailProvider`/`sessionsStreamProvider`/
/// `profileStatsProvider`/`isAllTimePbProvider` (`data/session_providers.dart`):
/// title/date/duration/sport/gear, the GPS track + jump markers, the hero
/// jump (height/airtime/landing grade), the 2×2 metric grid, and the
/// all-time "NEW PB" tag.
///
/// Il quad condizioni (`22 KT WIND · 27 KT GUST · SSE DIR · 28° AIR` nel
/// mockup) è REAL da E1.10: il Watch non ha un sensore di vento, ma
/// `SessionEnricher` cattura all'ingest uno snapshot del forecast per l'ora
/// della sessione e lo salva in `sessions.conditions_json`
/// ([SessionDetail.conditions]). Quando quello snapshot manca — sessione
/// vecchia, nessuno spot noto vicino, forecast che non copre quell'ora — le
/// quattro celle restano `—`: mai un valore inventato (N45/N88).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/kite_log.dart';
import '../../../data/community/spot_proposal_repository.dart';
import '../../../data/db.dart';
import '../../../data/providers.dart';
import '../../../data/remote/supabase_providers.dart';
import '../../../data/session_meta_actions.dart';
import '../../../data/session_providers.dart';
import '../../../data/sync/sync_service.dart';
import '../../../domain/community_models.dart';
import '../../../domain/jump.dart';
import '../../../domain/maneuver.dart';
import '../../../domain/session_conditions.dart';
import '../../../domain/session_metrics.dart';
import '../../../domain/session_wind.dart';
import '../../../domain/sport.dart';
import '../../../domain/track_point.dart';
import '../../../domain/units.dart';
import '../../../l10n/app_localizations.dart';
import '../../../metrics/foil_metrics.dart';
import '../../../metrics/geo.dart';
import '../../../metrics/thresholds.dart';
import '../../../metrics/upwind.dart';
import '../../foundation/format.dart';
import '../../foundation/icons.dart';
import '../../foundation/l10n_ext.dart';
import '../../foundation/tokens.dart';
import '../../foundation/track_geometry.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/back_chevron.dart';
import '../../foundation/widgets/delta_chip.dart';
import '../../foundation/widgets/grade_badge.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_card.dart';
import '../../foundation/widgets/kite_chips.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/kite_semantics.dart';
import '../../foundation/widgets/login_sheet.dart';
import '../../foundation/widgets/metric_tile.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/spark_arc.dart';
import '../../foundation/widgets/tolerance_note.dart';
import '../../shell/router.dart';
import '../spot/propose_spot_sheet.dart';
import 'jump_grade.dart';
import 'session_more_sheet.dart';

final class SessionDetailScreen extends ConsumerWidget {
  const SessionDetailScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    final AsyncValue<SessionDetail?> detailAsync = ref.watch(
      sessionDetailProvider(sessionId),
    );

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: detailAsync.when(
          loading: () =>
              Center(child: CircularProgressIndicator(color: colors.signal)),
          error: (error, stack) => _StatusMessage(
            colors: colors,
            message: l10n.sessionErrorLoad,
          ),
          data: (SessionDetail? detail) {
            if (detail == null) {
              return _StatusMessage(
                colors: colors,
                message: l10n.sessionNotFound,
              );
            }
            return _SessionDetailBody(sessionId: sessionId, detail: detail);
          },
        ),
      ),
    );
  }
}

void _goBack(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(KiteRoutes.home);
  }
}

class _StatusMessage extends StatelessWidget {
  const _StatusMessage({required this.colors, required this.message});

  final KiteColors colors;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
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
            BackChevron(colors: colors, onTap: () => _goBack(context), size: 26),
          ],
        ),
      ),
    );
  }
}

// ── Body (REAL) ──────────────────────────────────────────────────────────

class _SessionDetailBody extends ConsumerWidget {
  const _SessionDetailBody({required this.sessionId, required this.detail});

  final String sessionId;
  final SessionDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    final List<SessionListItem> allSessions =
        ref.watch(sessionsStreamProvider).valueOrNull ?? const [];
    final bool isAllTimePb = ref.watch(isAllTimePbProvider(sessionId));

    // Sync badge state (T9) comes from the reactive `allSessions` list, not
    // `detail` (a one-shot `FutureProvider` — see its own doc comment for
    // why it never `.watch()`es a stream): a `SyncService` write to this
    // session's row flows straight through `sessionsStreamProvider` with no
    // manual invalidation needed. Falls back to the column defaults
    // (private/local) for the brief instant before that stream's first
    // emission, matching `Sessions`' own DB defaults.
    final SessionListItem? liveSelf = _findById(allSessions, sessionId);
    final String liveVisibility = liveSelf?.visibility ?? 'private';
    final String liveSyncStatus = liveSelf?.syncStatus ?? 'local';
    final String? liveSyncError = liveSelf?.syncError;

    final List<Jump> jumps = detail.metrics.jumps;
    final bool hasJumps = jumps.isNotEmpty;

    Jump? bestJump;
    var bestJumpIndex = -1;
    for (var i = 0; i < jumps.length; i++) {
      if (bestJump == null || jumps[i].heightM > bestJump.heightM) {
        bestJump = jumps[i];
        bestJumpIndex = i;
      }
    }

    final int? ordinal = _sessionOrdinal(allSessions, sessionId);

    double? topSpeedDeltaKt;
    final SessionListItem? previous = _previousSession(allSessions, detail);
    if (previous != null) {
      final double currentKt = detail.metrics.speed.maxSpeedMs * kMsToKt;
      final double previousKt = previous.metrics.speed.maxSpeedMs * kMsToKt;
      topSpeedDeltaKt = currentKt - previousKt;
    }

    String? pbLabel;
    if (hasJumps && isAllTimePb && bestJump != null) {
      final double? previousBest = _previousBestExcluding(
        allSessions,
        sessionId,
      );
      pbLabel = previousBest == null
          ? l10n.sessionNewPbCaption
          : l10n.sessionNewPbDeltaCaption(
              (bestJump.heightM - previousBest).toStringAsFixed(2),
            );
    }

    final UnitFormat units = ref.watch(unitsProvider);
    final List<Widget> tiles = _metricTiles(
      l10n: l10n,
      sport: detail.sport,
      metrics: detail.metrics,
      colors: colors,
      topSpeedDeltaKt: topSpeedDeltaKt,
      units: units,
    );

    final String gearText = _gearCaption(detail.gear);
    final DateTime takeoffAt = bestJump == null
        ? detail.startedAt
        : detail.startedAt.add(Duration(milliseconds: bestJump.tTakeoffMs));

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: KiteSpacing.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              KiteSpacing.s5,
              6,
              KiteSpacing.s5,
              14,
            ),
            child: _Header(
              colors: colors,
              ordinal: ordinal,
              sessionId: sessionId,
              ref: ref,
              spotName: detail.spotName,
              track: detail.track,
              // `_confirm` di `ProposeSpotSheet` fa un `!` non-null sul
              // repository (Task 9): questo bottone è il suo "resta spento
              // offline", altrimenti scatterebbe un null-check a schermo.
              spotProposalAvailable: ref.watch(spotProposalRepositoryProvider) != null,
              startedAt: detail.startedAt,
              durationS: detail.durationS,
              sport: detail.sport,
              deviceModel: detail.deviceModel,
              onBack: () => _goBack(context),
              onMore: () => showSessionMoreSheet(
                context,
                ref,
                sessionId: sessionId,
                published: liveSelf?.publishedAt != null || liveSyncStatus != 'local',
                hasRaw: detail.hasRaw,
              ),
            ),
          ),
          _MapPlate(
            colors: colors,
            track: detail.track,
            jumps: jumps,
            distanceM: detail.metrics.speed.distanceM,
            units: units,
            sport: detail.sport,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              KiteSpacing.s5,
              18,
              KiteSpacing.s5,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hasJumps && bestJump != null) ...[
                  _BestJumpRow(
                    colors: colors,
                    index: bestJumpIndex + 1,
                    takeoffAt: takeoffAt,
                    pbLabel: pbLabel,
                  ),
                  const SizedBox(height: 10),
                  _HeroJumpCard(
                    colors: colors,
                    jump: bestJump,
                    totalJumps: jumps.length,
                    units: units,
                    // push, not go — keeps Session Detail on the stack so
                    // back from Jump Replay returns here.
                    onReplay: () => context.push(
                      KiteRoutes.jumpReplay(sessionId, bestJumpIndex),
                    ),
                    onShowAllJumps: () => _showJumpsSheet(
                      context,
                      colors,
                      jumps,
                      (index) => context.push(
                        KiteRoutes.jumpReplay(sessionId, index),
                      ),
                    ),
                  ),
                ] else
                  _EmptyJumpsCard(
                    colors: colors,
                    jumpsWithoutHeight: detail.metrics.jumpsWithoutHeight,
                  ),
                const SizedBox(height: KiteSpacing.s4),
                _MetricGrid(tiles: tiles),
                const SizedBox(height: KiteSpacing.s2),
                _UpwindRow(colors: colors, upwind: detail.metrics.upwind),
                const SizedBox(height: KiteSpacing.s4),
                _ConditionsRow(
                  colors: colors,
                  gearText: gearText,
                  conditions: detail.conditions,
                ),
                const SizedBox(height: KiteSpacing.s3),
                ToleranceNote.inline(
                  colors: colors,
                  text: windProvenanceNote(
                    l10n,
                    detail.metrics.wind,
                    conditions: detail.conditions,
                  ),
                ),
                const SizedBox(height: KiteSpacing.s2),
                // Canonical copy (ui-spec §2/§4), verbatim default.
                ToleranceNote.inline(colors: colors),
                const SizedBox(height: KiteSpacing.s6),
                _DiarySection(
                  colors: colors,
                  sessionId: sessionId,
                  initialNotes: detail.notes,
                  initialFeeling: liveSelf?.feeling,
                  linkedGearIds: {for (final GearRow g in detail.gear) g.id},
                ),
                const SizedBox(height: KiteSpacing.s6),
                _PublishSection(
                  colors: colors,
                  sessionId: sessionId,
                  visibility: liveVisibility,
                  syncStatus: liveSyncStatus,
                  syncError: liveSyncError,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Pure helpers ────────────────────────────────────────────────────────

/// 1-indexed position of [id] among every local session, oldest first —
/// `null` if [id] isn't (yet) present in [allSessions] (e.g. the detail
/// provider resolved before the list stream's first emission).
/// [allSessions] is sorted newest-first (DAO-side), so this reverses it.
int? _sessionOrdinal(List<SessionListItem> allSessions, String id) {
  final List<SessionListItem> ascending = allSessions.reversed.toList();
  final int idx = ascending.indexWhere((s) => s.id == id);
  return idx == -1 ? null : idx + 1;
}

/// Linear lookup of [id] within [allSessions] — small local list (see
/// `SessionListItem`'s own doc comment: "hundreds, not thousands"), so this
/// mirrors `_previousSession`'s/`_previousBestExcluding`'s existing scan
/// pattern rather than building a lookup map for a single call site.
SessionListItem? _findById(List<SessionListItem> allSessions, String id) {
  for (final SessionListItem s in allSessions) {
    if (s.id == id) return s;
  }
  return null;
}

/// The chronologically-nearest *earlier* session to [detail], regardless of
/// sport — `null` if [detail] is the very first session ever recorded.
SessionListItem? _previousSession(
  List<SessionListItem> allSessions,
  SessionDetail detail,
) {
  SessionListItem? prev;
  for (final s in allSessions) {
    if (s.id == detail.id) continue;
    if (!s.startedAt.isBefore(detail.startedAt)) continue;
    if (prev == null || s.startedAt.isAfter(prev.startedAt)) prev = s;
  }
  return prev;
}

/// Best jump height across every *other* local session — the record this
/// session's own best jump had to beat to become the new all-time PB.
/// `null` if no other session has ever landed a jump.
double? _previousBestExcluding(
  List<SessionListItem> allSessions,
  String sessionId,
) {
  double? best;
  for (final s in allSessions) {
    if (s.id == sessionId) continue;
    for (final j in s.metrics.jumps) {
      if (best == null || j.heightM > best) best = j.heightM;
    }
  }
  return best;
}

String _dateCaption(
  AppLocalizations l10n,
  Locale locale,
  DateTime startedAt,
  int durationS,
) {
  final DateTime end = startedAt.add(Duration(seconds: durationS));
  return l10n.sessionDateCaption(
    KiteFormat.dayMonth(locale, startedAt),
    KiteFormat.hm(startedAt),
    KiteFormat.hm(end),
    l10n.duration(durationS),
  );
}

String _gearCaption(List<GearRow> gear) {
  if (gear.isEmpty) return '—';
  return gear
      .map((g) => '${g.sizeLabel.toUpperCase()} ${g.name.toUpperCase()}')
      .join('\n');
}

// `gradeForLandingG`/`gradeTextColor` now live in `jump_grade.dart`, shared
// with the S4 Jump replay screen (both `session/` files, same A/B/C rule).

/// Da dove viene il vento usato per etichettare le manovre e per la VMG.
/// Mai una direzione senza provenienza, e mai una direzione quando non c'è:
/// se il vento non è noto lo dice, invece di mostrare "gybes" contate su
/// virate qualsiasi (N222).
///
/// [conditions] è lo snapshot meteo della sessione, quello che alimenta il
/// quad WIND/GUST/DIR sopra la nota. Serve a distinguere i due casi che
/// altrimenti dicevano la stessa cosa e ne facevano dire una falsa alla
/// schermata (fix round 1): «del vento non sappiamo niente» e «il vento lo
/// conosciamo — è lì sopra — ma non è stato applicato alle manovre di
/// questa sessione» (sessione pubblicata prima dell'arricchimento, quindi
/// immutabile, o backfill non ancora passato).
String windProvenanceNote(
  AppLocalizations l10n,
  SessionWind? wind, {
  SessionConditions? conditions,
}) {
  if (wind == null) {
    if (conditions != null) {
      return l10n.sessionWindNotAppliedNote(
        conditions.dirDeg,
        conditions.dirLabel,
        conditions.windKn,
      );
    }
    return l10n.sessionWindUnknownNote;
  }
  final int deg = wind.fromDeg.round() % 360;
  return switch (wind.source) {
    WindSource.forecast => l10n.sessionWindForecastNote(deg),
    WindSource.forecastAxis => l10n.sessionWindForecastAxisNote(deg),
  };
}

/// The 2×2 metric grid — ui-spec §3 3.1 + task rule: wing sessions get
/// foil/pump/turn tiles (cyan/wing telemetry), kite sessions swap in
/// jump-focused tiles instead (no foil metrics exist for kite — see
/// `metrics/metrics_engine.dart`: `foil` is only computed when
/// `sport == Sport.wing`). Top speed (+ delta vs the previous session, any
/// sport) is shared by both.
List<Widget> _metricTiles({
  required AppLocalizations l10n,
  required Sport sport,
  required SessionMetrics metrics,
  required KiteColors colors,
  required double? topSpeedDeltaKt,
  required UnitFormat units,
}) {
  final String topSpeed = units.speedMs(metrics.speed.maxSpeedMs);
  final String speedLabel = l10n.metricTopSpeedCaption(units.speedUnit);
  final Widget speedTile = topSpeedDeltaKt == null
      ? MetricTile.plain(colors: colors, value: topSpeed, label: speedLabel)
      : MetricTile.delta(
          colors: colors,
          value: topSpeed,
          label: speedLabel,
          deltaValue: units.speedMs(topSpeedDeltaKt.abs() / kMsToKt),
          deltaDirection: topSpeedDeltaKt >= 0
              ? DeltaDirection.up
              : DeltaDirection.down,
        );

  if (sport == Sport.wing) {
    final FoilMetrics? foil = metrics.foil;
    // `—` quando il foil non è stato misurato (nessuna finestra IMU, o
    // copertura sotto kMinFoilCoverage): una sessione senza dato non ha
    // 0:00 di foil (N319, A50).
    final bool foilMeasured = foil != null && foil.isReliable;
    final String foilValue;
    final String foilLabel;
    if (foilMeasured) {
      final int foilTimeS = foil.foilTimeS;
      foilValue =
          '${foilTimeS ~/ 60}:${(foilTimeS % 60).toString().padLeft(2, '0')}';
      foilLabel = l10n.metricFoilTimeRatioCaption(
        (foil.foilRatio * 100).round(),
      );
    } else {
      foilValue = '—';
      foilLabel = l10n.metricFoilTimeUnknownCaption;
    }

    // Pump rate normalizzato sul tempo in movimento *misurato* (i secondi
    // senza finestra IMU non hanno prodotto burst osservabili, quindi non
    // possono stare al denominatore).
    final String pumpValue = !foilMeasured || foil.measuredMovingS <= 0
        ? '—'
        : (foil.pumpCount / (foil.measuredMovingS / 60)).round().toString();

    // Senza vento reale le virate non sono classificabili: si contano tutte
    // e l'etichetta lo dice (N222). La nota sopra spiega perché.
    //
    // Il gate è il vento, non la presenza di `kind`: le etichette dei blob
    // scritti prima di N222 venivano dalla convenzione `asse+90°`, cioè
    // dalla moneta truccata che questo task toglie di mezzo. (Da E2.7 fix
    // round 1 `SessionMetrics.fromJson` le scarta già in lettura quando
    // manca `wind`; questo gate tiene le due schermate d'accordo comunque,
    // senza dipendere da quel dettaglio del parser.)
    final bool classified = metrics.wind != null;
    final List<Maneuver> turns = classified
        ? metrics.maneuvers
            .where((Maneuver m) => m.kind == ManeuverKind.gybe)
            .toList()
        : metrics.maneuvers;
    final String turnLabel = classified
        ? l10n.metricGybesLandedCaption
        : l10n.metricTurnsLandedCaption;
    // A52: una manovra senza velocità di uscita non è né riuscita né
    // fallita — fuori dal denominatore, non contata come fallimento.
    final List<Maneuver> judged =
        turns.where((Maneuver m) => m.success != null).toList();
    final int landed = judged.where((Maneuver m) => m.success!).length;
    final int totalTurns = judged.length;
    final double turnRatio = totalTurns == 0 ? 0 : landed / totalTurns;

    return [
      MetricTile.plain(colors: colors, value: foilValue, label: foilLabel),
      speedTile,
      MetricTile.plain(
        colors: colors,
        value: pumpValue,
        label: l10n.metricPumpPerMinCaption,
      ),
      MetricTile.progress(
        colors: colors,
        value: totalTurns == 0 ? '—' : '${(turnRatio * 100).round()}',
        unit: totalTurns == 0 ? '' : '%',
        fraction: totalTurns == 0 ? '—' : '$landed/$totalTurns',
        progress: turnRatio,
        label: turnLabel,
      ),
    ];
  }

  // Kite — jump-focused swap (task rule: "kite sessions swap in
  // jump-focused tiles per the sport-colour rule" — no foil/pump/turn data
  // exists for kite sessions, so the grid leans on the jump telemetry the
  // hero card already headlines instead).
  final List<Jump> jumps = metrics.jumps;
  final double avgHeight = jumps.isEmpty
      ? 0
      : jumps.map((j) => j.heightM).reduce((a, b) => a + b) / jumps.length;
  final int cleanCount = jumps
      .where((j) => gradeForLandingG(j.landingPeakG) != JumpGrade.c)
      .length;
  final double cleanRatio = jumps.isEmpty ? 0 : cleanCount / jumps.length;
  final int cleanPct = (cleanRatio * 100).round();

  return [
    MetricTile.plain(
      colors: colors,
      value: '${jumps.length}',
      label: l10n.metricJumpsCaption,
    ),
    speedTile,
    MetricTile.plain(
      colors: colors,
      value: jumps.isEmpty ? '—' : avgHeight.toStringAsFixed(2),
      label: l10n.metricAvgHeightCaption(units.heightUnit),
    ),
    MetricTile.progress(
      colors: colors,
      value: jumps.isEmpty ? '—' : '$cleanPct',
      unit: jumps.isEmpty ? null : '%',
      fraction: '$cleanCount/${jumps.length}',
      progress: cleanRatio,
      label: l10n.metricCleanLandingsCaption,
    ),
  ];
}

// ── Header ──────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  const _Header({
    required this.colors,
    required this.ordinal,
    required this.sessionId,
    required this.ref,
    required this.spotName,
    required this.track,
    required this.spotProposalAvailable,
    required this.startedAt,
    required this.durationS,
    required this.sport,
    required this.deviceModel,
    required this.onBack,
    required this.onMore,
  });

  final KiteColors colors;
  final int? ordinal;
  final String sessionId;

  /// Passato giù dal `ConsumerWidget` padre: qui serve solo dentro
  /// `onPressed` (mai durante `build`, che non è quello dell'owner di
  /// [ref]) per aprire la sheet di proposta e salvare l'arricchimento.
  final WidgetRef ref;
  final String? spotName;

  /// Traccia GPS della sessione: se non vuota, `session_enricher` ha già
  /// provato `nearest()` senza trovare nulla entro 5 km — è il momento con
  /// il dato migliore per proporre lo spot (coordinate vere, zero geocoding).
  final List<TrackPoint> track;

  /// `false` quando `spotProposalRepositoryProvider` è `null` (backend non
  /// configurato): `ProposeSpotSheet._confirm` fa un `!` non-null su quel
  /// provider, quindi il bottone deve restare spento offline, non solo
  /// senza traccia (Task 9's own doc comment lo dà per scontato).
  final bool spotProposalAvailable;
  final DateTime startedAt;
  final int durationS;
  final Sport sport;

  /// Modello del watch che ha registrato; `null` = sconosciuto, e l'header
  /// mostra `—` invece di dichiarare un modello che nessuno ha misurato
  /// (N181).
  final String? deviceModel;
  final VoidCallback onBack;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String? name = spotName;
    final bool hasName = name != null && name.trim().isNotEmpty;
    final String title = hasName ? name : l10n.sessionUnnamedSpot;
    final bool canProposeSpot = !hasName && track.isNotEmpty && spotProposalAvailable;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  BackChevron(colors: colors, onTap: onBack, size: 26),
                  const SizedBox(width: 8),
                  MonoLabel(
                    ordinal == null
                        ? l10n.sessionCaption
                        : l10n.sessionOrdinalCaption(ordinal!),
                    color: colors.textTertiary,
                    uppercase: false,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // `session_enricher` ha già provato `nearest()` e non ha
              // trovato nulla entro 5 km: la sessione è su un posto reale
              // che il database non conosce. È il momento con il dato
              // migliore — coordinate GPS vere, nessun geocoding di mezzo.
              canProposeSpot
                  ? KiteOutlineButton(
                      key: const ValueKey('session-name-spot'),
                      colors: colors,
                      label: l10n.spotSessionUnknownCta,
                      onPressed: () async {
                        // Stesso gate `ensureSignedIn` di `_changeVisibility`
                        // qui sopra: la proposta è un insert che pretende
                        // `auth.uid()`, un guest qui finirebbe altrimenti in
                        // un 42501 muto dentro `ProposeSpotSheet._confirm`.
                        if (!await ensureSignedIn(context, ref) || !context.mounted) return;
                        final TrackPoint firstPoint = track.first;
                        final SpotInfo? created = await showProposeSpotSheet(
                          context,
                          ref,
                          initialName: '',
                          lat: firstPoint.lat,
                          lon: firstPoint.lon,
                        );
                        if (created != null && context.mounted) {
                          await ref.read(syncServiceProvider)?.saveEnrichment(
                            sessionId,
                            spotId: created.id,
                            spotName: created.name,
                          );
                          if (!context.mounted) return;
                          // `sessionDetailProvider` è one-shot (letto una
                          // volta all'apertura): senza invalidarlo l'header
                          // continuerebbe a offrire lo stesso bottone dopo
                          // aver appena salvato lo spot.
                          ref.invalidate(sessionDetailProvider(sessionId));
                        }
                      },
                    )
                  : KiteScreenTitle(
                      title,
                      color: colors.textPrimary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
              const SizedBox(height: 6),
              Text(
                _dateCaption(
                  l10n,
                  Localizations.localeOf(context),
                  startedAt,
                  durationS,
                ),
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w400,
                  fontSize: 11.5,
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              button: true,
              label: l10n.a11yMore,
              child: InkWell(
                key: const ValueKey('session-more-button'),
                onTap: onMore,
                child: SizedBox(width: 48, height: 48, child: Center(child: KiteIcon.more(color: colors.textSecondary, size: 18))),
              ),
            ),
            _SportBadge(colors: colors, sport: sport),
            const SizedBox(height: 6),
            Text(
              key: const ValueKey('session-device-model'),
              deviceModel?.toUpperCase() ?? '—',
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
    );
  }
}

class _SportBadge extends StatelessWidget {
  const _SportBadge({required this.colors, required this.sport});

  final KiteColors colors;
  final Sport sport;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool isWing = sport == Sport.wing;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        // Badge di sola lettura (nessun gesture sopra): il bordo è decorativo,
        // quindi `hairline` — `hairlineStrong` è riservato ai confini dei
        // controlli interattivi (WCAG 1.4.11).
        border: Border.all(color: isWing ? colors.measure : colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r1),
      ),
      child: Text(
        sport.label(l10n),
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontWeight: FontWeight.w600,
          fontSize: 9,
          letterSpacing: 0.12 * 9,
          color: isWing ? colors.measure : colors.textSecondary,
        ),
      ),
    );
  }
}

// ── Map plate ───────────────────────────────────────────────────────────

enum _MapMode { speed, foil }

/// Full-bleed track map — ui-spec §2 "Map overlays" + §3 3.1. Stateful only
/// for the local SPEED/FOIL toggle; everything it draws comes from the real
/// `track`/`jumps`/`distanceM` passed in.
class _MapPlate extends StatefulWidget {
  const _MapPlate({
    required this.colors,
    required this.track,
    required this.jumps,
    required this.distanceM,
    required this.units,
    required this.sport,
  });

  final KiteColors colors;
  final List<TrackPoint> track;
  final List<Jump> jumps;
  final double distanceM;
  final UnitFormat units;
  final Sport sport;

  @override
  State<_MapPlate> createState() => _MapPlateState();
}

class _MapPlateState extends State<_MapPlate> {
  _MapMode _mode = _MapMode.speed;

  /// Sottocampionamento ricalcolato solo quando cambia l'istanza della
  /// traccia, mai a ogni build (e quindi mai a ogni frame di scroll).
  List<TrackPoint>? _plottedSource;
  List<TrackPoint> _plotted = const <TrackPoint>[];

  /// Punti di stacco dei salti, calcolati sulla traccia **intera** (fix round
  /// 1: sulla sottocampionata il marker scivolava fino a mezzo passo di
  /// campionamento dal takeoff reale). Memoizzati come il sottocampionamento.
  List<Jump>? _jumpSource;
  List<TrackPoint> _jumpPoints = const <TrackPoint>[];

  void _rebuildPlot() {
    if (identical(_plottedSource, widget.track) &&
        identical(_jumpSource, widget.jumps)) {
      return;
    }
    if (!identical(_plottedSource, widget.track)) {
      _plottedSource = widget.track;
      _plotted = subsampleTrack(widget.track);
    }
    _jumpSource = widget.jumps;
    _jumpPoints = jumpTakeoffPoints(widget.track, widget.jumps);
  }

  List<TrackPoint> get _plottedTrack {
    _rebuildPlot();
    return _plotted;
  }

  List<TrackPoint> get _jumpTakeoffPoints {
    _rebuildPlot();
    return _jumpPoints;
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = widget.colors;
    final bool hasTrack = widget.track.length >= 2;
    final int jumpCount = widget.jumps.length;
    final String distanceLabel =
        '${widget.units.distanceM(widget.distanceM)} ${widget.units.distanceUnit}';

    return Container(
      // ui-spec §3 3.1's map-plate mockup literal is 170px, not 200px.
      height: 170,
      color: colors.bgMap,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _GridPainter(color: colors.hairlineSubtle),
            ),
          ),
          if (hasTrack)
            Positioned.fill(
              // N254: senza questo confine `_RenderSingleChildViewport`
              // marca l'intero sottoalbero come "needs paint" a ogni frame
              // di scroll e il painter riesegue `paint()` per intero,
              // qualunque cosa dica `shouldRepaint`.
              child: RepaintBoundary(
                key: const ValueKey('sessionTrackPlate'),
                child: CustomPaint(
                  isComplex: true,
                  willChange: false,
                  painter: _TrackPainter(
                    // Sottocampionata: un plate da 170px non può mostrare
                    // più di ~400 segmenti (N254).
                    track: _plottedTrack,
                    // I marker no: posizione presa dalla traccia intera.
                    jumpPoints: _jumpTakeoffPoints,
                    mode: _mode,
                    trackColor: colors.measure,
                    offColor: colors.textTertiary,
                    jumpColor: colors.signal,
                    startColor: colors.textPrimary,
                    // Decorative track-scale tick, not a control boundary —
                    // [hairline] (fix round 1, N292 review: this line drew
                    // 3.2x heavier in light theme with no test covering it).
                    scaleColor: colors.hairline,
                    scaleLabelColor: colors.textTertiary,
                    // N280: la label della scala passa da `TextPainter`, che
                    // ignora il textScaler dell'albero.
                    textScale: MediaQuery.textScalerOf(context).scale(1),
                  ),
                ),
              ),
            )
          else
            Center(
              child: Text(
                l10n.sessionNoGpsTrack,
                style: KiteText.note(color: colors.textTertiary),
              ),
            ),
          if (hasTrack) ...[
            Positioned(
              left: 14,
              bottom: 12,
              child: _MapPill(
                colors: colors,
                // Trailing `▲` glyph — ui-spec §3 3.1's mockup literal for
                // this pill.
                text: l10n.sessionMapPillCaption(
                  distanceLabel,
                  l10n.sessionJumps(jumpCount),
                ),
              ),
            ),
            Positioned(
              right: 14,
              bottom: 12,
              child: Row(
                children: [
                  _ToggleChip(
                    colors: colors,
                    label: l10n.mapModeSpeedCaption,
                    active: _mode == _MapMode.speed,
                    onTap: () => setState(() => _mode = _MapMode.speed),
                  ),
                  // Foil esiste solo per il wing (`metrics_engine.dart`,
                  // `foil: payload.summary.sport == Sport.wing ? ... : null`):
                  // per il kite il toggle non avrebbe un dato dietro (N87).
                  if (widget.sport == Sport.wing) ...[
                    const SizedBox(width: 6),
                    _ToggleChip(
                      colors: colors,
                      label: l10n.mapModeFoilCaption,
                      active: _mode == _MapMode.foil,
                      onTap: () => setState(() => _mode = _MapMode.foil),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MapPill extends StatelessWidget {
  const _MapPill({required this.colors, required this.text});

  final KiteColors colors;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: colors.bgInk.withValues(alpha: 0.82),
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r1),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontWeight: FontWeight.w500,
          fontSize: 9,
          letterSpacing: 0.1 * 9,
          color: colors.textSecondary,
        ),
      ),
    );
  }
}

class _ToggleChip extends StatelessWidget {
  const _ToggleChip({
    required this.colors,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final KiteColors colors;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: active,
      label: label,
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
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: colors.bgInk.withValues(alpha: 0.82),
                border: Border.all(color: colors.hairline),
                borderRadius: BorderRadius.circular(KiteRadii.r1),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w500,
                  fontSize: 9,
                  color: active ? colors.textPrimary : colors.textTertiary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  const _GridPainter({required this.color});

  final Color color;
  static const double _cell = 28;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += _cell) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += _cell) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter oldDelegate) =>
      color != oldDelegate.color;
}

/// Track polyline + jump/start dots + scale bar — normalized (non
/// geo-accurate) equirectangular projection over the track's own bounding
/// box, same simplification `home_screen.dart`'s `_SessionMapPainter` uses
/// for its sparkline (a small map plate has no room for a true projection
/// either way). SPEED mode draws a single uniform-cyan path (matches the
/// mockup default). FOIL mode recolors each real segment by whether that
/// point's *actual recorded* speed clears [kFoilMinSpeedMs] — genuine
/// per-point telemetry already in `track`, not a fabricated "on foil" flag
/// the DB doesn't capture.
class _TrackPainter extends CustomPainter {
  _TrackPainter({
    required this.track,
    required this.jumpPoints,
    required this.mode,
    required this.trackColor,
    required this.offColor,
    required this.jumpColor,
    required this.startColor,
    required this.scaleColor,
    required this.scaleLabelColor,
    required this.textScale,
  });

  /// Già sottocampionata dal chiamante (`_MapPlateState._plottedTrack`):
  /// serve solo a disegnare la polilinea.
  final List<TrackPoint> track;

  /// Punti di stacco già risolti sulla traccia **intera**
  /// (`jumpTakeoffPoints`), non su [track]: un marker fattuale non può
  /// scivolare sul punto sottocampionato più vicino.
  final List<TrackPoint> jumpPoints;
  final _MapMode mode;
  final Color trackColor;
  final Color offColor;
  final Color jumpColor;
  final Color startColor;
  final Color scaleColor;
  final Color scaleLabelColor;

  /// Dynamic Type del contesto: `TextPainter` non lo legge da solo.
  final double textScale;

  static const double _pad = 16;
  static const double _scaleBarPx = 50;

  /// Memo dell'etichetta di scala: il layout di un `TextPainter` è la parte
  /// cara e dipende solo dal testo (colore e scala sono già nella chiave).
  String? _scaleKey;
  TextPainter? _scalePainter;

  @override
  void paint(Canvas canvas, Size size) {
    if (track.length < 2) return;

    double minLat = track.first.lat, maxLat = track.first.lat;
    double minLon = track.first.lon, maxLon = track.first.lon;
    // I punti di stacco entrano nel bounding box: vengono dalla traccia
    // intera, quindi possono cadere appena fuori da quella disegnata e
    // finirebbero sopra il padding del plate.
    for (final TrackPoint p in track.followedBy(jumpPoints)) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }
    final double latSpan = (maxLat - minLat).abs() < 1e-9
        ? 1e-9
        : maxLat - minLat;
    final double lonSpan = (maxLon - minLon).abs() < 1e-9
        ? 1e-9
        : maxLon - minLon;

    // Una sola proiezione per paint, riusata da polilinea, salti e start.
    Offset project(TrackPoint p) => Offset(
      _pad + ((p.lon - minLon) / lonSpan) * (size.width - 2 * _pad),
      _pad + (1 - (p.lat - minLat) / latSpan) * (size.height - 2 * _pad),
    );
    final List<Offset> pts = <Offset>[
      for (final TrackPoint p in track) project(p),
    ];

    if (mode == _MapMode.speed) {
      final Path path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      canvas.drawPath(path, _strokePaint(trackColor));
    } else {
      // Due soli Path (on/off foil) invece di un `Paint` + `drawLine` per
      // segmento (N254).
      final Path onFoil = Path();
      final Path offFoil = Path();
      for (var i = 1; i < pts.length; i++) {
        final Path target = track[i].speedMs >= kFoilMinSpeedMs
            ? onFoil
            : offFoil;
        target
          ..moveTo(pts[i - 1].dx, pts[i - 1].dy)
          ..lineTo(pts[i].dx, pts[i].dy);
      }
      canvas.drawPath(offFoil, _strokePaint(offColor));
      canvas.drawPath(onFoil, _strokePaint(trackColor));
    }

    final Paint jumpPaint = Paint()..color = jumpColor;
    for (final TrackPoint p in jumpPoints) {
      canvas.drawCircle(project(p), 4, jumpPaint);
    }
    canvas.drawCircle(pts.first, 3.5, Paint()..color = startColor);

    // Scale bar — top-right, real geographic width of this track's own
    // bounding box (haversine across it at its vertical midpoint), the same
    // straight-chord simplification `metrics/speed_stats.dart`'s distance
    // accumulation already makes per segment.
    final double midLat = (minLat + maxLat) / 2;
    final double widthM = haversineM(midLat, minLon, midLat, maxLon);
    final double contentWidthPx = size.width - 2 * _pad;
    if (widthM > 0 && contentWidthPx > 0) {
      final double meters = (widthM / contentWidthPx) * _scaleBarPx;
      final String label = meters >= 1000
          ? '${(meters / 1000).toStringAsFixed(1)} KM'
          : '${meters.round()} M';
      final double right = size.width - 14;
      const double top = 14;
      canvas.drawLine(
        Offset(right - _scaleBarPx, top),
        Offset(right, top),
        Paint()
          ..color = scaleColor
          ..strokeWidth = 1,
      );
      final TextPainter tp = _scaleLabelPainter(label);
      tp.paint(canvas, Offset(right - tp.width, top + 4));
    }
  }

  Paint _strokePaint(Color color) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  TextPainter _scaleLabelPainter(String label) {
    final String key = '$label|${scaleLabelColor.toARGB32()}|$textScale';
    final TextPainter? cached = _scalePainter;
    if (cached != null && _scaleKey == key) return cached;
    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontSize: 9 * textScale,
          color: scaleLabelColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    _scaleKey = key;
    _scalePainter = tp;
    return tp;
  }

  @override
  bool shouldRepaint(covariant _TrackPainter oldDelegate) =>
      !identical(track, oldDelegate.track) ||
      !identical(jumpPoints, oldDelegate.jumpPoints) ||
      mode != oldDelegate.mode ||
      trackColor != oldDelegate.trackColor ||
      offColor != oldDelegate.offColor ||
      textScale != oldDelegate.textScale;
}

// ── Best jump row + hero card ───────────────────────────────────────────

class _BestJumpRow extends StatelessWidget {
  const _BestJumpRow({
    required this.colors,
    required this.index,
    required this.takeoffAt,
    required this.pbLabel,
  });

  final KiteColors colors;
  final int index;
  final DateTime takeoffAt;
  final String? pbLabel;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String hm = KiteFormat.hm(takeoffAt);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: MonoLabel(
            l10n.sessionBestJumpCaption(index, hm),
            uppercase: false,
            color: colors.textTertiary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (pbLabel != null) ...[
          const SizedBox(width: 8),
          Flexible(
            child: MonoLabel(
              pbLabel!,
              uppercase: false,
              color: colors.signal,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ],
    );
  }
}

TextStyle _heroHeightStyle(Color color) => TextStyle(
  fontFamily: 'IBMPlexMono',
  fontWeight: FontWeight.w600,
  fontSize: 56,
  height: 0.84,
  letterSpacing: -0.05 * 56,
  color: color,
  fontFeatures: const [FontFeature.tabularFigures()],
);

class _HeroJumpCard extends StatelessWidget {
  const _HeroJumpCard({
    required this.colors,
    required this.jump,
    required this.totalJumps,
    required this.onReplay,
    required this.onShowAllJumps,
    required this.units,
  });

  final KiteColors colors;
  final Jump jump;
  final int totalJumps;
  final VoidCallback onReplay;
  final VoidCallback onShowAllJumps;
  final UnitFormat units;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final JumpGrade grade = gradeForLandingG(jump.landingPeakG);
    final Color gradeColor = gradeTextColor(grade, colors);

    return ClipRRect(
      borderRadius: BorderRadius.circular(KiteRadii.r3),
      child: KiteCard(
        colors: colors,
        // Hero-card border is always amber — baseline component styling
        // (ui-spec §2), not itself the PB signal (the PB tag/amber delta
        // sit in `_BestJumpRow` above; "One amber: PB elements only (or the
        // REPLAY primary when no PB on screen)" per the task brief — this
        // hero chrome + the REPLAY CTA below are the accepted always-amber
        // cluster the mock itself draws unconditionally).
        accentColor: colors.signal.withValues(alpha: 0.4),
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    flex: 4,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // A77: un'altezza a due cifre (o il Dynamic Type)
                        // faceva sforare il numerale da 56px fuori dalla
                        // card. Ora si rimpicciolisce invece di tagliarsi.
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.bottomLeft,
                          child: Text(
                            units.height(jump.heightM),
                            style: _heroHeightStyle(colors.signal),
                          ),
                        ),
                        const SizedBox(height: 7),
                        MonoLabel(
                          l10n.metricHeightUnitCaption(units.heightUnit),
                          uppercase: false,
                          color: colors.textMuted,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Flexible(
                    flex: 3,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 100),
                      child: SizedBox(
                        height: 56,
                        child: SparkArc(color: colors.measure, showApexDot: true),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Flexible(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              (jump.airtimeMs / 1000).toStringAsFixed(2),
                              style: TextStyle(
                                fontFamily: 'IBMPlexMono',
                                fontWeight: FontWeight.w600,
                                fontSize: 20,
                                color: colors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            MonoLabel(
                              l10n.metricAirtimeSecondsCaption,
                              uppercase: false,
                              color: colors.textTertiary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              grade.name.toUpperCase(),
                              style: TextStyle(
                                fontFamily: 'IBMPlexMono',
                                fontWeight: FontWeight.w600,
                                fontSize: 20,
                                color: gradeColor,
                              ),
                            ),
                            const SizedBox(height: 4),
                            MonoLabel(
                              l10n.metricLandingCaption,
                              uppercase: false,
                              color: colors.textTertiary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Container(height: 1, color: colors.hairline),
            SizedBox(
              height: 48,
              child: Row(
                children: [
                  Expanded(
                    child: Material(
                      color: colors.signal,
                      child: InkWell(
                        onTap: onReplay,
                        child: Center(
                          child: Text(
                            l10n.sessionReplayCta,
                            style: TextStyle(
                              fontFamily: 'IBMPlexMono',
                              fontWeight: FontWeight.w600,
                              fontSize: 10,
                              letterSpacing: 0.14 * 10,
                              color: colors.onSignal,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Container(width: 1, height: 48, color: colors.hairline),
                  Expanded(
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: onShowAllJumps,
                        child: Center(
                          child: Text(
                            l10n.sessionAllJumps(totalJumps),
                            style: TextStyle(
                              fontFamily: 'IBMPlexMono',
                              fontWeight: FontWeight.w600,
                              fontSize: 10,
                              letterSpacing: 0.14 * 10,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyJumpsCard extends StatelessWidget {
  const _EmptyJumpsCard({required this.colors, this.jumpsWithoutHeight = 0});

  final KiteColors colors;

  /// N317: salti realmente rilevati ma senza altezza misurabile. Diverso da
  /// "nessun salto": va detto, con il motivo e senza inventare un numero.
  final int jumpsWithoutHeight;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool measured = jumpsWithoutHeight == 0;
    return KiteCard(
      colors: colors,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                measured
                    ? l10n.sessionNoJumps
                    : l10n.sessionJumpsWithoutHeight(jumpsWithoutHeight),
                textAlign: TextAlign.center,
                style: KiteText.note(color: colors.textTertiary),
              ),
              if (!measured) ...[
                const SizedBox(height: 6),
                Text(
                  l10n.sessionEnableMotionFitness,
                  textAlign: TextAlign.center,
                  style: KiteText.note(color: colors.textTertiary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ── All-jumps sheet ─────────────────────────────────────────────────────

void _showJumpsSheet(
  BuildContext context,
  KiteColors colors,
  List<Jump> jumps,
  void Function(int index) onSelect,
) {
  unawaited(showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.bgRaised,
    // A21: senza questo il foglio è alto al massimo metà schermo e il
    // contenuto oltre l'ottavo salto viene clippato in silenzio.
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) {
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
          ),
          child: Padding(
            padding: const EdgeInsets.all(KiteSpacing.s5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MonoLabel(
                  AppLocalizations.of(
                    sheetContext,
                  ).sessionAllJumps(jumps.length),
                  color: colors.textMuted,
                  uppercase: false,
                ),
                const SizedBox(height: KiteSpacing.s4),
                // `Flexible` + `ListView`: la lista prende lo spazio che
                // resta e scrolla; le righe sono costruite pigramente, non
                // tutte e N in anticipo.
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: jumps.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: KiteSpacing.s2),
                    itemBuilder: (BuildContext context, int i) => _JumpRow(
                      colors: colors,
                      rank: i + 1,
                      jump: jumps[i],
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        onSelect(i);
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  ));
}

class _JumpRow extends StatelessWidget {
  const _JumpRow({
    required this.colors,
    required this.rank,
    required this.jump,
    required this.onTap,
  });

  final KiteColors colors;
  final int rank;
  final Jump jump;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final JumpGrade grade = gradeForLandingG(jump.landingPeakG);
    return Semantics(
      button: true,
      label: AppLocalizations.of(context).a11yJumpRow(rank, jump.heightM.toStringAsFixed(2)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KiteRadii.r2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: Text(
                    '#$rank',
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w500,
                      fontSize: 11,
                      color: colors.textMuted,
                    ),
                  ),
                ),
                SizedBox(
                  width: 34,
                  height: 20,
                  child: SparkArc(color: colors.signal, strokeWidth: 1.2),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${jump.heightM.toStringAsFixed(2)} M',
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                Text(
                  '${(jump.airtimeMs / 1000).toStringAsFixed(2)} S',
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: 11,
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(width: 10),
                GradeBadge(colors: colors, grade: grade),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Metric grid ─────────────────────────────────────────────────────────

class _MetricGrid extends StatelessWidget {
  const _MetricGrid({required this.tiles});

  /// Exactly 4 tiles, in 2×2 reading order (ui-spec §3 3.1).
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: tiles[0]),
            const SizedBox(width: KiteSpacing.s2),
            Expanded(child: tiles[1]),
          ],
        ),
        const SizedBox(height: KiteSpacing.s2),
        Row(
          children: [
            Expanded(child: tiles[2]),
            const SizedBox(width: KiteSpacing.s2),
            Expanded(child: tiles[3]),
          ],
        ),
      ],
    );
  }
}

// ── Upwind row ──────────────────────────────────────────────────────────

/// VMG e angolo al vento (spec §3, Must). Due tile a `—` quando la bolina
/// non è misurata: senza vento reale o senza tratti di bolina sostenuti la
/// metrica non esiste, e uno zero sarebbe una VMG nulla inventata (N223).
class _UpwindRow extends StatelessWidget {
  const _UpwindRow({required this.colors, required this.upwind});

  final KiteColors colors;
  final UpwindStats? upwind;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final UpwindStats? u = upwind;
    // Stessa regola del motore: `UpwindStats.isReliable` è l'unica soglia di
    // onestà della bolina, condivisa fra persistenza e visualizzazione.
    final bool measured = u != null && u.isReliable;
    return Row(
      children: [
        Expanded(
          child: MetricTile.plain(
            colors: colors,
            value: measured ? (u.vmgMs * kMsToKt).toStringAsFixed(1) : '—',
            label: l10n.metricUpwindVmgCaption,
          ),
        ),
        const SizedBox(width: KiteSpacing.s2),
        Expanded(
          child: MetricTile.plain(
            colors: colors,
            value: measured ? '${u.avgAngleDeg.round()}' : '—',
            label: l10n.metricUpwindAngleCaption,
          ),
        ),
      ],
    );
  }
}

// ── Conditions row ──────────────────────────────────────────────────────

class _ConditionsRow extends StatelessWidget {
  const _ConditionsRow({required this.colors, required this.gearText, required this.conditions});

  final KiteColors colors;
  final String gearText;

  /// `null` finché nessuno snapshot è stato catturato per questa sessione —
  /// le quattro celle restano `—` (data honesty), senza più promettere che
  /// "arriverà con il forecast sync".
  final SessionConditions? conditions;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final SessionConditions? c = conditions;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // A107: le quattro celle si stringono a loro volta — a 375pt con
          // Dynamic Type la fila di quad non entra nella metà che le tocca.
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: _ConditionCell(
                    colors: colors,
                    label: l10n.conditionWindCaption,
                    value: c?.windKn.toString(),
                  ),
                ),
                const SizedBox(width: 18),
                Flexible(
                  child: _ConditionCell(
                    colors: colors,
                    label: l10n.conditionGustCaption,
                    value: c?.gustKn.toString(),
                  ),
                ),
                const SizedBox(width: 18),
                Flexible(
                  child: _ConditionCell(
                    colors: colors,
                    label: l10n.conditionDirCaption,
                    value: c?.dirLabel,
                  ),
                ),
                const SizedBox(width: 18),
                Flexible(
                  child: _ConditionCell(
                    colors: colors,
                    label: l10n.conditionAirCaption,
                    value: c?.tempC == null ? null : '${c!.tempC}°',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // A107: il nome di un gear lungo spingeva la riga fuori dal
          // riquadro. Ora si spezza su tre righe e poi ellissizza.
          Flexible(
            child: Text(
              gearText,
              textAlign: TextAlign.right,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'IBMPlexMono',
                fontWeight: FontWeight.w400,
                fontSize: 9,
                height: 1.4,
                color: colors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Una cella WIND/GUST/DIR/AIR — [value] `null` ⇒ `—`, mai un numero inventato.
class _ConditionCell extends StatelessWidget {
  const _ConditionCell({required this.colors, required this.label, this.value});

  final KiteColors colors;
  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value ?? '—',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontWeight: FontWeight.w600,
            fontSize: 13,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: value == null ? colors.textTertiary : colors.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontWeight: FontWeight.w400,
            fontSize: 9,
            color: colors.textTertiary,
          ),
        ),
      ],
    );
  }
}

// ── Publish (T9 — sync engine) ─────────────────────────────────────────────

/// `private`/`followers`/`public` in `Sessions.visibility`'s own order —
/// [SyncApi]/the server expect these exact lowercase strings, never the
/// Italian labels below.
const List<String> kVisibilityValues = ['private', 'followers', 'public'];

/// A23: una sessione mai pubblicata ha `visibility: 'private'` solo per il
/// default di colonna (`Sessions.visibility`), non per una scelta
/// dell'utente. Preselezionare "Privata" faceva pubblicare sessioni che
/// consumano banda e quota ma non compaiono né in feed né in classifica
/// (RLS). Il default di prodotto è "Follower": condivide, resta ristretto.
/// Vale solo quando in Profilo non è stata scelta una privacy di default
/// (A75): una "Privata" scelta davvero resta rispettata.
///
/// È l'indice di [kDefaultVisibility] in [kVisibilityValues] — la stessa
/// risposta che Profilo mostra ed export scrive (fix round 1: prima Profilo
/// dichiarava PRIVATE mentre il selettore partiva da Follower). Il test
/// `A23: il default … è lo stesso che il Profilo dichiara` tiene le due
/// costanti allineate.
const int kPublishDefaultVisibilityIndex = 1;

/// Didascalia sotto il selettore: dice cosa vede chi, per ciascuna opzione.
/// Uno `switch` sul valore wire, mai una lista const di stringhe: la copy
/// sta nell'ARB (E7.5).
String visibilityNote(AppLocalizations l10n, String value) => switch (value) {
  'private' => l10n.visibilityPrivateNote,
  'followers' => l10n.visibilityFollowersNote,
  'public' => l10n.visibilityPublicNote,
  _ => '',
};

/// Publish CTA + visibility picker + sync status row — copy from
/// AppLocalizations (E7), mono uppercase labels matching the rest of this
/// screen. One-amber rule: this screen's amber is already spent on the hero
/// jump card above (accent border + REPLAY fill), so the publish CTA is
/// [KiteOutlineButton] — outline, never [colors.signal] — and the status row
/// below reuses existing tokens only ([colors.ok] for "synced", the same
/// green dot idiom `profile_screen.dart`'s account row uses; [colors.
/// textTertiary] for "queued" — no new colour is introduced).
// ── Diario (A16 — notes / feeling / gear) ──────────────────────────────────

/// Note, sensazione e attrezzatura della sessione: i tre campi che la spec
/// elenca fra i Must (§3) e che finora nessuna schermata scriveva
/// (`SessionDao.updateMeta` era senza chiamanti). Il salvataggio passa da
/// [saveSessionMeta], che con backend configurato accoda anche la sync per
/// una sessione già pubblicata.
class _DiarySection extends ConsumerStatefulWidget {
  const _DiarySection({
    required this.colors,
    required this.sessionId,
    required this.initialNotes,
    required this.initialFeeling,
    required this.linkedGearIds,
  });

  final KiteColors colors;
  final String sessionId;
  final String? initialNotes;
  final int? initialFeeling;
  final Set<String> linkedGearIds;

  @override
  ConsumerState<_DiarySection> createState() => _DiarySectionState();
}

class _DiarySectionState extends ConsumerState<_DiarySection> {
  late final TextEditingController _notes =
      TextEditingController(text: widget.initialNotes ?? '');
  late int? _feeling = widget.initialFeeling;
  late Set<String> _gear = Set.of(widget.linkedGearIds);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await saveSessionMeta(
        ref,
        widget.sessionId,
        notes: _notes.text.trim(),
        feeling: _feeling,
        // Il chip si deseleziona: senza questo flag `feeling: null` vorrebbe
        // dire "non toccare" e la sensazione non sarebbe mai togliibile
        // (review E4.5 round 1, rilievo 2).
        clearFeeling: _feeling == null,
        gearIds: _gear.toList(),
      );
    } catch (e, st) {
      KiteLog.w(
        'session_detail',
        'saveSessionMeta(${widget.sessionId}) fallita',
        error: e,
        stackTrace: st,
      );
      if (mounted) {
        setState(
          () => _error = AppLocalizations.of(context).errorSaveFailedRetry,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = widget.colors;
    final List<GearRollupItem> quiver = ref.watch(gearRollupProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MonoLabel(
          l10n.sessionDiaryCaption,
          color: colors.textTertiary,
          uppercase: false,
        ),
        const SizedBox(height: 10),
        MonoLabel(
          l10n.sessionDiaryFeelingCaption,
          color: colors.textMuted,
          uppercase: false,
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          children: [
            for (int f = 1; f <= 5; f++)
              _ChipTapTarget(
                key: ValueKey('diary-feeling-$f'),
                semanticsLabel: l10n.a11yFeeling(f),
                selected: _feeling == f,
                onTap: () => setState(() => _feeling = _feeling == f ? null : f),
                child: KiteChip(colors: colors, label: '$f', selected: _feeling == f),
              ),
          ],
        ),
        const SizedBox(height: 12),
        MonoLabel(
          l10n.sessionDiaryNotesCaption,
          color: colors.textMuted,
          uppercase: false,
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            border: Border.all(color: colors.hairline),
            borderRadius: BorderRadius.circular(KiteRadii.r2),
          ),
          child: TextField(
            key: const ValueKey('diary-notes-field'),
            controller: _notes,
            maxLines: 3,
            maxLength: 500,
            style: TextStyle(
              fontFamily: 'Archivo',
              fontSize: 13.5,
              color: colors.textPrimary,
            ),
            decoration: InputDecoration(
              isDense: true,
              counterText: '',
              border: InputBorder.none,
              hintText: l10n.sessionDiaryNotesHint,
              hintStyle: TextStyle(
                fontFamily: 'Archivo',
                fontSize: 13.5,
                color: colors.textTertiary,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        MonoLabel(
          l10n.sessionDiaryGearCaption,
          color: colors.textMuted,
          uppercase: false,
        ),
        const SizedBox(height: 6),
        if (quiver.isEmpty)
          Text(
            l10n.sessionDiaryNoGear,
            style: KiteText.note(color: colors.textTertiary),
          )
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final GearRollupItem item in quiver)
                _ChipTapTarget(
                  key: ValueKey('diary-gear-${item.gear.id}'),
                  semanticsLabel: l10n.gearNameSize(
                    item.gear.name,
                    item.gear.sizeLabel,
                  ),
                  selected: _gear.contains(item.gear.id),
                  onTap: () => setState(() {
                    _gear = _gear.contains(item.gear.id)
                        ? (_gear..remove(item.gear.id))
                        : (_gear..add(item.gear.id));
                  }),
                  child: KiteChip(
                    colors: colors,
                    label: l10n.gearNameSize(
                      item.gear.name,
                      item.gear.sizeLabel,
                    ),
                    selected: _gear.contains(item.gear.id),
                  ),
                ),
            ],
          ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: KiteText.note(color: colors.alert)),
        ],
        const SizedBox(height: 12),
        KiteOutlineButton(
          key: const ValueKey('diary-save-button'),
          colors: colors,
          label: _saving ? l10n.sessionDiarySaving : l10n.sessionDiarySave,
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }
}

/// Porta un [KiteChip] al tap target minimo di ui-spec §4 (48×48) anche in
/// *larghezza*: da E6.16 il chip di fondazione garantisce da sé i 48 px di
/// altezza, ma una cifra da 9.5 px resta larga ~29 px, e qui i chip sono il
/// comando principale del diario, non un filtro secondario.
///
/// Il gesto sta sul box esterno (opaco, così l'intera area conta) e il chip
/// resta puramente visivo: nessun `onTap`, nessun secondo bersaglio annidato.
/// La `key` sta qui e non sul chip, così i test toccano l'area vera.
class _ChipTapTarget extends StatelessWidget {
  const _ChipTapTarget({
    super.key,
    required this.child,
    required this.onTap,
    required this.selected,
    required this.semanticsLabel,
  });

  static const double minTapTarget = 48;

  final Widget child;
  final VoidCallback onTap;
  final bool selected;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      // E6.16 — [KiteChip] dichiara ora un proprio nodo `button + selected`:
      // senza `excludeSemantics` VoiceOver leggerebbe due volte lo stesso
      // chip, la seconda come un bottone inattivabile. Escludendo i figli si
      // perde anche la loro `onTap`, che va quindi ridichiarata qui.
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: minTapTarget,
            minHeight: minTapTarget,
          ),
          child: Center(widthFactor: 1, heightFactor: 1, child: child),
        ),
      ),
    );
  }
}

class _PublishSection extends ConsumerStatefulWidget {
  const _PublishSection({
    required this.colors,
    required this.sessionId,
    required this.visibility,
    required this.syncStatus,
    this.syncError,
  });

  final KiteColors colors;
  final String sessionId;
  final String visibility;
  final String syncStatus;
  final String? syncError;

  @override
  ConsumerState<_PublishSection> createState() => _PublishSectionState();
}

class _PublishSectionState extends ConsumerState<_PublishSection> {
  int _segmentIndex = 0;
  bool _submitting = false;
  bool _changingVisibility = false;

  @override
  void initState() {
    super.initState();
    // Già pubblicata: mostra la visibilità reale della riga. Mai
    // pubblicata: la privacy di default (A75) — scelta in Profilo, oppure
    // `kDefaultVisibility` se nessuna scelta è mai stata fatta (A23) — mai
    // il `private` che la colonna si porta dietro da sola.
    final bool neverPublished = widget.syncStatus == 'local';
    _segmentIndex = _indexForVisibility(
      neverPublished
          ? ref.read(preferencesProvider).defaultVisibility
          : widget.visibility,
    );
  }

  int _indexForVisibility(String visibility) {
    final int i = kVisibilityValues.indexOf(visibility);
    return i < 0 ? 0 : i;
  }

  @override
  void didUpdateWidget(_PublishSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    // La riga arriva da uno stream: dopo il salvataggio la nuova visibilità
    // rientra da qui. Riallineo solo su una sessione già pubblicata (per una
    // mai pubblicata il segmento è una scelta in corso, non uno specchio
    // della riga) e mai durante un cambio in volo, che gestisce da sé il
    // proprio ottimismo e il rollback.
    final bool neverPublished = widget.syncStatus == 'local';
    if (!neverPublished &&
        widget.visibility != oldWidget.visibility &&
        !_changingVisibility) {
      _segmentIndex = _indexForVisibility(widget.visibility);
    }
  }

  /// Post-publish: la visibilità è un metadato (spec §4.2) e si cambia con
  /// `update_session_meta`; il gate `ensureSignedIn` evita di accodare con
  /// utente nullo (il worker si metterebbe in pausa).
  Future<void> _changeVisibility(int i) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (_changingVisibility) return;
    final int previous = _segmentIndex;
    setState(() {
      _segmentIndex = i;
      _changingVisibility = true;
    });
    try {
      final bool signedIn =
          ref.read(syncServiceProvider) == null ||
          await ensureSignedIn(context, ref);
      if (!signedIn) {
        if (mounted) setState(() => _segmentIndex = previous);
        return;
      }
      await saveSessionMeta(
        ref,
        widget.sessionId,
        visibility: kVisibilityValues[i],
      );
    } catch (e, st) {
      KiteLog.e(
        'session',
        'changeVisibility(${widget.sessionId}) fallita',
        error: e,
        stackTrace: st,
      );
      if (mounted) {
        setState(() => _segmentIndex = previous);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.sessionVisibilityChangeFailed,
              style: KiteText.note(color: widget.colors.textPrimary),
            ),
            backgroundColor: widget.colors.bgRaised,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _changingVisibility = false);
    }
  }

  Future<void> _publish() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // Set before any `await` (fix round 1, Finding 1 — concausa UI): the
    // button reads `_submitting` at build time, so flipping it here first,
    // synchronously, disables it as soon as the next frame lands instead of
    // only after `ensureSignedIn`'s own await chain — narrows the window for
    // a second tap to re-enter this method while the first is still in
    // flight. `SyncService.publishSession`'s own transaction is what
    // actually guarantees correctness against a genuine race; this is
    // defense-in-depth on the UI side, not the fix itself.
    setState(() => _submitting = true);
    try {
      // Gate first (T9 contract): a signed-out tap opens the login sheet
      // (`ensureSignedIn`, T8) instead of failing later inside the worker.
      // Also covers "backend not configured" — that sheet shows the offline
      // explainer and returns `false`, so `syncServiceProvider` (`null` in
      // that case) is never even read below.
      final bool signedIn = await ensureSignedIn(context, ref);
      if (!signedIn || !mounted) return;

      final SyncService? sync = ref.read(syncServiceProvider);
      if (sync == null) return;

      await sync.publishSession(
        widget.sessionId,
        kVisibilityValues[_segmentIndex],
      );
    } catch (e, st) {
      // N89: la transazione Drift + enqueue outbox può fallire (DB
      // bloccato/corrotto). Prima l'eccezione diventava un errore async non
      // gestito e il bottone tornava com'era, come se nulla fosse.
      KiteLog.w(
        'session-detail',
        'publishSession fallita',
        error: e,
        stackTrace: st,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.sessionPublishFailed,
              style: KiteText.note(color: widget.colors.textPrimary),
            ),
            backgroundColor: widget.colors.bgRaised,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// Ritira la sessione dalla community (A22): la riga torna locale e
  /// privata, la copia remota parte in coda. Conferma esplicita perché
  /// l'effetto è visibile agli altri e la ripubblicazione non ricrea né
  /// reazioni né commenti.
  Future<void> _unpublish() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = widget.colors;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext d) => AlertDialog(
        backgroundColor: colors.bgRaised,
        title: Text(l10n.sessionUnpublishCta, style: KiteText.titleSm(color: colors.textPrimary)),
        content: Text(
          l10n.sessionUnpublishBody,
          style: KiteText.body(color: colors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(d).pop(false),
            child: Text(l10n.commonCancel, style: KiteText.body(color: colors.textMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(d).pop(true),
            child: Text(l10n.commonRemove, style: KiteText.body(color: colors.alert)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _submitting = true);
    try {
      final SyncService? sync = ref.read(syncServiceProvider);
      if (sync == null) return;
      await sync.unpublishSession(widget.sessionId);
      if (mounted) setState(() => _segmentIndex = 0);
    } catch (e, st) {
      KiteLog.e(
        'session',
        'unpublishSession(${widget.sessionId}) fallita',
        error: e,
        stackTrace: st,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.sessionUnpublishFailed,
              style: KiteText.note(color: colors.textPrimary),
            ),
            backgroundColor: colors.bgRaised,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _retry() async {
    final SyncService? sync = ref.read(syncServiceProvider);
    if (sync == null) return;
    final bool signedIn = await ensureSignedIn(context, ref);
    if (!signedIn || !mounted) return;
    await sync.retryFailed(widget.sessionId);
  }

  Future<void> _discard() async {
    final SyncService? sync = ref.read(syncServiceProvider);
    if (sync == null) return;
    await sync.discardFailed(widget.sessionId);
  }

  @override
  Widget build(BuildContext context) {
    // Tiene vivo lo stato auth da questa schermata, non solo da feed/profilo.
    // `_publish`/`_retry` fanno `ref.read(isSignedInProvider)` (sincrono)
    // dentro `onPressed`, e quel provider deriva da `authUserProvider`, uno
    // `StreamProvider`: se nessuno lo osserva prima del tap, viene creato
    // proprio lì ed è ancora `AsyncLoading` (uno stream non consegna mai il
    // primo evento in modo sincrono), quindi `isSignedInProvider` vale
    // `false` e un utente *già loggato* si vede la login sheet a vuoto.
    // `watch` qui apre la sottoscrizione al primo frame della sezione, molto
    // prima che il dito arrivi sul bottone. Il valore non serve al layout:
    // il gate resta in `_publish`/`_retry`, che devono poter aprire la sheet
    // quando l'utente è davvero disconnesso.
    ref.watch(isSignedInProvider);

    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = widget.colors;
    final bool neverPublished = widget.syncStatus == 'local';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MonoLabel(
          l10n.sessionShareCaption,
          color: colors.textMuted,
          uppercase: false,
        ),
        const SizedBox(height: 10),
        // Il controllo resta anche a sessione pubblicata (A20): la
        // visibilità è l'unico metadato che prima della pubblicazione si
        // poteva scegliere e dopo non si poteva più cambiare.
        KiteSegmentedControl(
          key: const ValueKey('publish-visibility-control'),
          colors: colors,
          labels: [
            l10n.visibilityPrivateCaption,
            l10n.visibilityFollowersCaption,
            l10n.visibilityPublicCaption,
          ],
          selectedIndex: _segmentIndex,
          onChanged: neverPublished
              ? (int i) => setState(() => _segmentIndex = i)
              : _changeVisibility,
        ),
        const SizedBox(height: 8),
        Text(
          visibilityNote(l10n, kVisibilityValues[_segmentIndex]),
          style: KiteText.note(color: colors.textTertiary),
        ),
        const SizedBox(height: 12),
        if (neverPublished)
          KiteOutlineButton(
            colors: colors,
            label: _submitting
                ? l10n.sessionPublishing
                : l10n.sessionPublishCta,
            onPressed: _submitting ? null : _publish,
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SyncStatusRow(
                colors: colors,
                syncStatus: widget.syncStatus,
                syncError: widget.syncError,
                onRetry: _retry,
                onDiscard: _discard,
              ),
              const SizedBox(height: 12),
              // Disabilitato finché la pubblicazione è in coda (review E4.7
              // round 1, rilievo 4): con `queued` il publish può essere fermo
              // sulla rete e, al ritorno, riscrive `syncStatus: 'synced'`
              // sopra il `local`/`private` appena scritto da
              // `unpublishSession` — la riga resterebbe "Pubblicata" a
              // schermo con la copia remota ormai cancellata. Non è un vicolo
              // cieco: `queued` è uno stato di passaggio e la rimozione torna
              // disponibile appena il drain lo risolve in `synced`; se invece
              // finisce `failed`, `_SyncStatusRow` offre già RIPROVA e
              // RIPORTA A LOCALE.
              KiteOutlineButton(
                key: const ValueKey('publish-unpublish-button'),
                colors: colors,
                label: _submitting
                    ? l10n.sessionRemoving
                    : l10n.sessionUnpublishCta,
                onPressed: _submitting || widget.syncStatus == 'queued'
                    ? null
                    : _unpublish,
              ),
            ],
          ),
      ],
    );
  }
}

/// "In coda…" (queued, neutral tertiary dot) / "Pubblicata" (synced,
/// [colors.ok] dot — same green-dot idiom as `profile_screen.dart`'s signed-
/// in account row) / "Pubblicazione non riuscita" ([colors.textPrimary] —
/// `colors.danger` non esiste in `tokens.dart`; il brief prescrive alla
/// lettera questo fallback e di lasciare il rosso fuori, quindi niente
/// `colors.alert` qui anche se sarebbe un token valido) with the reason the
/// worker persisted (`Sessions.syncError`) and two actions: RIPROVA
/// re-enqueues (auth-gated, same as the initial publish); RIPORTA A LOCALE
/// discards the failed attempt and re-exposes the visibility picker.
class _SyncStatusRow extends StatelessWidget {
  const _SyncStatusRow({
    required this.colors,
    required this.syncStatus,
    required this.syncError,
    required this.onRetry,
    required this.onDiscard,
  });

  final KiteColors colors;
  final String syncStatus;
  final String? syncError;
  final Future<void> Function() onRetry;
  final Future<void> Function() onDiscard;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool failed = syncStatus == 'failed';
    final bool queued = syncStatus == 'queued';
    final Color dotColor = failed
        ? colors.textPrimary
        : (queued ? colors.textTertiary : colors.ok);
    final String label = failed
        ? l10n.syncStatusFailedCaption
        : (queued
              ? l10n.syncStatusQueuedCaption
              : l10n.syncStatusPublishedCaption);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            MonoLabel(label, color: colors.textSecondary, uppercase: false),
          ],
        ),
        if (failed) ...[
          const SizedBox(height: 6),
          Text(
            syncError ?? '—',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: KiteText.note(color: colors.textTertiary),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton(
                onPressed: onRetry,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: colors.textPrimary,
                ),
                child: Text(l10n.commonRetryCaption),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: onDiscard,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: colors.textSecondary,
                ),
                child: Text(l10n.sessionDiscardToLocalCaption),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
