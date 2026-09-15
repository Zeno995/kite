import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/feed_providers.dart';
import 'package:kite/data/community/feed_repository.dart';
import 'package:kite/data/community/post_realtime.dart';

import '../fixtures/fake_feed_api.dart';

/// Fake seam realtime: memorizza la callback e la lascia invocare a mano.
class _FakeRealtimeApi implements PostRealtimeApi {
  void Function(PostRealtimeEvent)? emit;
  int subscribeCount = 0;
  int unsubscribeCount = 0;

  @override
  VoidCallback subscribe({
    required String sessionId,
    required void Function(PostRealtimeEvent event) onEvent,
  }) {
    subscribeCount++;
    emit = onEvent;
    return () => unsubscribeCount++;
  }
}

void main() {
  late FakeFeedApi api;
  late _FakeRealtimeApi realtime;
  late ProviderContainer container;

  setUp(() async {
    api = FakeFeedApi()..sessions.add(fakeFeedRow(id: 'p1', userId: 'marco', reactionCount: 42, commentCount: 7));
    realtime = _FakeRealtimeApi();
    container = ProviderContainer(
      overrides: [
        feedRepositoryProvider.overrideWithValue(FeedRepository(api)),
        postRealtimeApiProvider.overrideWithValue(realtime),
      ],
    );
    addTearDown(container.dispose);
    // `feedPostProvider`/`postCommentsProvider` sono `autoDispose` (N260,
    // E1.13): senza un listener persistente il container li libererebbe fra
    // un `await` e l'altro, azzerando lo stato che questi test costruiscono
    // a mano evento per evento.
    container.listen(feedPostProvider('p1'), (_, _) {});
    container.listen(postCommentsProvider('p1'), (_, _) {});
    await container.read(feedPostProvider('p1').future);
  });

  test('INSERT su reactions da un altro rider incrementa il conteggio senza rete (N258)', () async {
    final VoidCallback stop = subscribePostRealtime(container, 'p1', currentUserId: 'me');
    addTearDown(stop);
    final int callsBefore = api.fetchSessionCalls;

    realtime.emit!(
      const PostRealtimeEvent(
        table: PostRealtimeTable.reactions,
        change: PostRealtimeChange.insert,
        userId: 'sofia',
      ),
    );

    expect(container.read(feedPostProvider('p1')).requireValue!.post.sendItCount, 43);
    expect(api.fetchSessionCalls, callsBefore, reason: 'nessun rifetch del post');
  });

  test('l\'eco della mia stessa reazione non viene contata due volte', () async {
    final VoidCallback stop = subscribePostRealtime(container, 'p1', currentUserId: 'me');
    addTearDown(stop);

    realtime.emit!(
      const PostRealtimeEvent(
        table: PostRealtimeTable.reactions,
        change: PostRealtimeChange.insert,
        userId: 'me',
      ),
    );

    expect(container.read(feedPostProvider('p1')).requireValue!.post.sendItCount, 42);
  });

  test('raffica di commenti: una sola rilettura della lista dopo il debounce (N258)', () async {
    final VoidCallback stop = subscribePostRealtime(
      container,
      'p1',
      currentUserId: 'me',
      commentDebounce: const Duration(milliseconds: 50),
    );
    addTearDown(stop);
    await container.read(postCommentsProvider('p1').future);
    final int before = api.fetchCommentsCalls;

    for (int i = 0; i < 10; i++) {
      realtime.emit!(
        const PostRealtimeEvent(
          table: PostRealtimeTable.comments,
          change: PostRealtimeChange.insert,
          userId: 'sofia',
        ),
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await container.read(postCommentsProvider('p1').future);

    expect(api.fetchCommentsCalls - before, 1);
    expect(container.read(feedPostProvider('p1')).requireValue!.post.commentCount, 17);
  });

  test('un evento dopo l\'unsubscribe non tocca più nulla e non lancia (A33)', () async {
    final VoidCallback stop = subscribePostRealtime(container, 'p1', currentUserId: 'me');
    stop();
    expect(realtime.unsubscribeCount, 1);

    realtime.emit!(
      const PostRealtimeEvent(
        table: PostRealtimeTable.reactions,
        change: PostRealtimeChange.insert,
        userId: 'sofia',
      ),
    );

    expect(container.read(feedPostProvider('p1')).requireValue!.post.sendItCount, 42);
  });
}
