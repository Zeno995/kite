/// S7 Leaderboard (ui-spec §3 6.1). Rewritten in place by the S7
/// screen-agent; class name below is frozen (referenced by `router.dart`,
/// route `/leaderboard`).
///
/// MOCK per ui-spec §3 6.1's own classification — no leaderboard backend
/// exists. Every value comes from `data/mock/mock_providers.dart`'s
/// `leaderboardEntriesProvider`/`leaderboardFootnoteProvider`, both of which
/// already carried the exact sample rows/copy this screen needs (ranks 1-3 +
/// 12-14, the "You" delta caption, the verbatim tolerance footnote) — no new
/// mock model fields were needed.
///
/// Pushed route, not a tab: `router.dart` mounts `/leaderboard` as a
/// top-level `GoRoute` outside the 5-tab `StatefulShellRoute`, so `AppShell`
/// never wraps it in a bottom tab bar — that alone resolves the mockup's own
/// flagged inconsistency (ui-spec §3 6.1: "tab bar (FEED shown active —
/// likely a mockup inconsistency, see §4)"). This screen carries its own
/// back chevron instead (`_BackChevron`/`_goBack`, same pattern as
/// `session_detail_screen.dart`/`post_detail_screen.dart`), falling back to
/// `/home` when there's nothing to pop — consistent with this being reached
/// from either Feed or Home context rather than one fixed parent.
///
/// Metric chip row (HEIGHT/AIRTIME/SPEED/PUMP/FOIL TIME) and period
/// segmented (WEEK/MONTH/SEASON) are both **visual-only** state per the task
/// brief: `leaderboardEntriesProvider`'s fixed sample list is always the
/// HEIGHT/Lo Stagnone set regardless of which chip/segment is active — there
/// is no per-metric or per-period mock data to switch to.
///
/// Required self-identification (controller decision, not itself drawn in
/// the mockup, same pattern as `feed_screen.dart`'s `_PreviewBanner` — that
/// class is file-private so it's replicated minimally here rather than
/// imported/shared, per the task brief): an `ANTEPRIMA · LEADERBOARD IN
/// ARRIVO` mono chip up top.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/mock/mock_data.dart';
import '../../../data/mock/mock_providers.dart';
import '../../../domain/sport.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_card.dart';
import '../../foundation/widgets/kite_chips.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/tolerance_note.dart';
import '../../shell/router.dart';

/// See `feed_screen.dart`'s identical constant/doc comment for why this is
/// duplicated rather than shared — kept feature-specific ("leaderboard" not
/// "community") so the banner still names the actual mock surface.
const String _kPreviewBannerText = 'Anteprima · leaderboard in arrivo';

void _goBack(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(KiteRoutes.home);
  }
}

final class LeaderboardScreen extends ConsumerStatefulWidget {
  const LeaderboardScreen({super.key});

  @override
  ConsumerState<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends ConsumerState<LeaderboardScreen> {
  static const List<String> _metricLabels = [
    'HEIGHT',
    'AIRTIME',
    'SPEED',
    'PUMP',
    'FOIL TIME',
  ];
  static const List<String> _periodLabels = ['WEEK', 'MONTH', 'SEASON'];

  /// 0 = HEIGHT, matching the mockup's filled chip and the only sample data
  /// set that actually exists (see class doc comment — visual only).
  int _metricIndex = 0;

  /// 1 = MONTH, matching the mockup's active segment (visual only).
  int _periodIndex = 1;

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final List<LeaderboardEntry> entries = ref.watch(leaderboardEntriesProvider);
    final String footnote = ref.watch(leaderboardFootnoteProvider);
    final String homeSpotName = ref.watch(homeSpotInfoProvider).name;

    final List<LeaderboardEntry> topThree =
        entries.where((e) => !e.isYou && e.rank <= 3).toList()
          ..sort((a, b) => a.rank.compareTo(b.rank));
    final List<LeaderboardEntry> gapEntries =
        entries.where((e) => !e.isYou && e.rank > 3).toList()
          ..sort((a, b) => a.rank.compareTo(b.rank));
    LeaderboardEntry? youEntry;
    for (final e in entries) {
      if (e.isYou) {
        youEntry = e;
        break;
      }
    }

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
              Row(
                children: [
                  _BackChevron(colors: colors, onTap: () => _goBack(context)),
                  const SizedBox(width: 12),
                  Text('Leaderboards', style: KiteText.titleLg(color: colors.textPrimary)),
                ],
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerLeft,
                child: _PreviewBanner(colors: colors),
              ),
              const SizedBox(height: 16),
              _SpotSelectorRow(colors: colors, spotName: homeSpotName),
              const SizedBox(height: 12),
              KiteFilterRow(
                colors: colors,
                labels: _metricLabels,
                selectedIndex: _metricIndex,
                onChanged: (int i) => setState(() => _metricIndex = i),
              ),
              const SizedBox(height: 12),
              KiteSegmentedControl(
                colors: colors,
                labels: _periodLabels,
                selectedIndex: _periodIndex,
                onChanged: (int i) => setState(() => _periodIndex = i),
              ),
              if (youEntry != null) ...[
                const SizedBox(height: 20),
                _YouCard(colors: colors, entry: youEntry),
              ],
              const SizedBox(height: 16),
              _RankedList(colors: colors, topThree: topThree, gapEntries: gapEntries),
              const SizedBox(height: 16),
              ToleranceNote(colors: colors, headline: null, body: footnote),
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

/// Same anatomy as `session_detail_screen.dart`/`post_detail_screen.dart`'s
/// identical private widget — duplicated locally rather than shared/exported
/// from a frozen foundation file, matching this codebase's established
/// per-screen-file convention for this exact component.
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
              child: KiteIcon.chevronBack(color: colors.textSecondary, size: 14),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Spot selector row (visual only) ─────────────────────────────────────────

/// ui-spec §3 6.1: `"Lo Stagnone" + "CHANGE ›"` — task rule: visual only,
/// there is no spot picker to send it to yet (same "decorative, no route"
/// convention `home_screen.dart`'s `_AddSpotTile` documents for the same
/// reason). Reads the spot name off `homeSpotInfoProvider` instead of
/// hardcoding the sample string a second time in this file.
class _SpotSelectorRow extends StatelessWidget {
  const _SpotSelectorRow({required this.colors, required this.spotName});

  final KiteColors colors;
  final String spotName;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        children: [
          KiteIcon.spot(color: colors.textTertiary, size: 17),
          const SizedBox(width: 10),
          Text(
            spotName,
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: colors.textPrimary,
            ),
          ),
          const Spacer(),
          Text(
            'CHANGE ›',
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w400,
              fontSize: 10,
              color: colors.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Promoted "You" card ─────────────────────────────────────────────────────

/// ui-spec §2 "Leaderboard row": "The current user's row is visually
/// promoted into its own card above the list ... even when their rank (14)
/// is far outside the visible top-3..13 range." Amber border + amber rank
/// numeral + amber delta caption are this screen's one permitted "signal"
/// family (task rule) — the value itself stays `text.primary`, matching the
/// mockup's literal styling (line ~483: no colour on the `8.42` div).
class _YouCard extends StatelessWidget {
  const _YouCard({required this.colors, required this.entry});

  final KiteColors colors;
  final LeaderboardEntry entry;

  @override
  Widget build(BuildContext context) {
    return KiteCard(
      colors: colors,
      accentColor: colors.signal.withValues(alpha: 0.45),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 34,
            child: Text(
              '${entry.rank}',
              style: TextStyle(
                fontFamily: 'IBMPlexMono',
                fontWeight: FontWeight.w600,
                fontSize: 19,
                color: colors.signal,
              ),
            ),
          ),
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.bgRaised,
              border: Border.all(color: colors.signal.withValues(alpha: 0.5)),
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  entry.name,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                    color: colors.textPrimary,
                  ),
                ),
                if (entry.weekDeltaLabel != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    entry.weekDeltaLabel!,
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w400,
                      fontSize: 9,
                      color: colors.signal,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                entry.valueM.toStringAsFixed(2),
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w600,
                  fontSize: 20,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'M',
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w400,
                  fontSize: 8,
                  color: colors.textTertiary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Ranked list (top 3 · gap divider · 12-13) ───────────────────────────────

/// ui-spec §3 6.1: "ranked list (top 3 amber rank numerals, then a
/// truncated jump to ranks 12–13 near the user, grey rank numerals)". The
/// mockup itself just juxtaposes rank-3's row directly against rank-12's —
/// the mono `"· · ·"` divider row between them is a task-brief addition (not
/// itself drawn) making that rank truncation legible as a deliberate gap
/// rather than a missing-data bug.
class _RankedList extends StatelessWidget {
  const _RankedList({
    required this.colors,
    required this.topThree,
    required this.gapEntries,
  });

  final KiteColors colors;
  final List<LeaderboardEntry> topThree;
  final List<LeaderboardEntry> gapEntries;

  @override
  Widget build(BuildContext context) {
    final List<Widget> rows = [
      for (final entry in topThree) _RankedRow(colors: colors, entry: entry, isTopThree: true),
      if (topThree.isNotEmpty && gapEntries.isNotEmpty) _GapDivider(colors: colors),
      for (final entry in gapEntries) _RankedRow(colors: colors, entry: entry, isTopThree: false),
    ];

    final List<Widget> withDividers = [];
    for (var i = 0; i < rows.length; i++) {
      if (i > 0) {
        withDividers.add(Container(height: 1, color: colors.hairlineSubtle));
      }
      withDividers.add(rows[i]);
    }

    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairlineSubtle),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: withDividers),
    );
  }
}

class _GapDivider extends StatelessWidget {
  const _GapDivider({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        '· · ·',
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontWeight: FontWeight.w500,
          fontSize: 13,
          letterSpacing: 2,
          color: colors.textTertiary,
        ),
      ),
    );
  }
}

class _RankedRow extends StatelessWidget {
  const _RankedRow({
    required this.colors,
    required this.entry,
    required this.isTopThree,
  });

  final KiteColors colors;
  final LeaderboardEntry entry;
  final bool isTopThree;

  @override
  Widget build(BuildContext context) {
    final bool isWing = entry.sport == Sport.wing;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 34,
            child: Text(
              entry.rank.toString().padLeft(2, '0'),
              style: TextStyle(
                fontFamily: 'IBMPlexMono',
                fontWeight: isTopThree ? FontWeight.w600 : FontWeight.w500,
                fontSize: isTopThree ? 17 : 15,
                color: isTopThree ? colors.signal : colors.textTertiary,
              ),
            ),
          ),
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(shape: BoxShape.circle, color: colors.bgRaised),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  entry.name,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${entry.sport.name.toUpperCase()} · ${entry.jumpsCount} JUMPS',
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: 9,
                    color: isWing ? colors.measure : colors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          Text(
            entry.valueM.toStringAsFixed(2),
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w600,
              fontSize: isTopThree ? 19 : 17,
              color: colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
