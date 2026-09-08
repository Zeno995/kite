import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/feed_repository.dart';
import 'package:kite/domain/community_models.dart';
import 'package:kite/domain/sport.dart';

/// Fake [FeedApi] — no network, hits none of `supabase_flutter`. Rows are
/// plain `Map<String, dynamic>` matching exactly the shape
/// `SupabaseFeedApi`'s real queries decode PostgREST JSON into (contract's
/// embed shape: `profiles`, `session_metrics`, `spots`, `reactions(count)`,
/// `comments(count)`), same technique `sync_service_test.dart`'s
/// `FakeSyncApi` uses for `SyncApi`.
class FakeFeedApi implements FeedApi {
  final List<Map<String, dynamic>> sessions = [];
  final Map<String, List<Map<String, dynamic>>> commentsBySession = {};

  /// Righe commento per [fetchComments] (E1.15) — a differenza di
  /// [commentsBySession] (che resta la sola backing store di [addComment])
  /// questa lista è piatta: i test di paginazione lavorano su un'unica
  /// sessione e non hanno bisogno di una chiave per session id.
  final List<Map<String, dynamic>> commentRows = [];
  int? lastCommentLimit;
  CommentCursor? lastCommentCursor;

  /// sessionId -> set of userIds who reacted.
  final Map<String, Set<String>> reactions = {};

  /// blockerId -> set of blockedIds.
  final Map<String, Set<String>> blocked = {};

  final List<String> callLog = [];

  @override
  Future<List<String>> fetchFolloweeIds(String userId) async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchFeedPage({
    FeedCursor? before,
    required int limit,
    String? currentUserId,
    String? spotId,
    List<String>? authorIds,
  }) async {
    callLog.add('fetchFeedPage');
    // `started_at desc, id desc` — same composite order the real
    // `SupabaseFeedApi` now requests (fix round 1, Important 2: a tie
    // breaker is required, two rows can share the exact same `started_at`).
    final List<Map<String, dynamic>> sorted = List.of(sessions)
      ..sort((a, b) {
        final int byDate = (b['started_at'] as String).compareTo(a['started_at'] as String);
        if (byDate != 0) return byDate;
        return (b['id'] as String).compareTo(a['id'] as String);
      });
    // Replica il filtro che `SupabaseFeedApi` manda al server come
    // `or(visibility.eq.public,user_id.neq.<me>)`: le mie righe non
    // pubbliche non lasciano mai il database (C0).
    final List<Map<String, dynamic>> visible = [
      for (final row in sorted)
        if (!(currentUserId != null &&
            row['user_id'] == currentUserId &&
            row['visibility'] != 'public'))
          row,
    ];
    final List<Map<String, dynamic>> filtered = [
      for (final row in visible)
        if ((before == null || _isAfterCursor(row, before)) &&
            (spotId == null || row['spot_id'] == spotId) &&
            (authorIds == null || authorIds.contains(row['user_id'])))
          row,
    ];
    return filtered.take(limit).toList();
  }

  /// `true` when [row] sorts strictly after [cursor] in `started_at desc,
  /// id desc` order — mirrors the real composite `.or()` filter
  /// `SupabaseFeedApi` sends (timestamp-less-than, or timestamp-equal with
  /// a lexicographically smaller id).
  bool _isAfterCursor(Map<String, dynamic> row, FeedCursor cursor) {
    final DateTime rowStartedAt = DateTime.parse(row['started_at'] as String);
    final String rowId = row['id'] as String;
    if (rowStartedAt.isBefore(cursor.startedAt)) return true;
    if (rowStartedAt.isAtSameMomentAs(cursor.startedAt) && rowId.compareTo(cursor.id) < 0) return true;
    return false;
  }

  @override
  Future<Map<String, dynamic>?> fetchSession(String sessionId) async {
    callLog.add('fetchSession:$sessionId');
    for (final row in sessions) {
      if (row['id'] == sessionId) return row;
    }
    return null;
  }

  @override
  Future<List<Map<String, dynamic>>> fetchComments(
    String sessionId, {
    CommentCursor? before,
    required int limit,
  }) async {
    callLog.add('fetchComments:$sessionId');
    lastCommentLimit = limit;
    lastCommentCursor = before;
    final List<Map<String, dynamic>> sorted = List.of(commentRows)
      ..sort((a, b) => (b['created_at'] as String).compareTo(a['created_at'] as String));
    final Iterable<Map<String, dynamic>> after = before == null
        ? sorted
        : sorted.where((r) => DateTime.parse(r['created_at'] as String).isBefore(before.createdAt));
    return after.take(limit).toList();
  }

  @override
  Future<Set<String>> fetchReactedSessionIds({
    required String userId,
    required List<String> sessionIds,
  }) async {
    callLog.add('fetchReactedSessionIds:$userId:${sessionIds.join(',')}');
    return {
      for (final id in sessionIds)
        if (reactions[id]?.contains(userId) == true) id,
    };
  }

  @override
  Future<Set<String>> fetchBlockedUserIds(String userId) async {
    callLog.add('fetchBlockedUserIds:$userId');
    return Set.of(blocked[userId] ?? const {});
  }

  @override
  Future<void> addReaction({required String sessionId, required String userId}) async {
    callLog.add('addReaction:$sessionId:$userId');
    (reactions[sessionId] ??= {}).add(userId);
  }

  @override
  Future<void> removeReaction({required String sessionId, required String userId}) async {
    callLog.add('removeReaction:$sessionId:$userId');
    reactions[sessionId]?.remove(userId);
  }

  @override
  Future<void> addComment({
    required String sessionId,
    required String userId,
    required String body,
  }) async {
    callLog.add('addComment:$sessionId:$userId');
    // Mimics the server's `comments_clean` CHECK constraint — any body
    // containing the word "banned" is rejected, matching `admin`/
    // `moderator`/etc. in `supabase/migrations/20260804114313_social.sql`'s
    // seed list.
    if (body.toLowerCase().contains('banned')) {
      throw const FeedModerationException('new row violates check constraint "comments_clean"');
    }
    (commentsBySession[sessionId] ??= []).add({
      'id': 'comment-${commentsBySession[sessionId]!.length}',
      'user_id': userId,
      'body': body,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'profiles': {'username': 'commenter', 'display_name': 'Commenter'},
      'sessions': {'user_id': sessions.firstWhere((s) => s['id'] == sessionId)['user_id']},
    });
  }
}

/// Builds a `sessions` row exactly matching the contract's embed shape.
Map<String, dynamic> _row({
  required String id,
  required String userId,
  String sport = 'kite',
  String? spotName = 'Lo Stagnone',
  required String startedAt,
  String visibility = 'public',
  int durationS = 3600,
  String? notes,
  Map<String, dynamic>? profile,
  Map<String, dynamic>? metrics,
  dynamic reactionsField,
  dynamic commentsField,
}) {
  return {
    'id': id,
    'user_id': userId,
    'sport': sport,
    'started_at': startedAt,
    'visibility': visibility,
    'duration_s': durationS,
    'notes': notes,
    'profiles': profile ?? {'username': 'rider1', 'display_name': 'Rider One', 'avatar_url': null},
    'session_metrics': metrics,
    'spots': spotName == null ? null : {'name': spotName},
    'reactions': reactionsField ?? const <dynamic>[],
    'comments': commentsField ?? const <dynamic>[],
  };
}

/// Istante di riferimento delle righe di prova — stesso valore di `fixedNow`
/// dentro `main`, esposto a livello di libreria perché [_t] possa usarlo.
final DateTime _now = DateTime.utc(2026, 8, 4, 12);

/// `started_at` della riga di rango [rank] in ordine cronologico crescente:
/// `_t(3)` è più recente di `_t(2)`, così l'ordine atteso da un test si legge
/// direttamente dai numeri. Forma ISO, come la colonna che PostgREST
/// consegna.
String _t(int rank) => _now.subtract(Duration(hours: 10 - rank)).toIso8601String();

void main() {
  late FakeFeedApi api;
  late FeedRepository repo;
  final DateTime fixedNow = _now;

  setUp(() {
    api = FakeFeedApi();
    repo = FeedRepository(api);
  });

  group('fetchFeed — parsing', () {
    test('maps every field from the contract embed shape', () async {
      api.sessions.add(
        _row(
          id: 's1',
          userId: 'u1',
          sport: 'wing',
          spotName: 'Lo Stagnone',
          startedAt: fixedNow.subtract(const Duration(hours: 2)).toIso8601String(),
          durationS: 7200 + 240, // 2H04
          notes: 'Bella sessione',
          profile: {'username': 'marcof', 'display_name': 'Marco Fadda'},
          metrics: {
            'max_jump_m': 7.9,
            'max_speed_kn': 24.8,
            'jump_count': 12,
            'foil_time_s': 1862.4,
          },
          reactionsField: [
            {'count': 42},
          ],
          commentsField: [
            {'count': 7},
          ],
        ),
      );

      final FeedPage page = await repo.fetchFeed();
      expect(page.posts, hasLength(1));
      final FeedPost post = page.posts.single;

      expect(post.id, 's1');
      expect(post.authorName, 'Marco Fadda');
      expect(post.sport, Sport.wing);
      expect(post.spotName, 'Lo Stagnone');
      expect(post.startedAt, fixedNow.subtract(const Duration(hours: 2)));
      expect(post.isSpotRecord, isFalse);
      expect(post.heightM, 7.9);
      expect(post.airtimeS, isNull);
      expect(post.foilTimeS, 1862);
      expect(post.topSpeedKt, 24.8);
      expect(post.pumpPerMin, isNull);
      expect(post.jumpsCount, 12);
      expect(post.durationS, 7440);
      expect(post.captionIt, 'Bella sessione');
      expect(post.sendItCount, 42);
      expect(post.commentCount, 7);
    });

    test('falls back to username when display_name is missing/blank', () async {
      api.sessions.add(
        _row(
          id: 's1',
          userId: 'u1',
          startedAt: fixedNow.toIso8601String(),
          profile: {'username': 'kimlarsen', 'display_name': null},
        ),
      );
      final FeedPage page = await repo.fetchFeed();
      expect(page.posts.single.authorName, 'kimlarsen');
    });

    test('falls back to "Rider" when no profile name at all', () async {
      api.sessions.add(
        _row(id: 's1', userId: 'u1', startedAt: fixedNow.toIso8601String(), profile: {}),
      );
      final FeedPage page = await repo.fetchFeed();
      expect(page.posts.single.authorName, 'Rider');
    });

    test('spotName falls back to "—" (data honesty) when no spot linked', () async {
      api.sessions.add(
        _row(id: 's1', userId: 'u1', startedAt: fixedNow.toIso8601String(), spotName: null),
      );
      final FeedPage page = await repo.fetchFeed();
      expect(page.posts.single.spotName, '—');
    });

    test('null session_metrics leaves numeric fields null, not fabricated zeros', () async {
      api.sessions.add(
        _row(id: 's1', userId: 'u1', startedAt: fixedNow.toIso8601String(), metrics: null),
      );
      final FeedPost post = (await repo.fetchFeed()).posts.single;
      expect(post.heightM, isNull);
      expect(post.foilTimeS, isNull);
      expect(post.topSpeedKt, isNull);
      expect(post.jumpsCount, isNull);
      // durationS is a session-level field, always present regardless of
      // whether metrics exist.
      expect(post.durationS, isNotNull);
    });

    test('accepts a bare-map count aggregate as well as the list-of-one form', () async {
      api.sessions.add(
        _row(
          id: 's1',
          userId: 'u1',
          startedAt: fixedNow.toIso8601String(),
          reactionsField: {'count': 5},
          commentsField: {'count': 2},
        ),
      );
      final FeedPost post = (await repo.fetchFeed()).posts.single;
      expect(post.sendItCount, 5);
      expect(post.commentCount, 2);
    });

    test('missing/empty count aggregates default to 0', () async {
      api.sessions.add(
        _row(
          id: 's1',
          userId: 'u1',
          startedAt: fixedNow.toIso8601String(),
          reactionsField: const <dynamic>[],
          commentsField: null,
        ),
      );
      final FeedPost post = (await repo.fetchFeed()).posts.single;
      expect(post.sendItCount, 0);
      expect(post.commentCount, 0);
    });

    test('startedAt is parsed as UTC from started_at', () async {
      api.sessions.addAll([
        _row(
          id: 'now',
          userId: 'u1',
          startedAt: fixedNow.subtract(const Duration(seconds: 10)).toIso8601String(),
        ),
        _row(
          id: 'mins',
          userId: 'u1',
          startedAt: fixedNow.subtract(const Duration(minutes: 45)).toIso8601String(),
        ),
        _row(
          id: 'days',
          userId: 'u1',
          startedAt: fixedNow.subtract(const Duration(days: 3)).toIso8601String(),
        ),
      ]);
      final List<FeedPost> posts = (await repo.fetchFeed()).posts;
      final Map<String, DateTime> byId = {for (final p in posts) p.id: p.startedAt};
      expect(byId['now'], fixedNow.subtract(const Duration(seconds: 10)));
      expect(byId['mins'], fixedNow.subtract(const Duration(minutes: 45)));
      expect(byId['days'], fixedNow.subtract(const Duration(days: 3)));
      expect(byId['now']!.isUtc, isTrue);
    });
  });

  group('fetchFeed — pagination & ordering', () {
    test('newest first, hasMore true when the server has more than limit', () async {
      api.sessions.addAll([
        _row(id: 's1', userId: 'u1', startedAt: fixedNow.subtract(const Duration(hours: 1)).toIso8601String()),
        _row(id: 's2', userId: 'u1', startedAt: fixedNow.subtract(const Duration(hours: 2)).toIso8601String()),
        _row(id: 's3', userId: 'u1', startedAt: fixedNow.subtract(const Duration(hours: 3)).toIso8601String()),
      ]);
      final FeedPage page = await repo.fetchFeed(limit: 2);
      expect(page.posts.map((p) => p.id).toList(), ['s1', 's2']);
      expect(page.hasMore, isTrue);
      expect(
        page.nextCursor,
        FeedCursor(startedAt: fixedNow.subtract(const Duration(hours: 2)), id: 's2'),
      );
    });

    test('hasMore false when the server page is exactly the tail', () async {
      api.sessions.addAll([
        _row(id: 's1', userId: 'u1', startedAt: fixedNow.subtract(const Duration(hours: 1)).toIso8601String()),
        _row(id: 's2', userId: 'u1', startedAt: fixedNow.subtract(const Duration(hours: 2)).toIso8601String()),
      ]);
      final FeedPage page = await repo.fetchFeed(limit: 5);
      expect(page.posts, hasLength(2));
      expect(page.hasMore, isFalse);
    });

    test('a second page passes the first page cursor as `before`', () async {
      api.sessions.addAll([
        _row(id: 's1', userId: 'u1', startedAt: fixedNow.subtract(const Duration(hours: 1)).toIso8601String()),
        _row(id: 's2', userId: 'u1', startedAt: fixedNow.subtract(const Duration(hours: 2)).toIso8601String()),
        _row(id: 's3', userId: 'u1', startedAt: fixedNow.subtract(const Duration(hours: 3)).toIso8601String()),
      ]);
      final FeedPage first = await repo.fetchFeed(limit: 2);
      final FeedPage second = await repo.fetchFeed(before: first.nextCursor, limit: 2);
      expect(second.posts.map((p) => p.id).toList(), ['s3']);
      expect(second.hasMore, isFalse);
    });

    test(
      'duplicate started_at straddling the page boundary: no post lost, none duplicated '
      '(fix round 1, Important 2)',
      () async {
        // s1..s4 share the exact same `started_at` — with a page size of 2,
        // s2/s3 straddle the boundary. Tie-broken by `id desc`, so the
        // deterministic full order is s4, s3, s2, s1.
        final String sameInstant = fixedNow.subtract(const Duration(hours: 1)).toIso8601String();
        api.sessions.addAll([
          _row(id: 's1', userId: 'u1', startedAt: sameInstant),
          _row(id: 's2', userId: 'u1', startedAt: sameInstant),
          _row(id: 's3', userId: 'u1', startedAt: sameInstant),
          _row(id: 's4', userId: 'u1', startedAt: sameInstant),
        ]);

        final FeedPage first = await repo.fetchFeed(limit: 2);
        expect(first.posts.map((p) => p.id).toList(), ['s4', 's3']);
        expect(first.hasMore, isTrue);

        final FeedPage second = await repo.fetchFeed(before: first.nextCursor, limit: 2);
        expect(second.posts.map((p) => p.id).toList(), ['s2', 's1']);
        expect(second.hasMore, isFalse);

        // Union of both pages is exactly the 4 seeded ids — nothing lost,
        // nothing duplicated. A plain `started_at.lt.<cursor>` filter (the
        // pre-fix behaviour) would have dropped s2 here: it shares
        // `first.nextCursor`'s `started_at` exactly, so `lt` alone excludes
        // it from *every* page.
        final List<String> all = [...first.posts, ...second.posts].map((p) => p.id).toList();
        expect(all.toSet(), {'s1', 's2', 's3', 's4'});
        expect(all, hasLength(4));
      },
    );
  });

  group('fetchFeed — block filtering', () {
    test('hides rows authored by a blocked user', () async {
      api.sessions.addAll([
        _row(id: 's1', userId: 'good', startedAt: fixedNow.subtract(const Duration(hours: 1)).toIso8601String()),
        _row(id: 's2', userId: 'bad', startedAt: fixedNow.subtract(const Duration(hours: 2)).toIso8601String()),
      ]);
      final FeedPage page = await repo.fetchFeed(blockedUserIds: {'bad'});
      expect(page.posts.map((p) => p.id).toList(), ['s1']);
    });
  });

  group('fetchFeed — reacted (A98)', () {
    test('currentUserId popola FeedPost.reacted con una sola chiamata batched', () async {
      api.sessions.addAll([_row(id: 'p1', userId: 'u1', startedAt: _t(2)), _row(id: 'p2', userId: 'u2', startedAt: _t(1))]);
      api.reactions['p1'] = {'me'};

      final FeedPage page = await repo.fetchFeed(currentUserId: 'me');

      expect(page.posts.firstWhere((p) => p.id == 'p1').reacted, isTrue);
      expect(page.posts.firstWhere((p) => p.id == 'p2').reacted, isFalse);
      expect(
        api.callLog.where((c) => c.startsWith('fetchReactedSessionIds')).length,
        1,
        reason: 'una sola query per pagina, mai N+1',
      );
    });

    test('da sloggati reacted resta false e le reazioni non si leggono', () async {
      api.sessions.add(_row(id: 'p1', userId: 'u1', startedAt: _t(1)));
      api.reactions['p1'] = {'me'};

      final FeedPage page = await repo.fetchFeed();

      expect(page.posts.single.reacted, isFalse);
      expect(api.callLog.where((c) => c.startsWith('fetchReactedSessionIds')), isEmpty);
    });

    test('pagina interamente nascosta dai blocchi: nessuna query reazioni', () async {
      api.sessions.add(_row(id: 'p1', userId: 'bad', startedAt: _t(1)));

      final FeedPage page = await repo.fetchFeed(currentUserId: 'me', blockedUserIds: {'bad'});

      expect(page.posts, isEmpty);
      expect(api.callLog.where((c) => c.startsWith('fetchReactedSessionIds')), isEmpty);
    });
  });

  group('fetchFeed — sessioni proprie non pubbliche', () {
    test('le proprie sessioni non pubbliche non entrano nel feed (C0)', () async {
      final FakeFeedApi api = FakeFeedApi()
        ..sessions.add(_row(id: 'mia-privata', userId: 'me', visibility: 'private', startedAt: _t(3)))
        ..sessions.add(_row(id: 'mia-pubblica', userId: 'me', visibility: 'public', startedAt: _t(2)))
        ..sessions.add(_row(id: 'altrui', userId: 'marco', visibility: 'public', startedAt: _t(1)));
      final FeedRepository repo = FeedRepository(api);

      final FeedPage page = await repo.fetchFeed(currentUserId: 'me');

      expect(page.posts.map((p) => p.id), ['mia-pubblica', 'altrui']);
    });

    test('signed out: nessun filtro proprietario, la RLS resta l\'unico filtro', () async {
      final FakeFeedApi api = FakeFeedApi()
        ..sessions.add(_row(id: 'altrui', userId: 'marco', visibility: 'public', startedAt: _t(1)));
      final FeedRepository repo = FeedRepository(api);

      final FeedPage page = await repo.fetchFeed();

      expect(page.posts.map((p) => p.id), ['altrui']);
    });
  });

  group('fetchPost', () {
    test('null when the session does not exist / is not visible', () async {
      final PostDetail? detail = await repo.fetchPost('missing');
      expect(detail, isNull);
    });

    test('reacted is false with no current user (signed out/offline)', () async {
      api.sessions.add(_row(id: 's1', userId: 'u1', startedAt: fixedNow.toIso8601String()));
      final PostDetail? detail = await repo.fetchPost('s1');
      expect(detail, isNotNull);
      expect(detail!.reacted, isFalse);
    });

    test('reacted reflects the current user\'s own reaction row', () async {
      api.sessions.add(_row(id: 's1', userId: 'u1', startedAt: fixedNow.toIso8601String()));
      api.reactions['s1'] = {'me'};
      final PostDetail? detail = await repo.fetchPost('s1', currentUserId: 'me');
      expect(detail!.reacted, isTrue);

      final PostDetail? otherDetail = await repo.fetchPost('s1', currentUserId: 'someone-else');
      expect(otherDetail!.reacted, isFalse);
    });
  });

  group('fetchComments', () {
    test('isAuthor is true only for the post owner\'s own comment', () async {
      api.sessions.add(_row(id: 's1', userId: 'author-id', startedAt: fixedNow.toIso8601String()));
      api.commentRows.addAll([
        {
          'id': 'c1',
          'user_id': 'someone-else',
          'body': 'Nice one!',
          'created_at': fixedNow.subtract(const Duration(hours: 1)).toIso8601String(),
          'profiles': {'username': 'luca', 'display_name': 'Luca Ferrari'},
          'sessions': {'user_id': 'author-id'},
        },
        {
          'id': 'c2',
          'user_id': 'author-id',
          'body': 'Grazie!',
          'created_at': fixedNow.toIso8601String(),
          'profiles': {'username': 'author', 'display_name': 'The Author'},
          'sessions': {'user_id': 'author-id'},
        },
      ]);

      final CommentPage page = await repo.fetchComments('s1');
      final List<Comment> comments = page.comments;
      expect(comments, hasLength(2));
      expect(comments[0].authorName, 'Luca Ferrari');
      expect(comments[0].isAuthor, isFalse);
      expect(comments[1].authorName, 'The Author');
      expect(comments[1].isAuthor, isTrue);
    });
  });

  group('toggleReaction', () {
    test('inserts when not currently reacted', () async {
      await repo.toggleReaction(sessionId: 's1', userId: 'me', currentlyReacted: false);
      expect(api.callLog, contains('addReaction:s1:me'));
      expect(api.callLog.any((c) => c.startsWith('removeReaction')), isFalse);
    });

    test('deletes when already reacted', () async {
      await repo.toggleReaction(sessionId: 's1', userId: 'me', currentlyReacted: true);
      expect(api.callLog, contains('removeReaction:s1:me'));
      expect(api.callLog.any((c) => c.startsWith('addReaction')), isFalse);
    });
  });

  group('addComment — validation', () {
    test('rejects an empty/whitespace-only body without ever calling the API', () async {
      await expectLater(
        () => repo.addComment(sessionId: 's1', userId: 'me', rawBody: '   '),
        throwsA(isA<FeedValidationException>()),
      );
      expect(api.callLog, isEmpty);
    });

    test('rejects a body over 500 characters without ever calling the API', () async {
      final String tooLong = 'a' * 501;
      await expectLater(
        () => repo.addComment(sessionId: 's1', userId: 'me', rawBody: tooLong),
        throwsA(isA<FeedValidationException>()),
      );
      expect(api.callLog, isEmpty);
    });

    test('accepts exactly 500 characters (inclusive boundary)', () async {
      api.sessions.add(_row(id: 's1', userId: 'author', startedAt: fixedNow.toIso8601String()));
      final String exactly500 = 'a' * 500;
      await repo.addComment(sessionId: 's1', userId: 'me', rawBody: exactly500);
      expect(api.commentsBySession['s1'], hasLength(1));
    });

    test('translates a banned-word server rejection to the moderated code', () async {
      api.sessions.add(_row(id: 's1', userId: 'author', startedAt: fixedNow.toIso8601String()));
      await expectLater(
        () => repo.addComment(sessionId: 's1', userId: 'me', rawBody: 'you are banned'),
        throwsA(
          isA<FeedValidationException>().having((e) => e.code, 'code', FeedErrorCode.moderated),
        ),
      );
    });

    test('trims surrounding whitespace before sending', () async {
      api.sessions.add(_row(id: 's1', userId: 'author', startedAt: fixedNow.toIso8601String()));
      await repo.addComment(sessionId: 's1', userId: 'me', rawBody: '  hello there  ');
      expect(api.commentsBySession['s1']!.single['body'], 'hello there');
    });
  });

  group('fetchBlockedUserIds', () {
    test('delegates straight through to the API', () async {
      api.blocked['me'] = {'a', 'b'};
      final Set<String> ids = await repo.fetchBlockedUserIds('me');
      expect(ids, {'a', 'b'});
    });
  });

  group('avatar e paginazione commenti (E1.15)', () {
    test('_parsePost popola avatarUrl dal profilo embeddato (N67)', () async {
      final FakeFeedApi api = FakeFeedApi()
        ..sessions.add(_sessionRow(id: 's1', userId: 'u1', avatarUrl: 'https://cdn/u1.jpg'));
      final FeedRepository repo = FeedRepository(api);

      final FeedPage page = await repo.fetchFeed();

      expect(page.posts.single.avatarUrl, 'https://cdn/u1.jpg');
    });

    test('fetchComments chiede al massimo commentPageSize righe e segnala hasOlder (N257)', () async {
      final FakeFeedApi api = FakeFeedApi();
      for (int i = 0; i < 60; i++) {
        api.commentRows.add(_commentRow(id: 'c$i', minutesAgo: 60 - i));
      }
      final FeedRepository repo = FeedRepository(api);

      final CommentPage page = await repo.fetchComments('s1');

      expect(api.lastCommentLimit, FeedRepository.commentPageSize + 1);
      expect(page.comments, hasLength(FeedRepository.commentPageSize));
      expect(page.hasOlder, isTrue);
      // Ordine di lettura: dal più vecchio della pagina al più recente.
      expect(
        page.comments.first.id,
        isNot(page.comments.last.id),
      );
      expect(page.olderCursor, isNotNull);
    });
  });
}

Map<String, dynamic> _sessionRow({
  required String id,
  required String userId,
  String? avatarUrl,
}) => {
  'id': id,
  'user_id': userId,
  'sport': 'wing',
  'started_at': DateTime.utc(2026, 9, 5, 10).toIso8601String(),
  'duration_s': 3600,
  'notes': null,
  'profiles': {'username': 'sofia', 'display_name': 'Sofia Marino', 'avatar_url': avatarUrl},
  'session_metrics': null,
  'spots': null,
  'reactions': {'count': 0},
  'comments': {'count': 0},
};

Map<String, dynamic> _commentRow({required String id, required int minutesAgo}) => {
  'id': id,
  'user_id': 'u$id',
  'body': 'commento $id',
  'created_at': DateTime.utc(2026, 9, 5, 12).subtract(Duration(minutes: minutesAgo)).toIso8601String(),
  'profiles': {'username': 'r$id', 'display_name': null, 'avatar_url': 'https://cdn/$id.jpg'},
  'sessions': {'user_id': 'author'},
};
