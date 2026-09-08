/// S10 Gear quiver (ui-spec §3 9.1). Rewritten in place by the S10
/// screen-agent; class name below is frozen (referenced by `router.dart`,
/// route `/gear`, reached from Profile's gear/settings icon).
///
/// REAL per ui-spec §3 9.1's own classification — every value comes from
/// `data/session_providers.dart`'s `gearRollupAsyncProvider` (`GearItems` ↔
/// `SessionGear` ↔ `Sessions` join, kept as an `AsyncValue` so this screen
/// can tell "still loading" from "genuinely empty", N311) and
/// `profileStatsProvider` (all-time PB height, total hours on water), both
/// already REAL/frozen providers. One
/// additive extension was needed and made here: `GearRollupItem` gained a
/// new `sessionStartDates` field (every linked session's `startedAt`,
/// unordered) so this screen can bucket sessions per month for its
/// histogram — every existing field/caller of `GearRollupItem` is untouched,
/// this is a pure addition (see that field's doc comment in
/// `session_providers.dart`).
///
/// Pushed route, not a tab (same pattern as `spot_screen.dart`/
/// `leaderboard_screen.dart`): carries its own back chevron
/// (`foundation/widgets/back_chevron.dart`'s `BackChevron` + a local
/// `_goBack`), falling back to `/home` when there's nothing
/// to pop.
///
/// BINDING CONTROLLER DECISION — no wind data anywhere: `Sessions` carries
/// no wind measurement (no wind sensor on the Watch — same constraint
/// `session_detail_screen.dart` documents for its own conditions row). Gear
/// captions are exactly `N SESSIONS · N H`, never a KT range, even though
/// both the design-system copy and the mockup's literal sample text show a
/// `KT RANGE` stat and an inline `18–26 KT` caption fragment. The featured
/// card's mockup "sessions by wind" histogram is likewise replaced with
/// "sessions per month" (last 6 calendar months, real data, bucketed from
/// the new `sessionStartDates` field) — same bar-chart anatomy (ui-spec §2
/// "Charts": inactive bars `bg.raised`, active range in `measure`/`signal`,
/// no legend, label the axis directly) with a different real X axis instead
/// of a fabricated wind axis.
///
/// "Retired" gap: `GearItems` has no retired column (`lib/data/db.dart`) and
/// this task does not touch the DB schema — every gear item renders as
/// active (no `opacity: .5` dimming anywhere on this screen), documented
/// here as the fase-2 gap rather than faked via a name-matching heuristic.
///
/// One amber (ui-spec §1.3): reserved for PB elements only on this screen —
/// the featured card's `PB 8.42`-style chip, its "best height" stat cell
/// when that height is the all-time PB, and a plain row's trailing height
/// value under the same condition. Cyan (`measure`) marks the featured
/// card's border/icon/tag/histogram (wing-foil-adjacent gear data) and
/// violet (`coach`) marks only the recommendation footnote, matching the
/// "Coach insight card" anatomy (ui-spec §2) even though the copy itself is
/// a static template filled with real numbers, not an actual Coach feature
/// (marked with an `INSIGHT · ANTEPRIMA` mono tag so it never reads as more
/// real than it is).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../../data/providers.dart';
import '../../../data/session_providers.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/format.dart';
import '../../foundation/icons.dart';
import '../../foundation/l10n_ext.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/back_chevron.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_chips.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/kite_semantics.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../shell/router.dart';
import 'gear_edit_sheet.dart';

void _goBack(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(KiteRoutes.home);
  }
}

// Local `_isAllTimePb` promoted to foundation's `isPbHeight` (see that
// function's doc comment — same epsilon-equality convention
// `isAllTimePbProvider` in `session_providers.dart` uses for a session's
// best jump; kept as a free function there rather than a provider watch
// since this screen compares an arbitrary per-gear-item height, not one
// specific session's).

enum _Category {
  all,
  wings,
  kites,
  boards,
  foils;

  /// Caption del chip, dall'ARB (E7.5): il nome dell'enum è un valore di
  /// codice, non copy.
  String label(AppLocalizations l10n) => switch (this) {
    _Category.all => l10n.gearCategoryAllCaption,
    _Category.wings => l10n.gearCategoryWingsCaption,
    _Category.kites => l10n.gearCategoryKitesCaption,
    _Category.boards => l10n.gearCategoryBoardsCaption,
    _Category.foils => l10n.gearCategoryFoilsCaption,
  };

  /// Maps a chip to `GearItems.kind` (`db.dart`: plain text, documented
  /// `'kite'|'wing'|'board'`, extended additively here with `'foil'` — see
  /// `dev_seed.dart`'s `_seedDevGear` doc comment for why that's safe, no
  /// schema change).
  bool matches(String kind) {
    switch (this) {
      case _Category.all:
        return true;
      case _Category.wings:
        return kind == 'wing';
      case _Category.kites:
        return kind == 'kite';
      case _Category.boards:
        return kind == 'board';
      case _Category.foils:
        return kind == 'foil';
    }
  }
}

final class GearScreen extends ConsumerStatefulWidget {
  const GearScreen({super.key});

  @override
  ConsumerState<GearScreen> createState() => _GearScreenState();
}

class _GearScreenState extends ConsumerState<GearScreen> {
  _Category _category = _Category.all;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    final AsyncValue<List<GearRollupItem>> rollupsAsync = ref.watch(gearRollupAsyncProvider);
    final List<GearRollupItem> rollups = rollupsAsync.valueOrNull ?? const [];
    final ProfileStats profile = ref.watch(profileStatsProvider);
    final double gearLinkedHours = ref.watch(gearLinkedHoursProvider);

    final List<GearRollupItem> filtered = [
      for (final item in rollups)
        if (_category.matches(item.gear.kind)) item,
    ];

    GearRollupItem? mostUsed;
    for (final item in filtered) {
      if (mostUsed == null || item.hoursTracked > mostUsed.hoursTracked) {
        mostUsed = item;
      }
    }
    // `final` locale: la promozione a non-null regge anche dentro le closure
    // `onTap` qui sotto, cosa che una variabile riassegnata non permette.
    final GearRollupItem? featured = mostUsed;
    final List<GearRollupItem> plainRows = [
      for (final item in filtered)
        if (!identical(item, featured)) item,
    ];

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
                // null finché gli stream non hanno emesso: "0 ITEMS · 0 H"
                // durante il caricamento era una bugia (N311).
                itemCount: rollupsAsync.hasValue ? rollups.length : null,
                hoursTracked: rollupsAsync.hasValue ? gearLinkedHours : null,
                onBack: () => _goBack(context),
                onAdd: () => showGearEditSheet(context, ref),
              ),
              const SizedBox(height: KiteSpacing.s4),
              KiteFilterRow(
                colors: colors,
                labels: [for (final c in _Category.values) c.label(l10n)],
                selectedIndex: _Category.values.indexOf(_category),
                onChanged: (int i) =>
                    setState(() => _category = _Category.values[i]),
              ),
              const SizedBox(height: KiteSpacing.s5),
              Expanded(
                child: rollupsAsync.when(
                  // N311: nessun frame "0 ITEMS" / empty state prima che
                  // gear, link e sessioni abbiano emesso almeno una volta.
                  loading: () => const SizedBox.shrink(),
                  error: (Object error, StackTrace stack) => _EmptyState(
                    colors: colors,
                    onAdd: () => showGearEditSheet(context, ref),
                    text: l10n.gearErrorUnavailable,
                    // Review round 1 (Important): il testo da solo non
                    // basta — l'utente deve poter rilanciare gli stream
                    // senza dover davvero riaprire l'app.
                    onRetry: () => retryGearRollup(ref),
                  ),
                  data: (List<GearRollupItem> items) => items.isEmpty
                      ? _EmptyState(
                          colors: colors,
                          onAdd: () => showGearEditSheet(context, ref),
                        )
                      : SingleChildScrollView(
                          padding: const EdgeInsets.only(
                            bottom: KiteSpacing.s8,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (featured != null) ...[
                                _FeaturedCard(
                                  colors: colors,
                                  item: featured,
                                  allTimeBestHeight: profile.bestHeightM,
                                  now: ref.watch(clockProvider)(),
                                  onTap: () => showGearEditSheet(
                                    context,
                                    ref,
                                    existing: featured.gear,
                                  ),
                                ),
                                const SizedBox(height: KiteSpacing.s3),
                              ],
                              if (filtered.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 24,
                                  ),
                                  child: Center(
                                    child: Text(
                                      l10n.gearEmptyCategory,
                                      style: KiteText.note(
                                        color: colors.textTertiary,
                                      ),
                                    ),
                                  ),
                                )
                              else
                                for (var i = 0; i < plainRows.length; i++) ...[
                                  if (i > 0) const SizedBox(height: KiteSpacing.s2),
                                  _GearRow(
                                    colors: colors,
                                    item: plainRows[i],
                                    allTimeBestHeight: profile.bestHeightM,
                                    onTap: () => showGearEditSheet(
                                      context,
                                      ref,
                                      existing: plainRows[i].gear,
                                    ),
                                  ),
                                ],
                              const SizedBox(height: KiteSpacing.s4),
                              _RecommendationFootnote(
                                colors: colors,
                                rollups: rollups,
                                allTimeBestHeight: profile.bestHeightM,
                              ),
                            ],
                          ),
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

// ── Header ──────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  const _Header({
    required this.colors,
    required this.itemCount,
    required this.hoursTracked,
    required this.onBack,
    required this.onAdd,
  });

  final KiteColors colors;

  /// `null` finché `gearRollupAsyncProvider` non ha ancora emesso (N311):
  /// senza questo stato distinto la riga mostrava "0 ITEMS · 0 H TRACKED"
  /// durante il caricamento, indistinguibile da un quiver davvero vuoto.
  final int? itemCount;

  /// Hours across only the sessions that have *any* gear linked
  /// ([gearLinkedHoursProvider]) — not [ProfileStats.hoursOnWater]'s
  /// all-sessions total, which would over-count hours the quiver was never
  /// actually used for (e.g. a jump-less/no-gear session). `null` insieme a
  /// [itemCount] durante il caricamento.
  final double? hoursTracked;
  final VoidCallback onBack;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        BackChevron(colors: colors, onTap: onBack),
        const SizedBox(width: 4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              KiteScreenTitle(l10n.gearTitle, color: colors.textPrimary),
              const SizedBox(height: 8),
              Text(
                itemCount == null || hoursTracked == null
                    ? l10n.gearCaptionUnknown
                    : l10n.gearCaption(itemCount!, formatHours(hoursTracked!)),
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
        _AddButton(colors: colors, onTap: onAdd),
      ],
    );
  }
}

/// Apre l'editor del quiver ([showGearEditSheet]) in modalità creazione.
class _AddButton extends StatelessWidget {
  const _AddButton({required this.colors, required this.onTap});

  final KiteColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: AppLocalizations.of(context).a11yAddGear,
      child: InkWell(
        key: const ValueKey('gear-add-button'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: colors.hairlineStrong),
                borderRadius: BorderRadius.circular(4),
              ),
              child: KiteIcon.plus(color: colors.textSecondary, size: 18),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Empty state ─────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.colors,
    required this.onAdd,
    this.text,
    this.onRetry,
  });

  final KiteColors colors;
  final VoidCallback onAdd;

  /// N311: il ramo `error` di `gearRollupAsyncProvider` riusa questo stato
  /// con una copy diversa ([gearErrorUnavailable]) invece di un secondo
  /// widget quasi identico. `null` = quiver davvero vuoto.
  final String? text;

  /// Review round 1 (Important) — non nullo solo dal ramo `error`: senza
  /// azione, quel testo violava il vincolo globale "dove l'utente è
  /// coinvolto, stato di errore con retry" (prima di N311 lo stesso errore
  /// era addirittura mascherato da "0 ITEMS"/empty state, quindi questo
  /// resta comunque un miglioramento). Quando presente sostituisce "+ Add
  /// gear": nel ramo errore non c'è alcun quiver caricato su cui aggiungere
  /// un pezzo, la sola azione sensata è rilanciare gli stream.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final VoidCallback? retry = onRetry;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: KiteSpacing.s5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text ?? l10n.gearEmpty,
              textAlign: TextAlign.center,
              style: KiteText.note(color: colors.textTertiary),
            ),
            const SizedBox(height: KiteSpacing.s5),
            // `KitePrimaryButton`/`KiteOutlineButton` uppercasano la label:
            // rendono esattamente `+ ADD GEAR` o `RIPROVA`.
            if (retry != null)
              KiteOutlineButton(colors: colors, label: l10n.commonRetry, onPressed: retry)
            else
              KitePrimaryButton(
                colors: colors,
                label: l10n.gearAddCta,
                onPressed: onAdd,
              ),
          ],
        ),
      ),
    );
  }
}

// ── Featured card (most-used by hours) ─────────────────────────────────

class _FeaturedCard extends StatelessWidget {
  const _FeaturedCard({
    required this.colors,
    required this.item,
    required this.allTimeBestHeight,
    required this.now,
    required this.onTap,
  });

  final KiteColors colors;
  final GearRollupItem item;
  final double? allTimeBestHeight;

  /// Istante di riferimento del grafico per mese ([clockProvider], N12).
  final DateTime now;

  /// Apre l'editor su questo item (modifica/elimina).
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool isPb = isPbHeight(item.bestHeightM, allTimeBestHeight);

    return Semantics(
      button: true,
      label: l10n.a11yEditGear(item.gear.name),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KiteRadii.r3),
        child: Container(
          key: const ValueKey('gear-featured-card'),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.bgSurface,
            border: Border.all(color: colors.measure.withValues(alpha: 0.4)),
            borderRadius: BorderRadius.circular(KiteRadii.r3),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _KindIconBox(
                    colors: colors,
                    kind: item.gear.kind,
                    boxSize: 40,
                    iconSize: 22,
                    borderColor: colors.measure.withValues(alpha: 0.4),
                    iconColor: colors.measure,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item.gear.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Archivo',
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        MonoLabel(
                          l10n.gearMostUsedCaption(item.gear.kind),
                          color: colors.measure,
                          uppercase: false,
                        ),
                      ],
                    ),
                  ),
                  if (isPb) ...[
                    const SizedBox(width: 8),
                    _PbChip(colors: colors, heightM: item.bestHeightM!),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              _StatsGrid(colors: colors, item: item, isPb: isPb),
              const SizedBox(height: 14),
              _SessionsPerMonthChart(
                colors: colors,
                sessionStartDates: item.sessionStartDates,
                now: now,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PbChip extends StatelessWidget {
  const _PbChip({required this.colors, required this.heightM});

  final KiteColors colors;
  final double heightM;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        border: Border.all(color: colors.signal.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(KiteRadii.r1),
      ),
      child: Text(
        AppLocalizations.of(context).historyPbBadge(heightM.toStringAsFixed(2)),
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontWeight: FontWeight.w600,
          fontSize: 9,
          color: colors.signal,
        ),
      ),
    );
  }
}

/// 3-up sessions/hours/best-height grid — degrades to 2 columns when the
/// gear has never recorded a jump (task rule: "third stat: best height with
/// that gear if any, else omit", rather than rendering an empty 3rd cell).
class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.colors, required this.item, required this.isPb});

  final KiteColors colors;
  final GearRollupItem item;
  final bool isPb;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final List<Widget> cells = [
      _StatCell(
        colors: colors,
        value: '${item.sessionCount}',
        label: l10n.metricSessionsCaption,
      ),
      _StatCell(
        colors: colors,
        value: formatHoursValue(item.hoursTracked),
        unit: formatHoursUnit(item.hoursTracked),
        label: l10n.metricTimeCaption,
      ),
    ];
    if (item.bestHeightM != null) {
      cells.add(
        _StatCell(
          colors: colors,
          value: item.bestHeightM!.toStringAsFixed(2),
          unit: 'M',
          label: l10n.metricBestHeightCaption,
          valueColor: isPb ? colors.signal : null,
        ),
      );
    }

    return Row(
      children: [
        for (var i = 0; i < cells.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: cells[i]),
        ],
      ],
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.colors,
    required this.value,
    this.unit,
    required this.label,
    this.valueColor,
  });

  final KiteColors colors;
  final String value;
  final String? unit;
  final String label;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text.rich(
          TextSpan(
            text: value,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w600,
              fontSize: 19,
              color: valueColor ?? colors.textPrimary,
            ),
            children: [
              if (unit != null)
                TextSpan(
                  text: unit,
                  style: TextStyle(fontSize: 9, color: colors.textTertiary),
                ),
            ],
          ),
        ),
        const SizedBox(height: 5),
        MonoLabel(label, color: colors.textTertiary, uppercase: false),
      ],
    );
  }
}

// ── Sessions per month histogram (documented substitution — see the file
// doc comment's "BINDING CONTROLLER DECISION") ─────────────────────────

class _MonthBucket {
  const _MonthBucket(this.label, this.count);

  final String label;
  final int count;
}

/// 6 calendar-month buckets, oldest → newest (this month last), counting how
/// many of [dates] fall in each — real data, no fabricated wind axis.
List<_MonthBucket> _sessionsPerMonth(List<DateTime> dates, DateTime now, Locale locale) {
  // Foundation's `monthsAgo` preserves day-of-month (clamping it to the
  // target month's last day, see that function's doc comment) — this
  // bucketing only ever needs year/month, so a day-less anchor (day 1) is
  // passed in instead of `now` directly and the buckets never depend on
  // today's day at all.
  final DateTime monthAnchor = DateTime(now.year, now.month);
  return [
    for (var i = 5; i >= 0; i--)
      () {
        final DateTime m = monthsAgo(monthAnchor, i);
        final int count = dates
            .where((d) => d.year == m.year && d.month == m.month)
            .length;
        return _MonthBucket(KiteFormat.monthAbbrev(locale, m), count);
      }(),
  ];
}

class _SessionsPerMonthChart extends StatelessWidget {
  const _SessionsPerMonthChart({
    required this.colors,
    required this.sessionStartDates,
    required this.now,
  });

  final KiteColors colors;
  final List<DateTime> sessionStartDates;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final List<_MonthBucket> buckets =
        _sessionsPerMonth(sessionStartDates, now, Localizations.localeOf(context));
    final int maxCount = buckets.fold(
      0,
      (int m, _MonthBucket b) => b.count > m ? b.count : m,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MonoLabel(
          AppLocalizations.of(context).gearSessionsPerMonthCaption,
          color: colors.textTertiary,
          uppercase: false,
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 34,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < buckets.length; i++) ...[
                if (i > 0) const SizedBox(width: 3),
                Expanded(
                  child: FractionallySizedBox(
                    // Zero-count months still render a thin sliver (never
                    // literally 0 height) so every one of the 6 buckets
                    // stays visible — same "floor, never fully collapse"
                    // convention as the mockup's own smallest wind-histogram
                    // bar (14%, never 0%).
                    heightFactor: maxCount == 0
                        ? 0.06
                        : (buckets[i].count / maxCount).clamp(0.06, 1.0),
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      color: buckets[i].count > 0
                          ? colors.measure
                          : colors.bgRaised,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 7),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final b in buckets)
              Text(
                b.label,
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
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

// ── Plain gear row ──────────────────────────────────────────────────────

class _GearRow extends StatelessWidget {
  const _GearRow({
    required this.colors,
    required this.item,
    required this.allTimeBestHeight,
    required this.onTap,
  });

  final KiteColors colors;
  final GearRollupItem item;
  final double? allTimeBestHeight;

  /// Apre l'editor su questo item (modifica/elimina).
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool isPb = isPbHeight(item.bestHeightM, allTimeBestHeight);
    // Task rule: "trailing best-height (amber if all-time PB) or usage %
    // for foils/boards" — foils/boards trail on foil-ratio usage, every
    // other kind (wing/kite) trails on its best recorded jump height.
    final bool showUsagePct =
        item.gear.kind == 'foil' || item.gear.kind == 'board';

    late final String value;
    late final String? unit;
    late final Color valueColor;
    if (showUsagePct) {
      final double? pct = item.bestFoilRatio;
      value = pct == null ? '—' : '${(pct * 100).round()}';
      unit = pct == null ? null : '%';
      valueColor = colors.textSecondary;
    } else {
      final double? h = item.bestHeightM;
      value = h == null ? '—' : h.toStringAsFixed(2);
      unit = h == null ? null : 'M';
      valueColor = isPb ? colors.signal : colors.textSecondary;
    }

    final String caption = l10n.gearRowCaption(
      item.sessionCount,
      formatHours(item.hoursTracked),
    );

    return Semantics(
      button: true,
      label: l10n.a11yGearRow(item.gear.name, caption),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KiteRadii.r2),
        child: Container(
          key: ValueKey('gear-row-${item.gear.id}'),
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            border: Border.all(color: colors.hairline),
            borderRadius: BorderRadius.circular(KiteRadii.r2),
          ),
          child: Row(
            children: [
              _KindIconBox(
                colors: colors,
                kind: item.gear.kind,
                boxSize: 34,
                iconSize: 19,
                iconColor: colors.textSecondary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.gear.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      caption,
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
              Text.rich(
                TextSpan(
                  text: value,
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: valueColor,
                  ),
                  children: [
                    if (unit != null)
                      TextSpan(
                        text: unit,
                        style: TextStyle(fontSize: 9, color: colors.textTertiary),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Kind icon (wing/kite/foil/board) ────────────────────────────────────

class _KindIconBox extends StatelessWidget {
  const _KindIconBox({
    required this.colors,
    required this.kind,
    required this.boxSize,
    required this.iconSize,
    this.borderColor,
    required this.iconColor,
  });

  final KiteColors colors;
  final String kind;
  final double boxSize;
  final double iconSize;
  final Color? borderColor;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: boxSize,
      height: boxSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: borderColor ?? colors.hairline),
        borderRadius: BorderRadius.circular(4),
      ),
      child: _kindIcon(kind, color: iconColor, size: iconSize),
    );
  }
}

/// Maps `GearItems.kind` to an icon. `wing`/`kite`/`foil` reuse
/// `foundation/icons.dart`'s existing sport icons verbatim (`KiteIcon.foil`'s
/// mast-and-fin geometry and `KiteIcon.kiteMark`'s diamond are pixel-for
/// -pixel the same paths the mockup's own Armstrong-foil and North-Reach
/// -kite quiver rows use). `board` has no counterpart in that shared icon
/// set — rather than extend `icons.dart` (foundation is out of scope for
/// this screen's task), its rectangle-plus-deck-line glyph (transcribed
/// from the mockup's board row, ~kite-iphone-screens.dc.html line 839) is
/// kept local to this file, in the same 1.6px-stroke language.
Widget _kindIcon(String kind, {required Color color, required double size}) {
  switch (kind) {
    case 'wing':
      return KiteIcon.wing(color: color, size: size);
    case 'kite':
      return KiteIcon.kiteMark(color: color, size: size);
    case 'foil':
      return KiteIcon.foil(color: color, size: size);
    case 'board':
      return SvgPicture.string(_boardSvg(color), width: size, height: size);
    default:
      return KiteIcon.quiver(color: color, size: size);
  }
}

String _boardSvg(Color color) {
  final String c = _rgbaLocal(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<rect x="3" y="7" width="18" height="12" fill="none" stroke="$c" stroke-width="1.6"/>'
      '<path d="M3 11 H21" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

/// Same `Color -> rgba()` mapping as `foundation/icons.dart`'s private
/// `_rgba` — duplicated locally rather than imported (that helper isn't
/// exported, and this is the one board-icon builder that needs it).
String _rgbaLocal(Color color) {
  int channel(double v) => (v * 255).round().clamp(0, 255);
  return 'rgba(${channel(color.r)},${channel(color.g)},${channel(color.b)},'
      '${color.a.toStringAsFixed(3)})';
}

// ── Recommendation footnote (Coach-styled, real numbers) ────────────────

/// ui-spec §3 9.1 sample copy: "Your best heights all come on the 6.0 in
/// 20–24 kt. The 4.5 is under-used — 11 sessions in 3 seasons." — the wind
/// range is dropped (see the file doc comment's "BINDING CONTROLLER
/// DECISION"), and "all come" is dropped too (N187): a single PB is one
/// data point, not every best height, so the fact stated is only the PB
/// itself. "Under-used" is likewise only said of an item that truly is —
/// at most 20 % of the sessions logged with any gear ([_kUnderusedDivisor]
/// below) — never the item that merely isn't the PB one.
class _RecommendationFootnote extends StatelessWidget {
  const _RecommendationFootnote({
    required this.colors,
    required this.rollups,
    required this.allTimeBestHeight,
  });

  final KiteColors colors;
  final List<GearRollupItem> rollups;
  final double? allTimeBestHeight;

  /// Un item è "under-used" solo se ha ≤ 20 % delle sessioni con gear
  /// (N187): con 1 sessione PB e 12 sull'altra ala non c'è nulla di
  /// sottoutilizzato da dire.
  static const int _kUnderusedDivisor = 5;

  @override
  Widget build(BuildContext context) {
    final double? pb = allTimeBestHeight;
    // Needs a genuine all-time-PB item plus at least one other item to say
    // anything — otherwise there's nothing honest to say, so the card is
    // omitted rather than showing a hollow/fabricated insight.
    if (rollups.length < 2 || pb == null) return const SizedBox.shrink();

    GearRollupItem? pbItem;
    for (final item in rollups) {
      if (isPbHeight(item.bestHeightM, pb)) {
        pbItem = item;
        break;
      }
    }
    if (pbItem == null) return const SizedBox.shrink();

    final int totalSessions = rollups.fold(0, (sum, r) => sum + r.sessionCount);
    GearRollupItem? leastUsed;
    for (final item in rollups) {
      if (identical(item, pbItem)) continue;
      if (leastUsed == null || item.sessionCount < leastUsed.sessionCount) leastUsed = item;
    }
    final GearRollupItem? underused =
        (leastUsed != null && leastUsed.sessionCount * _kUnderusedDivisor <= totalSessions) ? leastUsed : null;

    // Fatti, non generalizzazioni: il PB è una misura, "all your best
    // heights" no.
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String pbSentence = l10n.gearInsightPbSentence(
      pb.toStringAsFixed(2),
      pbItem.gear.name,
    );
    final String copy = underused == null
        ? pbSentence
        : l10n.gearInsightUnderused(
            pbSentence,
            underused.gear.name,
            l10n.gearUnderusedSessions(underused.sessionCount),
            totalSessions,
          );

    return Container(
      key: const ValueKey('gear-recommendation-footnote'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        border: Border.all(color: colors.coach.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: KiteIcon.coach(color: colors.coach, size: 16),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                MonoLabel(
                  l10n.gearInsightPreviewCaption,
                  color: colors.coach,
                  uppercase: false,
                ),
                const SizedBox(height: 6),
                Text(
                  copy,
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
        ],
      ),
    );
  }
}
