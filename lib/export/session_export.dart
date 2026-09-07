/// Export locale senza backend (GDPR art. 20 + "export GPX" di spec §9):
/// per ogni sessione un `.gpx` (traccia) e un `.json` (summary, metriche,
/// diario, gear); più `profile.json` con le preferenze. Scrive in una
/// directory passata dal chiamante (test: temp dir; app: `getTemporaryDirectory`).
///
/// **Memoria**: lo storico non viene mai materializzato. `writeAll` legge la
/// sola lista di id (`SessionDao.allSessionIds`) e poi lavora una sessione
/// alla volta: metadati senza blob (`metaById`), traccia letta da sola
/// (`trackJsonById`) e riversata sul file via `IOSink` mentre si decodifica.
/// Il picco è una traccia, non l'archivio — e `raw_payload_json`, la colonna
/// più grande, non viene letta affatto. Il conteggio di avanzamento passa da
/// [ExportProgress] perché un export lungo non resti muto.
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show innerJoin;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/db.dart';
import '../data/providers.dart';
import '../data/session_dao.dart';
import '../domain/track_point.dart';
import 'gpx_writer.dart';

/// `done` file-set completati su `total` previsti (sessioni + `profile.json`).
typedef ExportProgress = void Function(int done, int total);

class SessionExporter {
  SessionExporter(this.db, this.prefs);

  final KiteDb db;
  final KitePreferences prefs;

  /// Ogni sessione dello storico, una alla volta, più `profile.json`.
  /// [onProgress] viene chiamato a ogni sessione scritta (e a inizio export
  /// con `0`), così la UI può mostrare un avanzamento reale invece di uno
  /// spinner cieco.
  Future<List<File>> writeAll(Directory dir, {ExportProgress? onProgress}) async {
    final List<String> ids = await db.sessionDao.allSessionIds();
    final int total = ids.length + 1; // +1: profile.json
    final List<File> files = <File>[];
    int done = 0;
    onProgress?.call(done, total);
    for (final String id in ids) {
      // Riga per riga: `meta` e traccia della sessione precedente sono già
      // fuori scope quando si legge la successiva.
      final SessionMeta? meta = await db.sessionDao.metaById(id);
      if (meta != null) files.addAll(await _writeSession(dir, meta));
      onProgress?.call(++done, total);
    }
    files.add(await _writeProfile(dir));
    onProgress?.call(++done, total);
    return files;
  }

  Future<List<File>> writeOne(Directory dir, String sessionId) async {
    final SessionMeta? meta = await db.sessionDao.metaById(sessionId);
    if (meta == null) return const [];
    return _writeSession(dir, meta);
  }

  Future<List<File>> _writeSession(Directory dir, SessionMeta meta) async {
    final List<GearRow> gear = await (db.select(db.gearItems).join([
      innerJoin(db.sessionGear, db.sessionGear.gearId.equalsExp(db.gearItems.id)),
    ])..where(db.sessionGear.sessionId.equals(meta.id)))
        .map((r) => r.readTable(db.gearItems))
        .get();

    final File gpx = File('${dir.path}/${meta.id}.gpx');
    await _writeGpxFile(gpx, meta);

    final File json = File('${dir.path}/${meta.id}.json');
    await json.writeAsString(const JsonEncoder.withIndent('  ').convert({
      'id': meta.id,
      'sport': meta.sport.name,
      'startedAt': meta.startedAt.toUtc().toIso8601String(),
      'durationS': meta.durationS,
      'spotName': meta.spotName,
      'spotId': meta.spotId,
      'notes': meta.notes,
      'feeling': meta.feeling,
      'visibility': meta.visibility,
      'publishedAt': meta.publishedAt?.toUtc().toIso8601String(),
      'metricsVersion': meta.metricsVersion,
      'metrics': jsonDecode(meta.metricsJson),
      'gear': [for (final GearRow g in gear) {'id': g.id, 'kind': g.kind, 'name': g.name, 'size': g.sizeLabel}],
    }));
    return [gpx, json];
  }

  /// La traccia viene letta da sola, decodificata e riversata sul file punto
  /// per punto: il GPX non esiste mai come stringa unica. Se la riga è sparita
  /// fra l'elenco degli id e qui, o non ha traccia, il documento resta valido
  /// e senza `<trkpt>` — nessun numero inventato al posto dei punti mancanti.
  Future<void> _writeGpxFile(File file, SessionMeta meta) async {
    final String? trackJson = await db.sessionDao.trackJsonById(meta.id);
    final Iterable<TrackPoint> track = trackJson == null
        ? const <TrackPoint>[]
        : (jsonDecode(trackJson) as List)
            .map((e) => TrackPoint.fromJson((e as Map).cast<String, dynamic>()));
    final IOSink sink = file.openWrite();
    try {
      writeGpx(
        sink,
        sessionId: meta.id,
        startedAt: meta.startedAt,
        sport: meta.sport.name,
        spotName: meta.spotName,
        track: track,
      );
      await sink.flush();
    } finally {
      await sink.close();
    }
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

/// [onProgress] avanza durante la scrittura; [onWritten] scatta quando i file
/// ci sono e prima che si apra la share sheet — è lì che la UI chiude il suo
/// indicatore, altrimenti resterebbe appeso sotto il foglio di sistema per
/// tutto il tempo della condivisione.
Future<void> exportAllDataAction(
  WidgetRef ref, {
  ExportProgress? onProgress,
  void Function()? onWritten,
}) async {
  final SessionExporter exporter = SessionExporter(ref.read(kiteDbProvider), ref.read(preferencesProvider));
  final List<File> files = await exporter.writeAll(await _exportDir(), onProgress: onProgress);
  onWritten?.call();
  await _share(files, 'Kite — export dati');
}

Future<void> exportSessionAction(WidgetRef ref, String sessionId) async {
  final SessionExporter exporter = SessionExporter(ref.read(kiteDbProvider), ref.read(preferencesProvider));
  await _share(await exporter.writeOne(await _exportDir(), sessionId), 'Kite — sessione $sessionId');
}
