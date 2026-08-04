/// Fix wave (fase 2 final review, Important 2): production never called
/// `SyncService.resumeAfterAuth()`, so an outbox paused by a 401 mid-drain
/// stayed stuck forever even past a fresh sign-in — `main.dart` only kicked
/// `drainOnce()` on app start/resume, neither of which clears
/// `SyncService.authPaused`. `data/remote/supabase_providers.dart`'s new
/// `syncResumeProvider` fixes this by listening on `authUserProvider` (same
/// "read once via main.dart's post-frame callback" wiring as
/// `profile_repository.dart`'s `profileBootstrapProvider`) and resuming +
/// re-kicking the drain on every sign-in it observes.
///
/// This test drives that wiring directly via a bare `ProviderContainer`
/// (no widget tree needed — `syncResumeProvider` is pure Riverpod/`ref.
/// listen` logic) with a real `SyncService`/in-memory `KiteDb` and a fake
/// `AuthClient`/`SyncApi`, exactly mirroring `sync_service_test.dart`'s own
/// "401 pauses the worker" test up through the pause, then adds the missing
/// half: a login event actually drains again.
library;

import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/data/sync/sync_api.dart';
import 'package:kite/data/sync/sync_service.dart';
import 'package:kite/metrics/metrics_engine.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../fixtures/synth.dart';

/// Same minimal seam `auth_repository_test.dart`/`login_sheet_test.dart`
/// already use — a controllable `Stream<AuthState>`, no real `GoTrueClient`.
class _FakeAuthClient implements AuthClient {
  @override
  User? currentUser;

  final StreamController<AuthState> _controller = StreamController<AuthState>.broadcast();

  void emit(AuthState state) => _controller.add(state);

  @override
  Stream<AuthState> get onAuthStateChange => _controller.stream;

  @override
  Future<void> signOut() async {}

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? nonce,
  }) => throw UnimplementedError('not exercised by this test');

  Future<void> close() => _controller.close();
}

User _user(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-08-04T00:00:00.000Z',
);

Session _session(User user) => Session(accessToken: 'test-access-token', tokenType: 'bearer', user: user);

/// Only `uploadTrack` is exercised (the first step of `_publish`) — every
/// other member throws if reached, so a wrongly-repeated/duplicated call
/// path fails loudly instead of silently.
class _FakeSyncApi implements SyncApi {
  bool failNextUpload = false;
  final List<String> uploadTrackCalls = [];

  @override
  Future<String> uploadTrack(String sessionId, String userId, List<int> gzipBytes) async {
    uploadTrackCalls.add(sessionId);
    if (failNextUpload) {
      failNextUpload = false;
      throw const SyncAuthException('expired');
    }
    return '$userId/$sessionId.json.gz';
  }

  @override
  Future<void> upsertSession(RemoteSession s) async {}

  @override
  Future<void> upsertMetrics(RemoteMetrics m) async {}

  @override
  Future<void> upsertGear(List<RemoteGear> items) async {}

  @override
  Future<void> replaceSessionGear(String sessionId, List<String> gearIds) async {}

  @override
  Future<void> updateSessionMeta({
    required String sessionId,
    String? notes,
    int? feeling,
    required String visibility,
    required DateTime clientUpdatedAt,
  }) async {}
}

void main() {
  test(
    'a worker paused by a 401 resumes and re-drains on the next successful '
    'sign-in — not only via app start/resume',
    () async {
      final KiteDb db = KiteDb(NativeDatabase.memory());
      addTearDown(db.close);

      final SynthSession synth = buildKiteSession();
      final analyzed = analyzeSession(synth.payload);
      await db.sessionDao.insertFullSession(
        summary: synth.payload.summary,
        metrics: analyzed.metrics,
        cleanedTrack: analyzed.cleanedTrack,
        spotName: 'Talamone',
      );
      final String sessionId = synth.payload.summary.id;

      final _FakeSyncApi api = _FakeSyncApi();
      final SyncService sync = SyncService(db: db, api: api, currentUserId: () => 'user-1', autoDrain: false);

      // Queue the publish, then drain once with the upload set to fail as a
      // 401 — mirrors `sync_service_test.dart`'s own "401 pauses the
      // worker" test.
      api.failNextUpload = true;
      await sync.publishSession(sessionId, 'public');
      await sync.drainOnce();
      expect(sync.authPaused, isTrue);
      expect(api.uploadTrackCalls, [sessionId]);

      final _FakeAuthClient authClient = _FakeAuthClient();
      addTearDown(authClient.close);
      final AuthRepository authRepo = AuthRepository.withAuthClient(authClient);

      final ProviderContainer container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          syncServiceProvider.overrideWithValue(sync),
        ],
      );
      addTearDown(container.dispose);

      // Registers the `authUserProvider` listener — same "read once to
      // keep the ref.listen alive" technique `main.dart`'s post-frame
      // callback uses in production.
      container.read(syncResumeProvider);

      // Fresh sign-in event.
      authClient.emit(AuthState(AuthChangeEvent.signedIn, _session(_user('user-1'))));
      // Let the stream event propagate through `authUserProvider` and the
      // listener's own `unawaited(sync.drainOnce())` run to completion.
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(sync.authPaused, isFalse);
      // Drained again — the upload was retried and this time succeeded.
      expect(api.uploadTrackCalls, [sessionId, sessionId]);
      final SessionRow? row = await db.sessionDao.sessionById(sessionId);
      expect(row!.syncStatus, 'synced');
    },
  );

  test('no signed-in user yet (null emission): resumeAfterAuth is never called, worker stays paused', () async {
    final KiteDb db = KiteDb(NativeDatabase.memory());
    addTearDown(db.close);

    final SynthSession synth = buildKiteSession();
    final analyzed = analyzeSession(synth.payload);
    await db.sessionDao.insertFullSession(
      summary: synth.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
      spotName: 'Talamone',
    );
    final String sessionId = synth.payload.summary.id;

    final _FakeSyncApi api = _FakeSyncApi();
    final SyncService sync = SyncService(db: db, api: api, currentUserId: () => 'user-1', autoDrain: false);

    api.failNextUpload = true;
    await sync.publishSession(sessionId, 'public');
    await sync.drainOnce();
    expect(sync.authPaused, isTrue);

    final _FakeAuthClient authClient = _FakeAuthClient();
    addTearDown(authClient.close);
    final AuthRepository authRepo = AuthRepository.withAuthClient(authClient);

    final ProviderContainer container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(authRepo),
        syncServiceProvider.overrideWithValue(sync),
      ],
    );
    addTearDown(container.dispose);
    container.read(syncResumeProvider);

    authClient.emit(const AuthState(AuthChangeEvent.signedOut, null));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(sync.authPaused, isTrue);
    expect(api.uploadTrackCalls, [sessionId]); // unchanged — no re-drain.
  });
}
