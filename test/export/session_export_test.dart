import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/session_dao.dart';
import 'package:kite/data/session_repository.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/export/gpx_writer.dart';
import 'package:kite/export/session_export.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fixtures/synth.dart';

void main() {
  late KiteDb db;
  late Directory dir;

  setUp(() async {
    db = KiteDb(NativeDatabase.memory());
    dir = await Directory.systemTemp.createTemp('kite-export-');
    SharedPreferences.setMockInitialValues({'pref_sport': 'kite', 'pref_level': 'advanced'});
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test('writeAll produces one .gpx + one .json per session plus profile.json', () async {
    final SessionRepository repo = SessionRepository(db);
    await repo.ingestWatchPayload(buildKiteSession().payload.toJson());
    await repo.ingestWatchPayload(buildWingSession().payload.toJson());
    await db.sessionDao.updateMeta('synth-kite-1', notes: 'gusty', feeling: 4, now: DateTime.now());
    final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());

    final List<File> files = await SessionExporter(db, prefs).writeAll(dir);

    final Set<String> names = files.map((f) => f.uri.pathSegments.last).toSet();
    expect(names, {'synth-kite-1.gpx', 'synth-kite-1.json', 'synth-wing-1.gpx', 'synth-wing-1.json', 'profile.json'});
    final Map<String, dynamic> kite = jsonDecode(await File('${dir.path}/synth-kite-1.json').readAsString()) as Map<String, dynamic>;
    expect(kite['notes'], 'gusty');
    expect(kite['feeling'], 4);
    expect((kite['metrics'] as Map)['jumps'], hasLength(2));
    final Map<String, dynamic> profile = jsonDecode(await File('${dir.path}/profile.json').readAsString()) as Map<String, dynamic>;
    expect(profile['sport'], 'kite');
    expect(profile['level'], 'advanced');
  });

  test('writeOne exports only that session', () async {
    final SessionRepository repo = SessionRepository(db);
    await repo.ingestWatchPayload(buildKiteSession().payload.toJson());
    final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
    final List<File> files = await SessionExporter(db, prefs).writeOne(dir, 'synth-kite-1');
    expect(files.map((f) => f.uri.pathSegments.last), ['synth-kite-1.gpx', 'synth-kite-1.json']);
  });

  test('writeAll reports progress one session at a time, profile included', () async {
    final SessionRepository repo = SessionRepository(db);
    await repo.ingestWatchPayload(buildKiteSession().payload.toJson());
    await repo.ingestWatchPayload(buildWingSession().payload.toJson());
    final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
    final List<(int, int)> seen = <(int, int)>[];

    await SessionExporter(db, prefs).writeAll(dir, onProgress: (int d, int t) => seen.add((d, t)));

    // 2 sessioni + profile.json: il totale è noto prima di scrivere, e ogni
    // passo avanza di uno -> nessun batch, una sessione per volta.
    expect(seen, [(0, 3), (1, 3), (2, 3), (3, 3)]);
  });

  test('the GPX written by streaming is identical to buildGpx on the same track', () async {
    final SessionRepository repo = SessionRepository(db);
    await repo.ingestWatchPayload(buildKiteSession().payload.toJson());
    final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());

    await SessionExporter(db, prefs).writeOne(dir, 'synth-kite-1');

    final SessionMeta meta = (await db.sessionDao.metaById('synth-kite-1'))!;
    final List<TrackPoint> track = (jsonDecode((await db.sessionDao.trackJsonById('synth-kite-1'))!) as List)
        .map((e) => TrackPoint.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
    expect(track, isNotEmpty);
    expect(
      await File('${dir.path}/synth-kite-1.gpx').readAsString(),
      buildGpx(
        sessionId: meta.id,
        startedAt: meta.startedAt,
        sport: meta.sport.name,
        spotName: meta.spotName,
        track: track,
      ),
    );
  });

  test('allSessionIds returns ids newest first without touching the blobs', () async {
    final SessionRepository repo = SessionRepository(db);
    await repo.ingestWatchPayload(buildKiteSession().payload.toJson());
    await repo.ingestWatchPayload(buildWingSession().payload.toJson());

    final List<String> ids = await db.sessionDao.allSessionIds();
    final List<SessionRow> rows = await db.sessionDao.allSessions();

    expect(ids, rows.map((SessionRow r) => r.id).toList());
  });
}
