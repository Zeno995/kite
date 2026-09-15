/// S7 Leaderboard (ui-spec §3 6.1). Real data as of T11 —
/// `rpc('get_leaderboard')`/`rpc('get_my_rank')` via `data/community/
/// leaderboard_providers.dart` (T5's already-deployed matview-backed
/// functions). Class name below is frozen (referenced by `router.dart`,
/// route `/leaderboard`).
///
/// Metric chip row: `HEIGHT/AIRTIME/SPEED/DISTANCE/FOIL TIME` — `DISTANCE`
/// replaces the mockup's decorative `PUMP` chip (see `leaderboard_providers.
/// dart`'s `LeaderboardMetric` doc comment: no pump-rate column exists
/// server-side). Period segmented: `WEEK/MONTH/ALL` — `ALL` replaces the
/// mockup's decorative `SEASON` (no `'season'` value server-side). Both
/// selectors now genuinely re-query the server on every tap, unlike the
/// mock's visual-only switch.
///
/// Selettore sport KITE/WING (E1.14): `get_leaderboard`/`get_my_rank`
/// accettano un solo `'kite'|'wing'`, quindi lo schermo espone la scelta
/// invece di forzarla sullo sport dichiarato — chi ha dichiarato "Both"
/// prima vedeva solo wing, senza alcun controllo (A36).
///
/// Pushed route, not a tab: `router.dart` mounts `/leaderboard` as a
/// top-level `GoRoute` outside the 5-tab `StatefulShellRoute`, so `AppShell`
/// never wraps it in a bottom tab bar. This screen carries its own back
/// chevron instead (`BackChevron`), falling back to `/home` when there's
/// nothing to pop.
///
/// No `PreviewBanner` any more — this screen graduated out of ui-spec §3
/// 6.1's MOCK classification (T11 contract: "ANTEPRIMA via da leaderboard e
/// spot").
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/community/leaderboard_providers.dart';
import '../../../data/community/profile_repository.dart' show myProfileProvider;
import '../../../data/community/spot_repository.dart' show homeSpotIdProvider;
import '../../../data/remote/supabase_providers.dart';
import '../../../domain/community_models.dart';
import '../../../domain/sport.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/icons.dart';
import '../../foundation/l10n_ext.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/back_chevron.dart';
import '../../foundation/widgets/choice_sheet.dart';
import '../../foundation/widgets/kite_avatar.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_card.dart';
import '../../foundation/widgets/kite_chips.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/kite_semantics.dart';
import '../../foundation/widgets/login_sheet.dart';
import '../../foundation/widgets/mini_profile_sheet.dart';
import '../../foundation/widgets/spot_picker_sheet.dart';
import '../../foundation/widgets/tolerance_note.dart';
import '../../shell/router.dart';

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

class _LeaderboardScreenState extends ConsumerState<LeaderboardScreen>
    with WidgetsBindingObserver {
  /// 0 = HEIGHT, matching the mockup's filled chip.
  int _metricIndex = 0;

  /// 1 = MONTH, matching the mockup's active segment.
  int _periodIndex = 1;

  /// Scope spot: parte dal home spot (comportamento precedente) e cambia
  /// dalla riga `CAMBIA ›`. `null` = tutti gli spot.
  late String? _spotId = ref.read(homeSpotIdProvider);

  LeaderboardQuery? _lastQuery;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// La classifica vive dietro una matview rinfrescata ogni ora: tornando
  /// dall'app in background va rifatta, altrimenti resta quella del mattino
  /// (N259).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final LeaderboardQuery? query = _lastQuery;
    if (query != null) ref.invalidate(leaderboardProvider(query));
  }

  Future<void> _refresh() async {
    final LeaderboardQuery? query = _lastQuery;
    if (query == null) return;
    ref.invalidate(leaderboardProvider(query));
    await ref.read(leaderboardProvider(query).future);
  }

  /// Apre la sheet di scelta scope (`CAMBIA ›`, ex-`CHANGE ›` finto, A102):
  /// tutti gli spot, l'home spot (se impostato), o la ricerca di uno spot
  /// qualsiasi via [showSpotPickerSheet].
  Future<void> _changeSpot() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String? homeSpotId = ref.read(homeSpotIdProvider);
    final String? choice = await showChoiceSheet(
      context,
      title: l10n.leaderboardScopeSheetTitle,
      options: [
        ChoiceOption('all', l10n.leaderboardScopeAllSpots),
        if (homeSpotId != null)
          ChoiceOption('home', l10n.leaderboardScopeHomeSpot),
        ChoiceOption('search', l10n.leaderboardScopeSearch),
      ],
      selected: _spotId == null ? 'all' : (_spotId == homeSpotId ? 'home' : 'search'),
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'all':
        setState(() => _spotId = null);
      case 'home':
        setState(() => _spotId = homeSpotId);
      case 'search':
        final SpotInfo? spot = await showSpotPickerSheet(context, ref);
        if (spot != null && mounted) setState(() => _spotId = spot.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final LeaderboardMetric metric = LeaderboardMetric.values[_metricIndex];
    final LeaderboardPeriod period = LeaderboardPeriod.values[_periodIndex];
    final Sport sport = ref.watch(leaderboardSportProvider);
    final LeaderboardQuery query = LeaderboardQuery(
      period: period,
      metric: metric,
      sport: sport,
      spotId: _spotId,
    );
    _lastQuery = query;

    final AppLocalizations l10n = AppLocalizations.of(context);
    // `leaderboardRepositoryProvider` (not `supabaseClientProvider` directly)
    // — same reasoning `feed_providers.dart`/`post_detail_screen.dart`
    // document: widget tests force the "online" state via a single
    // repository override, no real `SupabaseClient` needed.
    final bool offline = ref.watch(leaderboardRepositoryProvider) == null;
    final bool signedIn = ref.watch(isSignedInProvider);
    final AsyncValue<LeaderboardPage> pageAsync = ref.watch(leaderboardProvider(query));
    final LeaderboardPage? page = pageAsync.valueOrNull;
    final AsyncValue<String?> spotNameAsync = ref.watch(
      leaderboardSpotNameProvider(_spotId),
    );

    final List<LeaderboardEntry> topThree = <LeaderboardEntry>[
      ...?page?.entries.where((e) => e.rank <= 3),
    ]..sort((a, b) => a.rank.compareTo(b.rank));
    final List<LeaderboardEntry> rest = <LeaderboardEntry>[
      ...?page?.entries.where((e) => e.rank > 3),
    ]..sort((a, b) => a.rank.compareTo(b.rank));

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refresh,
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
                Row(
                  children: [
                    BackChevron(colors: colors, onTap: () => _goBack(context)),
                    const SizedBox(width: 12),
                    // N278: il titolo prende lo spazio residuo e va a capo,
                    // invece di sfondare la riga a Dynamic Type alto.
                    Expanded(
                      child: KiteScreenTitle(
                        l10n.leaderboardTitle,
                        color: colors.textPrimary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                _SpotSelectorRow(
                  colors: colors,
                  // La riga deve dire esattamente su cosa è filtrata la query
                  // qui sopra (`spotId: _spotId`). `leaderboardSpotNameProvider`
                  // rende `null` in tre casi diversi — nessuno spot in scope,
                  // repository non configurato, riga non trovata — e resta
                  // `null` anche mentre la fetch è in volo o se fallisce:
                  // collassarli tutti su "Tutti gli spot" faceva leggere
                  // «4° in assoluto» a chi è 4° in un solo spot (review
                  // finale, finding 4). Solo `_spotId == null` è davvero
                  // "tutti gli spot"; con uno spot in scope e il nome non
                  // ancora noto si mostra il placeholder '—' come ovunque
                  // nell'app, e la riga resta tappabile per cambiare scope.
                  spotName: _spotId == null
                      ? l10n.leaderboardScopeAllSpots
                      : (spotNameAsync.valueOrNull ?? '—'),
                  onTap: _changeSpot,
                ),
                const SizedBox(height: 12),
                KiteSegmentedControl(
                  key: const ValueKey('leaderboard-sport-segmented'),
                  colors: colors,
                  labels: [l10n.sportKite, l10n.sportWing],
                  selectedIndex: sport == Sport.kite ? 0 : 1,
                  onChanged: (int i) => ref
                      .read(leaderboardSportProvider.notifier)
                      .select(i == 0 ? Sport.kite : Sport.wing),
                ),
                const SizedBox(height: 12),
                KiteFilterRow(
                  colors: colors,
                  labels: [for (final m in LeaderboardMetric.values) m.label(l10n)],
                  selectedIndex: _metricIndex,
                  onChanged: (int i) => setState(() => _metricIndex = i),
                ),
                const SizedBox(height: 12),
                KiteSegmentedControl(
                  colors: colors,
                  labels: [
                    for (final p in LeaderboardPeriod.values) p.label(l10n),
                  ],
                  selectedIndex: _periodIndex,
                  onChanged: (int i) => setState(() => _periodIndex = i),
                ),
                const SizedBox(height: 20),
                if (offline)
                  _OfflineCard(colors: colors)
                else if (page == null && pageAsync.hasError)
                  _ErrorCard(
                    colors: colors,
                    onRetry: () => ref.invalidate(leaderboardProvider(query)),
                  )
                else if (page == null)
                  _LoadingCard(colors: colors)
                else ...[
                  if (!signedIn)
                    _SignInCard(colors: colors)
                  else if (page.you != null)
                    _YouCard(colors: colors, entry: page.you!, metric: metric)
                  else
                    _NoRankCard(colors: colors),
                  const SizedBox(height: 16),
                  if (page.entries.isEmpty)
                    _EmptyCard(colors: colors)
                  else
                    _RankedList(
                      colors: colors,
                      metric: metric,
                      topThree: topThree,
                      rest: rest,
                      onOpenProfile: (String userId) =>
                          showMiniProfileSheet(context, ref, userId: userId),
                    ),
                ],
                const SizedBox(height: 16),
                ToleranceNote(
                  colors: colors,
                  headline: null,
                  body: l10n.leaderboardFootnote,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Spot scope row — tutti / home / ricerca ─────────────────────────────────
//
// Prima era un `Container` con la scritta `CHANGE ›` e nessun `onTap`: un
// affordance morto (A102). Ora apre `showChoiceSheet` con le tre scelte che
// il server sa davvero servire (`p_spot = null`, `p_spot = <home spot>`, o
// uno spot qualsiasi trovato via `showSpotPickerSheet`), quindi resta sempre
// tappabile — anche senza home spot c'è sempre "tutti" e "cerca".

class _SpotSelectorRow extends StatelessWidget {
  const _SpotSelectorRow({required this.colors, required this.spotName, required this.onTap});

  final KiteColors colors;
  final String spotName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: AppLocalizations.of(context).a11yChangeLeaderboardScope,
      child: InkWell(
        key: const ValueKey('leaderboard-spot-row'),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            border: Border.all(color: colors.hairline),
            borderRadius: BorderRadius.circular(KiteRadii.r2),
          ),
          child: Row(
            children: [
              KiteIcon.spot(color: colors.textTertiary, size: 17),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  spotName,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              Text(
                AppLocalizations.of(context).leaderboardChangeScopeLink,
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
      ),
    );
  }
}

// ── Offline / sign-in states (replace the promoted You card) ──────────────

class _OfflineCard extends StatelessWidget {
  const _OfflineCard({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return KiteCard(
      colors: colors,
      child: Text(
        AppLocalizations.of(context).leaderboardOffline,
        style: KiteText.note(color: colors.textTertiary),
      ),
    );
  }
}

/// Signed-out state — a CTA in place of the promoted You card, never
/// fabricated rank/value numbers (global-constraints.md's data-honesty
/// rule). Tapping opens the shared [ensureSignedIn] sheet; on a completed
/// sign-in, `leaderboardProvider` re-runs on its own (it watches
/// `authUserProvider`) and this card is replaced by the real You card.
class _SignInCard extends ConsumerWidget {
  const _SignInCard({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return KiteCard(
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            AppLocalizations.of(context).leaderboardSignedOut,
            style: KiteText.note(color: colors.textSecondary),
          ),
          const SizedBox(height: KiteSpacing.s3),
          KiteOutlineButton(
            colors: colors,
            label: AppLocalizations.of(context).loginTitle,
            onPressed: () => ensureSignedIn(context, ref),
          ),
        ],
      ),
    );
  }
}

/// A68 — la RPC ha fallito: mai una lista vuota al suo posto (letta come
/// "nessuno ha pubblicato"), sempre il motivo + un retry che rilancia
/// davvero `get_leaderboard`.
class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.colors, required this.onRetry});

  final KiteColors colors;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return KiteCard(
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            AppLocalizations.of(context).leaderboardError,
            style: KiteText.note(color: colors.textSecondary),
          ),
          const SizedBox(height: KiteSpacing.s3),
          KiteOutlineButton(
            colors: colors,
            label: AppLocalizations.of(context).commonRetry,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}

/// A68 — prima emissione ancora in volo. Nessun numero, nessuna riga
/// scheletro con valori finti: solo l'indicatore.
class _LoadingCard extends StatelessWidget {
  const _LoadingCard({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return KiteCard(
      colors: colors,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2, color: colors.signal),
          ),
        ),
      ),
    );
  }
}

/// A68 — periodo/metrica senza nessuna sessione pubblica: lo dice, invece
/// di sparire (`_RankedList` restituiva `SizedBox.shrink`).
class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return KiteCard(
      colors: colors,
      child: Text(
        AppLocalizations.of(context).leaderboardEmpty,
        style: KiteText.note(color: colors.textTertiary),
      ),
    );
  }
}

/// N77 — loggato ma `get_my_rank` non restituisce righe: prima non veniva
/// renderizzato nulla al posto della You card e il rider non capiva perché
/// non compare. Nessun rank/valore inventato: solo la ragione e la strada
/// per entrarci.
class _NoRankCard extends StatelessWidget {
  const _NoRankCard({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return KiteCard(
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            AppLocalizations.of(context).leaderboardNoRank,
            style: KiteText.note(color: colors.textSecondary),
          ),
          const SizedBox(height: KiteSpacing.s3),
          KiteOutlineButton(
            colors: colors,
            label: AppLocalizations.of(context).leaderboardMySessions,
            // `go`, non `push`: /leaderboard è una route top-level fuori
            // dallo shell a tab, quindi la History va raggiunta ripartendo
            // dal branch corretto (stessa regola di E6.4 per il Feed).
            onPressed: () => context.go(KiteRoutes.history),
          ),
        ],
      ),
    );
  }
}

// ── Promoted "You" card ─────────────────────────────────────────────────────

/// ui-spec §2 "Leaderboard row": the current user's row is visually
/// promoted into its own card above the list. Amber border + amber rank
/// numeral + amber delta caption are this screen's one permitted "signal"
/// family — the value itself stays `text.primary`.
class _YouCard extends ConsumerWidget {
  const _YouCard({required this.colors, required this.entry, required this.metric});

  final KiteColors colors;
  final LeaderboardEntry entry;
  final LeaderboardMetric metric;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ({String value, String unit}) v = formatLeaderboardValue(metric, entry.valueM);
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
          KiteAvatar(
            colors: colors,
            avatarUrl: ref.watch(myProfileProvider).valueOrNull?.avatarUrl,
            name: entry.name,
            size: 34,
            borderColor: colors.signal.withValues(alpha: 0.5),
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
                v.value,
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w600,
                  fontSize: 20,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                v.unit,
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
    );
  }
}

// ── Ranked list (top 3 · optional gap divider · rest) ───────────────────────

/// ui-spec §3 6.1: "ranked list (top 3 amber rank numerals ...)". The
/// mono `"· · ·"` divider only renders when [rest] genuinely skips ranks
/// (real data is a contiguous 1..N list by construction, so this only ever
/// fires against non-contiguous test/edge-case data — never a fabricated
/// gap over data that's actually adjacent).
class _RankedList extends StatelessWidget {
  const _RankedList({
    required this.colors,
    required this.metric,
    required this.topThree,
    required this.rest,
    required this.onOpenProfile,
  });

  final KiteColors colors;
  final LeaderboardMetric metric;
  final List<LeaderboardEntry> topThree;
  final List<LeaderboardEntry> rest;
  final void Function(String userId) onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final bool genuineGap =
        topThree.isNotEmpty && rest.isNotEmpty && (rest.first.rank - topThree.last.rank) > 1;

    _RankedRow row(LeaderboardEntry entry, {required bool isTopThree}) {
      final String? userId = entry.userId;
      return _RankedRow(
        colors: colors,
        entry: entry,
        metric: metric,
        isTopThree: isTopThree,
        // Nessun id (righe mock): riga non tappabile, mai un tap che non
        // apre nulla.
        onTap: userId == null ? null : () => onOpenProfile(userId),
      );
    }

    final List<Widget> rows = [
      for (final entry in topThree) row(entry, isTopThree: true),
      if (genuineGap) _GapDivider(colors: colors),
      for (final entry in rest) row(entry, isTopThree: false),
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
    required this.metric,
    required this.isTopThree,
    required this.onTap,
  });

  final KiteColors colors;
  final LeaderboardEntry entry;
  final LeaderboardMetric metric;
  final bool isTopThree;

  /// `null` — riga non tappabile (mock senza `userId`); N78 apre il mini
  /// profilo del rider quando presente.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bool isWing = entry.sport == Sport.wing;
    // `jumpsCount` is `null` for every real entry (no such column
    // server-side) — the caption drops the "N JUMPS" segment entirely
    // rather than showing a fabricated or confusing dash there.
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String metaCaption = entry.jumpsCount != null
        ? l10n.leaderboardMetaCaption(
            entry.sport.label(l10n),
            l10n.leaderboardJumps(entry.jumpsCount!),
          )
        : entry.sport.label(l10n);
    final ({String value, String unit}) v = formatLeaderboardValue(metric, entry.valueM);

    return Semantics(
      button: onTap != null,
      label: onTap == null ? null : l10n.a11yOpenProfileOf(entry.name),
      child: InkWell(
        onTap: onTap,
        child: Padding(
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
              KiteAvatar(colors: colors, avatarUrl: entry.avatarUrl, name: entry.name, size: 32),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      entry.name,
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
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    v.value,
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w600,
                      fontSize: isTopThree ? 19 : 17,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    v.unit,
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
