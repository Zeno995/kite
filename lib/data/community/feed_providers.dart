/// Real Riverpod wiring for the community feed (T10) — mirrors the shape of
/// the mock providers it replaces (`data/mock/mock_providers.dart`'s
/// `feedPostsProvider`/`feedPostProvider`/`postCommentsProvider`) so
/// `feed_screen.dart`/`post_detail_screen.dart` only need to swap their
/// import, not restructure how they watch data. Every provider here is
/// `null`/empty-safe when [supabaseClientProvider] is `null` (offline/not
/// configured, global-constraints.md's tracking-without-login rule) — the
/// screens tell "offline" apart from "genuinely empty" by checking
/// [supabaseClientProvider] directly, not by inspecting these providers'
/// state.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';
import '../../domain/community_models.dart';
import '../remote/supabase_providers.dart';
import 'feed_repository.dart';
import 'post_realtime.dart';
import 'profile_repository.dart'
    show blockAction, blockedProfilesProvider, miniProfileProvider, profileCountsProvider, unblockAction;
import 'spot_repository.dart' show homeSpotIdProvider;

const int _kFeedPageSize = FeedRepository.pageSize;

/// Scope del feed scelto dalle chip ALL/SPOT/FOLLOWING (A60).
enum FeedFilter { all, spot, following }

/// `all` = lo stream "own + public + followers" che la RLS già fonde
/// (comportamento precedente, invariato). `spot`/`following` restringono
/// ulteriormente via [FeedRepository.fetchFeed]'s `spotId`/`authorIds`.
final feedFilterProvider = StateProvider<FeedFilter>((_) => FeedFilter.all);

/// `null` when [supabaseClientProvider] is `null` — same offline-first
/// contract as `syncApiProvider`/`authRepositoryProvider`.
final feedApiProvider = Provider<FeedApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseFeedApi(client);
});

final feedRepositoryProvider = Provider<FeedRepository?>((ref) {
  final FeedApi? api = ref.watch(feedApiProvider);
  return api == null ? null : FeedRepository(api);
});

/// Ultimo set di bloccati letto con successo, per utente. Vive nel
/// `ProviderContainer` (non in una variabile globale) così un test o un
/// cambio utente non se lo trascina dietro: [blockedUserIdsProvider] lo
/// rilegge quando una lettura fallisce, invece di degradare a "nessuno
/// bloccato".
class _BlockedUsersCache {
  String? userId;
  Set<String>? ids;
}

final _blockedUsersCacheProvider = Provider<_BlockedUsersCache>(
  (ref) => _BlockedUsersCache(),
);

/// Blocked-user ids for the signed-in user, cached across feed pages
/// (contract: "lista block in cache provider") rather than refetched by
/// every page — re-runs only when the signed-in user or backend
/// availability actually changes (`ref.watch`), not on every
/// [feedPostsProvider] page load.
///
/// **Il blocco non si bypassa mai in silenzio** (fix round 1, Important 1).
/// La RLS lato server *non* filtra i bloccati sul feed: `sessions_public_
/// select` (`20260804113544_core.sql`) filtra solo su `visibility =
/// 'public'`; l'esclusione dei bloccati esiste solo su `comments_select` e
/// su `sessions_followers_select` (`20260828090000_integrity_hardening.
/// sql`). Restituire un insieme vuoto dopo un errore farebbe quindi
/// ricomparire nel feed i post di chi ho bloccato — su UGC è un requisito
/// App Store, non un dettaglio. Quindi, in ordine:
///
/// 1. un secondo tentativo immediato, perché l'errore tipico qui è
///    transitorio (audit 8: un blip di rete non deve rendere il feed
///    irrecuperabile);
/// 2. se fallisce anche quello, l'**ultimo set valido** dello stesso utente,
///    loggando;
/// 3. se non se n'è mai avuto uno, l'errore si propaga: il feed mostra il
///    proprio stato di errore con il pull-to-refresh per riprovare. Meglio
///    un feed che non carica di un feed che mostra chi ho bloccato.
final blockedUserIdsProvider = FutureProvider<Set<String>>((ref) async {
  final FeedRepository? repo = ref.watch(feedRepositoryProvider);
  // `valueOrNull` e non `.future`: ogni consumatore (build/refresh/loadMore)
  // attende già la prima emissione di `authUserProvider` prima di leggere
  // questo provider, quindi qui il valore è sempre quello risolto.
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  final _BlockedUsersCache cache = ref.watch(_blockedUsersCacheProvider);
  if (repo == null || userId == null) return const {};

  Set<String> remember(Set<String> ids) {
    cache
      ..userId = userId
      ..ids = ids;
    return ids;
  }

  try {
    return remember(await repo.fetchBlockedUserIds(userId));
  } catch (e, st) {
    KiteLog.w('feed', 'lista bloccati: primo tentativo fallito, riprovo', error: e, stackTrace: st);
    try {
      return remember(await repo.fetchBlockedUserIds(userId));
    } catch (e2, st2) {
      final Set<String>? lastGood = cache.userId == userId ? cache.ids : null;
      if (lastGood != null) {
        KiteLog.w(
          'feed',
          'lista bloccati non caricata: uso l\'ultimo set valido',
          error: e2,
          stackTrace: st2,
        );
        return lastGood;
      }
      KiteLog.e(
        'feed',
        'lista bloccati non caricata e nessun set valido in cache: il feed resta in errore',
        error: e2,
        stackTrace: st2,
      );
      rethrow;
    }
  }
});

/// [feedPostsProvider]'s value — one always-growing page list.
/// [FeedPostsNotifier.build]/`refresh` resolve to [empty] (never an error)
/// when the backend isn't configured, matching the offline-first contract
/// every other real provider in this codebase follows.
class FeedPostsState {
  const FeedPostsState({required this.posts, required this.hasMore});

  final List<FeedPost> posts;
  final bool hasMore;

  static const FeedPostsState empty = FeedPostsState(posts: [], hasMore: false);
}

/// Backs [feedPostsProvider]. Tracks its own `(started_at, id)` keyset
/// cursor — not part of [FeedPostsState] since no screen needs to read it,
/// only [loadMore] itself.
class FeedPostsNotifier extends AsyncNotifier<FeedPostsState> {
  FeedCursor? _cursor;

  /// Parametri di scope risolti dall'ultimo [_resolveScope] — riusati da
  /// [refresh]/[loadMore] senza rirosolvere il filtro a ogni pagina.
  String? _spotId;
  List<String>? _authorIds;

  /// Risolve [feedFilterProvider] → `spotId`/`authorIds` per
  /// [FeedRepository.fetchFeed]. Ritorna `false` quando il filtro scelto non
  /// è applicabile (FOLLOWING da sloggati): il feed resta vuoto, mai un
  /// errore — stesso principio "mai un catch muto" applicato a uno stato,
  /// non a un'eccezione.
  Future<bool> _resolveScope({required bool watch}) async {
    final FeedFilter filter = watch ? ref.watch(feedFilterProvider) : ref.read(feedFilterProvider);
    _spotId = null;
    _authorIds = null;
    switch (filter) {
      case FeedFilter.all:
        return true;
      case FeedFilter.spot:
        _spotId = watch ? ref.watch(homeSpotIdProvider) : ref.read(homeSpotIdProvider);
        return _spotId != null;
      case FeedFilter.following:
        final String? me = ref.read(authUserProvider).valueOrNull?.id;
        if (me == null) return false;
        final FeedRepository? repo = ref.read(feedRepositoryProvider);
        if (repo == null) return false;
        _authorIds = [...await repo.followeeIds(me), me];
        return true;
    }
  }

  /// A57 — quante pagine server consecutive interamente nascoste dal filtro
  /// blocchi [_fetchVisiblePage] tira avanti da sola prima di arrendersi.
  /// Un tetto serve: un feed fatto solo di autori bloccati altrimenti
  /// scorrerebbe l'intera tabella in un colpo.
  static const int _kMaxBlockedPagesSkipped = 5;

  /// Una pagina con **almeno un post visibile**, o l'ultima pagina raggiunta
  /// entro [_kMaxBlockedPagesSkipped] salti.
  ///
  /// A57: il filtro blocchi è locale (`FeedRepository.fetchFeed` scarta le
  /// righe dopo che il server le ha consegnate), quindi una pagina può
  /// tornare vuota pur avendone altre dietro. Chiamare `fetchFeed` una volta
  /// sola faceva dire "il feed è vuoto" con 20 post visibili a una pagina di
  /// distanza — e l'unico modo di raggiungerli, "Carica altri", non veniva
  /// nemmeno disegnato. Un `hasMore` a `true` su una pagina vuota resta
  /// comunque onesto: lo schermo mostra il bottone, non l'empty state.
  Future<FeedPage> _fetchVisiblePage(
    FeedRepository repo, {
    required Set<String> blocked,
    required String? currentUserId,
    FeedCursor? before,
  }) async {
    Future<FeedPage> fetch(FeedCursor? cursor) => repo.fetchFeed(
      before: cursor,
      limit: _kFeedPageSize,
      blockedUserIds: blocked,
      currentUserId: currentUserId,
      spotId: _spotId,
      authorIds: _authorIds,
    );

    FeedPage page = await fetch(before);
    var skipped = 0;
    // `hasMore` vero implica una pagina server non vuota, quindi un
    // `nextCursor` non nullo: il ciclo avanza sempre.
    while (page.posts.isEmpty && page.hasMore && skipped < _kMaxBlockedPagesSkipped) {
      skipped++;
      page = await fetch(page.nextCursor);
    }
    return page;
  }

  /// Re-entrancy guard for [loadMore] — `state` itself stays `AsyncData`
  /// throughout an in-flight `loadMore` (it only ever becomes `AsyncLoading`
  /// on the very first [build] or on [refresh]), so `state.isLoading` can't
  /// tell "a load-more is already running" apart from "idle"; this flag can.
  bool _loadingMore = false;

  /// Incrementata da ogni [build] e da ogni [refresh]: un [loadMore] partito
  /// prima e atterrato dopo confronta la generazione catturata e si arrende
  /// invece di riscrivere la pagina 1 vecchia sopra il refresh appena
  /// concluso (audit 88).
  int _generation = 0;

  @override
  Future<FeedPostsState> build() async {
    _generation++;
    // `.future`, non `.valueOrNull`: `authUserProvider` parte sempre da
    // `AsyncLoading` e emette l'utente subito dopo, quindi leggerne il valore
    // corrente farebbe partire la prima pagina da sloggati e poi di nuovo da
    // loggati — due fetch concorrenti a ogni apertura del feed (N325).
    // Attendere la prima emissione ne lascia una sola; una emissione
    // successiva (sign-in/out) rifà comunque il build.
    final User? user = await ref.watch(authUserProvider.future);
    final String? userId = user?.id;
    final FeedRepository? repo = ref.watch(feedRepositoryProvider);
    if (repo == null) {
      _cursor = null;
      return FeedPostsState.empty;
    }
    // Feed vuoto (mai un errore) quando il filtro scelto non è applicabile —
    // FOLLOWING da sloggati (A60).
    if (!await _resolveScope(watch: true)) return FeedPostsState.empty;
    // `read`, non `watch`: [refresh] invalida questo provider per rileggere la
    // lista dopo un errore, e un `watch` trasformerebbe quella invalidazione
    // in un rebuild che corre contro il refresh stesso. Il blocco di un utente
    // passa da `blockUserAndRefreshFeed`, che invalida esplicitamente anche
    // [feedPostsProvider]; un cambio di utente rifà comunque questo build, e
    // la `read` qui sotto rilegge la lista aggiornata.
    final Set<String> blocked = await ref.read(blockedUserIdsProvider.future);
    final FeedPage page = await _fetchVisiblePage(repo, blocked: blocked, currentUserId: userId);
    _cursor = page.nextCursor;
    return FeedPostsState(posts: page.posts, hasMore: page.hasMore);
  }

  /// Pull-to-refresh. Non distrugge nulla: durante la richiesta lo stato resta
  /// `AsyncLoading` **con** il valore precedente, e se fallisce si torna al
  /// valore precedente restituendo l'errore al chiamante, che lo mostra come
  /// SnackBar (audit 35). Ritorna `null` quando è andata bene.
  Future<Object?> refresh() async {
    _generation++;
    final int generation = _generation;
    final FeedPostsState? previous = state.valueOrNull;
    state = const AsyncValue<FeedPostsState>.loading().copyWithPrevious(state);
    // La lista bloccati è in cache e non si invalida da sola: senza questo un
    // suo errore restava valido per sempre e ogni refresh riproponeva lo
    // stesso stato rotto (audit 8).
    ref.invalidate(blockedUserIdsProvider);
    try {
      final FeedRepository? repo = ref.read(feedRepositoryProvider);
      if (repo == null) {
        state = const AsyncValue.data(FeedPostsState.empty);
        return null;
      }
      // Stessa sorgente del `build`: `authUserProvider.future`, non il valore
      // corrente (fix round 1, Important 2). Un pull-to-refresh partito prima
      // della prima emissione dello stream auth leggerebbe `null` e
      // rifetcherebbe il feed da sloggato — niente `or(...)` lato server e
      // niente cintura `_isOwnNonPublic`, quindi le proprie sessioni private
      // rientrerebbero nel feed via `sessions_select_own` (C0).
      final User? user = await ref.read(authUserProvider.future);
      final String? userId = user?.id;
      if (!await _resolveScope(watch: false)) {
        if (generation == _generation) state = const AsyncValue.data(FeedPostsState.empty);
        _cursor = null;
        return null;
      }
      final Set<String> blocked = await ref.read(blockedUserIdsProvider.future);
      final FeedPage page = await _fetchVisiblePage(repo, blocked: blocked, currentUserId: userId);
      if (generation != _generation) return null;
      // Il cursore si sposta solo a refresh riuscito.
      _cursor = page.nextCursor;
      state = AsyncData<FeedPostsState>(FeedPostsState(posts: page.posts, hasMore: page.hasMore));
      return null;
    } catch (e, st) {
      KiteLog.w('feed', 'refresh fallito', error: e, stackTrace: st);
      if (generation == _generation) {
        state = previous == null
            ? AsyncValue<FeedPostsState>.error(e, st)
            : AsyncData<FeedPostsState>(previous);
      }
      return e;
    }
  }

  /// Appende la pagina successiva. `null` quando è andata bene o quando non
  /// c'era nulla da fare.
  Future<Object?> loadMore() async {
    final FeedPostsState? current = state.valueOrNull;
    if (_loadingMore || current == null || !current.hasMore) return null;
    final FeedRepository? repo = ref.read(feedRepositoryProvider);
    if (repo == null) return null;
    final int generation = _generation;
    _loadingMore = true;
    try {
      // Come in [build]/[refresh]: si attende la prima emissione dell'utente
      // invece di leggerne il valore corrente, o una pagina successiva
      // caricata troppo presto tornerebbe da sloggata (C0, fix round 1).
      final User? user = await ref.read(authUserProvider.future);
      final String? userId = user?.id;
      final Set<String> blocked = await ref.read(blockedUserIdsProvider.future);
      final FeedPage page = await _fetchVisiblePage(
        repo,
        blocked: blocked,
        currentUserId: userId,
        before: _cursor,
      );
      // Un refresh (o un rebuild) concluso nel frattempo ha già riscritto lo
      // stato e il cursore: questa pagina è di un'altra epoca, si scarta.
      if (generation != _generation) return null;
      _cursor = page.nextCursor ?? _cursor;
      final FeedPostsState now = state.valueOrNull ?? current;
      state = AsyncData<FeedPostsState>(
        FeedPostsState(posts: [...now.posts, ...page.posts], hasMore: page.hasMore),
      );
      return null;
    } catch (e, st) {
      KiteLog.w('feed', 'loadMore fallito', error: e, stackTrace: st);
      return e;
    } finally {
      _loadingMore = false;
    }
  }

  /// Allinea i contatori — e, dopo un SEND IT, [FeedPost.reacted] (A98) — di
  /// **una** card senza rifare alcuna richiesta e senza perdere le pagine
  /// caricate: `ref.invalidate(feedPostsProvider)` le butterebbe via. No-op
  /// se il post non è (più) in lista (audit 34).
  void patchPost(String sessionId, {int sendItDelta = 0, int commentDelta = 0, bool? reacted}) {
    final FeedPostsState? current = state.valueOrNull;
    if (current == null || (sendItDelta == 0 && commentDelta == 0 && reacted == null)) return;
    var found = false;
    final List<FeedPost> posts = [
      for (final FeedPost p in current.posts)
        if (p.id != sessionId)
          p
        else ...[
          () {
            found = true;
            return p.copyWith(
              sendItCount: (p.sendItCount + sendItDelta).clamp(0, 1 << 30),
              commentCount: (p.commentCount + commentDelta).clamp(0, 1 << 30),
              reacted: reacted,
            );
          }(),
        ],
    ];
    if (!found) return;
    state = AsyncData<FeedPostsState>(FeedPostsState(posts: posts, hasMore: current.hasMore));
  }
}

final feedPostsProvider = AsyncNotifierProvider<FeedPostsNotifier, FeedPostsState>(
  FeedPostsNotifier.new,
);

/// Post singolo (5.2) + se il signed-in user ha già reagito. `null` = assente
/// o nascosto dalla RLS (privata, non mia, non seguita) — `post_detail_
/// screen.dart` lo rende come "Post non trovato.".
///
/// Notifier (non più `FutureProvider`) perché il realtime e le mutazioni
/// locali devono poter **correggere** il conteggio senza rileggere la riga
/// con i suoi 5 embed a ogni evento (N258). `AutoDispose` (N260): il pop di
/// `PostDetailScreen` libera post e lista commenti, e la riapertura rifetcha
/// invece di mostrare contatori/commenti fermi alla prima apertura.
class PostDetailNotifier extends AutoDisposeFamilyAsyncNotifier<PostDetail?, String> {
  @override
  Future<PostDetail?> build(String sessionId) async {
    final FeedRepository? repo = ref.watch(feedRepositoryProvider);
    if (repo == null) return null;
    // `.future`, non `.valueOrNull`: stessa ragione di
    // [FeedPostsNotifier.build] (N325). `authUserProvider` parte sempre da
    // `AsyncLoading` e emette subito dopo, quindi leggerne il valore corrente
    // rileggeva la riga del post **due volte** a ogni apertura — con i suoi 5
    // embed — la prima da sloggati, con `reacted: false` sbagliato per un
    // istante.
    final User? user = await ref.watch(authUserProvider.future);
    return repo.fetchPost(sessionId, currentUserId: user?.id);
  }

  /// Rilettura completa — usata solo quando davvero serve (ricomparsa dopo un
  /// errore, cambio di visibilità). Rilegge con `ref.read`: `ref.watch` vive
  /// solo dentro [build], e le dipendenze sono già registrate lì.
  Future<void> reload() async {
    final FeedRepository? repo = ref.read(feedRepositoryProvider);
    if (repo == null) {
      state = const AsyncData<PostDetail?>(null);
      return;
    }
    final String? userId = ref.read(authUserProvider).valueOrNull?.id;
    state = const AsyncValue<PostDetail?>.loading().copyWithPrevious(state);
    state = await AsyncValue.guard(() => repo.fetchPost(arg, currentUserId: userId));
  }

  /// Correzione in loco. No-op finché il post non è caricato: non si inventa
  /// un [PostDetail] a partire da un delta.
  void patch({int sendItDelta = 0, int commentDelta = 0, bool? reacted}) {
    final PostDetail? current = state.valueOrNull;
    if (current == null) return;
    if (sendItDelta == 0 && commentDelta == 0 && reacted == null) return;
    state = AsyncData<PostDetail?>(
      current.copyWith(
        post: current.post.copyWith(
          sendItCount: (current.post.sendItCount + sendItDelta).clamp(0, 1 << 30),
          commentCount: (current.post.commentCount + commentDelta).clamp(0, 1 << 30),
          // Anche sul post incapsulato, non solo su [PostDetail.reacted]: da
          // A98 [FeedPost.reacted] esiste e le due copie devono coincidere.
          reacted: reacted,
        ),
        reacted: reacted,
      ),
    );
  }
}

final feedPostProvider = AsyncNotifierProvider.autoDispose.family<PostDetailNotifier, PostDetail?, String>(
  PostDetailNotifier.new,
);

/// Stato della lista commenti di un post: la pagina più recente più le
/// eventuali pagine più vecchie già caricate.
class CommentsState {
  const CommentsState({required this.comments, required this.hasOlder});

  final List<Comment> comments;
  final bool hasOlder;

  static const CommentsState empty = CommentsState(comments: [], hasOlder: false);
}

/// `autoDispose` (N260): stessa ragione di [feedPostProvider] — la lista
/// commenti non deve restare ferma alla prima apertura del post.
class PostCommentsNotifier extends AutoDisposeFamilyAsyncNotifier<CommentsState, String> {
  CommentCursor? _olderCursor;
  bool _loadingOlder = false;

  @override
  Future<CommentsState> build(String sessionId) async {
    final FeedRepository? repo = ref.watch(feedRepositoryProvider);
    if (repo == null) {
      _olderCursor = null;
      return CommentsState.empty;
    }
    final CommentPage page = await repo.fetchComments(sessionId);
    _olderCursor = page.olderCursor;
    return CommentsState(comments: page.comments, hasOlder: page.hasOlder);
  }

  /// Antepone la pagina di commenti più vecchia. No-op se non ce n'è.
  /// `null` = andata bene o nulla da fare, altrimenti l'errore — stesso
  /// contratto di [FeedPostsNotifier.loadMore] (fix round 1, Important 1):
  /// prima non c'era alcun `catch`, quindi un errore transiente nel fetch
  /// diventava un'eccezione async non gestita, senza log né stato d'errore
  /// visibile al rider.
  Future<Object?> loadOlder() async {
    final CommentsState? current = state.valueOrNull;
    if (_loadingOlder || current == null || !current.hasOlder) return null;
    final FeedRepository? repo = ref.read(feedRepositoryProvider);
    if (repo == null) return null;
    _loadingOlder = true;
    try {
      final CommentPage page = await repo.fetchComments(arg, before: _olderCursor);
      _olderCursor = page.olderCursor ?? _olderCursor;
      state = AsyncData<CommentsState>(
        CommentsState(
          comments: [...page.comments, ...current.comments],
          hasOlder: page.hasOlder,
        ),
      );
      return null;
    } catch (e, st) {
      KiteLog.w('feed', 'loadOlder fallito su $arg', error: e, stackTrace: st);
      return e;
    } finally {
      _loadingOlder = false;
    }
  }
}

final postCommentsProvider =
    AsyncNotifierProvider.autoDispose.family<PostCommentsNotifier, CommentsState, String>(
      PostCommentsNotifier.new,
    );

/// Alterna la reazione del signed-in user su [sessionId] e allinea
/// **entrambe** le viste (post aperto e card in lista) senza rileggere nulla.
/// Il chiamante ha già passato da `ensureSignedIn` (contratto: "Mutazioni
/// passano da ensureSignedIn") — un utente `null` qui è un no-op difensivo.
///
/// Prende un [ProviderContainer], non un `WidgetRef`: `WidgetRef.invalidate`
/// dopo un `await` lancia `StateError` se nel frattempo il widget è stato
/// smontato — inghiottito nel caso reazione (che quindi restava non
/// aggiornata) e non gestito nel caso commento (N297). Il container vive
/// quanto la `ProviderScope`, non quanto lo schermo.
Future<void> toggleReaction(
  ProviderContainer container,
  String sessionId, {
  required bool currentlyReacted,
}) async {
  final FeedRepository? repo = container.read(feedRepositoryProvider);
  final String? userId = container.read(authRepositoryProvider)?.currentUser?.id;
  if (repo == null || userId == null) return;
  await repo.toggleReaction(sessionId: sessionId, userId: userId, currentlyReacted: currentlyReacted);
  final int delta = currentlyReacted ? -1 : 1;
  // `exists`: dal feed il post detail non è aperto, e leggerne il notifier lo
  // creerebbe da zero — cioè una lettura completa della riga con i suoi 5
  // embed, per poi buttarla via (`autoDispose`). Si allinea solo se c'è già.
  if (container.exists(feedPostProvider(sessionId))) {
    container.read(feedPostProvider(sessionId).notifier).patch(sendItDelta: delta, reacted: !currentlyReacted);
  }
  container.read(feedPostsProvider.notifier).patchPost(sessionId, sendItDelta: delta, reacted: !currentlyReacted);
}

/// Pubblica un commento su [sessionId], poi allinea i due contatori in loco e
/// rilegge la sola lista commenti (il testo e l'autore del nuovo commento
/// richiedono comunque una lettura). Lancia [FeedValidationException] con la
/// copy italiana pronta da mostrare su rifiuto di lunghezza/moderazione — i
/// chiamanti mostrano `error.message` direttamente.
Future<void> addFeedComment(ProviderContainer container, String sessionId, String body) async {
  final FeedRepository? repo = container.read(feedRepositoryProvider);
  final String? userId = container.read(authRepositoryProvider)?.currentUser?.id;
  if (repo == null || userId == null) return;
  await repo.addComment(sessionId: sessionId, userId: userId, rawBody: body);
  container.read(feedPostProvider(sessionId).notifier).patch(commentDelta: 1);
  container.read(feedPostsProvider.notifier).patchPost(sessionId, commentDelta: 1);
  container.invalidate(postCommentsProvider(sessionId));
}

/// Blocks [targetUserId] for the signed-in user and refreshes every cached
/// state that block affects — the **one** place "block" is fully performed
/// in this codebase (fix round 1, Critical 1: every screen that can block a
/// user must call this, never [blockAction] directly, or the block silently
/// doesn't take effect until the app restarts).
///
/// [blockedUserIdsProvider] is cached across feed pages by design (its own
/// doc comment: "lista block in cache provider" — a block shouldn't cost a
/// lookup per scroll), which means nothing invalidates it automatically;
/// [feedPostsProvider] reads it once via `ref.read(blockedUserIdsProvider.
/// future)` in [FeedPostsNotifier.build] and otherwise never re-checks it.
/// Before this fix, every call site invalidated at most [feedPostsProvider]
/// (post detail) or nothing at all (the mini profile sheet's ⋯ — the most
/// common block path: avatar tap → mini profile → ⋯ → Blocca — had no
/// `onBlocked` wired at all), so [feedPostsProvider] rebuilt against the
/// *same stale* [blockedUserIdsProvider] value either way and the blocked
/// author's posts kept showing. Invalidating both, in order, guarantees
/// [feedPostsProvider] rebuilds against a freshly-fetched blocked set.
Future<void> blockUserAndRefreshFeed(WidgetRef ref, String targetUserId) async {
  await blockAction(ref, targetUserId);
  ref.invalidate(blockedUserIdsProvider);
  ref.invalidate(feedPostsProvider);
  // Il blocco cancella le follow nei due sensi (trigger
  // `integrity_hardening.sql`): senza queste, il mini profilo restava su
  // FOLLOWING e i contatori sui numeri di prima (N121).
  ref.invalidate(miniProfileProvider(targetUserId));
  ref.invalidate(profileCountsProvider(targetUserId));
  final String? me = ref.read(authRepositoryProvider)?.currentUser?.id;
  if (me != null) {
    ref.invalidate(miniProfileProvider(me));
    ref.invalidate(profileCountsProvider(me));
  }
}

/// Speculare a [blockUserAndRefreshFeed]: sblocca e invalida le stesse
/// cache più la lista bloccati.
Future<void> unblockUserAndRefreshFeed(WidgetRef ref, String targetUserId) async {
  await unblockAction(ref, targetUserId);
  ref.invalidate(blockedProfilesProvider);
  ref.invalidate(blockedUserIdsProvider);
  ref.invalidate(feedPostsProvider);
}

/// Realtime del solo post aperto (contratto: "Realtime nel post aperto …
/// solo nel post aperto"). Da chiamare una volta in `initState`, invocando
/// il callback restituito da `dispose`.
///
/// Tre cose che prima non faceva:
/// - non usa più il `WidgetRef` dello `State`: un evento in arrivo mentre il
///   `phx_leave` è ancora in volo invocava `ref.invalidate` su un ref
///   disposto e lanciava `StateError` dentro l'handler del websocket
///   (audit 33). Ora c'è un flag `disposed` **e** un [ProviderContainer];
/// - usa il payload: un INSERT/DELETE su `reactions` muove il contatore in
///   loco, zero richieste, invece di rileggere post + lista commenti (N258);
/// - i commenti coalescono: una raffica produce una sola rilettura della
///   lista dopo [commentDebounce].
///
/// Sottoscrizione no-op (un callback che non fa nulla) quando
/// [postRealtimeApiProvider] è `null` — offline/non configurato, e ogni
/// widget test che non lo overrida.
VoidCallback subscribePostRealtime(
  ProviderContainer container,
  String sessionId, {
  String? currentUserId,
  Duration commentDebounce = const Duration(milliseconds: 500),
}) {
  final PostRealtimeApi? api = container.read(postRealtimeApiProvider);
  if (api == null) return () {};

  var disposed = false;
  Timer? commentTimer;

  int deltaOf(PostRealtimeChange change) => switch (change) {
    PostRealtimeChange.insert => 1,
    PostRealtimeChange.delete => -1,
    PostRealtimeChange.update => 0,
  };

  void onEvent(PostRealtimeEvent event) {
    if (disposed) return;
    // La mia stessa mutazione ha già aggiornato lo stato localmente
    // (`toggleReaction`/`addFeedComment`): contarla di nuovo raddoppierebbe.
    if (event.userId != null && event.userId == currentUserId) return;
    final int delta = deltaOf(event.change);
    switch (event.table) {
      case PostRealtimeTable.reactions:
        if (delta == 0) return;
        container.read(feedPostProvider(sessionId).notifier).patch(sendItDelta: delta);
        container.read(feedPostsProvider.notifier).patchPost(sessionId, sendItDelta: delta);
      case PostRealtimeTable.comments:
        if (delta != 0) {
          container.read(feedPostProvider(sessionId).notifier).patch(commentDelta: delta);
          container.read(feedPostsProvider.notifier).patchPost(sessionId, commentDelta: delta);
        }
        // Il testo del commento nuovo (e il suo autore) richiedono comunque
        // una lettura: una sola, dopo il debounce.
        commentTimer?.cancel();
        commentTimer = Timer(commentDebounce, () {
          if (disposed) return;
          container.invalidate(postCommentsProvider(sessionId));
        });
    }
  }

  final VoidCallback unsubscribe = api.subscribe(sessionId: sessionId, onEvent: onEvent);

  return () {
    disposed = true;
    commentTimer?.cancel();
    unsubscribe();
  };
}
