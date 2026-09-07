/// Community feed backend (T10) — [FeedApi] is a thin, network-agnostic
/// contract around the raw PostgREST queries (same split as T9's
/// `sync_api.dart`/`supabase_sync_api.dart`, collapsed into this one file
/// per this task's own file list); [SupabaseFeedApi] is the one real
/// implementation; [FeedRepository] turns [FeedApi]'s raw JSON rows into
/// [FeedPost]/[Comment] domain values and owns every business rule (block
/// filtering, comment validation, time-ago/riding-time formatting).
///
/// **Test seam**: [FeedApi]'s own signatures use only plain Dart types
/// (`Map`/`Set`/`List`/`DateTime`) — no `supabase_flutter` type appears in
/// its public surface, so `test/data/feed_repository_test.dart`'s
/// `FakeFeedApi` implements it and drives [FeedRepository] with zero
/// network, exactly like T9's `FakeSyncApi` drives `SyncService`.
library;

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/community_models.dart';
import '../../domain/sport.dart';

/// Keyset pagination cursor — `started_at` alone isn't unique enough: two
/// sessions published in the exact same instant can straddle a page
/// boundary, and a single-column `started_at.lt.<cursor>` filter would
/// silently drop whichever one lands exactly *on* the cursor value (fix
/// round 1, Important 2 — discovered via a widget/repository test seeding
/// two rows with an identical `started_at` across the page-size boundary).
/// The cursor is therefore the composite `(started_at, id)` pair, matching
/// the query's own `order(started_at desc, id desc)` — "strictly after this
/// row in that order" is expressible as a single tie-broken filter. [id]
/// ties break on `sessions.id`'s own lexicographic `text` ordering (not a
/// semantic timestamp) — it only needs to be *stable*, not meaningful.
class FeedCursor {
  const FeedCursor({required this.startedAt, required this.id});

  final DateTime startedAt;
  final String id;

  @override
  bool operator ==(Object other) =>
      other is FeedCursor && other.startedAt.isAtSameMomentAs(startedAt) && other.id == id;

  @override
  int get hashCode => Object.hash(startedAt, id);

  @override
  String toString() => 'FeedCursor(startedAt: $startedAt, id: $id)';
}

/// Cursore keyset dei commenti — stessa forma di [FeedCursor] ma
/// sull'ordine `created_at desc, id desc` usato per caricare i commenti
/// *precedenti* (N257: prima `fetchComments` non aveva né `limit` né
/// `range`, quindi PostgREST tagliava silenziosamente a `max_rows = 1000`
/// — `supabase/config.toml:18` — e ogni evento realtime riscaricava tutto).
class CommentCursor {
  const CommentCursor({required this.createdAt, required this.id});

  final DateTime createdAt;
  final String id;

  @override
  bool operator ==(Object other) =>
      other is CommentCursor && other.createdAt.isAtSameMomentAs(createdAt) && other.id == id;

  @override
  int get hashCode => Object.hash(createdAt, id);
}

/// Una pagina di commenti, già ordinata dal più vecchio al più recente
/// *dentro la pagina* (è l'ordine di lettura); [hasOlder] dice se esistono
/// commenti ancora più vecchi da caricare con [olderCursor].
class CommentPage {
  const CommentPage({required this.comments, required this.hasOlder, required this.olderCursor});

  final List<Comment> comments;
  final bool hasOlder;
  final CommentCursor? olderCursor;

  static const CommentPage empty = CommentPage(comments: [], hasOlder: false, olderCursor: null);
}

/// One page of the feed (contract: `sessions?select=...&order=started_at.
/// desc&limit=20` + keyset pagination).
class FeedPage {
  const FeedPage({required this.posts, required this.hasMore, required this.nextCursor});

  final List<FeedPost> posts;

  /// `true` when the server returned more rows than [FeedRepository.pageSize]
  /// — there's a next page to fetch.
  final bool hasMore;

  /// `(started_at, id)` of the last row on this page — pass as `before` to
  /// [FeedRepository.fetchFeed] to fetch the next page. `null` only when the
  /// page itself came back empty.
  final FeedCursor? nextCursor;
}

/// A single post (5.2) plus whether the current user has already reacted to
/// it — kept separate from [FeedPost] itself (not a field on it) so
/// [FeedPost]'s constructor signature stays exactly what it was as a mock
/// model (T10 contract: "SENZA cambiarne le firme").
class PostDetail {
  const PostDetail({required this.post, required this.reacted});

  final FeedPost post;
  final bool reacted;

  /// Serve a `PostDetailNotifier.patch`: un evento realtime (o la mia stessa
  /// mutazione) corregge il conteggio in loco invece di rileggere la riga con
  /// i suoi 5 embed (N258).
  PostDetail copyWith({FeedPost? post, bool? reacted}) =>
      PostDetail(post: post ?? this.post, reacted: reacted ?? this.reacted);
}

/// Thin, network-agnostic contract for the raw feed queries. Every method
/// returns/accepts plain Dart collections — decoded PostgREST JSON rows are
/// already `Map<String, dynamic>` (`supabase_flutter`'s own `PostgrestMap`
/// typedef), so this interface needs no `supabase_flutter` import at all.
abstract interface class FeedApi {
  /// One page of the feed, newest session first (`started_at desc, id desc`).
  /// RLS resta il filtro di *visibilità verso gli altri*; [currentUserId], se
  /// passato, aggiunge l'unica cosa che la RLS non può sapere: che le **mie**
  /// sessioni private/followers non appartengono a uno stream sociale
  /// (`sessions_select_own` restituisce ogni riga mia, C0). [before] is an
  /// exclusive composite keyset cursor (`null` for the first page) — see
  /// [FeedCursor]'s own doc comment for why `started_at` alone isn't enough.
  /// Rows carry the contract's embedded shape: `profiles`,
  /// `session_metrics`, `spots`, `reactions`(count), `comments`(count).
  /// [spotId] → `spot_id = eq.<id>`; [authorIds] → `user_id = in.(…)`.
  /// Entrambi sono filtri di *scope* sopra la RLS, mai di visibilità.
  Future<List<Map<String, dynamic>>> fetchFeedPage({
    FeedCursor? before,
    required int limit,
    String? currentUserId,
    String? spotId,
    List<String>? authorIds,
  });

  /// `follows?select=followee_id&follower_id=eq.<userId>` (policy
  /// `follows_select`, authenticated).
  Future<List<String>> fetchFolloweeIds(String userId);

  /// Single session row (post detail), same embedded shape as
  /// [fetchFeedPage]'s rows — `null` if the id doesn't exist or RLS hides it
  /// (private, not mine, not followed).
  Future<Map<String, dynamic>?> fetchSession(String sessionId);

  /// Commenti di una sessione, **dal più recente**, al massimo [limit]
  /// righe. [before] è un cursore keyset esclusivo su `(created_at, id)`
  /// per caricare la pagina precedente (più vecchia). Ogni riga porta il
  /// profilo dell'autore (username, display name, avatar) più lo `user_id`
  /// della sessione padre, così [FeedRepository] calcola il badge `AUTHOR`
  /// senza un secondo round trip.
  Future<List<Map<String, dynamic>>> fetchComments(
    String sessionId, {
    CommentCursor? before,
    required int limit,
  });

  /// Which of [sessionIds] [userId] has already reacted to — one batched
  /// query for the whole page/post, never one call per row (T10 task
  /// context: "niente N+1 per riga").
  Future<Set<String>> fetchReactedSessionIds({
    required String userId,
    required List<String> sessionIds,
  });

  /// Ids [userId] has blocked — the caller caches this across pages
  /// (contract: "lista block in cache provider"), this method itself always
  /// hits the network.
  Future<Set<String>> fetchBlockedUserIds(String userId);

  Future<void> addReaction({required String sessionId, required String userId});

  Future<void> removeReaction({required String sessionId, required String userId});

  /// Throws [FeedModerationException] when the server's `comments_clean`
  /// CHECK constraint rejected [body] (banned-word list,
  /// `supabase/migrations/20260804114313_social.sql`) — every other failure
  /// propagates unchanged.
  Future<void> addComment({required String sessionId, required String userId, required String body});
}

/// Thrown by [FeedApi.addComment] when the server's moderation CHECK
/// constraint rejected the body. [FeedRepository.addComment] maps this to
/// the exact user-facing copy the contract requires ("Linguaggio non
/// consentito").
class FeedModerationException implements Exception {
  const FeedModerationException([this.message]);

  final String? message;

  @override
  String toString() => 'FeedModerationException: ${message ?? 'rejected'}';
}

/// User-facing validation failure a screen shows verbatim (comment length
/// 1..500 — checked client-side — or the banned-word rejection translated
/// from [FeedModerationException]). [message] is ready-to-show Italian
/// copy; screens never construct their own text for these two cases.
class FeedValidationException implements Exception {
  const FeedValidationException(this.message);

  final String message;

  @override
  String toString() => 'FeedValidationException: $message';
}

/// Contract's exact embed shape: `profiles!inner(...)` (a post's author must
/// exist), `session_metrics(...)`/`spots(name)` optional to-one, `reactions
/// (count)`/`comments(count)` aggregate embeds.
///
/// Fix wave (fase 2 final review, Critical 1 + Important 1) —
/// verified live against the real project:
///
/// - `profiles!inner(...)` alone is ambiguous once `reactions` also carries
///   its own FK to `profiles` — PostgREST can no longer pick a single
///   relationship between `sessions` and `profiles` and answers every query
///   with `HTTP 300 PGRST201`, so the feed never loads against the real
///   server. `!sessions_user_id_fkey` pins the embed to the one path that
///   means "this session's author" (Postgres' default constraint name for
///   `sessions.user_id references profiles(id)`).
/// - `session_metrics(*)` pulled the jsonb `metrics` blob (2-10KB/post) on
///   every feed row despite [FeedRepository._parsePost] never reading it —
///   pure wasted egress on the free tier. Replaced with the explicit column
///   list `_parsePost` actually reads (`max_jump_m`, `max_speed_kn`,
///   `jump_count`, `foil_time_s`).
const String _kFeedSelect =
    '*,profiles!sessions_user_id_fkey!inner(username,display_name,avatar_url),'
    'session_metrics(max_jump_m,max_speed_kn,jump_count,foil_time_s),'
    'spots(name),reactions(count),comments(count)';

/// The one real [FeedApi] implementation — every method a thin wrapper
/// around a `supabase_flutter` REST call.
class SupabaseFeedApi implements FeedApi {
  SupabaseFeedApi(this._client);

  final SupabaseClient _client;

  @override
  Future<List<Map<String, dynamic>>> fetchFeedPage({
    FeedCursor? before,
    required int limit,
    String? currentUserId,
    String? spotId,
    List<String>? authorIds,
  }) async {
    // `user_id = in.()` con lista vuota è un caso degenere (FOLLOWING senza
    // nessun seguito) — niente giro di rete, la risposta è comunque vuota.
    if (authorIds != null && authorIds.isEmpty) return const [];
    var query = _client.from('sessions').select(_kFeedSelect);
    if (currentUserId != null) {
      // "pubblica, oppure di un altro" — le mie righe private/followers
      // restano fuori dal feed; quelle altrui sono già state filtrate dalla
      // RLS prima di arrivare qui.
      query = query.or('visibility.eq.public,user_id.neq.$currentUserId');
    }
    if (spotId != null) query = query.eq('spot_id', spotId);
    if (authorIds != null) query = query.inFilter('user_id', authorIds);
    if (before != null) {
      // "Strictly after `before` in `started_at desc, id desc` order":
      // either an earlier `started_at`, or the exact same `started_at` with
      // a lexicographically smaller `id` (fix round 1, Important 2 — a
      // plain `started_at.lt.<ts>` filter alone would drop same-instant
      // rows sitting exactly at the cursor).
      final String ts = before.startedAt.toUtc().toIso8601String();
      final String id = before.id;
      query = query.or('started_at.lt.$ts,and(started_at.eq.$ts,id.lt.$id)');
    }
    final List<Map<String, dynamic>> rows = await query
        .order('started_at', ascending: false)
        .order('id', ascending: false)
        .limit(limit);
    return rows;
  }

  @override
  Future<List<String>> fetchFolloweeIds(String userId) async {
    final List<Map<String, dynamic>> rows =
        await _client.from('follows').select('followee_id').eq('follower_id', userId);
    return [for (final row in rows) row['followee_id'] as String];
  }

  @override
  Future<Map<String, dynamic>?> fetchSession(String sessionId) async {
    final Map<String, dynamic>? row = await _client
        .from('sessions')
        .select(_kFeedSelect)
        .eq('id', sessionId)
        .maybeSingle();
    return row;
  }

  @override
  Future<List<Map<String, dynamic>>> fetchComments(
    String sessionId, {
    CommentCursor? before,
    required int limit,
  }) async {
    var query = _client
        .from('comments')
        .select(
          'id,user_id,body,created_at,'
          'profiles!inner(username,display_name,avatar_url),sessions(user_id)',
        )
        .eq('session_id', sessionId);
    if (before != null) {
      final String ts = before.createdAt.toUtc().toIso8601String();
      query = query.or('created_at.lt.$ts,and(created_at.eq.$ts,id.lt.${before.id})');
    }
    final List<Map<String, dynamic>> rows = await query
        .order('created_at', ascending: false)
        .order('id', ascending: false)
        .limit(limit);
    return rows;
  }

  @override
  Future<Set<String>> fetchReactedSessionIds({
    required String userId,
    required List<String> sessionIds,
  }) async {
    if (sessionIds.isEmpty) return const {};
    final List<Map<String, dynamic>> rows = await _client
        .from('reactions')
        .select('session_id')
        .eq('user_id', userId)
        .inFilter('session_id', sessionIds);
    return {for (final row in rows) row['session_id'] as String};
  }

  @override
  Future<Set<String>> fetchBlockedUserIds(String userId) async {
    final List<Map<String, dynamic>> rows = await _client
        .from('blocked_users')
        .select('blocked_id')
        .eq('blocker_id', userId);
    return {for (final row in rows) row['blocked_id'] as String};
  }

  @override
  Future<void> addReaction({required String sessionId, required String userId}) async {
    try {
      await _client.from('reactions').insert({'session_id': sessionId, 'user_id': userId});
    } on PostgrestException catch (e) {
      // Unique-violation (already reacted — e.g. a racing double tap):
      // idempotent no-op, same "upsert idempotenti" spirit as every other
      // write in this codebase (global-constraints.md).
      if (e.code != '23505') rethrow;
    }
  }

  @override
  Future<void> removeReaction({required String sessionId, required String userId}) async {
    await _client.from('reactions').delete().eq('session_id', sessionId).eq('user_id', userId);
  }

  @override
  Future<void> addComment({
    required String sessionId,
    required String userId,
    required String body,
  }) async {
    try {
      await _client.from('comments').insert({
        'session_id': sessionId,
        'user_id': userId,
        'body': body,
      });
    } on PostgrestException catch (e) {
      // check_violation — either `comments_clean` (banned word) or the
      // length CHECK (client already validates 1..500 before this call, so
      // in practice this is always the banned-word one; treated the same
      // either way per the contract's own required copy).
      if (e.code == '23514') throw FeedModerationException(e.message);
      rethrow;
    }
  }
}

/// Orchestrates [FeedApi] into typed [FeedPost]/[Comment] values, owning
/// every business rule the raw API doesn't: client-side block filtering
/// (contract: "Filtro blocked lato client in più"), comment validation, and
/// the time-ago/riding-time label formatting every screen relies on.
class FeedRepository {
  FeedRepository(this._api, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final FeedApi _api;
  final DateTime Function() _now;

  static const int pageSize = 20;

  /// Commenti per pagina. 50 è il compromesso fra "una schermata di lettura
  /// intera" e "niente 1000 righe in un frame" — con questo tetto la lista
  /// resta una `Column` senza bisogno di diventare lazy.
  static const int commentPageSize = 50;

  /// One feed page. [blockedUserIds] hides rows authored by a blocked user
  /// *after* the server page is fetched — a page can come back under
  /// [limit] when some of its rows are hidden this way; the caller's
  /// [FeedPage.hasMore] flag is still correct (it only reflects whether the
  /// *server* has more rows past this page, independent of local hiding).
  Future<FeedPage> fetchFeed({
    FeedCursor? before,
    int limit = pageSize,
    Set<String> blockedUserIds = const {},
    String? currentUserId,
    String? spotId,
    List<String>? authorIds,
  }) async {
    final List<Map<String, dynamic>> rows = await _api.fetchFeedPage(
      before: before,
      limit: limit + 1,
      currentUserId: currentUserId,
      spotId: spotId,
      authorIds: authorIds,
    );
    final bool hasMore = rows.length > limit;
    final List<Map<String, dynamic>> pageRows = hasMore ? rows.sublist(0, limit) : rows;
    final List<Map<String, dynamic>> visibleRows = [
      for (final Map<String, dynamic> row in pageRows)
        if (!blockedUserIds.contains(row['user_id'] as String) && !_isOwnNonPublic(row, currentUserId)) row,
    ];
    // A98: una sola query batched per pagina — il glifo send-it della card
    // deve dire se *io* ho già reagito, e chiederlo riga per riga sarebbe
    // N+1. Da sloggati (o a pagina vuota) non si chiede nulla.
    final Set<String> reactedIds = currentUserId == null || visibleRows.isEmpty
        ? const {}
        : await _api.fetchReactedSessionIds(
            userId: currentUserId,
            sessionIds: [for (final Map<String, dynamic> row in visibleRows) row['id'] as String],
          );
    final DateTime now = _now();
    final List<FeedPost> posts = [
      for (final Map<String, dynamic> row in visibleRows)
        _parsePost(row, now, reacted: reactedIds.contains(row['id'] as String)),
    ];
    final FeedCursor? nextCursor = pageRows.isEmpty
        ? before
        : FeedCursor(
            startedAt: DateTime.parse(pageRows.last['started_at'] as String).toUtc(),
            id: pageRows.last['id'] as String,
          );
    return FeedPage(posts: posts, hasMore: hasMore, nextCursor: nextCursor);
  }

  /// Ids seguiti da [userId] — usato dal filtro FOLLOWING per limitare
  /// [fetchFeed] a `authorIds`.
  Future<List<String>> followeeIds(String userId) => _api.fetchFolloweeIds(userId);

  /// Cintura lato client sul filtro di [SupabaseFeedApi.fetchFeedPage]: se un
  /// giorno la `or(...)` venisse persa in un refactor, una sessione privata
  /// non ricomparirebbe comunque nel feed (C0).
  static bool _isOwnNonPublic(Map<String, dynamic> row, String? currentUserId) {
    if (currentUserId == null) return false;
    return row['user_id'] == currentUserId && row['visibility'] != 'public';
  }

  /// Single post (5.2) + whether [currentUserId] has reacted to it. `null`
  /// post detail either way when the session doesn't exist/isn't visible.
  /// [currentUserId] `null` (signed out/offline) always yields `reacted:
  /// false` without a reactions lookup.
  Future<PostDetail?> fetchPost(String sessionId, {String? currentUserId}) async {
    final Map<String, dynamic>? row = await _api.fetchSession(sessionId);
    if (row == null) return null;
    var reacted = false;
    if (currentUserId != null) {
      final Set<String> reactedIds = await _api.fetchReactedSessionIds(
        userId: currentUserId,
        sessionIds: [sessionId],
      );
      reacted = reactedIds.contains(sessionId);
    }
    return PostDetail(post: _parsePost(row, _now(), reacted: reacted), reacted: reacted);
  }

  Future<CommentPage> fetchComments(String sessionId, {CommentCursor? before, int? limit}) async {
    final int size = limit ?? commentPageSize;
    final List<Map<String, dynamic>> rows = await _api.fetchComments(
      sessionId,
      before: before,
      limit: size + 1,
    );
    final bool hasOlder = rows.length > size;
    final List<Map<String, dynamic>> pageRows = hasOlder ? rows.sublist(0, size) : rows;
    final DateTime now = _now();
    // Le righe arrivano dal più recente: la pagina si legge al contrario.
    final List<Comment> comments = [
      for (final Map<String, dynamic> row in pageRows.reversed) _parseComment(row, now),
    ];
    final CommentCursor? olderCursor = pageRows.isEmpty
        ? before
        : CommentCursor(
            createdAt: DateTime.parse(pageRows.last['created_at'] as String).toUtc(),
            id: pageRows.last['id'] as String,
          );
    return CommentPage(comments: comments, hasOlder: hasOlder, olderCursor: olderCursor);
  }

  Future<Set<String>> fetchBlockedUserIds(String userId) => _api.fetchBlockedUserIds(userId);

  /// Insert if not yet reacted, delete if already reacted — per-user
  /// uniqueness is the server's own primary key on `(session_id, user_id)`;
  /// [currentlyReacted] is the caller's already-known state (from
  /// [fetchPost]'s [PostDetail.reacted]), never re-derived here, so this
  /// never costs an extra lookup.
  Future<void> toggleReaction({
    required String sessionId,
    required String userId,
    required bool currentlyReacted,
  }) {
    return currentlyReacted
        ? _api.removeReaction(sessionId: sessionId, userId: userId)
        : _api.addReaction(sessionId: sessionId, userId: userId);
  }

  /// Validates length (1..500, trimmed) before ever calling [_api] — the
  /// server's own CHECK is the same range, but failing fast client-side
  /// avoids a round trip for the common empty-composer case. Banned-word
  /// rejections only surface once the server checks them; both failure
  /// modes throw [FeedValidationException] with ready-to-show copy.
  Future<void> addComment({
    required String sessionId,
    required String userId,
    required String rawBody,
  }) async {
    final String body = rawBody.trim();
    if (body.isEmpty || body.length > 500) {
      throw const FeedValidationException('Il commento deve avere tra 1 e 500 caratteri.');
    }
    try {
      await _api.addComment(sessionId: sessionId, userId: userId, body: body);
    } on FeedModerationException {
      throw const FeedValidationException('Linguaggio non consentito.');
    }
  }

  // ── Parsing ──────────────────────────────────────────────────────────

  FeedPost _parsePost(Map<String, dynamic> row, DateTime now, {bool reacted = false}) {
    final Map<String, dynamic>? profile = _asMap(row['profiles']);
    final Map<String, dynamic>? metrics = _extractToOne(row['session_metrics']);
    final Map<String, dynamic>? spot = _extractToOne(row['spots']);
    final int durationS = (row['duration_s'] as num?)?.toInt() ?? 0;

    return FeedPost(
      id: row['id'] as String,
      authorId: row['user_id'] as String,
      authorName: _authorName(profile),
      avatarUrl: profile?['avatar_url'] as String?,
      sport: Sport.fromName(row['sport'] as String),
      spotName: (spot?['name'] as String?) ?? '—',
      timeAgoLabel: _timeAgoLabel(DateTime.parse(row['started_at'] as String).toUtc(), now),
      // No spot-record computation exists server-side in fase 2 — never
      // fabricated (see [FeedPost.isSpotRecord]'s doc comment).
      isSpotRecord: false,
      heightM: (metrics?['max_jump_m'] as num?)?.toDouble(),
      // `session_metrics.total_airtime_s` is the *whole session's* summed
      // airtime (sync_service.dart's `_publish`), not one jump's — using it
      // here would misrepresent what this field means on a feed post, so it
      // stays honestly absent rather than borrowing the wrong number.
      airtimeS: null,
      foilTimeS: (metrics?['foil_time_s'] as num?)?.round(),
      topSpeedKt: (metrics?['max_speed_kn'] as num?)?.toDouble(),
      // No pump-rate column exists in `session_metrics` — same reasoning.
      pumpPerMin: null,
      jumpsCount: (metrics?['jump_count'] as num?)?.toInt(),
      ridingTimeLabel: _ridingTimeLabel(durationS),
      captionIt: row['notes'] as String?,
      sendItCount: _extractCount(row['reactions']),
      commentCount: _extractCount(row['comments']),
      reacted: reacted,
    );
  }

  Comment _parseComment(Map<String, dynamic> row, DateTime now) {
    final Map<String, dynamic>? profile = _asMap(row['profiles']);
    final Map<String, dynamic>? session = _asMap(row['sessions']);
    return Comment(
      id: row['id'] as String,
      authorId: row['user_id'] as String,
      authorName: _authorName(profile),
      avatarUrl: profile?['avatar_url'] as String?,
      isAuthor: session != null && session['user_id'] == row['user_id'],
      timeAgoLabel: _timeAgoLabel(DateTime.parse(row['created_at'] as String).toUtc(), now),
      bodyText: row['body'] as String,
    );
  }

  static String _authorName(Map<String, dynamic>? profile) {
    final String? displayName = profile?['display_name'] as String?;
    if (displayName != null && displayName.trim().isNotEmpty) return displayName;
    final String? username = profile?['username'] as String?;
    if (username != null && username.trim().isNotEmpty) return username;
    return 'Rider';
  }

  static Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map) return value.cast<String, dynamic>();
    return null;
  }

  /// A to-one PostgREST embed (`session_metrics(*)`, `spots(name)`,
  /// `sessions(user_id)`) is a `Map` on every observed Supabase response
  /// shape, but this defensively also accepts a single-element `List` in
  /// case a given PostgREST/Supabase version represents it that way —
  /// there's no way to exercise a live server from this codebase's tests to
  /// pin the exact wire shape down further.
  static Map<String, dynamic>? _extractToOne(dynamic value) {
    if (value == null) return null;
    if (value is Map) return value.cast<String, dynamic>();
    if (value is List) return value.isEmpty ? null : _asMap(value.first);
    return null;
  }

  /// A `reactions(count)`/`comments(count)` aggregate embed — accepts every
  /// shape PostgREST is documented to use for this (`{'count': N}` or
  /// `[{'count': N}]`) plus a bare number, same defensive reasoning as
  /// [_extractToOne].
  static int _extractCount(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toInt();
    if (value is Map) return (value['count'] as num?)?.toInt() ?? 0;
    if (value is List && value.isNotEmpty) {
      final dynamic first = value.first;
      if (first is Map) return (first['count'] as num?)?.toInt() ?? 0;
    }
    return 0;
  }

  /// `2H AGO`/`45M AGO`/`3D AGO`/`NOW` — mono-caption style token, matching
  /// the existing all-caps `Nh AGO`/`N DAYS AGO` idiom already used
  /// elsewhere in this codebase (`home_screen.dart`'s `_relativeDayLabel`),
  /// not translated prose (same non-localized convention as `SSE`/`GUST 27`
  /// wind labels).
  static String _timeAgoLabel(DateTime from, DateTime now) {
    final Duration diff = now.difference(from);
    if (diff.inMinutes < 1) return 'NOW';
    if (diff.inMinutes < 60) return '${diff.inMinutes}M AGO';
    if (diff.inHours < 24) return '${diff.inHours}H AGO';
    if (diff.inDays < 7) return '${diff.inDays}D AGO';
    return '${diff.inDays ~/ 7}W AGO';
  }

  /// `2H04` from a session's `duration_s` — identical format/logic to
  /// `providers.dart`'s own `_durationLabel` (home_screen.dart), duplicated
  /// rather than shared: `data/` doesn't depend on `ui/` in this codebase
  /// (layering convention, see `sync_service.dart`'s `_kMsToKt` comment for
  /// the same rationale).
  static String _ridingTimeLabel(int durationS) {
    final int h = durationS ~/ 3600;
    final int m = (durationS % 3600) ~/ 60;
    return '${h}H${m.toString().padLeft(2, '0')}';
  }
}
