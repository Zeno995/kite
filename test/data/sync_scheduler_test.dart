import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/sync/sync_scheduler.dart';
import 'package:kite/data/sync/sync_service.dart';
import 'package:kite/metrics/metrics_engine.dart';

import '../fixtures/fake_sync_api.dart';
import '../fixtures/pump.dart';
import '../fixtures/synth.dart';

/// Timer manuale: registra durata e callback, il test lo fa scattare.
class _ManualTimer implements Timer {
  _ManualTimer(this.duration, this.callback);
  final Duration duration;
  final void Function() callback;
  bool _active = true;
  void fire() { if (_active) { _active = false; callback(); } }
  @override void cancel() => _active = false;
  @override bool get isActive => _active;
  @override int get tick => 0;
}

void main() {
  test('dopo un fallimento arma un timer sul nextRetryAt e al tick ridrena (N144)', () async {
    final KiteDb db = KiteDb(NativeDatabase.memory());
    addTearDown(db.close);
    final SynthSession s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(summary: s.payload.summary, metrics: analyzed.metrics, cleanedTrack: analyzed.cleanedTrack);

    DateTime clock = DateTime.utc(2026, 1, 1, 10);
    final FakeSyncApi api = FakeSyncApi();
    final SyncService sync = SyncService(db: db, api: api, now: () => clock, currentUserId: () => 'user-1', autoDrain: false);
    final List<_ManualTimer> timers = [];
    final SyncScheduler scheduler = SyncScheduler(
      sync,
      now: () => clock,
      createTimer: (Duration d, void Function() cb) { final t = _ManualTimer(d, cb); timers.add(t); return t; },
    );

    api.failNextCall('uploadTrack', Exception('blip'));
    await sync.publishSession(s.payload.summary.id, 'public');
    await scheduler.kick();

    expect(timers, hasLength(1));
    expect(timers.single.duration.inSeconds, greaterThan(0));

    clock = clock.add(timers.single.duration + const Duration(seconds: 1));
    timers.single.fire();
    await waitUntil(
      () async => (await db.sessionDao.metaById(s.payload.summary.id))!.syncStatus == 'synced',
      reason: 'il tick del timer non ha ridrenato',
    );

    expect(api.uploadTrackCalls, hasLength(2));
    // Coda vuota: nessun nuovo timer armato.
    expect(timers.where((t) => t.isActive), isEmpty);

    scheduler.cancel();
  });

  test('cancel() stacca la callback: un drain successivo non riarma nulla (rilievo 1)', () async {
    final KiteDb db = KiteDb(NativeDatabase.memory());
    addTearDown(db.close);
    final SynthSession s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(summary: s.payload.summary, metrics: analyzed.metrics, cleanedTrack: analyzed.cleanedTrack);

    final DateTime clock = DateTime.utc(2026, 1, 1, 10);
    final FakeSyncApi api = FakeSyncApi();
    final SyncService sync = SyncService(db: db, api: api, now: () => clock, currentUserId: () => 'user-1', autoDrain: false);
    final List<_ManualTimer> timers = [];
    final SyncScheduler scheduler = SyncScheduler(
      sync,
      now: () => clock,
      createTimer: (Duration d, void Function() cb) { final t = _ManualTimer(d, cb); timers.add(t); return t; },
    );

    // App in background: `main.dart` cancella lo scheduler.
    scheduler.cancel();

    // Un drain qualunque arriva comunque (autoDrain di publishSession,
    // `syncResumeProvider` su un `tokenRefreshed`) e fallisce: senza il
    // distacco della callback riarmerebbe un timer a scheduler cancellato.
    api.failNextCall('uploadTrack', Exception('blip'));
    await sync.publishSession(s.payload.summary.id, 'public');
    await sync.drainOnce();
    expect(timers, isEmpty);

    // Ritorno in foreground: `kick()` riattacca e il riarmo torna a
    // funzionare (l'entry non è ancora esigibile — il retry è ~10 s avanti —
    // quindi il drain non fa nulla e resta il solo timer).
    await scheduler.kick();
    expect(timers.where((t) => t.isActive), hasLength(1));
    expect(timers.single.duration.inSeconds, greaterThan(0));
    scheduler.cancel();
  });

  test('un drain esterno durante un drain in corso non riarma a delay zero (rilievo 2)', () async {
    final KiteDb db = KiteDb(NativeDatabase.memory());
    addTearDown(db.close);
    final SynthSession s = buildKiteSession();
    final analyzed = analyzeSession(s.payload);
    await db.sessionDao.insertFullSession(summary: s.payload.summary, metrics: analyzed.metrics, cleanedTrack: analyzed.cleanedTrack);

    final DateTime clock = DateTime.utc(2026, 1, 1, 10);
    final FakeSyncApi api = FakeSyncApi();
    final SyncService sync = SyncService(db: db, api: api, now: () => clock, currentUserId: () => 'user-1', autoDrain: false);
    final List<_ManualTimer> timers = [];
    final SyncScheduler scheduler = SyncScheduler(
      sync,
      now: () => clock,
      createTimer: (Duration d, void Function() cb) { final t = _ManualTimer(d, cb); timers.add(t); return t; },
    );

    await sync.publishSession(s.payload.summary.id, 'public');
    // Kick di foreground / `tokenRefreshed` che cade mentre l'upload della
    // traccia è in volo: `drainOnce` esce subito, la callback scatta lo
    // stesso e l'entry è ancora in outbox e già esigibile.
    api.onUploadTrack = (_) async {
      await scheduler.kick();
      await scheduler.kick();
    };

    await scheduler.kick();

    // Nessun timer a delay zero: quello riarmato lì ripartirebbe subito nello
    // stesso early-return, girando a vuoto per tutta la durata dell'upload.
    expect(timers.where((t) => t.duration == Duration.zero), isEmpty);
    // E il drain vero è andato a termine una volta sola.
    expect(api.uploadTrackCalls, hasLength(1));
    expect((await db.sessionDao.metaById(s.payload.summary.id))!.syncStatus, 'synced');
    expect(timers.where((t) => t.isActive), isEmpty);

    scheduler.cancel();
  });
}
