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

/// Blocked-user ids for the signed-in user, cached across feed pages
/// (contract: "lista block in cache provider") rather than refetched by
/// every page — re-runs only when the signed-in user or backend
/// availability actually changes (`ref.watch`), not on every
/// [feedPostsProvider] page load.
final blockedUserIdsProvider = FutureProvider<Set<String>>((ref) async {
  final FeedRepository? repo = ref.watch(feedRepositoryProvider);
  final String? userId = ref.watch(authUserProvider).valueOrNull?.id;
  if (repo == null || userId == null) return const {};
  return repo.fetchBlockedUserIds(userId);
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

/// Backs [feedPostsProvider]. Tracks its own `started_at` keyset cursor
/// (contract: `started_at=lt.<cursor>`) — not part of [FeedPostsState] since
/// no screen needs to read it, only [loadMore] itself.
class FeedPostsNotifier extends AsyncNotifier<FeedPostsState> {
  FeedCursor? _cursor;

  /// Re-entrancy guard for [loadMore] — `state` itself stays `AsyncData`
  /// throughout an in-flight `loadMore` (it only ever becomes `AsyncLoading`
  /// on the very first [build] or on [refresh]), so `state.isLoading` can't
  /// tell "a load-more is already running" apart from "idle"; this flag can.
  bool _loadingMore = false;

  @override
  Future<FeedPostsState> build() async {
    // Re-run on sign-in/out (visibility changes with it) and when the
    // blocked list resolves/changes — `ref.watch`, not `read`.
    ref.watch(authUserProvider);
    final FeedRepository? repo = ref.watch(feedRepositoryProvider);
    if (repo == null) {
      _cursor = null;
      return FeedPostsState.empty;
    }
    final Set<String> blocked = await ref.watch(blockedUserIdsProvider.future);
    final FeedPage page = await repo.fetchFeed(limit: _kFeedPageSize, blockedUserIds: blocked);
    _cursor = page.nextCursor;
    return FeedPostsState(posts: page.posts, hasMore: page.hasMore);
  }

  /// Pull-to-refresh — resets the cursor and reloads the first page.
  Future<void> refresh() async {
    _cursor = null;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final FeedRepository? repo = ref.read(feedRepositoryProvider);
      if (repo == null) return FeedPostsState.empty;
      final Set<String> blocked = await ref.read(blockedUserIdsProvider.future);
      final FeedPage page = await repo.fetchFeed(limit: _kFeedPageSize, blockedUserIds: blocked);
      _cursor = page.nextCursor;
      return FeedPostsState(posts: page.posts, hasMore: page.hasMore);
    });
  }

  /// Appends the next page after the current one. No-op while already
  /// loading, offline, or when the current page said there's nothing more.
  Future<void> loadMore() async {
    final FeedPostsState? current = state.valueOrNull;
    if (_loadingMore || current == null || !current.hasMore) return;
    final FeedRepository? repo = ref.read(feedRepositoryProvider);
    if (repo == null) return;
    _loadingMore = true;
    try {
      final Set<String> blocked = await ref.read(blockedUserIdsProvider.future);
      final FeedPage page = await repo.fetchFeed(
        before: _cursor,
        limit: _kFeedPageSize,
        blockedUserIds: blocked,
      );
      _cursor = page.nextCursor ?? _cursor;
      state = AsyncData<FeedPostsState>(
        FeedPostsState(posts: [...current.posts, ...page.posts], hasMore: page.hasMore),
      );
    } finally {
      _loadingMore = false;
    }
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
/// [feedPostsProvider] reads it once via `ref.watch(blockedUserIdsProvider.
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
