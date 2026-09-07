/// Export locale senza backend (GDPR art. 20 + "export GPX" di spec §9):
/// per ogni sessione un `.gpx` (traccia) e un `.json` (summary, metriche,
/// diario, gear); più `profile.json` con le preferenze. Scrive in una
/// directory passata dal chiamante (test: temp dir; app: `getTemporaryDirectory`).
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show innerJoin;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/db.dart';
import '../data/providers.dart';
import '../domain/track_point.dart';
import 'gpx_writer.dart';

class SessionExporter {
  SessionExporter(this.db, this.prefs);

  final KiteDb db;
  final KitePreferences prefs;

  Future<List<File>> writeAll(Directory dir) async {
    final List<SessionRow> rows = await db.sessionDao.allSessions();
    final List<File> files = [];
    for (final SessionRow row in rows) {
      files.addAll(await _writeSession(dir, row));
    }
    files.add(await _writeProfile(dir));
    return files;
  }

  Future<List<File>> writeOne(Directory dir, String sessionId) async {
    final SessionRow? row = await db.sessionDao.sessionById(sessionId);
    if (row == null) return const [];
    return _writeSession(dir, row);
  }

  Future<List<File>> _writeSession(Directory dir, SessionRow row) async {
    final List<TrackPoint> track = (jsonDecode(row.trackJson) as List)
        .map((e) => TrackPoint.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
    final List<GearRow> gear = await (db.select(db.gearItems).join([
      innerJoin(db.sessionGear, db.sessionGear.gearId.equalsExp(db.gearItems.id)),
    ])..where(db.sessionGear.sessionId.equals(row.id)))
        .map((r) => r.readTable(db.gearItems))
        .get();

    final File gpx = File('${dir.path}/${row.id}.gpx');
    await gpx.writeAsString(buildGpx(
      sessionId: row.id,
      startedAt: row.startedAt,
      sport: row.sport.name,
      spotName: row.spotName,
      track: track,
    ));
    final File json = File('${dir.path}/${row.id}.json');
    await json.writeAsString(const JsonEncoder.withIndent('  ').convert({
      'id': row.id,
      'sport': row.sport.name,
      'startedAt': row.startedAt.toUtc().toIso8601String(),
      'durationS': row.durationS,
      'spotName': row.spotName,
      'spotId': row.spotId,
      'notes': row.notes,
      'feeling': row.feeling,
      'visibility': row.visibility,
      'publishedAt': row.publishedAt?.toUtc().toIso8601String(),
      'metricsVersion': row.metricsVersion,
      'metrics': jsonDecode(row.metricsJson),
      'gear': [for (final GearRow g in gear) {'id': g.id, 'kind': g.kind, 'name': g.name, 'size': g.sizeLabel}],
    }));
    return [gpx, json];
  }

  Future<File> _writeProfile(Directory dir) async {
    final File f = File('${dir.path}/profile.json');
    await f.writeAsString(const JsonEncoder.withIndent('  ').convert({
      'displayName': prefs.displayName,
      'sport': prefs.sport,
      'level': prefs.level,
      'homeSpotId': prefs.homeSpot,
      'units': prefs.units,
      'defaultVisibility': prefs.defaultVisibility,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
    }));
    return f;
  }
}

Future<void> _share(List<File> files, String subject) async {
  if (files.isEmpty) return;
  await SharePlus.instance.share(ShareParams(
    files: [for (final File f in files) XFile(f.path)],
    subject: subject,
  ));
}

Future<Directory> _exportDir() async {
  final Directory tmp = await getTemporaryDirectory();
  final Directory dir = Directory('${tmp.path}/kite-export');
  if (await dir.exists()) await dir.delete(recursive: true);
  return dir.create(recursive: true);
}

Future<void> exportAllDataAction(WidgetRef ref) async {
  final SessionExporter exporter = SessionExporter(ref.read(kiteDbProvider), ref.read(preferencesProvider));
  await _share(await exporter.writeAll(await _exportDir()), 'Kite — export dati');
}

Future<void> exportSessionAction(WidgetRef ref, String sessionId) async {
  final SessionExporter exporter = SessionExporter(ref.read(kiteDbProvider), ref.read(preferencesProvider));
  await _share(await exporter.writeOne(await _exportDir(), sessionId), 'Kite — sessione $sessionId');
}
