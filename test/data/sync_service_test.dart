import 'dart:math' as math;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/sync/outbox_dao.dart';
import 'package:kite/data/sync/sync_api.dart';
import 'package:kite/data/sync/sync_service.dart';
import 'package:kite/metrics/metrics_engine.dart';

import '../fixtures/synth.dart';

/// Records every call and lets a test fail exactly one named method exactly
/// once (`failNextCall`) — after that single failure the method behaves
/// normally again, matching "retry the whole entry, every step idempotent"
/// (see `sync_api.dart`'s own doc comment): a retried step is expected to
/// succeed on its second attempt, not fail forever.
class FakeSyncApi implements SyncApi {
  final Map<String, RemoteSession> sessions = {};
  final Map<String, RemoteMetrics> metrics = {};
  final Map<String, RemoteGear> gear = {};
  final Map<String, List<String>> sessionGearLinks = {};
  final Map<String, List<int>> uploadedTracks = {};

  final List<String> uploadTrackCalls = [];
  final List<List<RemoteGear>> upsertGearCalls = [];
  final List<UpdateMetaCall> updateSessionMetaCalls = [];
  final List<String> callLog = [];

  final Map<String, Object> _failNext = {};

  /// Called at the very start of [uploadTrack], before anything else —
  /// lets a test run arbitrary code (e.g. enqueue a *second* publish)
  /// synchronously from inside a `drainOnce()` call that's already in
  /// progress, to exercise the "kick lands mid-drain" path (fix round 1,
  /// Finding 2) without any real timer/external trigger.
  Future<void> Function(String sessionId)? onUploadTrack;

  /// The next call to [method] throws [error] instead of succeeding; every
  /// call after that (including a retry of the same entry) behaves
  /// normally.
  void failNextCall(String method, Object error) => _failNext[method] = error;

  void _maybeThrow(String method) {
    final Object? error = _failNext.remove(method);
    if (error != null) throw error;
  }

  @override
  Future<void> upsertSession(RemoteSession s) async {
    _maybeThrow('upsertSession');
    sessions[s.id] = s;
    callLog.add('upsertSession:${s.id}');
  }

  @override
  Future<void> upsertMetrics(RemoteMetrics m) async {
    _maybeThrow('upsertMetrics');
    metrics[m.sessionId] = m;
    callLog.add('upsertMetrics:${m.sessionId}');
  }

  @override
  Future<void> upsertGear(List<RemoteGear> items) async {
    _maybeThrow('upsertGear');
    for (final RemoteGear g in items) {
      gear[g.id] = g;
    }
    upsertGearCalls.add(items);
    callLog.add('upsertGear:${items.map((g) => g.id).join(',')}');
  }

  @override
  Future<void> replaceSessionGear(String sessionId, List<String> gearIds) async {
    _maybeThrow('replaceSessionGear');
    sessionGearLinks[sessionId] = gearIds;
    callLog.add('replaceSessionGear:$sessionId');
  }

  @override
  Future<String> uploadTrack(
    String sessionId,
    String userId,
    List<int> gzipBytes,
  ) async {
    uploadTrackCalls.add(sessionId);
    if (onUploadTrack != null) await onUploadTrack!(sessionId);
    _maybeThrow('uploadTrack');
    final String path = '$userId/$sessionId.json.gz';
    uploadedTracks[path] = gzipBytes;
    callLog.add('uploadTrack:$sessionId');
    return path;
  }

  @override
  Future<void> updateSessionMeta({
    required String sessionId,
    String? notes,
    int? feeling,
    required String visibility,
    required DateTime clientUpdatedAt,
  }) async {
    _maybeThrow('updateSessionMeta');
    updateSessionMetaCalls.add(
      UpdateMetaCall(
        sessionId: sessionId,
        notes: notes,
        feeling: feeling,
        visibility: visibility,
        clientUpdatedAt: clientUpdatedAt,
      ),
    );
    callLog.add('updateSessionMeta:$sessionId');
  }
}

class UpdateMetaCall {
  const UpdateMetaCall({
    required this.sessionId,
    required this.notes,
    required this.feeling,
    required this.visibility,
    required this.clientUpdatedAt,
  });

  final String sessionId;
  final String? notes;
  final int? feeling;
  final String visibility;
  final DateTime clientUpdatedAt;
}

void main() {
  late KiteDb db;

  setUp(() => db = KiteDb(NativeDatabase.memory()));
  tearDown(() => db.close());

  /// Inserts `synth-kite-1` (2 jumps, real track+metrics via the actual
  /// metrics engine — `test/fixtures/synth.dart`, same fixture
  /// `session_dao_test.dart` uses) and returns its id.
  Future<String> seedSession() async {
    final SynthSession s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
      spotName: 'Talamone',
    );
    return s.payload.summary.id;
  }

  /// Second, distinct session id (`synth-wing-1`) — needed by tests that
  /// exercise two sessions in flight at once (`seedSession`'s
  /// `synth-kite-1` is fixed, so a single-session test can't use it twice).
  Future<String> seedWingSession() async {
    final SynthSession s = buildWingSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(
      summary: s.payload.summary,
      metrics: analyzed.metrics,
      cleanedTrack: analyzed.cleanedTrack,
      spotName: 'Lo Stagnone',
    );
    return s.payload.summary.id;
  }

  Future<void> seedGear(String sessionId) async {
    await db
        .into(db.gearItems)
        .insert(
          GearItemsCompanion.insert(
            id: 'gear-1',
            kind: 'kite',
            name: 'Test Kite',
            sizeLabel: '9.0',
          ),
        );
    await db
        .into(db.sessionGear)
        .insert(SessionGearCompanion.insert(sessionId: sessionId, gearId: 'gear-1'));
  }

  group('publishSession happy path', () {
    test(
      'runs the fixed step order and marks the row synced, gear included',
      () async {
        final String id = await seedSession();
        await seedGear(id);
        final FakeSyncApi fake = FakeSyncApi();
        final SyncService service = SyncService(
          db: db,
          api: fake,
          currentUserId: () => 'user-1',
          autoDrain: false,
        );

        await service.publishSession(id, 'public');
        final SessionRow? queuedRow = await db.sessionDao.sessionById(id);
        expect(queuedRow!.syncStatus, 'queued');
        expect(queuedRow.visibility, 'public');
        expect(queuedRow.publishedAt, isNotNull);

        await service.drainOnce();

        expect(fake.uploadTrackCalls, [id]);
        expect(fake.sessions.keys, [id]);
        expect(fake.sessions[id]!.userId, 'user-1');
        expect(fake.sessions[id]!.sport, 'kite');
        expect(fake.sessions[id]!.visibility, 'public');
        expect(fake.metrics[id]!.jumpCount, 2);
        expect(fake.metrics[id]!.trackRef, 'user-1/$id.json.gz');
        // Version marker inside the jsonb blob (T3's "nota vincolante").
        expect(fake.metrics[id]!.metrics['v'], 1);
        expect(fake.metrics[id]!.metrics['jumps'], isNotNull);
        expect(fake.gear.keys, ['gear-1']);
        expect(fake.sessionGearLinks[id], ['gear-1']);

        // Fixed order: track uploaded, then session, then metrics, then
        // gear, then the session_gear link — each only once.
        expect(fake.callLog, [
          'uploadTrack:$id',
          'upsertSession:$id',
          'upsertMetrics:$id',
          'upsertGear:gear-1',
          'replaceSessionGear:$id',
        ]);

        final SessionRow? syncedRow = await db.sessionDao.sessionById(id);
        expect(syncedRow!.syncStatus, 'synced');

        final OutboxDao outboxDao = OutboxDao(db);
        expect(
          await outboxDao.dueEntries(DateTime.now().add(const Duration(days: 1))),
          isEmpty,
        );
      },
    );

    test('a session with no linked gear skips upsertGear entirely', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(
        db: db,
        api: fake,
        currentUserId: () => 'user-1',
        autoDrain: false,
      );

      await service.publishSession(id, 'private');
      await service.drainOnce();

      expect(fake.upsertGearCalls, isEmpty);
      expect(fake.sessionGearLinks[id], isEmpty);
      expect((await db.sessionDao.sessionById(id))!.syncStatus, 'synced');
    });
  });

  test(
    'retries with backoff after a mid-flight failure; the retry restarts '
    'from the top with no duplication on the remote side',
    () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      fake.failNextCall('upsertSession', Exception('network blip'));
      DateTime clock = DateTime.utc(2026, 1, 1, 10);
      final SyncService service = SyncService(
        db: db,
        api: fake,
        now: () => clock,
        currentUserId: () => 'user-1',
        autoDrain: false,
        random: math.Random(7),
      );

      await service.publishSession(id, 'public');
      await service.drainOnce();

      // Track uploaded, then upsertSession blew up — no duplication means
      // the fake never recorded a session at all yet, just the one upload.
      expect(fake.uploadTrackCalls, [id]);
      expect(fake.sessions, isEmpty);
      expect((await db.sessionDao.sessionById(id))!.syncStatus, 'queued');

      final OutboxDao outboxDao = OutboxDao(db);
      final SyncOutboxData entry = (await outboxDao.dueEntries(
        clock.add(const Duration(days: 1)),
      )).single;
      expect(entry.attempts, 1);
      expect(entry.nextRetryAt, isNotNull);
      expect(entry.nextRetryAt!.isAfter(clock), isTrue);

      // Not yet due: draining again right now must not retry early.
      await service.drainOnce();
      expect(fake.uploadTrackCalls, [id]);

      // Advance the injected clock past the backoff window.
      clock = entry.nextRetryAt!.add(const Duration(seconds: 1));
      await service.drainOnce();

      // Restarted the whole entry from the top (uploadTrack called again)…
      expect(fake.uploadTrackCalls, [id, id]);
      // …but the remote side shows no duplication: exactly one session row.
      expect(fake.sessions.keys, [id]);
      expect(fake.metrics.keys, [id]);
      expect((await db.sessionDao.sessionById(id))!.syncStatus, 'synced');
      expect(
        await outboxDao.dueEntries(clock.add(const Duration(days: 1))),
        isEmpty,
      );
    },
  );

  test(
    'double publish is idempotent — no duplicate outbox entry, and '
    'republishing an already-synced session is a no-op',
    () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(
        db: db,
        api: fake,
        currentUserId: () => 'user-1',
        autoDrain: false,
      );

      // Two rapid taps before anything has drained.
      await service.publishSession(id, 'public');
      await service.publishSession(id, 'followers');

      final OutboxDao outboxDao = OutboxDao(db);
      final List<SyncOutboxData> due = await outboxDao.dueEntries(
        DateTime.now().add(const Duration(days: 1)),
      );
      expect(due.where((e) => e.refId == id), hasLength(1));
      // First call's visibility choice stands — the second is a no-op
      // (already queued), it does not overwrite the pending choice.
      expect((await db.sessionDao.sessionById(id))!.visibility, 'public');

      await service.drainOnce();
      expect(fake.uploadTrackCalls, [id]);

      // Tapping publish again after the session is already synced must not
      // touch the network or the outbox at all (spec §4.2 immutability).
      await service.publishSession(id, 'private');
      expect(fake.uploadTrackCalls, [id]);
      expect((await db.sessionDao.sessionById(id))!.visibility, 'public');
      expect(
        await outboxDao.dueEntries(DateTime.now().add(const Duration(days: 1))),
        isEmpty,
      );
    },
  );

  test(
    'two genuinely concurrent publishSession calls for the same session '
    'produce exactly one outbox entry, and the first call wins the '
    'visibility (fix round 1, Finding 1 — TOCTOU race)',
    () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(
        db: db,
        api: fake,
        currentUserId: () => 'user-1',
        autoDrain: false,
      );

      // Neither call is awaited before the other starts — both run their
      // `sessionById` read before either has written, unless
      // `db.transaction()` genuinely serializes them (drift queues
      // transactions on the same connection). Before the fix this raced:
      // both passed the "not already queued" check and both enqueued.
      final Future<void> first = service.publishSession(id, 'public');
      final Future<void> second = service.publishSession(id, 'followers');
      await Future.wait([first, second]);

      final OutboxDao outboxDao = OutboxDao(db);
      final List<SyncOutboxData> due = await outboxDao.dueEntries(
        DateTime.now().add(const Duration(days: 1)),
      );
      expect(due.where((e) => e.refId == id && e.kind == 'publish_session'), hasLength(1));

      // First call wins — not "whichever write happened to land last".
      expect((await db.sessionDao.sessionById(id))!.visibility, 'public');

      await service.drainOnce();
      // A single publish went out, not two.
      expect(fake.uploadTrackCalls, [id]);
      expect(fake.sessions[id]!.visibility, 'public');
    },
  );

  test(
    'an enqueue that lands while drainOnce is already running gets drained '
    'in the same call — no external trigger needed (fix round 1, Finding 2)',
    () async {
      final String idA = await seedSession();
      final String idB = await seedWingSession();
      final FakeSyncApi fake = FakeSyncApi();
      late SyncService service;
      var triggered = false;
      // Fires while `_publish(idA)` is mid-flight, i.e. while `_draining`
      // is already `true` — this call's own `_kick()` must defer via
      // `_kickPending` rather than either no-op silently or start a second
      // overlapping drain.
      fake.onUploadTrack = (String sessionId) async {
        if (sessionId == idA && !triggered) {
          triggered = true;
          await service.publishSession(idB, 'public');
        }
      };
      service = SyncService(
        db: db,
        api: fake,
        currentUserId: () => 'user-1',
        autoDrain: false,
      );

      await service.publishSession(idA, 'public');
      await service.drainOnce(); // the ONE external call this test makes

      expect((await db.sessionDao.sessionById(idA))!.syncStatus, 'synced');
      // idB was enqueued mid-drain and still got synced within this same
      // drainOnce() — proof the pending kick was honored, not dropped.
      expect((await db.sessionDao.sessionById(idB))!.syncStatus, 'synced');
      expect(fake.uploadTrackCalls, [idA, idB]);
    },
  );

  group('updateMeta', () {
    test('on a never-published session stays local-only — no outbox entry', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(
        db: db,
        api: fake,
        currentUserId: () => 'user-1',
        autoDrain: false,
      );

      await service.updateMeta(id, notes: 'private note', feeling: 3);

      final SessionRow? row = await db.sessionDao.sessionById(id);
      expect(row!.notes, 'private note');
      expect(row.feeling, 3);
      final OutboxDao outboxDao = OutboxDao(db);
      expect(
        await outboxDao.dueEntries(DateTime.now().add(const Duration(days: 1))),
        isEmpty,
      );
      expect(fake.updateSessionMetaCalls, isEmpty);
    });

    test(
      'on a published session enqueues update_session_meta carrying the '
      'fresh clientUpdatedAt (LWW)',
      () async {
        final String id = await seedSession();
        final FakeSyncApi fake = FakeSyncApi();
        DateTime clock = DateTime.utc(2026, 2, 1, 8);
        final SyncService service = SyncService(
          db: db,
          api: fake,
          now: () => clock,
          currentUserId: () => 'user-1',
          autoDrain: false,
        );

        await service.publishSession(id, 'public');
        await service.drainOnce();
        expect((await db.sessionDao.sessionById(id))!.syncStatus, 'synced');

        clock = clock.add(const Duration(hours: 2));
        await service.updateMeta(id, notes: 'updated', feeling: 5, visibility: 'followers');
        await service.drainOnce();

        expect(fake.updateSessionMetaCalls, hasLength(1));
        final UpdateMetaCall call = fake.updateSessionMetaCalls.single;
        expect(call.sessionId, id);
        expect(call.notes, 'updated');
        expect(call.feeling, 5);
        expect(call.visibility, 'followers');
        // `row.clientUpdatedAt` round-trips through drift local-flagged
        // (T2's documented quirk — same instant, different `isUtc`), and
        // `DateTime.==` requires matching flags, not just a matching
        // instant — `.toUtc()` on both sides normalizes that, same
        // technique `test/data/migration_v2_test.dart` already uses.
        expect(call.clientUpdatedAt.toUtc(), clock.toUtc());
      },
    );
  });

  group('401 pauses the worker', () {
    test(
      'a SyncAuthException pauses drainOnce entirely until resumeAfterAuth',
      () async {
        final String id = await seedSession();
        final FakeSyncApi fake = FakeSyncApi();
        fake.failNextCall('uploadTrack', const SyncAuthException('expired'));
        final SyncService service = SyncService(
          db: db,
          api: fake,
          currentUserId: () => 'user-1',
          autoDrain: false,
        );

        await service.publishSession(id, 'public');
        await service.drainOnce();

        expect(service.authPaused, isTrue);
        final OutboxDao outboxDao = OutboxDao(db);
        final SyncOutboxData entry = (await outboxDao.dueEntries(
          DateTime.now().add(const Duration(days: 1)),
        )).single;
        // No backoff bump for an auth pause — it's not that entry's fault.
        expect(entry.attempts, 0);
        expect(entry.nextRetryAt, isNull);

        // Draining again while paused must not touch the network at all.
        await service.drainOnce();
        expect(fake.uploadTrackCalls, [id]);

        service.resumeAfterAuth();
        expect(service.authPaused, isFalse);
        await service.drainOnce();

        expect(fake.uploadTrackCalls, [id, id]);
        expect((await db.sessionDao.sessionById(id))!.syncStatus, 'synced');
      },
    );

    test('publishing while signed out pauses instead of retrying forever', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(
        db: db,
        api: fake,
        currentUserId: () => null, // signed out
        autoDrain: false,
      );

      await service.publishSession(id, 'public');
      await service.drainOnce();

      expect(service.authPaused, isTrue);
      expect(fake.uploadTrackCalls, isEmpty);
    });
  });
}
