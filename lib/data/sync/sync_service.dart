/// Outbox → Supabase sync worker (T9). Plain Dart, no Riverpod/Flutter
/// dependency — `data/remote/supabase_providers.dart` is the one place that
/// wires a live instance to a real [SyncApi]; tests construct this directly
/// with a `FakeSyncApi`.
///
/// **Test seam**: no real `Timer`/`Future.delayed` anywhere in this class —
/// `now` is an injectable clock (defaults to [DateTime.now]) and the worker
/// itself is driven by explicitly calling [drainOnce] rather than a
/// self-scheduling loop. Production code (`main.dart`) calls [drainOnce] at
/// three points (app start, `AppLifecycleState.resumed`, and internally
/// after every enqueue via [autoDrain]); tests construct the service with
/// `autoDrain: false` so [publishSession]/[updateMeta] never race a
/// background drain, then call [drainOnce] themselves and `await` it —
/// fully deterministic, no polling/sleeping required.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../domain/jump.dart';
import '../../domain/session_metrics.dart';
import '../db.dart';
import 'outbox_dao.dart';
import 'sync_api.dart';

/// m/s → knots — duplicated from `ui/foundation/format.dart`'s `kMsToKt`
/// rather than imported: `data/` never depends on `ui/` in this codebase
/// (layering convention), and this is a single pure numeric constant, not
/// worth bending that for.
const double _kMsToKt = 1.9438444924;

const String _kKindPublishSession = 'publish_session';
const String _kKindUpdateSessionMeta = 'update_session_meta';

class SyncService {
  SyncService({
    required this.db,
    required this.api,
    DateTime Function()? now,
    String? Function()? currentUserId,
    math.Random? random,
    this.autoDrain = true,
  }) : _outboxDao = OutboxDao(db),
       _now = now ?? DateTime.now,
       _currentUserId = currentUserId ?? (() => null),
       _random = random ?? math.Random();

  final KiteDb db;
  final SyncApi api;
  final OutboxDao _outboxDao;
  final DateTime Function() _now;

  /// Signed-in Supabase user id, or `null` when signed out/offline. Read
  /// live at drain time (not cached at construction) — the same
  /// [SyncService] instance lives across sign-in/sign-out transitions.
  final String? Function() _currentUserId;
  final math.Random _random;

  /// When `true` (production default), [publishSession]/[updateMeta] kick
  /// [drainOnce] themselves after enqueueing (fire-and-forget — callers get
  /// control back as soon as the *local* write+enqueue lands, per the
  /// offline-first outbox pattern; the network sync happens in the
  /// background). Tests set this `false` and call [drainOnce] explicitly.
  final bool autoDrain;

  bool _authPaused = false;
  bool _draining = false;

  /// Set by [_kick] when an enqueue happens *while [drainOnce] is already
  /// running* (fix round 1, Finding 2) — [drainOnce] checks this after each
  /// pass and loops again instead of losing the kick, so an entry queued
  /// mid-drain (e.g. from inside a [SyncApi] call, or a second screen
  /// publishing while the first is still uploading) is drained in the same
  /// [drainOnce] call rather than sitting at "In coda…" until the next
  /// external trigger.
  bool _kickPending = false;

  /// `true` once a [SyncAuthException] has paused the worker — [drainOnce]
  /// is a no-op while this holds. Exposed for tests/UI to observe.
  bool get authPaused => _authPaused;

  /// Call after a fresh sign-in so a previously auth-paused worker resumes.
  /// Does not itself drain — callers still decide when (main.dart kicks on
  /// resume/start, or just let the next enqueue do it).
  void resumeAfterAuth() {
    _authPaused = false;
  }

  /// First publish of a session: flips it local `queued`, enqueues a
  /// `publish_session` outbox entry, kicks the worker. Idempotent — even
  /// against two genuinely concurrent calls for the same [id] (fix round 1,
  /// Finding 1: the read-check-write-enqueue sequence used to run
  /// unsynchronized, so two overlapping calls could both pass the "not
  /// already queued" check before either had written — two outbox entries,
  /// and whichever call's write landed last silently won the visibility).
  /// The whole sequence now runs inside a single [KiteDb.transaction]: drift
  /// serializes transactions on the same connection, so a second concurrent
  /// call's transaction body only starts once the first has committed — by
  /// then the row is already `queued`, and the second call's own read
  /// inside its transaction sees that and no-ops. "First call wins" holds
  /// unconditionally, not just for sequential (`await`ed one after another)
  /// callers.
  Future<void> publishSession(String id, String visibility) async {
    var didEnqueue = false;
    await db.transaction(() async {
      final SessionRow? row = await db.sessionDao.sessionById(id);
      if (row == null) return;
      if (row.syncStatus == 'synced' || row.syncStatus == 'queued') {
        return;
      }

      final DateTime now = _now();
      await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
        SessionsCompanion(
          visibility: Value(visibility),
          clientUpdatedAt: Value(now),
          publishedAt: Value(row.publishedAt ?? now),
          syncStatus: const Value('queued'),
        ),
      );

      // No separate `pendingFor` de-dup check needed anymore — the
      // transaction above already guarantees only the winning call ever
      // observes `syncStatus` outside `queued`/`synced`, so this branch of
      // this transaction can only ever run once per session.
      await _outboxDao.enqueue(kind: _kKindPublishSession, refId: id, now: now);
      didEnqueue = true;
    });
    if (didEnqueue) _kick();
  }

  /// Metadata edit (notes/feeling/visibility). A never-published session
  /// only updates the local row — nothing to sync yet, [publishSession] is
  /// what queues the first publish. A published session additionally
  /// enqueues an `update_session_meta` entry (RPC, LWW on
  /// `clientUpdatedAt`).
  Future<void> updateMeta(
    String id, {
    String? notes,
    int? feeling,
    String? visibility,
  }) async {
    final SessionRow? row = await db.sessionDao.sessionById(id);
    if (row == null) return;

    final DateTime now = _now();
    await (db.update(db.sessions)..where((t) => t.id.equals(id))).write(
      SessionsCompanion(
        notes: notes == null ? const Value.absent() : Value(notes),
        feeling: feeling == null ? const Value.absent() : Value(feeling),
        visibility: visibility == null ? const Value.absent() : Value(visibility),
        clientUpdatedAt: Value(now),
      ),
    );

    if (row.publishedAt == null) return;

    await _outboxDao.enqueue(kind: _kKindUpdateSessionMeta, refId: id, now: now);
    _kick();
  }

  /// If a drain is already running (however it was started — an explicit
  /// test/lifecycle call *or* a previous [_kick]), this enqueue must not be
  /// lost: [_draining] is checked *before* [autoDrain], so [_kickPending]
  /// gets set even when `autoDrain: false` — the already-running
  /// [drainOnce] call (which the caller, e.g. a test, is already awaiting)
  /// picks it up on its next pass, no *new* background work is started
  /// either way. Only when nothing is currently draining does [autoDrain]
  /// decide whether to kick off a new one.
  void _kick() {
    if (_draining) {
      _kickPending = true;
      return;
    }
    if (!autoDrain) return;
    unawaited(drainOnce());
  }

  /// Drains every currently-due outbox entry, in FIFO order, stopping early
  /// if a [SyncAuthException] pauses the worker mid-pass. Re-entrancy
  /// guarded (a kicked background drain and an explicit test/lifecycle call
  /// landing at the same time run one pass, not two overlapping ones) —
  /// but that one pass loops internally (fix round 1, Finding 2) as long as
  /// [_kickPending] keeps getting set by an enqueue landing *during* this
  /// call, so nothing queued while this is running has to wait for a
  /// separate external trigger.
  Future<void> drainOnce() async {
    if (_draining || _authPaused) return;
    _draining = true;
    try {
      while (true) {
        final DateTime now = _now();
        final List<SyncOutboxData> entries = await _outboxDao.dueEntries(now);
        for (final SyncOutboxData entry in entries) {
          if (_authPaused) break;
          await _processEntry(entry);
        }
        if (_authPaused || !_kickPending) break;
        _kickPending = false;
      }
    } finally {
      _draining = false;
      _kickPending = false;
    }
  }

  Future<void> _processEntry(SyncOutboxData entry) async {
    try {
      switch (entry.kind) {
        case _kKindPublishSession:
          await _publish(entry);
        case _kKindUpdateSessionMeta:
          await _pushMeta(entry);
        default:
          // Unknown kind (shouldn't happen outside a bad migration/manual
          // DB edit) — drop it rather than retry forever.
          break;
      }
      await _outboxDao.remove(entry.id);
    } on SyncAuthException {
      _authPaused = true;
      // Entry is left exactly as-is (no attempts bump) — it's due again
      // immediately once resumeAfterAuth() + the next drain runs.
    } catch (error) {
      await _scheduleRetry(entry, error);
    }
  }

  Future<void> _scheduleRetry(SyncOutboxData entry, Object error) async {
    final int attempts = entry.attempts + 1;
    final int exponent = attempts > 20 ? 20 : attempts;
    final int baseSeconds = math.min(300, (1 << exponent) * 5);
    // ±20% jitter.
    final double jitter = 1 + (_random.nextDouble() * 0.4 - 0.2);
    final Duration delay = Duration(
      milliseconds: (baseSeconds * 1000 * jitter).round(),
    );
    await _outboxDao.recordFailedAttempt(
      id: entry.id,
      attempts: attempts,
      nextRetryAt: _now().add(delay),
      lastError: error.toString(),
    );
  }

  /// `publish_session`: gzip the track → upload → upsert session → upsert
  /// metrics (carrying the resulting `track_ref`) → upsert gear → replace
  /// session_gear links → mark synced. Fixed order (T9 contract); every
  /// step is idempotent so a retry simply restarts here from the top rather
  /// than resuming from a checkpoint.
  Future<void> _publish(SyncOutboxData entry) async {
    final SessionRow? row = await db.sessionDao.sessionById(entry.refId);
    if (row == null) return; // deleted locally in the meantime.
    if (row.syncStatus == 'synced') return; // already fully synced.

    final String? userId = _currentUserId();
    if (userId == null) {
      throw const SyncAuthException('Non autenticato.');
    }

    final SessionMetrics metrics = SessionMetrics.fromJson(
      (jsonDecode(row.metricsJson) as Map).cast<String, dynamic>(),
    );
    final List<int> gzipBytes = gzip.encode(utf8.encode(row.trackJson));

    final String trackRef = await api.uploadTrack(row.id, userId, gzipBytes);

    final DateTime publishedAt = row.publishedAt ?? row.clientUpdatedAt ?? _now();
    final DateTime clientUpdatedAt = row.clientUpdatedAt ?? publishedAt;

    await api.upsertSession(
      RemoteSession(
        id: row.id,
        userId: userId,
        sport: row.sport.name,
        spotId: row.spotId,
        startedAt: row.startedAt,
        durationS: row.durationS,
        visibility: row.visibility,
        notes: row.notes,
        feeling: row.feeling,
        publishedAt: publishedAt,
        clientUpdatedAt: clientUpdatedAt,
      ),
    );

    final List<Jump> jumps = metrics.jumps;
    double? maxJumpM;
    var totalAirtimeMs = 0;
    for (final Jump jump in jumps) {
      if (maxJumpM == null || jump.heightM > maxJumpM) maxJumpM = jump.heightM;
      totalAirtimeMs += jump.airtimeMs;
    }

    await api.upsertMetrics(
      RemoteMetrics(
        sessionId: row.id,
        metricsVersion: row.metricsVersion,
        distanceM: metrics.speed.distanceM,
        maxSpeedKn: metrics.speed.maxSpeedMs * _kMsToKt,
        avgSpeedKn: metrics.speed.avgMovingSpeedMs * _kMsToKt,
        jumpCount: jumps.length,
        maxJumpM: maxJumpM,
        totalAirtimeS: totalAirtimeMs / 1000,
        foilTimeS: metrics.foil?.foilTimeS.toDouble(),
        metrics: {'v': row.metricsVersion, ...metrics.toJson()},
        trackRef: trackRef,
        trackVersion: row.trackVersion,
      ),
    );

    final List<String> gearIds = await _linkedGearIds(row.id);
    if (gearIds.isNotEmpty) {
      final List<GearRow> gearRows = await (db.select(
        db.gearItems,
      )..where((t) => t.id.isIn(gearIds))).get();
      await api.upsertGear([
        for (final GearRow g in gearRows)
          RemoteGear(
            id: g.id,
            userId: userId,
            kind: g.kind,
            name: g.name,
            sizeLabel: g.sizeLabel,
          ),
      ]);
    }
    await api.replaceSessionGear(row.id, gearIds);

    await (db.update(db.sessions)..where((t) => t.id.equals(row.id))).write(
      const SessionsCompanion(syncStatus: Value('synced')),
    );
  }

  Future<List<String>> _linkedGearIds(String sessionId) async {
    final List<SessionGearData> links = await (db.select(
      db.sessionGear,
    )..where((t) => t.sessionId.equals(sessionId))).get();
    return [for (final SessionGearData l in links) l.gearId];
  }

  /// `update_session_meta`: pushes the row's *current* notes/feeling/
  /// visibility/clientUpdatedAt — always the latest local state at drain
  /// time, so several queued entries for the same session collapse into
  /// resending the same final state (harmless: the RPC's LWW makes a
  /// same-or-older `clientUpdatedAt` resend a no-op).
  Future<void> _pushMeta(SyncOutboxData entry) async {
    final SessionRow? row = await db.sessionDao.sessionById(entry.refId);
    if (row == null) return;
    if (row.publishedAt == null) return; // defensive — shouldn't happen.

    final String? userId = _currentUserId();
    if (userId == null) {
      throw const SyncAuthException('Non autenticato.');
    }

    await api.updateSessionMeta(
      sessionId: row.id,
      notes: row.notes,
      feeling: row.feeling,
      visibility: row.visibility,
      clientUpdatedAt: row.clientUpdatedAt ?? _now(),
    );
  }
}
