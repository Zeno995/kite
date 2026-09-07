/// Fixture condivisa del backend community: un [FakeFeedApi] senza rete più
/// il costruttore di righe [fakeFeedRow].
///
/// Viveva come `_FakeFeedApi` privata dentro `test/ui/feed_test.dart`; da
/// E1.12 la usano due file (`test/ui/feed_test.dart` e
/// `test/data/post_realtime_test.dart`), quindi è estratta qui come già fa
/// `test/fixtures/fake_sync_api.dart` per `SyncService`. Duplicarla avrebbe
/// lasciato due verità sulle stesse regole (conteggi vivi, cursore
/// composito, moderazione).
library;

import 'dart:async';

import 'package:kite/data/community/feed_repository.dart';

/// Istante di riferimento delle righe generate da [fakeFeedRow] quando il
/// test non ne passa uno: i test che formattano il "time ago" costruiscono
/// il loro `FeedRepository` con `now: () => kFakeFeedNow`.
final DateTime kFakeFeedNow = DateTime.utc(2026, 8, 4, 12);

/// Fake [FeedApi] — nessuna rete, stessa tecnica del `FakeFeedApi` di
/// `test/data/feed_repository_test.dart` (e del `FakeSyncApi` di T9).
class FakeFeedApi implements FeedApi {
  final List<Map<String, dynamic>> sessions = [];
  final Map<String, List<Map<String, dynamic>>> commentsBySession = {};

  /// Extra reactors toggled *during* a test, on top of whatever baseline
  /// `fakeFeedRow(reactionCount: ...)` baked into the row — [_withLiveCounts]
  /// adds this set's size to that baseline so `addReaction`/`removeReaction`
  /// visibly move the count a real server's live `reactions(count)` embed
  /// would also move after the same mutation.
  final Map<String, Set<String>> reactions = {};

  Map<String, dynamic> _withLiveCounts(Map<String, dynamic> row) {
    final String id = row['id'] as String;
    final List<dynamic> baseline = row['reactions'] as List<dynamic>;
    final int base = baseline.isEmpty ? 0 : (baseline.first as Map)['count'] as int;
    final int live = base + (reactions[id]?.length ?? 0);
    return {...row, 'reactions': [{'count': live}]};
  }

  /// Quante volte la lista è stata chiesta — serve a provare che il login dal
  /// feed vuoto non fa partire due fetch concorrenti della prima pagina
  /// (N325).
  int feedPageCalls = 0;

  /// Quante volte la **riga singola** del post aperto è stata riletta: un
  /// evento realtime che muove solo un contatore non deve farla rileggere
  /// (N258).
  int fetchSessionCalls = 0;

  /// Quante volte la lista commenti è stata riletta — una raffica di INSERT
  /// realtime deve coalescere in una sola rilettura (N258).
  int fetchCommentsCalls = 0;

  /// Il `currentUserId` di **ogni** chiamata, in ordine: un `null` qui
  /// significa una pagina chiesta da sloggati — niente filtro proprietario
  /// lato server né cintura `_isOwnNonPublic`, cioè il buco C0 (fix round 1,
  /// Important 2).
  final List<String?> currentUserIds = [];

  /// follower_id -> followee ids (tabella `follows` finta), usato da
  /// [fetchFolloweeIds] per il filtro FOLLOWING (A60).
  final Map<String, List<String>> followees = {};

  /// Errori di rete iniettabili (N2): prima di questo, [FakeFeedApi] non
  /// poteva fallire su nessuna lettura, quindi nessun test copriva il
  /// recupero da un errore transitorio (audit 8/35/88).
  Object? failNextFetchFeedPage;

  /// Fallisce **una sola** lettura dei bloccati: il provider ritenta, quindi
  /// questo flag descrive un blip transitorio.
  Object? failNextFetchBlocked;

  /// Fallisce **ogni** lettura dei bloccati finché non torna `null` — serve a
  /// provare che un guasto duraturo non fa mai ricomparire nel feed chi ho
  /// bloccato (fix round 1, Important 1).
  Object? failFetchBlockedAlways;

  /// Fallisce **una sola** lettura dei commenti (usata da `loadOlder`, fix
  /// round 1, Important 1 su E1.15): prima non c'era modo di provare che un
  /// errore transitorio nel caricare i commenti più vecchi venisse loggato e
  /// mostrato, invece di lanciare un'eccezione async non gestita.
  Object? failNextFetchComments;

  @override
  Future<List<String>> fetchFolloweeIds(String userId) async => List.of(followees[userId] ?? const []);

  @override
  Future<List<Map<String, dynamic>>> fetchFeedPage({
    FeedCursor? before,
    required int limit,
    String? currentUserId,
    String? spotId,
    List<String>? authorIds,
  }) async {
    feedPageCalls++;
    currentUserIds.add(currentUserId);
    final Object? failure = failNextFetchFeedPage;
    if (failure != null) {
      failNextFetchFeedPage = null;
      throw failure;
    }
    // `started_at desc, id desc` — same composite order/tie-break the real
    // `SupabaseFeedApi` now requests (fix round 1, Important 2).
    final List<Map<String, dynamic>> sorted = List.of(sessions)
      ..sort((a, b) {
        final int byDate = (b['started_at'] as String).compareTo(a['started_at'] as String);
        if (byDate != 0) return byDate;
        return (b['id'] as String).compareTo(a['id'] as String);
      });
    final List<Map<String, dynamic>> filtered = [
      for (final row in sorted)
        if ((before == null || _isAfterCursor(row, before)) &&
            (spotId == null || row['spot_id'] == spotId) &&
            (authorIds == null || authorIds.contains(row['user_id'])))
          row,
    ];
    return filtered.take(limit).map(_withLiveCounts).toList();
  }

  bool _isAfterCursor(Map<String, dynamic> row, FeedCursor cursor) {
    final DateTime rowStartedAt = DateTime.parse(row['started_at'] as String);
    final String rowId = row['id'] as String;
    if (rowStartedAt.isBefore(cursor.startedAt)) return true;
    if (rowStartedAt.isAtSameMomentAs(cursor.startedAt) && rowId.compareTo(cursor.id) < 0) return true;
    return false;
  }

  @override
  Future<Map<String, dynamic>?> fetchSession(String sessionId) async {
    fetchSessionCalls++;
    for (final row in sessions) {
      if (row['id'] == sessionId) return _withLiveCounts(row);
    }
    return null;
  }

  @override
  Future<List<Map<String, dynamic>>> fetchComments(
    String sessionId, {
    CommentCursor? before,
    required int limit,
  }) async {
    fetchCommentsCalls++;
    final Object? failure = failNextFetchComments;
    if (failure != null) {
      failNextFetchComments = null;
      throw failure;
    }
    final List<Map<String, dynamic>> sorted = List.of(commentsBySession[sessionId] ?? const [])
      ..sort((a, b) {
        final int byDate = (b['created_at'] as String).compareTo(a['created_at'] as String);
        if (byDate != 0) return byDate;
        return (b['id'] as String).compareTo(a['id'] as String);
      });
    final Iterable<Map<String, dynamic>> after = before == null
        ? sorted
        : sorted.where((row) {
            final DateTime ts = DateTime.parse(row['created_at'] as String);
            final String id = row['id'] as String;
            if (ts.isBefore(before.createdAt)) return true;
            if (ts.isAtSameMomentAs(before.createdAt) && id.compareTo(before.id) < 0) return true;
            return false;
          });
    return after.take(limit).toList();
  }

  @override
  Future<Set<String>> fetchReactedSessionIds({
    required String userId,
    required List<String> sessionIds,
  }) async {
    return {
      for (final id in sessionIds)
        if (reactions[id]?.contains(userId) == true) id,
    };
  }

  /// Kept in sync with a `FakeProfileApi.onBlockRecorded` hook (real blocks
  /// go through `blocked_users`, which backs both the insert and this select
  /// server-side).
  final Set<String> blockedByMe = {};

  @override
  Future<Set<String>> fetchBlockedUserIds(String userId) async {
    final Object? always = failFetchBlockedAlways;
    if (always != null) throw always;
    final Object? failure = failNextFetchBlocked;
    if (failure != null) {
      failNextFetchBlocked = null;
      throw failure;
    }
    return Set.of(blockedByMe);
  }

  /// Fix round 1, Important 3 coverage — forces `addReaction`/
  /// `removeReaction` to fail so the widget test can prove `_handleSendIt`
  /// catches it (SnackBar, no unhandled exception) instead of silently
  /// swallowing it.
  bool throwOnReact = false;

  /// Fa fallire [addComment] con un errore **generico** (rete caduta), caso
  /// distinto dalla moderazione già coperta da `banned`: prima di E1.12 il
  /// composer aveva solo il ramo `FeedValidationException`, quindi una rete
  /// caduta lasciava un'eccezione async non gestita (N297).
  bool throwOnComment = false;

  /// N82 — se non nullo, [addComment] resta in volo finché il test non
  /// completa questo gate: serve a osservare il composer *durante* l'invio
  /// (bottone disabilitato + spinner), non solo prima e dopo.
  Completer<void>? commentGate;

  /// Quante scritture di reazione sono partite davvero — un doppio tap sulla
  /// stessa cella send-it deve fermarsi a 1 (fix round 1): la seconda
  /// `addReaction` con lo stesso `(session_id, user_id)` urterebbe l'unicità
  /// server-side e farebbe comparire un errore su una reazione riuscita.
  int addReactionCalls = 0;
  int removeReactionCalls = 0;

  @override
  Future<void> addReaction({required String sessionId, required String userId}) async {
    addReactionCalls++;
    if (throwOnReact) throw Exception('network down');
    (reactions[sessionId] ??= {}).add(userId);
  }

  @override
  Future<void> removeReaction({required String sessionId, required String userId}) async {
    removeReactionCalls++;
    if (throwOnReact) throw Exception('network down');
    reactions[sessionId]?.remove(userId);
  }

  @override
  Future<void> addComment({
    required String sessionId,
    required String userId,
    required String body,
  }) async {
    if (throwOnComment) throw Exception('network down');
    if (body.toLowerCase().contains('banned')) {
      throw const FeedModerationException('violates check constraint "comments_clean"');
    }
    await commentGate?.future;
    final String authorId = sessions.firstWhere((s) => s['id'] == sessionId)['user_id'] as String;
    (commentsBySession[sessionId] ??= []).add({
      'id': 'comment-${commentsBySession[sessionId]!.length}',
      'user_id': userId,
      'body': body,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'profiles': {'username': 'you', 'display_name': 'You'},
      'sessions': {'user_id': authorId},
    });
  }
}

/// [FakeFeedApi] che sa trattenere in volo ciò che al test serve tenere in
/// volo, finché non apre [gate]:
///
/// - la **pagina successiva** (`before != null`), per far atterrare un
///   `loadMore` partito prima di un refresh e concluso dopo (audit 88). La
///   prima pagina, che il refresh stesso rilegge, non passa mai dal gate:
///   andrebbe in stallo;
/// - la **scrittura di una reazione**, per far uscire il rider dal post
///   mentre il SEND IT è ancora in volo (N297).
class SlowFeedApi extends FakeFeedApi {
  Completer<void>? gate;

  @override
  Future<List<Map<String, dynamic>>> fetchFeedPage({
    FeedCursor? before,
    required int limit,
    String? currentUserId,
    String? spotId,
    List<String>? authorIds,
  }) async {
    if (before != null) await gate?.future;
    return super.fetchFeedPage(
      before: before,
      limit: limit,
      currentUserId: currentUserId,
      spotId: spotId,
      authorIds: authorIds,
    );
  }

  @override
  Future<void> addReaction({required String sessionId, required String userId}) async {
    await gate?.future;
    return super.addReaction(sessionId: sessionId, userId: userId);
  }

  @override
  Future<void> removeReaction({required String sessionId, required String userId}) async {
    await gate?.future;
    return super.removeReaction(sessionId: sessionId, userId: userId);
  }
}

/// Una riga `sessions` con la forma embedded del contratto (`profiles`,
/// `session_metrics`, `spots`, `reactions(count)`, `comments(count)`).
Map<String, dynamic> fakeFeedRow({
  required String id,
  required String userId,
  String sport = 'wing',
  String? spotName = 'Lo Stagnone',
  String? spotId,
  DateTime? startedAt,
  String visibility = 'public',
  int durationS = 8460,
  String? notes,
  String authorName = 'Marco Fadda',
  String? avatarUrl,
  Map<String, dynamic>? metrics,
  int reactionCount = 0,
  int commentCount = 0,
}) {
  return {
    'id': id,
    'user_id': userId,
    'sport': sport,
    'spot_id': spotId,
    'started_at': (startedAt ?? kFakeFeedNow).toIso8601String(),
    'visibility': visibility,
    'duration_s': durationS,
    'notes': notes,
    'profiles': {
      'username': authorName.toLowerCase(),
      'display_name': authorName,
      'avatar_url': avatarUrl,
    },
    'session_metrics': metrics,
    'spots': spotName == null ? null : {'name': spotName},
    'reactions': [
      {'count': reactionCount},
    ],
    'comments': [
      {'count': commentCount},
    ],
  };
}
