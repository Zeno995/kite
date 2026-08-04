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
  /// `publish_session` outbox entry, kicks the worker. Idempotent —
  /// re-calling this on a session that's already queued or already synced
  /// is a no-op (no duplicate outbox entry, no re-upload of an already-
  /// synced session's immutable metrics/track — spec §4.2).
  Future<void> publishSession(String id, String visibility) async {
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

    final SyncOutboxData? pending = await _outboxDao.pendingFor(
      kind: _kKindPublishSession,
      refId: id,
    );
    if (pending == null) {
      await _outboxDao.enqueue(kind: _kKindPublishSession, refId: id, now: now);
    }
    _kick();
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

  void _kick() {
    if (!autoDrain) return;
    unawaited(drainOnce());
  }

  /// Drains every currently-due outbox entry once, in FIFO order, stopping
  /// early if a [SyncAuthException] pauses the worker mid-pass. Re-entrancy
  /// guarded (a kicked background drain and an explicit test/lifecycle call
  /// landing at the same time run one pass, not two overlapping ones).
  Future<void> drainOnce() async {
    if (_draining || _authPaused) return;
    _draining = true;
    try {
      final DateTime now = _now();
      final List<SyncOutboxData> entries = await _outboxDao.dueEntries(now);
      for (final SyncOutboxData entry in entries) {
        if (_authPaused) break;
        await _processEntry(entry);
      }
    } finally {
      _draining = false;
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
