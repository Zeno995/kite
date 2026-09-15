/// S6 Community feed (ui-spec §3 5.1) — real Supabase-backed feed (T10).
/// Class name below is frozen (referenced by `router.dart`).
///
/// REAL per T10: every post comes from `data/community/feed_providers.dart`
/// (`feedPostsProvider`), itself backed by `sessions`/`profiles`/
/// `session_metrics`/`spots`/`reactions`/`comments` via
/// `FeedRepository`/`SupabaseFeedApi` — RLS is the *visibility* filter (own
/// + public + followers), never a client-side one. The card layout/anatomy
/// below is unchanged from fase 1c (ui-spec §2 "Feed card") — only the data
/// source moved, so the `ANTEPRIMA` mock-preview banner and the (never-real,
/// data-honesty) live-presence strip are both gone (global-constraints.md:
/// "Le schermate che passano a dati reali PERDONO il banner ANTEPRIMA").
///
/// ALL/SPOT/FOLLOWING (A60): the chip row is a real query-time scope on top
/// of that RLS stream, not a client-side toggle — see `feed_providers.dart`'s
/// `feedFilterProvider`/`FeedPostsNotifier._resolveScope` for how each chip
/// maps to `FeedRepository.fetchFeed`'s `spotId`/`authorIds`.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/kite_log.dart';
import '../../../data/community/feed_providers.dart';
import '../../../data/community/spot_repository.dart' show homeSpotIdProvider;
import '../../../data/providers.dart' show clockProvider;
import '../../../data/remote/supabase_providers.dart';
import '../../../domain/community_models.dart';
import '../../../domain/sport.dart';
import '../../../l10n/app_localizations.dart';
import '../../foundation/icons.dart';
import '../../foundation/l10n_ext.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_avatar.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_card.dart';
import '../../foundation/widgets/kite_chips.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/kite_semantics.dart';
import '../../foundation/widgets/login_sheet.dart';
import '../../foundation/widgets/mini_profile_sheet.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/spark_arc.dart';
import '../../shell/router.dart';

/// Ordine dei chip in [KiteFilterRow]. Le caption escono dall'ARB
/// ([_filterCaption]): qui restano solo i valori di filtro.
const List<FeedFilter> _kFilters = [
  FeedFilter.all,
  FeedFilter.spot,
  FeedFilter.following,
];

String _filterCaption(AppLocalizations l10n, FeedFilter filter) =>
    switch (filter) {
      FeedFilter.all => l10n.feedFilterAllCaption,
      FeedFilter.spot => l10n.feedFilterSpotCaption,
      FeedFilter.following => l10n.feedFilterFollowingCaption,
    };

final class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({super.key});

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  bool _loadingMoreTap = false;

  /// Fix round 1 — i post con un SEND IT ancora in volo. Guard di
  /// re-entrancy per-post (non un unico `bool` come in
  /// `post_detail_screen.dart`, dove il post aperto è uno solo): qui la
  /// lista ne mostra molti, e reagire a due card diverse in parallelo è
  /// legittimo; ritappare *la stessa* card no.
  ///
  /// Senza questa guard due tap ravvicinati sulla stessa cella, prima che la
  /// lista si ricostruisca con `post.reacted` aggiornato, chiamavano
  /// `toggleReaction` due volte con lo stesso `currentlyReacted` (stantio,
  /// catturato nella closure): due `addReaction`/`removeReaction` identiche,
  /// di cui la seconda urta l'unicità server-side `(session_id, user_id)` e
  /// finiva nel `catch` qui sotto, mostrando "Non è stato possibile
  /// aggiornare la reazione" su una reazione in realtà andata a buon fine.
  /// `FeedRepository.toggleReaction` è un insert/delete secco, non un upsert
  /// idempotente: la protezione deve stare qui.
  final Set<String> _reactingPostIds = <String>{};

  /// Catturato una volta sola, come in `post_detail_screen.dart`: sopravvive
  /// allo smontaggio dello schermo, quindi le `patch` di [toggleReaction] che
  /// atterrano dopo un `await` non lanciano (audit 33, N297).
  late final ProviderContainer _container;

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
  }

  /// Tap su una chip ALL/SPOT/FOLLOWING. SPOT senza uno spot di casa e
  /// FOLLOWING da sloggati non passano in silenzio — il primo mostra una
  /// SnackBar e resta sul filtro corrente, il secondo apre il login sheet
  /// prima di applicare il filtro (A60).
  Future<void> _selectFilter(int i) async {
    final FeedFilter filter = _kFilters[i];
    if (filter == FeedFilter.spot && ref.read(homeSpotIdProvider) == null) {
      _showToast(AppLocalizations.of(context).feedNoHomeSpot);
      return;
    }
    if (filter == FeedFilter.following && !ref.read(isSignedInProvider)) {
      final bool signedIn = await ensureSignedIn(context, ref);
      if (!signedIn) return;
    }
    ref.read(feedFilterProvider.notifier).state = filter;
  }

  Future<void> _handleSignIn() async {
    // Nessuna `refresh()` esplicita: `FeedPostsNotifier.build` osserva già
    // `authUserProvider` e riparte da sola al login. Chiamarle entrambe
    // faceva due fetch concorrenti della prima pagina (N325).
    await ensureSignedIn(context, ref);
  }

  Future<void> _handleRefresh() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Object? error = await ref.read(feedPostsProvider.notifier).refresh();
    if (error != null && mounted) _showToast(l10n.feedRefreshError);
  }

  Future<void> _handleLoadMore() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    setState(() => _loadingMoreTap = true);
    try {
      final Object? error = await ref.read(feedPostsProvider.notifier).loadMore();
      if (error != null && mounted) _showToast(l10n.feedLoadMoreError);
    } finally {
      if (mounted) setState(() => _loadingMoreTap = false);
    }
  }

  /// A98 — SEND IT dalla action bar della card, senza passare dal post
  /// detail. Stesso contratto del bottone in 5.2: `ensureSignedIn` prima,
  /// errore raccontato con una SnackBar, mai inghiottito.
  Future<void> _handleSendIt(FeedPost post) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // Il flag si alza *prima* di qualunque `await` (login sheet compreso):
    // il secondo tap di un doppio tap arriva mentre il primo è ancora
    // sospeso, quindi alzarlo dopo l'await non chiuderebbe la finestra.
    if (!_reactingPostIds.add(post.id)) return;
    setState(() {});
    try {
      final bool signedIn = await ensureSignedIn(context, ref);
      if (!signedIn || !mounted) return;
      await toggleReaction(_container, post.id, currentlyReacted: post.reacted);
    } catch (e, st) {
      KiteLog.w('reaction', 'toggle reazione fallito su ${post.id}', error: e, stackTrace: st);
      if (mounted) _showToast(l10n.feedReactionError);
    } finally {
      _reactingPostIds.remove(post.id);
      if (mounted) setState(() {});
    }
  }

  void _showToast(String text) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(text, style: KiteText.note(color: context.kiteColors.textPrimary)),
          backgroundColor: context.kiteColors.bgRaised,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    // `feedRepositoryProvider` is `null` exactly when the backend isn't
    // configured (mirrors `supabaseClientProvider`) — checked here rather
    // than `supabaseClientProvider` directly so a widget test can put this
    // screen in its "online" state with a `feedRepositoryProvider` override
    // alone, without needing a real/fake `SupabaseClient`.
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool offline = ref.watch(feedRepositoryProvider) == null;
    final bool isSignedIn = ref.watch(isSignedInProvider);
    final AsyncValue<FeedPostsState> feedAsync = ref.watch(feedPostsProvider);
    final FeedFilter filter = ref.watch(feedFilterProvider);

    final Widget header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // `Wrap`, non `Row`: con l'icona di ricerca in più titolo e chip non
        // ci stanno sempre su una riga sola (schermi stretti, testo
        // ingrandito) — lì i filtri vanno a capo invece di traboccare.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: KiteSpacing.s2,
          children: [
            // Ricerca rider (N53): il feed era l'unico posto da cui si
            // incrociavano altri rider, ma solo quelli già seguiti. Dietro
            // `ensureSignedIn` come ogni altra superficie community che porta
            // a una mutazione (il Follow vive nella mini-sheet che le righe
            // aprono).
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                KiteScreenTitle(l10n.feedTitle, color: colors.textPrimary),
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: l10n.a11ySearchRiders,
                  child: InkWell(
                    key: const ValueKey('feed-search-button'),
                    onTap: () async {
                      if (await ensureSignedIn(context, ref) && context.mounted) {
                        unawaited(context.push(KiteRoutes.riderSearch));
                      }
                    },
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Center(child: KiteIcon.search(color: colors.textSecondary, size: 18)),
                    ),
                  ),
                ),
              ],
            ),
            KiteFilterRow(
              colors: colors,
              labels: [for (final f in _kFilters) _filterCaption(l10n, f)],
              selectedIndex: _kFilters.indexOf(filter),
              onChanged: _selectFilter,
            ),
          ],
        ),
        const SizedBox(height: 4),
        // Entry point into `/leaderboard` — otherwise a dead route (nothing
        // else in the app navigates there). Right-aligned under the filter
        // chips, matching the mockup's own Feed↔Leaderboards association;
        // `text.secondary`, not amber — this is chrome navigation, not the
        // screen's one signal moment.
        Align(
          alignment: Alignment.centerRight,
          child: _LeaderboardLink(
            colors: colors,
            onTap: () => context.push(KiteRoutes.leaderboard),
          ),
        ),
        const SizedBox(height: 18),
      ],
    );

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: RefreshIndicator(
          color: colors.signal,
          onRefresh: _handleRefresh,
          // N256: slivers, non `SingleChildScrollView` + `Column` — con la
          // seconda ogni card di ogni pagina caricata veniva costruita e
          // misurata a ogni frame, anche fuori dallo schermo. Qui solo le
          // card nel viewport (più la cache) esistono, a qualunque numero di
          // pagine.
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, KiteSpacing.s3, KiteSpacing.s5, 0),
                sliver: SliverToBoxAdapter(child: header),
              ),
              if (offline)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: KiteSpacing.s5),
                  sliver: SliverToBoxAdapter(
                    child: _FeedMessage(colors: colors, text: l10n.feedOffline),
                  ),
                )
              else
                ...feedAsync.when<List<Widget>>(
                  // Con `copyWithPrevious` in `refresh()` questi due tengono i
                  // post a schermo mentre la richiesta è in volo e anche se
                  // fallisce: l'errore lo racconta la SnackBar, non uno
                  // schermo svuotato (audit 35).
                  skipLoadingOnRefresh: true,
                  skipError: feedAsync.hasValue,
                  loading: () => [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 40),
                        child: Center(child: CircularProgressIndicator(color: colors.signal)),
                      ),
                    ),
                  ],
                  error: (Object error, StackTrace stack) => [
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: KiteSpacing.s5),
                      sliver: SliverToBoxAdapter(
                        child: _FeedMessage(colors: colors, text: l10n.feedLoadError),
                      ),
                    ),
                  ],
                  data: (FeedPostsState state) => _postSlivers(colors, state, isSignedIn),
                ),
              const SliverPadding(padding: EdgeInsets.only(bottom: KiteSpacing.s8)),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _postSlivers(KiteColors colors, FeedPostsState state, bool isSignedIn) {
    // A57: "il feed è vuoto" solo quando nemmeno il server ha altre pagine.
    // Con `hasMore` a `true` e nessun post visibile la pagina è stata svuotata
    // dal filtro blocchi: si mostra "Carica altri", non un empty state falso.
    if (state.posts.isEmpty && !state.hasMore) {
      return [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: KiteSpacing.s5),
          sliver: SliverToBoxAdapter(
            child: _EmptyFeed(
              colors: colors,
              isSignedIn: isSignedIn,
              onSignIn: _handleSignIn,
              // go, non push: /history è la root di un altro branch dello
              // StatefulShellRoute — una push lo impilerebbe DENTRO il branch
              // Feed (A15).
              onGoToSessions: () => context.go(KiteRoutes.history),
            ),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: KiteSpacing.s5),
        sliver: SliverList.separated(
          itemCount: state.posts.length,
          separatorBuilder: (BuildContext context, int i) => const SizedBox(height: 12),
          itemBuilder: (BuildContext context, int i) {
            final FeedPost post = state.posts[i];
            return _FeedCard(
              colors: colors,
              post: post,
              // Il "2H AGO" della card si calcola al build da
              // `post.startedAt` (E7.3): l'orologio arriva da
              // [clockProvider] (N12) così un test lo può fissare.
              now: ref.watch(clockProvider)(),
              // push, not go — preserves the Feed stack so back from Post
              // Detail returns here.
              onTap: () => context.push(KiteRoutes.post(post.id)),
              onAvatarTap: () => showMiniProfileSheet(context, ref, userId: post.authorId),
              onSendIt: () => _handleSendIt(post),
              reacting: _reactingPostIds.contains(post.id),
            );
          },
        ),
      ),
      if (state.hasMore)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, 14, KiteSpacing.s5, 0),
          sliver: SliverToBoxAdapter(
            child: KiteOutlineButton(
              colors: colors,
              label: _loadingMoreTap
                  ? AppLocalizations.of(context).feedLoadingMore
                  : AppLocalizations.of(context).feedLoadMore,
              onPressed: _loadingMoreTap ? null : _handleLoadMore,
            ),
          ),
        ),
    ];
  }
}

// ── Offline / empty / error states ─────────────────────────────────────────

class _FeedMessage extends StatelessWidget {
  const _FeedMessage({required this.colors, required this.text});

  final KiteColors colors;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: KiteText.note(color: colors.textTertiary),
      ),
    );
  }
}

/// Contract: constant copy either way, only the CTA changes — "Vai alle
/// sessioni" (signed in, closest real flow to "publish a session": History
/// is where an existing local session gets published) vs "Accedi" (signed
/// out).
class _EmptyFeed extends StatelessWidget {
  const _EmptyFeed({
    required this.colors,
    required this.isSignedIn,
    required this.onSignIn,
    required this.onGoToSessions,
  });

  final KiteColors colors;
  final bool isSignedIn;
  final VoidCallback onSignIn;
  final VoidCallback onGoToSessions;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Text(
            l10n.feedEmpty,
            textAlign: TextAlign.center,
            style: KiteText.note(color: colors.textTertiary),
          ),
          const SizedBox(height: KiteSpacing.s4),
          KiteOutlineButton(
            colors: colors,
            label: isSignedIn ? l10n.feedGoToSessions : l10n.loginTitle,
            onPressed: isSignedIn ? onGoToSessions : onSignIn,
          ),
        ],
      ),
    );
  }
}

// ── Leaderboards entry link ─────────────────────────────────────────────

/// `LEADERBOARDS ›` — a small mono text link, same 48×48 minimum tap-target
/// padding technique `home_screen.dart`'s `_TapLink` uses for its own
/// trailing links (duplicated locally rather than shared/exported from a
/// screen file, matching this codebase's established per-screen-file
/// convention for this exact component).
class _LeaderboardLink extends StatelessWidget {
  const _LeaderboardLink({required this.colors, required this.onTap});

  final KiteColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: AppLocalizations.of(context).a11yLeaderboards,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Align(
            alignment: Alignment.centerRight,
            child: MonoLabel(
              AppLocalizations.of(context).feedLeaderboardsLink,
              color: colors.textSecondary,
              uppercase: false,
            ),
          ),
        ),
      ),
    );
  }
}

// ── Feed card ────────────────────────────────────────────────────────────

/// ui-spec §2 "Feed card" anatomy + §3 5.1's two sample cards. Marco's card
/// (`isSpotRecord == false`) uses the 4-metric grid variant — no track strip:
/// no per-post track series exists server-side (A58); Sofia's
/// (`isSpotRecord == true`) swaps in the inline "hero jump card" variant
/// instead of the metric row/sparkline.
class _FeedCard extends StatelessWidget {
  const _FeedCard({
    required this.colors,
    required this.post,
    required this.now,
    required this.onTap,
    required this.onAvatarTap,
    required this.onSendIt,
    required this.reacting,
  });

  final KiteColors colors;
  final FeedPost post;

  /// Istante di riferimento del "2H AGO" dell'header — iniettato dal parent
  /// ([clockProvider]) invece di leggere `DateTime.now()` qui dentro.
  final DateTime now;
  final VoidCallback onTap;

  /// T12 — tap avatar → mini profile sheet (contract: "tap avatar → mini
  /// profilo con follow"). Independent tap target from [onTap] (the card's
  /// own "open post" tap) — `_CardHeader`'s avatar circle wraps its own
  /// `GestureDetector` so a tap there never also opens the post.
  final VoidCallback onAvatarTap;

  /// A98 — tap sulla cella SEND IT della action bar. Come [onAvatarTap] è un
  /// tap target a sé: la cella ha il proprio `GestureDetector` e vince
  /// l'arena sul tap della card.
  final VoidCallback onSendIt;

  /// Un SEND IT su questo post è ancora in volo: la cella resta un tap
  /// target (assorbe il tap invece di lasciarlo cadere sulla card, che
  /// aprirebbe il post detail) ma è annunciata come disabilitata.
  final bool reacting;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Il tap "apri il post" vive su un nodo semantico *dedicato* e
        // foglia, non su un contenitore attorno alla card:
        // - un `Semantics(button: true, onTap:)` senza `label` è un bottone
        //   senza nome accessibile (WCAG 4.1.2);
        // - un nodo con figli non-merged non è esposto come accessibility
        //   element su iOS, quindi la navigazione primaria del Feed
        //   diventerebbe irraggiungibile a VoiceOver.
        // Mettergli invece una `label` sopra la card intera concatenerebbe
        // il riassunto a tutte le righe che poi lo ripetono (N281): il nodo
        // dedicato tiene le due cose separate — qui il nome e l'azione, nel
        // contenuto sotto le righe da leggere così come sono.
        // È solo un nodo: `SizedBox.expand` non disegna e non assorbe tap,
        // quindi avatar e cella SEND IT restano tap target a sé.
        Positioned.fill(
          child: Semantics(
            button: true,
            label: AppLocalizations.of(context).a11yOpenPost(post.authorName),
            onTap: onTap,
            child: const SizedBox.expand(),
          ),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(KiteRadii.r3),
            child: KiteCard(
              colors: colors,
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _CardHeader(
                    colors: colors,
                    post: post,
                    now: now,
                    onAvatarTap: onAvatarTap,
                  ),
                  if (post.isSpotRecord)
                    _HeroRecordInline(colors: colors, post: post)
                  else ...[
                    _MetricRow(colors: colors, post: post),
                    if (post.captionIt != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 13),
                        child: Text(
                          post.captionIt!,
                          style: TextStyle(
                            fontFamily: 'Archivo',
                            fontWeight: FontWeight.w400,
                            fontSize: 12.5,
                            height: 1.5,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                  ],
                  _ActionBar(colors: colors, post: post, onSendIt: onSendIt, reacting: reacting),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CardHeader extends StatelessWidget {
  const _CardHeader({
    required this.colors,
    required this.post,
    required this.now,
    required this.onAvatarTap,
  });

  final KiteColors colors;
  final FeedPost post;
  final DateTime now;
  final VoidCallback onAvatarTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: AppLocalizations.of(
              context,
            ).a11yOpenProfileOf(post.authorName),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onAvatarTap,
              child: KiteAvatar(
                colors: colors,
                avatarUrl: post.avatarUrl,
                name: post.authorName,
                size: 32,
                borderColor: colors.hairline,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  post.authorName,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  AppLocalizations.of(context).feedPostMetaCaption(
                    post.spotName.toUpperCase(),
                    AppLocalizations.of(context).timeAgo(post.startedAt, now),
                  ),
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
          _SportBadge(colors: colors, sport: post.sport),
        ],
      ),
    );
  }
}

class _SportBadge extends StatelessWidget {
  const _SportBadge({required this.colors, required this.sport});

  final KiteColors colors;
  final Sport sport;

  @override
  Widget build(BuildContext context) {
    final bool isWing = sport == Sport.wing;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(
          // Badge di sola lettura (nessun gesture sopra): bordo decorativo →
          // `hairline`. `hairlineStrong` resta ai controlli (WCAG 1.4.11).
          color: isWing
              ? colors.measure.withValues(alpha: 0.5)
              : colors.hairline,
        ),
        borderRadius: BorderRadius.circular(KiteRadii.r1),
      ),
      child: Text(
        sport.label(AppLocalizations.of(context)),
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontWeight: FontWeight.w600,
          fontSize: 9,
          letterSpacing: 0.1 * 9,
          color: isWing ? colors.measure : colors.textSecondary,
        ),
      ),
    );
  }
}

/// Marco's card — 4-stacked value/label pairs (ui-spec §2 "Feed card":
/// "Metric row: 3–4 stacked value/label pairs"). Only the first
/// (`M MAX`, the height) is amber — this card is not the screen's one
/// "signal" moment (that's Sofia's record card below), so every other value
/// here stays `text.primary`.
class _MetricRow extends StatelessWidget {
  const _MetricRow({required this.colors, required this.post});

  final KiteColors colors;
  final FeedPost post;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // Flexible (loose fit, not Expanded/tight) around each cell: a cell
    // whose content already fits its quarter-share renders at its own
    // natural width exactly as before (no visual change for the current
    // English labels), but a longer localized label (e.g. IT strings run
    // ~35% longer) is bounded to that share and wraps instead of forcing a
    // Row overflow.
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          Flexible(
            child: _MetricCell(
              colors: colors,
              value: post.heightM?.toStringAsFixed(2) ?? '—',
              label: l10n.metricMaxHeightUnitCaption,
              valueColor: colors.signal,
            ),
          ),
          const SizedBox(width: 18),
          Flexible(
            child: _MetricCell(
              colors: colors,
              value: post.foilTimeLabel ?? '—',
              label: l10n.mapModeFoilCaption,
            ),
          ),
          const SizedBox(width: 18),
          Flexible(
            child: _MetricCell(
              colors: colors,
              value: post.topSpeedKt?.toStringAsFixed(1) ?? '—',
              label: l10n.metricKtTopCaption,
            ),
          ),
          const SizedBox(width: 18),
          Flexible(
            child: _MetricCell(
              colors: colors,
              value: post.pumpPerMin?.toString() ?? '—',
              label: l10n.metricPumpPerMinShortCaption,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  const _MetricCell({
    required this.colors,
    required this.value,
    required this.label,
    this.valueColor,
  });

  final KiteColors colors;
  final String value;
  final String label;
  final Color? valueColor;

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
            fontSize: 21,
            height: 1,
            color: valueColor ?? colors.textPrimary,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontWeight: FontWeight.w500,
            fontSize: 9,
            letterSpacing: 0.1 * 9,
            color: colors.textTertiary,
          ),
        ),
      ],
    );
  }
}

/// Sofia's card — inline "hero jump card" variant (ui-spec §3 5.1: "card 2 —
/// Sofia Marino ... `13.2 M · SPOT RECORD` hero jump card"), same amber-
/// bordered anatomy as §2's hero numeral component, scaled down to sit
/// inside a feed card rather than filling a whole screen (that's 5.2's job).
/// This border + numeral is the screen's one permitted amber "signal"
/// moment (task rule) — the action bar below stays `text.secondary` even
/// though the mockup itself renders that `▲ 168` in amber, since letting a
/// second, visually separate element (below a hairline divider) also read
/// amber would violate the "one signal" rule this codebase enforces
/// elsewhere (see `session_detail_screen.dart`'s identical reasoning).
class _HeroRecordInline extends StatelessWidget {
  const _HeroRecordInline({required this.colors, required this.post});

  final KiteColors colors;
  final FeedPost post;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 13),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: colors.signal.withValues(alpha: 0.4)),
          borderRadius: BorderRadius.circular(KiteRadii.r2),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  post.heightM?.toStringAsFixed(1) ?? '—',
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w600,
                    fontSize: 30,
                    height: 0.9,
                    color: colors.signal,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  AppLocalizations.of(context).feedSpotRecordCaption,
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: FontWeight.w500,
                    fontSize: 9,
                    letterSpacing: 0.12 * 9,
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 60,
              height: 40,
              child: SparkArc(
                color: colors.signal,
                baselineColor: colors.hairline,
                showApexDot: false,
                strokeWidth: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// La action bar in fondo alla card (ui-spec §2 "Feed card": "Footer …
/// hairline-divided").
///
/// A98 — prima era decorativa. Il glifo pieno/vuoto veniva da
/// [FeedPost.isSpotRecord] (che sui dati reali è sempre `false`,
/// quindi ogni post sembrava "non ancora reagito" anche a chi aveva appena
/// reagito), nessuna cella era tappabile, e la terza cella mostrava `⤴` per
/// una condivisione che non esiste. Ora il glifo dice davvero se ho reagito e
/// la cella SEND IT è un tap target a sé; la condivisione è sparita finché
/// non esisterà (fase 3), invece di fingere un'azione morta.
class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.colors,
    required this.post,
    required this.onSendIt,
    required this.reacting,
  });

  final KiteColors colors;
  final FeedPost post;
  final VoidCallback onSendIt;
  final bool reacting;

  @override
  Widget build(BuildContext context) {
    // Pieno = ho già reagito, vuoto = non ancora — mai da `isSpotRecord`.
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String sendItGlyph = post.reacted ? '▲' : '△';
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.hairlineSubtle)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _ActionCell(
              colors: colors,
              text: l10n.feedSendItCaption(sendItGlyph, post.sendItCount),
              semanticLabel: post.reacted
                  ? l10n.a11ySendItDone(post.sendItCount)
                  : l10n.a11ySendIt(post.sendItCount),
              onTap: onSendIt,
              busy: reacting,
            ),
          ),
          _ActionDivider(colors: colors),
          Expanded(
            child: _ActionCell(
              colors: colors,
              text: l10n.feedCommentsCaption(post.commentCount),
              semanticLabel: l10n.postComments(post.commentCount),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionDivider extends StatelessWidget {
  const _ActionDivider({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: 48, color: colors.hairlineSubtle);
  }
}

class _ActionCell extends StatelessWidget {
  const _ActionCell({
    required this.colors,
    required this.text,
    required this.semanticLabel,
    this.onTap,
    this.busy = false,
  });

  final KiteColors colors;
  final String text;

  /// Il glifo letto per esteso: VoiceOver leggerebbe `△ 0` come "triangolo
  /// bianco puntato in su, zero".
  final String semanticLabel;

  /// `null` = cella non interattiva (i commenti si aprono dal tap sulla card).
  final VoidCallback? onTap;

  /// L'azione della cella è in volo. [onTap] resta agganciato apposta: un
  /// `GestureDetector` senza recognizer non vince l'arena, quindi mettere
  /// `onTap` a `null` qui farebbe vincere il `GestureDetector` della card e
  /// il tap "disabilitato" aprirebbe il post detail. La re-entrancy è
  /// bloccata a monte (`_FeedScreenState._reactingPostIds`); qui si annuncia
  /// solo lo stato a VoiceOver.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final Widget cell = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Center(
        child: Text(
          text,
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontWeight: FontWeight.w500,
            fontSize: 9.5,
            letterSpacing: 0.1 * 9.5,
            color: colors.textSecondary,
          ),
        ),
      ),
    );
    return Semantics(
      button: onTap != null,
      enabled: onTap == null ? null : !busy,
      label: busy
          ? AppLocalizations.of(context).a11yBusySuffix(semanticLabel)
          : semanticLabel,
      // N281 — `excludeSemantics` scarta anche l'azione del figlio: senza
      // questa riga la cella era annunciata come bottone ma senza tap.
      onTap: onTap,
      excludeSemantics: true,
      child: onTap == null
          ? cell
          // Il `GestureDetector` figlio vince l'arena sul tap della card
          // intera: un tap qui reagisce, non apre il post.
          : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: cell),
    );
  }
}
