import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/session_repository.dart';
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
}
