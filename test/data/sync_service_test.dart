import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/session_dao.dart';
import 'package:kite/data/sync/outbox_dao.dart';
import 'package:kite/data/sync/sync_api.dart';
import 'package:kite/data/sync/sync_service.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/metrics/metrics_engine.dart';
import 'package:kite/metrics/speed_stats.dart';
import 'package:kite/metrics/thresholds.dart';

import '../fixtures/fake_sync_api.dart';
import '../fixtures/synth.dart';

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
        // v3 da E2.7: blocco `wind` e `maneuvers[].kind` che può mancare
        // quando il vento della sessione non è noto (N222).
        expect(fake.metrics[id]!.metrics['v'], SessionMetrics.currentVersion);
        expect(fake.metrics[id]!.metrics['jumps'], isNotNull);
        expect(fake.gear.keys, ['gear-1']);
        expect(fake.sessionGearLinks[id], ['gear-1']);

        expect(fake.callLog, ['uploadTrack:$id', 'publishSession:$id']);
        // Sanificazione (N114): nessun salto oltre il limite server.
        expect(fake.metrics[id]!.maxJumpM, lessThanOrEqualTo(kMaxPlausibleJumpM));

        final SessionRow? syncedRow = await db.sessionDao.sessionById(id);
        expect(syncedRow!.syncStatus, 'synced');

        final OutboxDao outboxDao = OutboxDao(db);
        expect(
          await outboxDao.dueEntries(DateTime.now().add(const Duration(days: 1))),
          isEmpty,
        );
      },
    );

    test('a session with no linked gear publishes an empty gear list', () async {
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

      expect(fake.gear, isEmpty);
      expect(fake.sessionGearLinks[id], isEmpty);
      expect((await db.sessionDao.sessionById(id))!.syncStatus, 'synced');
    });

    test('un salto barometrico implausibile viene scartato prima della pubblicazione (N114)', () async {
      final String id = await seedSession();
      // Inietta un salto da 55 m nel blob locale.
      final SessionRow row = (await db.sessionDao.sessionById(id))!;
      final Map<String, dynamic> m = (jsonDecode(row.metricsJson) as Map).cast<String, dynamic>();
      (m['jumps'] as List).add({'tTakeoffMs': 1, 'airtimeMs': 900, 'heightM': 55.0, 'landingPeakG': 2.0});
      await (db.update(db.sessions)..where((t) => t.id.equals(id)))
          .write(SessionsCompanion(metricsJson: Value(jsonEncode(m))));

      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
      await service.publishSession(id, 'public');
      await service.drainOnce();

      expect(fake.metrics[id]!.jumpCount, 2);
      expect(fake.metrics[id]!.maxJumpM, lessThan(kMaxPlausibleJumpM));
    });

    test('rifiuta una sessione seed di sviluppo: nessun outbox, riga intatta', () async {
      await db.sessionDao.insertFullSession(
        summary: SessionSummary(id: 'dev-seed-wing-pb', sport: Sport.wing, startedAt: DateTime(2026, 8, 1), durationS: 60),
        metrics: const SessionMetrics(
          speed: SpeedStats(maxSpeedMs: 1, avgMovingSpeedMs: 1, distanceM: 1, movingTimeS: 1),
          jumps: [], maneuvers: [], foil: null, issues: [],
        ),
        cleanedTrack: const [],
      );
      final SyncService service = SyncService(db: db, api: FakeSyncApi(), currentUserId: () => 'user-1', autoDrain: false);

      await expectLater(service.publishSession('dev-seed-wing-pb', 'public'), throwsStateError);

      expect((await db.sessionDao.sessionById('dev-seed-wing-pb'))!.syncStatus, 'local');
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    });
  });

  test(
    'retries with backoff after a mid-flight failure; the retry restarts '
    'from the top with no duplication on the remote side',
    () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      fake.failNextCall('publishSession', Exception('network blip'));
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

    test('gearIds replaces local links; on a published session the drain pushes gear + links', () async {
      final String id = await seedSession();
      await db.gearDao.insertGear(id: 'gear-a', kind: 'kite', name: 'A', sizeLabel: '9');
      await db.gearDao.insertGear(id: 'gear-b', kind: 'kite', name: 'B', sizeLabel: '12');
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);

      await service.updateMeta(id, gearIds: ['gear-a']);
      expect((await db.select(db.sessionGear).get()).map((l) => l.gearId), ['gear-a']);
      expect(fake.callLog, isEmpty); // mai pubblicata: solo locale

      await service.publishSession(id, 'followers');
      await service.drainOnce();
      fake.callLog.clear();

      await service.updateMeta(id, gearIds: ['gear-b'], feeling: 4);
      await service.drainOnce();

      expect((await db.select(db.sessionGear).get()).map((l) => l.gearId), ['gear-b']);
      expect(fake.sessionGearLinks[id], ['gear-b']);
      expect(fake.gear.keys, contains('gear-b'));
      expect(fake.updateSessionMetaCalls.last.feeling, 4);
      expect(fake.callLog, ['updateSessionMeta:$id', 'upsertGear:gear-b', 'replaceSessionGear:$id']);
    });

    test('un salvataggio senza gearIds non tocca i link remoti (review round 1, rilievo 1)', () async {
      final String id = await seedSession();
      await seedGear(id);
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);

      await service.publishSession(id, 'public');
      await service.drainOnce();
      fake.callLog.clear();

      // Solo note: l'utente non ha aperto la sezione gear, i link remoti
      // non sono affar suo.
      await service.updateMeta(id, notes: 'raffiche a 25 nodi');
      await service.drainOnce();
      expect(fake.callLog, ['updateSessionMeta:$id']);

      // Idem per l'arricchimento automatico (spot/condizioni): è la stessa
      // coda `update_session_meta`, ma nessuna azione dell'utente c'è dietro
      // — prima del fix ogni suo drain rispediva un replace dei link.
      fake.callLog.clear();
      await service.saveEnrichment(id, spotId: 'spot-1', spotName: 'Lo Stagnone');
      await service.drainOnce();
      expect(fake.callLog, ['updateSessionMeta:$id']);
      expect(fake.sessionGearLinks[id], ['gear-1'], reason: 'i link del publish restano');
    });

    test('gearIds: [] su catalogo sano scollega davvero il gear remoto', () async {
      final String id = await seedSession();
      await seedGear(id);
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);

      await service.publishSession(id, 'public');
      await service.drainOnce();
      fake.callLog.clear();

      await service.updateMeta(id, gearIds: const []);
      await service.drainOnce();

      expect(await db.select(db.sessionGear).get(), isEmpty);
      expect(fake.sessionGearLinks[id], isEmpty);
      expect(fake.callLog, ['updateSessionMeta:$id', 'replaceSessionGear:$id']);
    });

    test('clearFeeling azzera la sensazione; feeling: null la lascia stare (review round 1, rilievo 2)', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);

      await service.updateMeta(id, feeling: 4);
      expect((await db.sessionDao.sessionById(id))!.feeling, 4);

      // Un salvataggio di sole note non deve perdere la sensazione.
      await service.updateMeta(id, notes: 'solo note');
      expect((await db.sessionDao.sessionById(id))!.feeling, 4);

      // Il chip deselezionato: la colonna torna NULL e ci resta.
      await service.updateMeta(id, clearFeeling: true, notes: 'solo note');
      expect((await db.sessionDao.sessionById(id))!.feeling, isNull);
    });

    test('two updateMeta calls before a drain enqueue ONE update_session_meta entry', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
      await service.publishSession(id, 'public');
      await service.drainOnce();

      await service.updateMeta(id, visibility: 'followers');
      await service.updateMeta(id, visibility: 'private');

      final OutboxDao outbox = OutboxDao(db);
      final entries = await outbox.dueEntries(DateTime.now().add(const Duration(days: 1)));
      expect(entries.where((e) => e.kind == 'update_session_meta'), hasLength(1));
      await service.drainOnce();
      expect(fake.updateSessionMetaCalls.single.visibility, 'private');
    });

    test('un salvataggio arrivato durante il push non viene inghiottito dalla deduplica', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
      await service.publishSession(id, 'public');
      await service.drainOnce();

      await service.updateMeta(id, visibility: 'followers');
      // Il secondo cambio arriva mentre l'entry del primo è già in volo:
      // quell'entry ha letto la riga prima di questa scrittura e sta per
      // essere rimossa, quindi la deduplica non può appoggiarsi a lei.
      fake.onUpdateSessionMeta = (_) async {
        fake.onUpdateSessionMeta = null;
        await service.updateMeta(id, visibility: 'private');
      };
      await service.drainOnce();

      expect(
        fake.updateSessionMetaCalls.map((c) => c.visibility),
        ['followers', 'private'],
      );
    });
  });

  group('unpublishSession', () {
    test('flips the row back to local/private, drops pending entries and deletes remotely', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
      await service.publishSession(id, 'public');
      await service.drainOnce();
      await service.updateMeta(id, notes: 'x'); // entry update_session_meta pendente

      await service.unpublishSession(id);

      final SessionRow row = (await db.sessionDao.sessionById(id))!;
      expect(row.syncStatus, 'local');
      expect(row.publishedAt, isNull);
      expect(row.visibility, 'private');
      expect(row.notes, 'x'); // metadati e metriche locali intatti
      final OutboxDao outbox = OutboxDao(db);
      final entries = await outbox.dueEntries(DateTime.now().add(const Duration(days: 1)));
      expect(entries.map((e) => e.kind), ['delete_session_remote']);

      await service.drainOnce();
      expect(fake.deletedSessions, [id]);
      expect(fake.sessions.containsKey(id), isFalse);
      expect(fake.uploadedTracks.containsKey('user-1/$id.json.gz'), isFalse);
      expect(await outbox.dueEntries(DateTime.now().add(const Duration(days: 1))), isEmpty);
    });

    test('a never-published session is a no-op', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
      await service.unpublishSession(id);
      expect(await OutboxDao(db).dueEntries(DateTime.now().add(const Duration(days: 1))), isEmpty);
    });

    test('re-publishing after unpublish cancels the pending delete', () async {
      // Il brief chiedeva "delete prima del publish, ci pensa il FIFO". La
      // review round 1 (rilievo 1) ha mostrato che il FIFO non garantisce
      // niente: basta che la delete fallisca una volta e finisca in backoff
      // perché `dueEntries` la salti e il publish la superi. La proprietà
      // giusta non è l'ordine, è lo stato finale — la sessione resta
      // pubblicata con la nuova visibilità — e si ottiene togliendo dalla
      // coda una delete ormai superata invece di sperare nell'ordine.
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
      await service.publishSession(id, 'public');
      await service.drainOnce();
      fake.callLog.clear();
      await service.unpublishSession(id);
      await service.publishSession(id, 'followers');
      await service.drainOnce();
      expect(fake.deletedSessions, isEmpty);
      expect(fake.sessions[id]!.visibility, 'followers');
      expect(fake.uploadedTracks.containsKey('user-1/$id.json.gz'), isTrue);
      expect(await OutboxDao(db).dueEntries(DateTime.now().add(const Duration(days: 1))), isEmpty);
    });

    test('una delete in backoff non porta via la copia ripubblicata', () async {
      // Review round 1, rilievo 1, la sequenza reale: unpublish → la delete
      // prende un errore transitorio → l'utente ripubblica → alla scadenza
      // del backoff la delete cancellava riga e traccia appena pubblicate,
      // lasciando a schermo una sessione "Pubblicata" che nella community
      // non c'era più.
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      DateTime clock = DateTime.utc(2026, 9, 7, 12);
      final SyncService service = SyncService(
        db: db,
        api: fake,
        currentUserId: () => 'user-1',
        autoDrain: false,
        now: () => clock,
      );
      await service.publishSession(id, 'public');
      await service.drainOnce();

      await service.unpublishSession(id);
      fake.failNextCall('deleteSession', const SocketException('offline'));
      await service.drainOnce();
      expect(fake.deletedSessions, isEmpty, reason: 'la delete deve essere andata in backoff');
      expect(fake.sessions.containsKey(id), isTrue);

      await service.publishSession(id, 'followers');
      await service.drainOnce();
      expect(fake.sessions[id]!.visibility, 'followers');

      clock = clock.add(const Duration(days: 1)); // backoff scaduto
      await service.drainOnce();

      expect(fake.deletedSessions, isEmpty);
      expect(fake.sessions.containsKey(id), isTrue);
      expect(fake.uploadedTracks.containsKey('user-1/$id.json.gz'), isTrue);
      expect((await db.sessionDao.sessionById(id))!.syncStatus, 'synced');
    });

    test('un unpublish arrivato mentre il publish è in volo vince sul publish', () async {
      // Review finale, finding 1: `_publish` scriveva `synced` senza
      // rileggere la riga. L'unpublish partito durante l'upload aveva già
      // riportato la riga a `local`/`private` e accodato la delete remota;
      // la scrittura incondizionata la ricopriva con `synced`, e
      // `_deleteRemote` — che si rifiuta di cancellare una sessione "di
      // nuovo pubblicata" — annullava la cancellazione. Risultato: sessione
      // ancora in feed e classifica dopo che l'utente l'aveva rimossa.
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(
        db: db,
        api: fake,
        currentUserId: () => 'user-1',
        autoDrain: false,
      );
      await service.publishSession(id, 'public');

      // L'utente tocca «Rimuovi dalla community» mentre l'upload della
      // traccia è ancora in volo.
      fake.onUploadTrack = (_) async {
        fake.onUploadTrack = null;
        await service.unpublishSession(id);
      };
      await service.drainOnce();

      final SessionRow? row = await db.sessionDao.sessionById(id);
      expect(row!.syncStatus, 'local');
      expect(row.publishedAt, isNull);
      expect(row.visibility, 'private');
      // E la copia remota se n'è andata davvero.
      expect(fake.deletedSessions, [id]);
      expect(fake.sessions.containsKey(id), isFalse);
      expect(await OutboxDao(db).allEntries(), isEmpty);
    });

    test('una delete_session_remote su una sessione tornata pubblicata viene scartata al drain', () async {
      // La seconda rete di `_deleteRemote`: un'entry che è in coda comunque
      // — accodata da una versione precedente dell'app, quindi senza
      // `userId` — non deve cancellare una sessione di nuovo pubblicata.
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
      await service.publishSession(id, 'public');
      await service.drainOnce();

      final OutboxDao outbox = OutboxDao(db);
      await outbox.enqueue(kind: 'delete_session_remote', refId: id, now: DateTime.now());
      await service.drainOnce();

      expect(fake.deletedSessions, isEmpty);
      expect(fake.sessions.containsKey(id), isTrue);
      expect(await outbox.dueEntries(DateTime.now().add(const Duration(days: 1))), isEmpty);
    });

    test('una delete che non passa resta parcheggiata in coda invece di sparire', () async {
      // Review round 1, rilievo 2: nel ramo generico di `_deadLetter`
      // l'entry veniva rimossa e nessuna riga marcata (`failed` è solo per
      // `publish_session`), quindi l'intento di rimozione spariva: copia
      // remota pubblicata, riga locale privata, e nemmeno un modo di
      // riprovare (`unpublishSession` esce subito su una riga già `local`).
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      DateTime clock = DateTime.utc(2026, 9, 7, 12);
      final SyncService service = SyncService(
        db: db,
        api: fake,
        currentUserId: () => 'user-1',
        autoDrain: false,
        now: () => clock,
      );
      await service.publishSession(id, 'public');
      await service.drainOnce();
      await service.unpublishSession(id);

      fake.failNextCall('deleteSession', const SyncPermanentException('42501', 'RLS'));
      await service.drainOnce();

      final OutboxDao outbox = OutboxDao(db);
      final List<SyncOutboxData> parked = await outbox.dueEntries(clock.add(const Duration(days: 2)));
      expect(parked.map((e) => e.kind), ['delete_session_remote']);
      expect(parked.single.attempts, 0, reason: 'il parcheggio non consuma tentativi');
      expect(await outbox.dueEntries(clock.add(const Duration(hours: 1))), isEmpty,
          reason: 'parcheggiata a 24h, non riesigibile subito');

      clock = clock.add(kRemoteDeleteParkDelay);
      await service.drainOnce();
      expect(fake.deletedSessions, [id]);
      expect(await outbox.dueEntries(clock), isEmpty);
    });

    test('la delete parte solo con l\'account che ha pubblicato', () async {
      // Review round 1, rilievo 3: l'entry non portava `userId`, così con un
      // altro account loggato al drain la DELETE era un no-op di RLS e la
      // `storage.remove` puntava a un path non suo — entry consumata come
      // riuscita, sessione del proprietario pubblicata per sempre.
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      DateTime clock = DateTime.utc(2026, 9, 7, 12);
      String user = 'user-1';
      final SyncService service = SyncService(
        db: db,
        api: fake,
        currentUserId: () => user,
        autoDrain: false,
        now: () => clock,
      );
      await service.publishSession(id, 'public');
      await service.drainOnce();
      await service.unpublishSession(id);

      user = 'user-2'; // logout/login sullo stesso telefono
      await service.drainOnce();

      expect(fake.deletedSessions, isEmpty);
      expect(fake.sessions.containsKey(id), isTrue);
      expect(fake.uploadedTracks.containsKey('user-1/$id.json.gz'), isTrue);
      final List<SyncOutboxData> parked =
          await OutboxDao(db).dueEntries(clock.add(const Duration(days: 1)));
      expect(parked.single.kind, 'delete_session_remote');
      expect(parked.single.userId, 'user-1', reason: 'il proprietario è catturato all\'accodamento');

      user = 'user-1'; // il proprietario torna
      await service.drainOnce();
      expect(fake.deletedSessions, [id]);
      expect(fake.sessions.containsKey(id), isFalse);
      expect(fake.uploadedTracks.containsKey('user-1/$id.json.gz'), isFalse);
    });
  });

  group('401 pauses the worker', () {
    test(
      'a SyncAuthException pauses drainOnce entirely until resumeAfterAuth',
      () async {
        final String id = await seedSession();
        final FakeSyncApi fake = FakeSyncApi();
        fake.failNextCall('uploadTrack', const SyncAuthException(SyncErrorCode.unauthorized, 'expired'));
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

    test('un drain da sloggati mette in pausa invece di riprovare all\'infinito', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      String? current = 'user-1';
      final SyncService service = SyncService(
        db: db,
        api: fake,
        currentUserId: () => current,
        autoDrain: false,
      );

      await service.publishSession(id, 'public');
      current = null; // logout prima che la coda parta
      await service.drainOnce();

      expect(service.authPaused, isTrue);
      expect(fake.uploadTrackCalls, isEmpty);
    });

    test('publishSession da sloggati è un errore di programmazione: niente coda', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      final SyncService service = SyncService(
        db: db,
        api: fake,
        currentUserId: () => null, // signed out
        autoDrain: false,
      );

      // La UI passa sempre dal gate `ensureSignedIn` (session_detail_screen):
      // arrivare qui senza utente significa che il gate manca, e accodare
      // un'entry senza proprietario (N142) sarebbe peggio che fallire.
      await expectLater(service.publishSession(id, 'public'), throwsStateError);

      expect((await db.sessionDao.metaById(id))!.syncStatus, 'local');
      expect(
        await OutboxDao(db).dueEntries(DateTime.now().add(const Duration(days: 1))),
        isEmpty,
      );
    });
  });

  // Il fake sostituisce il server in ogni test di SyncService: se mente sul
  // contratto, tutti quei test valgono zero (N14). Qui si verifica la
  // proprietà aggiunta dalla migration 20260905140000: un id gear già di un
  // altro utente è un errore permanente e visibile, non un link perso in
  // silenzio (gli id gear sono client-generated e non namespaced —
  // `dev-seed-gear-wing-60` è identico su ogni installazione).
  group('FakeSyncApi rispecchia publish_session (N14)', () {
    RemoteSession sessionOf(String id, String userId) => RemoteSession(
      id: id,
      userId: userId,
      sport: 'kite',
      spotId: null,
      startedAt: DateTime.utc(2026, 8),
      durationS: 600,
      visibility: 'public',
      notes: null,
      feeling: null,
      conditions: null,
      publishedAt: DateTime.utc(2026, 8),
      clientUpdatedAt: DateTime.utc(2026, 8),
    );
    RemoteMetrics metricsOf(String id) => RemoteMetrics(
      sessionId: id,
      metricsVersion: 1,
      distanceM: 0,
      maxSpeedKn: 0,
      avgSpeedKn: 0,
      jumpCount: 0,
      maxJumpM: null,
      totalAirtimeS: 0,
      foilTimeS: null,
      metrics: const {'v': 1},
      trackRef: 'u/$id.json.gz',
      trackVersion: 1,
    );

    test('un id gear di un altro utente è permanente, non un link perso', () async {
      final FakeSyncApi fake = FakeSyncApi();
      await fake.publishSession(
        session: sessionOf('sess-user-1', 'user-1'),
        metrics: metricsOf('sess-user-1'),
        gear: const [
          RemoteGear(id: 'dev-seed-gear-wing-60', userId: 'user-1', kind: 'wing', name: 'Slick', sizeLabel: '6.0'),
        ],
        gearIds: const ['dev-seed-gear-wing-60'],
      );

      await expectLater(
        fake.publishSession(
          session: sessionOf('sess-user-2', 'user-2'),
          metrics: metricsOf('sess-user-2'),
          gear: const [
            RemoteGear(id: 'dev-seed-gear-wing-60', userId: 'user-2', kind: 'wing', name: 'Slick', sizeLabel: '6.0'),
          ],
          gearIds: const ['dev-seed-gear-wing-60'],
        ),
        throwsA(
          isA<SyncPermanentException>().having((SyncPermanentException e) => e.code, 'code', 'P0001'),
        ),
      );

      expect(fake.gear['dev-seed-gear-wing-60']!.userId, 'user-1');
      expect(fake.sessions.containsKey('sess-user-2'), isFalse);
      expect(fake.sessionGearLinks.containsKey('sess-user-2'), isFalse);
    });
  });
  group('dead-letter (A44)', () {
    test('un errore permanente porta subito la riga a failed con syncError leggibile', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      fake.failNextCall('publishSession', const SyncPermanentException('23514', 'violates check max_jump_m'));
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);

      await service.publishSession(id, 'public');
      await service.drainOnce();

      final SessionMeta meta = (await db.sessionDao.metaById(id))!;
      expect(meta.syncStatus, 'failed');
      expect(meta.syncError, contains('23514'));
      expect(await OutboxDao(db).dueEntries(DateTime.now().add(const Duration(days: 365))), isEmpty);
    });

    test('dopo kMaxSyncAttempts fallimenti transitori la riga va in failed', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      DateTime clock = DateTime.utc(2026, 1, 1);
      final SyncService service = SyncService(
        db: db, api: fake, now: () => clock, currentUserId: () => 'user-1', autoDrain: false, random: math.Random(1),
      );
      await service.publishSession(id, 'public');
      for (int i = 0; i < kMaxSyncAttempts; i++) {
        fake.failNextCall('uploadTrack', Exception('blip $i'));
        await service.drainOnce();
        clock = clock.add(const Duration(hours: 1));
      }
      expect((await db.sessionDao.metaById(id))!.syncStatus, 'failed');
      expect(fake.uploadTrackCalls, hasLength(kMaxSyncAttempts));
    });

    test('retryFailed rimette in coda e discardFailed riporta a local', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      fake.failNextCall('publishSession', const SyncPermanentException('42501', 'rls'));
      final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
      await service.publishSession(id, 'public');
      await service.drainOnce();
      expect((await db.sessionDao.metaById(id))!.syncStatus, 'failed');

      await service.retryFailed(id);
      expect((await db.sessionDao.metaById(id))!.syncStatus, 'queued');
      await service.drainOnce();
      expect((await db.sessionDao.metaById(id))!.syncStatus, 'synced');

      final String id2 = await seedWingSession();
      fake.failNextCall('publishSession', const SyncPermanentException('42501', 'rls'));
      await service.publishSession(id2, 'public');
      await service.drainOnce();
      await service.discardFailed(id2);
      final SessionMeta m2 = (await db.sessionDao.metaById(id2))!;
      expect(m2.syncStatus, 'local');
      expect(m2.syncError, isNull);
    });
  });

  test('owner catturato all\'enqueue: un altro utente al drain non carica nulla (N142)', () async {
    final String id = await seedSession();
    final FakeSyncApi fake = FakeSyncApi();
    String current = 'user-A';
    final SyncService service = SyncService(db: db, api: fake, currentUserId: () => current, autoDrain: false);
    await service.publishSession(id, 'public');
    expect((await db.sessionDao.metaById(id))!.publishedByUserId, 'user-A');

    current = 'user-B';
    await service.drainOnce();
    expect(fake.uploadTrackCalls, isEmpty);
    expect(service.authPaused, isFalse);
    final SyncOutboxData entry = (await OutboxDao(db).dueEntries(DateTime.now().add(const Duration(days: 1)))).single;
    expect(entry.lastError, contains('user-A'));
    expect((await db.sessionDao.metaById(id))!.syncStatus, 'queued');

    current = 'user-A';
    await service.drainOnce();
    expect(fake.uploadTrackCalls, [id]);
    expect(fake.sessions[id]!.userId, 'user-A');
  });

  test('il payload gzip caricato è la traccia pulita, decodificabile (N13)', () async {
    final String id = await seedSession();
    final FakeSyncApi fake = FakeSyncApi();
    final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
    await service.publishSession(id, 'public');
    await service.drainOnce();

    final List<int> bytes = fake.uploadedTracks['user-1/$id.json.gz']!;
    final List<dynamic> json = jsonDecode(utf8.decode(gzip.decode(bytes))) as List<dynamic>;
    final analyzed = analyzeSession(buildKiteSession().payload);
    expect(json.length, analyzed.cleanedTrack.length);
    expect((json.first as Map)['tMs'], analyzed.cleanedTrack.first.tMs);
    expect(fake.metrics[id]!.trackVersion, 1);
  });

  test('retry con riga locale cambiata: il remoto conserva il primo valore (N14)', () async {
    final String id = await seedSession();
    final FakeSyncApi fake = FakeSyncApi();
    final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
    await service.publishSession(id, 'public');
    await service.drainOnce();
    // Seconda pubblicazione "forzata" con altra visibilità: la fake ignora.
    await service.discardFailed(id); // riporta a local per il test
    await service.publishSession(id, 'private');
    await service.drainOnce();
    expect(fake.sessions[id]!.visibility, 'public');
  });

  test('conditions_json corrotto: pubblica senza condizioni invece di fallire', () async {
    final String id = await seedSession();
    await (db.update(db.sessions)..where((t) => t.id.equals(id)))
        .write(const SessionsCompanion(conditionsJson: Value('{non-json')));
    final FakeSyncApi fake = FakeSyncApi();
    final SyncService service = SyncService(
      db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false,
    );

    await service.publishSession(id, 'public');
    await service.drainOnce();

    expect(fake.sessions[id], isNotNull);
    expect(fake.sessions[id]!.conditions, isNull);
    expect((await db.sessionDao.metaById(id))!.syncStatus, 'synced');
  });

  test('saveEnrichment: spot e condizioni arrivano al remoto anche dopo la pubblicazione', () async {
    final String id = await seedSession();
    final FakeSyncApi fake = FakeSyncApi();
    DateTime clock = DateTime.utc(2026, 1, 1, 10);
    final SyncService service = SyncService(
      db: db, api: fake, now: () => clock, currentUserId: () => 'user-1', autoDrain: false,
    );
    await service.publishSession(id, 'public');
    await service.drainOnce();
    expect(fake.sessions[id]!.spotId, isNull);

    clock = clock.add(const Duration(minutes: 1));
    await service.saveEnrichment(
      id,
      spotId: '550e8400-e29b-41d4-a716-446655440000',
      conditionsJson: '{"v":1,"windKn":18,"gustKn":24,"dirDeg":200,'
          '"tempC":29,"observedAt":"2026-01-01T09:00:00.000Z","source":"open-meteo"}',
    );
    await service.drainOnce();

    final UpdateMetaCall call = fake.updateSessionMetaCalls.single;
    expect(call.spotId, '550e8400-e29b-41d4-a716-446655440000');
    expect(call.conditions!['windKn'], 18);
    // `.toUtc()`: drift restituisce le colonne datetime con il flag "local"
    // pur essendo l'istante giusto — stessa normalizzazione di RemoteSession.
    expect(call.clientUpdatedAt.toUtc(), clock);
    expect(fake.sessions[id]!.spotId, '550e8400-e29b-41d4-a716-446655440000');
    expect(fake.sessions[id]!.conditions!['gustKn'], 24);
  });

  test('nextDueAt: null a coda vuota, now per entry fresche, il min dei nextRetryAt altrimenti', () async {
    final String id = await seedSession();
    final FakeSyncApi fake = FakeSyncApi();
    DateTime clock = DateTime.utc(2026, 1, 1, 10);
    final SyncService service = SyncService(
      db: db, api: fake, now: () => clock, currentUserId: () => 'user-1', autoDrain: false, random: math.Random(3),
    );
    expect(await service.nextDueAt(), isNull);
    await service.publishSession(id, 'public');
    expect(await service.nextDueAt(), clock);
    fake.failNextCall('uploadTrack', Exception('blip'));
    await service.drainOnce();
    final DateTime? next = await service.nextDueAt();
    expect(next, isNotNull);
    expect(next!.isAfter(clock), isTrue);
  });

  test('il gzip non gira mai sull\'isolate UI e la traccia arriva integra (A93)', () async {
    final String id = await seedSession();
    // ~1,2 MB di JSON, l'ordine di grandezza di una sessione da 3 h.
    final String trackJson = jsonEncode([
      for (int i = 0; i < 20000; i++)
        {'tMs': i * 1000, 'lat': 43.0 + i / 1e6, 'lon': 10.0, 'speedMs': 9.5},
    ]);
    await (db.update(db.sessions)..where((t) => t.id.equals(id)))
        .write(SessionsCompanion(trackJson: Value(trackJson)));

    final FakeSyncApi fake = FakeSyncApi();
    final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
    final int gzipsBefore = gzipOnThisIsolate;
    await service.publishSession(id, 'public');
    await service.drainOnce();

    final List<int> bytes = fake.uploadedTracks['user-1/$id.json.gz']!;
    expect(utf8.decode(gzip.decode(bytes)), trackJson);
    expect((await db.sessionDao.metaById(id))!.syncStatus, 'synced');
    // La compressione è avvenuta (il payload c'è) ma il contatore di *questo*
    // isolate non si è mosso: è girata nella copia di libreria dell'isolate
    // effimero di `Isolate.run`. Se il gzip tornasse in linea, questo
    // fallirebbe (fix round 1, rilievo 4).
    expect(gzipOnThisIsolate, gzipsBefore);
  });

  test('anche una traccia corta (percorso di default) comprime fuori dall\'isolate UI (A93)', () async {
    final String id = await seedSession();
    final FakeSyncApi fake = FakeSyncApi();
    final SyncService service = SyncService(db: db, api: fake, currentUserId: () => 'user-1', autoDrain: false);
    final int gzipsBefore = gzipOnThisIsolate;
    await service.publishSession(id, 'public');
    await service.drainOnce();

    expect(fake.uploadedTracks['user-1/$id.json.gz'], isNotNull);
    expect(gzipOnThisIsolate, gzipsBefore);
  });

  test('update_session_meta accodato da un altro account non parte e resta in coda (N142)', () async {
    final String id = await seedSession();
    final FakeSyncApi fake = FakeSyncApi();
    String current = 'user-A';
    final SyncService service = SyncService(db: db, api: fake, currentUserId: () => current, autoDrain: false);
    await service.publishSession(id, 'public');
    await service.drainOnce();
    expect((await db.sessionDao.metaById(id))!.syncStatus, 'synced');

    await service.updateMeta(id, notes: 'raffiche a 25 nodi', feeling: 4);
    current = 'user-B';
    await service.drainOnce();

    // Niente RPC con l'utente sbagliato, e soprattutto niente entry sparita
    // in silenzio: resta in coda, parcheggiata, senza tentativi consumati.
    expect(fake.updateSessionMetaCalls, isEmpty);
    final SyncOutboxData parked =
        (await OutboxDao(db).dueEntries(DateTime.now().add(const Duration(days: 1)))).single;
    expect(parked.kind, 'update_session_meta');
    expect(parked.attempts, 0);
    expect(parked.lastError, contains('user-A'));

    current = 'user-A';
    await service.drainOnce();
    expect(fake.updateSessionMetaCalls.single.notes, 'raffiche a 25 nodi');
    expect(await OutboxDao(db).dueEntries(DateTime.now().add(const Duration(days: 1))), isEmpty);
  });

  group('update_session_meta: esito del LWW (E8.1/N148)', () {
    /// Riscrive la riga "remota" come se l'avesse toccata un altro
    /// dispositivo: stesso id e stessa sessione, metadati diversi e
    /// `client_updated_at` a [at]. È l'unico stato che fa rispondere `0`
    /// alla RPC (e alla LWW della fake, che la riproduce).
    void remoteEditedAt(
      FakeSyncApi fake,
      String id,
      DateTime at, {
      required String notes,
      String visibility = 'followers',
      int? feeling = 5,
    }) {
      final RemoteSession before = fake.sessions[id]!;
      fake.sessions[id] = RemoteSession(
        id: before.id,
        userId: before.userId,
        sport: before.sport,
        spotId: before.spotId,
        startedAt: before.startedAt,
        durationS: before.durationS,
        visibility: visibility,
        notes: notes,
        feeling: feeling,
        conditions: before.conditions,
        publishedAt: before.publishedAt,
        clientUpdatedAt: at,
      );
    }

    test('rifiuto con timestamp remoto nel passato: vince l\'altro dispositivo e la copia locale si allinea', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      DateTime clock = DateTime.utc(2026, 3, 1, 8);
      final SyncService service = SyncService(
        db: db,
        api: fake,
        now: () => clock,
        currentUserId: () => 'user-1',
        autoDrain: false,
      );

      await service.publishSession(id, 'public');
      await service.drainOnce();

      // Un altro telefono modifica la stessa sessione alle 9.
      final DateTime remoteAt = clock.add(const Duration(hours: 1));
      remoteEditedAt(fake, id, remoteAt, notes: 'scritta dall\'altro telefono');

      // La nostra modifica è delle 8:30 ed è rimasta in coda (offline) fino
      // alle 11: è genuinamente più vecchia di quella remota.
      clock = clock.add(const Duration(minutes: 30));
      await service.updateMeta(id, notes: 'la mia, piu\' vecchia', visibility: 'private');
      clock = clock.add(const Duration(hours: 2, minutes: 30));
      await service.drainOnce();

      // Il server non viene toccato: la LWW la vince chi ha scritto per
      // ultimo, non chi ritenta per ultimo.
      expect(fake.sessions[id]!.notes, 'scritta dall\'altro telefono');
      expect(fake.sessions[id]!.visibility, 'followers');
      expect(fake.updateSessionMetaCalls, hasLength(1));

      // E la riga locale non resta divergente in silenzio: si allinea a
      // quella remota, timestamp compreso.
      final SessionRow? row = await db.sessionDao.sessionById(id);
      expect(row!.notes, 'scritta dall\'altro telefono');
      expect(row.visibility, 'followers');
      expect(row.feeling, 5);
      expect(row.clientUpdatedAt!.toUtc(), remoteAt);

      // Nessun retry infinito e nessun ribump: l'entry ha finito il suo giro.
      expect(await db.select(db.syncOutbox).get(), isEmpty);
      expect(fake.fetchSessionMetaCalls, [id]);
    });

    test('rifiuto con timestamp remoto nel futuro dell\'orologio locale: l\'edit altrui non viene sovrascritto', () async {
      // Review E8.1 round 2, rilievo 2. Prima qui c'era un confronto
      // passato/futuro fatto con l'orologio LOCALE: un timestamp remoto che
      // cadeva nel futuro veniva letto come "artefatto del clamp, quindi
      // roba nostra" e sovrascritto con un ribump. Ma nel futuro locale ci
      // finisce anche l'edit genuino di un altro dispositivo — basta che il
      // suo orologio sia avanti (il server lo clampa a now()+5min, non a
      // now()) o che il nostro sia indietro. Adesso non esiste più nessun
      // ramo che sovrascrive: il rifiuto ha una causa sola.
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      DateTime clock = DateTime.utc(2026, 3, 1, 8);
      final SyncService service = SyncService(
        db: db,
        api: fake,
        now: () => clock,
        currentUserId: () => 'user-1',
        autoDrain: false,
      );

      await service.publishSession(id, 'public');
      await service.drainOnce();

      clock = clock.add(const Duration(minutes: 10));
      await service.updateMeta(id, notes: 'mia', visibility: 'followers');

      // L'altro telefono ha il clock avanti: il server ha clampato la sua
      // scrittura a now()+5min, che per noi è ancora nel futuro.
      final DateTime peerAt = clock.add(const Duration(minutes: 5));
      remoteEditedAt(fake, id, peerAt, notes: 'scritta dall\'altro telefono');

      await service.drainOnce();

      // Il contenuto remoto resta quello del peer.
      expect(fake.sessions[id]!.notes, 'scritta dall\'altro telefono');
      expect(fake.updateSessionMetaCalls, hasLength(1));

      // E la copia locale si allinea invece di ritentare: nessun ribump,
      // nessuna entry che riprova finché non vince.
      final SessionRow? row = await db.sessionDao.sessionById(id);
      expect(row!.notes, 'scritta dall\'altro telefono');
      expect(row.clientUpdatedAt!.toUtc(), peerAt);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    });

    test('orologio locale che torna indietro: la marca resta monotona e la scrittura passa', () async {
      // L'altra metà dell'invariante (review E8.1 round 2, rilievo 2): la
      // marca di revisione non è l'orologio nudo ma `max(now, precedente +
      // 1s)`, quindi un clock che torna indietro non produce mai un
      // timestamp che il server rifiuterebbe — e nessun rifiuto va quindi
      // interpretato come "colpa del nostro orologio".
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      DateTime clock = DateTime.utc(2026, 3, 1, 8);
      final SyncService service = SyncService(
        db: db,
        api: fake,
        now: () => clock,
        currentUserId: () => 'user-1',
        autoDrain: false,
      );

      await service.publishSession(id, 'public');
      await service.drainOnce();
      expect(fake.sessions[id]!.clientUpdatedAt.toUtc(), DateTime.utc(2026, 3, 1, 8));

      // NTP corregge una deriva: l'orologio torna indietro di un'ora.
      clock = clock.subtract(const Duration(hours: 1));
      await service.updateMeta(id, notes: 'scritta con il clock indietro');

      final DateTime expected = DateTime.utc(2026, 3, 1, 8, 0, 1);
      expect((await db.sessionDao.sessionById(id))!.clientUpdatedAt!.toUtc(), expected);

      await service.drainOnce();

      expect(fake.updateSessionMetaCalls.single.clientUpdatedAt.toUtc(), expected);
      expect(fake.sessions[id]!.notes, 'scritta con il clock indietro');
      // Nessun rifiuto: niente lettura di controllo, niente coda residua.
      expect(fake.fetchSessionMetaCalls, isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    });

    test('riga remota sparita: la copia locale torna non pubblicata invece di restare divergente', () async {
      // Review E8.1 round 2, rilievo 3: prima l'entry usciva dalla coda con
      // il solo log e la riga restava `synced`/`publishedAt` per una
      // sessione che sul server non c'è più — divergenza permanente e
      // invisibile (`insertPulledSession` è insert-or-ignore, nessun pull
      // l'avrebbe riallineata).
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      DateTime clock = DateTime.utc(2026, 3, 1, 8);
      final SyncService service = SyncService(
        db: db,
        api: fake,
        now: () => clock,
        currentUserId: () => 'user-1',
        autoDrain: false,
      );

      await service.publishSession(id, 'public');
      await service.drainOnce();

      clock = clock.add(const Duration(hours: 1));
      await service.updateMeta(id, notes: 'nota mia');

      // La sessione è stata cancellata da un altro dispositivo: la `update`
      // della RPC non trova la riga e risponde 0 (la fake risponde con la
      // propria LWW solo per le righe che ha, quindi qui il valore va
      // forzato, come farebbe il server).
      fake.sessions.remove(id);
      fake.updateMetaResult = 0;
      clock = clock.add(const Duration(minutes: 10));
      await service.drainOnce();

      expect(fake.fetchSessionMetaCalls, [id]);
      expect(await db.select(db.syncOutbox).get(), isEmpty);

      final SessionRow? row = await db.sessionDao.sessionById(id);
      // Lo stato dice la verità: non è più pubblicata.
      expect(row!.syncStatus, 'local');
      expect(row.publishedAt, isNull);
      expect(row.visibility, 'private');
      expect(row.syncError, isNull);
      // E niente è andato perso: note, feeling e traccia restano.
      expect(row.notes, 'nota mia');
      expect(row.trackJson, isNotEmpty);
    });

    test('publish ancora in coda: il meta non scambia "mai pubblicata" per "cancellata altrove"', () async {
      // Review finale, finding 0. `_pushMeta` leggeva `fetchSessionMeta ==
      // null` come "un altro dispositivo l'ha cancellata" e chiamava
      // `_demoteToLocal`, che riporta la riga a privata/locale **e** svuota
      // l'outbox di quella sessione — `publish_session` compresa. Ma la riga
      // remota può non esistere semplicemente perché la pubblicazione non è
      // ancora passata: la sua entry è in backoff e `dueEntries` la salta,
      // quindi il meta accodato da `saveEnrichment` la scavalca.
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      DateTime clock = DateTime.utc(2026, 3, 1, 8);
      final SyncService service = SyncService(
        db: db,
        api: fake,
        now: () => clock,
        currentUserId: () => 'user-1',
        autoDrain: false,
      );

      // L'utente tocca PUBBLICA in spiaggia; il primo drain non arriva in
      // fondo (rete assente) e l'entry va in backoff.
      await service.publishSession(id, 'public');
      fake.failNextCall('uploadTrack', const SocketException('offline'));
      await service.drainOnce();
      expect(fake.sessions, isEmpty);

      // `SessionEnricher` finisce e accoda un `update_session_meta`.
      await service.saveEnrichment(id, spotId: 'spot-1', spotName: 'Talamone');

      // Il drain successivo vede solo il meta: la RPC non trova la riga
      // remota (non esiste ancora) e risponde 0, come farebbe il server.
      fake.updateMetaResult = 0;
      await service.drainOnce();

      final SessionRow? row = await db.sessionDao.sessionById(id);
      expect(row!.syncStatus, 'queued', reason: 'la pubblicazione richiesta resta in corso');
      expect(row.publishedAt, isNotNull);
      expect(row.visibility, 'public');
      expect(
        [for (final SyncOutboxData e in await OutboxDao(db).allEntries()) e.kind],
        contains('publish_session'),
      );

      // E quando il backoff scade la pubblicazione passa davvero, con lo
      // spot risolto dall'arricchimento.
      fake.updateMetaResult = null;
      clock = clock.add(const Duration(hours: 1));
      await service.drainOnce();
      expect(fake.sessions[id]!.spotId, 'spot-1');
      expect((await db.sessionDao.sessionById(id))!.syncStatus, 'synced');
    });

    test('modifica locale arrivata durante il push: l\'allineamento non la sovrascrive', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      DateTime clock = DateTime.utc(2026, 3, 1, 8);
      final SyncService service = SyncService(
        db: db,
        api: fake,
        now: () => clock,
        currentUserId: () => 'user-1',
        autoDrain: false,
      );

      await service.publishSession(id, 'public');
      await service.drainOnce();

      final DateTime remoteAt = clock.add(const Duration(hours: 1));
      remoteEditedAt(fake, id, remoteAt, notes: 'dall\'altro telefono');

      clock = clock.add(const Duration(minutes: 30));
      await service.updateMeta(id, notes: 'la mia, piu\' vecchia');

      // Mentre il push è in volo l'utente salva di nuovo: quella modifica è
      // la più recente di tutte e non deve essere cancellata
      // dall'allineamento alla copia remota.
      clock = clock.add(const Duration(hours: 2));
      bool typedAgain = false;
      fake.onUpdateSessionMeta = (String _) async {
        if (typedAgain) return;
        typedAgain = true;
        await service.updateMeta(id, notes: 'appena scritta');
      };

      await service.drainOnce();

      expect((await db.sessionDao.sessionById(id))!.notes, 'appena scritta');
      expect(fake.sessions[id]!.notes, 'appena scritta');
    });

    test('esito positivo: entry rimossa, nessun ribump del timestamp', () async {
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi(); // LWW della fake: accetta
      DateTime clock = DateTime.utc(2026, 3, 1, 8);
      final SyncService service = SyncService(
        db: db,
        api: fake,
        now: () => clock,
        currentUserId: () => 'user-1',
        autoDrain: false,
      );

      await service.publishSession(id, 'public');
      await service.drainOnce();

      clock = clock.add(const Duration(hours: 1));
      final DateTime editedAt = clock;
      await service.updateMeta(id, notes: 'accettata', visibility: 'private');
      clock = clock.add(const Duration(minutes: 5));
      await service.drainOnce();

      expect((await db.sessionDao.sessionById(id))!.clientUpdatedAt!.toUtc(), editedAt);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
      // Nessuna lettura di controllo quando il server accetta.
      expect(fake.fetchSessionMetaCalls, isEmpty);
    });

    test('un update_session_meta che non passa resta parcheggiato con il suo errore, la sessione non diventa failed', () async {
      // Review E8.1 round 2, rilievo 4: nel ramo generico di `_deadLetter`
      // l'entry veniva rimossa e — a differenza di `publish_session` — non
      // marcava nulla sulla riga, quindi il `last_error` spariva con lei e
      // la modifica restava diversa da quella sul server senza che nessuno
      // potesse più dirlo. Marcare la riga `failed` non è l'alternativa: la
      // sessione È pubblicata, e Session Detail offrirebbe RIPORTA A LOCALE
      // su una bugia.
      final String id = await seedSession();
      final FakeSyncApi fake = FakeSyncApi();
      DateTime clock = DateTime.utc(2026, 3, 1, 8);
      final SyncService service = SyncService(
        db: db,
        api: fake,
        now: () => clock,
        currentUserId: () => 'user-1',
        autoDrain: false,
      );

      await service.publishSession(id, 'public');
      await service.drainOnce();

      clock = clock.add(const Duration(hours: 1));
      await service.updateMeta(id, notes: 'da salvare');
      fake.failNextCall(
        'updateSessionMeta',
        const SyncPermanentException('42501', 'RLS'),
      );
      await service.drainOnce();

      final OutboxDao outbox = OutboxDao(db);
      final List<SyncOutboxData> parked =
          await outbox.dueEntries(clock.add(const Duration(days: 2)));
      expect(parked.map((e) => e.kind), ['update_session_meta']);
      expect(parked.single.attempts, 0, reason: 'il parcheggio non consuma tentativi');
      expect(parked.single.lastError, contains('42501'));
      expect(await outbox.dueEntries(clock.add(const Duration(hours: 1))), isEmpty,
          reason: 'parcheggiata a 24h, non riesigibile subito');

      // La riga resta quella che è: pubblicata, sincronizzata, senza errore
      // inventato addosso.
      final SessionRow? row = await db.sessionDao.sessionById(id);
      expect(row!.syncStatus, 'synced');
      expect(row.publishedAt, isNotNull);
      expect(row.syncError, isNull);

      // E la modifica arriva davvero, al giro successivo.
      clock = clock.add(kRemoteDeleteParkDelay);
      await service.drainOnce();
      expect(fake.sessions[id]!.notes, 'da salvare');
      expect(await outbox.dueEntries(clock), isEmpty);
    });
  });
}
