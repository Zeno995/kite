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
import 'profile_repository.dart' show blockAction;

const int _kFeedPageSize = FeedRepository.pageSize;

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
    // `read`, non `watch`: [refresh] invalida questo provider per rileggere la
    // lista dopo un errore, e un `watch` trasformerebbe quella invalidazione
    // in un rebuild che corre contro il refresh stesso. Il blocco di un utente
    // passa da `blockUserAndRefreshFeed`, che invalida esplicitamente anche
    // [feedPostsProvider]; un cambio di utente rifà comunque questo build, e
    // la `read` qui sotto rilegge la lista aggiornata.
    final Set<String> blocked = await ref.read(blockedUserIdsProvider.future);
    final FeedPage page = await repo.fetchFeed(
      limit: _kFeedPageSize,
      blockedUserIds: blocked,
      currentUserId: userId,
    );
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
      final Set<String> blocked = await ref.read(blockedUserIdsProvider.future);
      final FeedPage page = await repo.fetchFeed(
        limit: _kFeedPageSize,
        blockedUserIds: blocked,
        currentUserId: userId,
      );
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
      final FeedPage page = await repo.fetchFeed(
        before: _cursor,
        limit: _kFeedPageSize,
        blockedUserIds: blocked,
        currentUserId: userId,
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

  /// Allinea i contatori di **una** card senza rifare alcuna richiesta e senza
  /// perdere le pagine caricate: `ref.invalidate(feedPostsProvider)` le
  /// butterebbe via. No-op se il post non è (più) in lista (audit 34).
  void patchPost(String sessionId, {int sendItDelta = 0, int commentDelta = 0}) {
    final FeedPostsState? current = state.valueOrNull;
    if (current == null || (sendItDelta == 0 && commentDelta == 0)) return;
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

/// Single post (post detail, 5.2) + whether the signed-in user has reacted
/// to it. `null` — missing or RLS-hidden (private, not mine, not followed)
/// — renders `post_detail_screen.dart`'s "Post not found." state, same
/// contract the mock `feedPostProvider` had.
final feedPostProvider = FutureProvider.family<PostDetail?, String>((ref, sessionId) async {
  final FeedRepository? repo = ref.watch(feedRepositoryProvider);
  if (repo == null) return null;
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  return repo.fetchPost(sessionId, currentUserId: userId);
});

final postCommentsProvider = FutureProvider.family<List<Comment>, String>((ref, sessionId) async {
  final FeedRepository? repo = ref.watch(feedRepositoryProvider);
  if (repo == null) return const [];
  return repo.fetchComments(sessionId);
});

/// Toggles the signed-in user's reaction on [sessionId] and refreshes
/// [feedPostProvider] so the post-detail screen picks up the new count/
/// state. Caller must already have gated this behind `ensureSignedIn`
/// (contract: "Mutazioni passano da ensureSignedIn") — a `null` current user
/// here is a defensive no-op, not expected in practice post-gate.
Future<void> toggleReaction(
  WidgetRef ref,
  String sessionId, {
  required bool currentlyReacted,
}) async {
  final FeedRepository? repo = ref.read(feedRepositoryProvider);
  final String? userId = ref.read(authRepositoryProvider)?.currentUser?.id;
  if (repo == null || userId == null) return;
  await repo.toggleReaction(sessionId: sessionId, userId: userId, currentlyReacted: currentlyReacted);
  ref.read(feedPostsProvider.notifier).patchPost(sessionId, sendItDelta: currentlyReacted ? -1 : 1);
  ref.invalidate(feedPostProvider(sessionId));
}

/// Posts a new comment on [sessionId], then refreshes both
/// [postCommentsProvider] and [feedPostProvider] (comment count). Throws
/// [FeedValidationException] with ready-to-show Italian copy on length/
/// banned-word rejection — callers show `error.message` directly, e.g. in a
/// `SnackBar`.
Future<void> addFeedComment(WidgetRef ref, String sessionId, String body) async {
  final FeedRepository? repo = ref.read(feedRepositoryProvider);
  final String? userId = ref.read(authRepositoryProvider)?.currentUser?.id;
  if (repo == null || userId == null) return;
  await repo.addComment(sessionId: sessionId, userId: userId, rawBody: body);
  ref.read(feedPostsProvider.notifier).patchPost(sessionId, commentDelta: 1);
  ref.invalidate(postCommentsProvider(sessionId));
  ref.invalidate(feedPostProvider(sessionId));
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
}

/// Realtime for one open post — `postgres_changes` on `comments`/
/// `reactions` filtered to [sessionId] (contract: "Realtime nel post aperto
/// ... solo nel post aperto"), invalidating both this post's providers on
/// any change so the screen refetches. Call once from the screen's
/// `initState` and invoke the returned callback from `dispose`.
///
/// No-op subscription (a callback that does nothing) when
/// [supabaseClientProvider] is `null` — offline/not configured, and every
/// widget test (no live client either) — so callers never need to special-
/// case "is realtime even possible right now" themselves.
VoidCallback subscribePostRealtime(WidgetRef ref, String sessionId) {
  final SupabaseClient? client = ref.read(supabaseClientProvider);
  if (client == null) return () {};

  void onChange(PostgresChangePayload _) {
    ref.invalidate(feedPostProvider(sessionId));
    ref.invalidate(postCommentsProvider(sessionId));
  }

  final RealtimeChannel channel = client
      .channel('post-$sessionId')
      .onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'comments',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'session_id',
          value: sessionId,
        ),
        callback: onChange,
      )
      .onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'reactions',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'session_id',
          value: sessionId,
        ),
        callback: onChange,
      )
      .subscribe();

  return () {
    unawaited(client.removeChannel(channel));
  };
}
