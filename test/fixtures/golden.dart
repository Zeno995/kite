/// Loader del golden dataset condiviso Dart/Swift (spec §6/§10).
///
/// Un golden è un file `test/fixtures/golden/<nome>.json`:
/// ```json
/// { "payload": { …WatchPayload.toJson()… },
///   "truth": { "jumpCount": 7, "bestHeightM": 4.2, "distanceM": 18400, "maneuverCount": 26 } }
/// ```
/// Facoltativo, accanto: `<nome>.imu.jsonl`, una riga per campione IMU 50 Hz
/// (`{"tMs":0,"vertG":1.01,"altM":0.0}`) — è lo stream che il `JumpDetector`
/// Swift rigioca in `GoldenFixtureTests`, così i due algoritmi vedono
/// esattamente gli stessi dati.
library;

import 'dart:convert';
import 'dart:io';

import 'package:kite/domain/watch_payload.dart';

class GoldenImuSample {
  const GoldenImuSample({required this.tMs, required this.vertG, this.altM});

  final int tMs;
  final double vertG;
  final double? altM;
}

class GoldenSession {
  const GoldenSession({
    required this.name,
    required this.payload,
    required this.truth,
    required this.rawImu,
  });

  final String name;
  final WatchPayload payload;
  final Map<String, dynamic> truth;
  final List<GoldenImuSample> rawImu;
}

/// Cartella dei golden, relativa alla root del package (che è la cwd di
/// `flutter test`).
Directory goldenDirectory() => Directory('test/fixtures/golden');

/// Cartella vuota e cartella assente sono due cose diverse.
///
/// Vuota = nessun golden registrato ancora (field test E13): i test che la
/// consumano si dichiarano `skipped` con il motivo. Assente/illeggibile =
/// il loader sta guardando nel posto sbagliato (cartella spostata o
/// rinominata, `flutter test` lanciato da un'altra cwd): sarebbe uno skip
/// perenne che nessuno nota, quindi è un fallimento duro.
///
/// [from] serve solo ai test di questo loader (cartella inesistente, riga IMU
/// malformata): in produzione la cartella è sempre [goldenDirectory].
List<GoldenSession> loadGoldenSessions({Directory? from}) {
  final Directory dir = from ?? goldenDirectory();
  if (!dir.existsSync()) {
    throw StateError(
      'cartella dei golden non trovata: "${dir.path}" risolta in '
      '"${dir.absolute.path}" (cwd: "${Directory.current.path}"). '
      'Non è "nessun golden registrato": è il loader che guarda nel posto '
      'sbagliato. Eseguire `flutter test` dalla root del package, o '
      'aggiornare goldenDirectory() se la cartella è stata spostata.',
    );
  }
  // listSync() propaga FileSystemException se la cartella è illeggibile:
  // anche quello deve essere un errore visibile, non uno skip silenzioso.
  final List<File> files = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.json'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  return files.map((File f) {
    final Map<String, dynamic> json =
        (jsonDecode(f.readAsStringSync()) as Map).cast<String, dynamic>();
    final String name = f.uri.pathSegments.last.replaceAll('.json', '');
    final File rawFile = File(f.path.replaceAll('.json', '.imu.jsonl'));
    final List<GoldenImuSample> raw = rawFile.existsSync()
        ? rawFile
            .readAsLinesSync()
            .where((l) => l.trim().isNotEmpty)
            .map((l) {
              final Map<String, dynamic> m =
                  (jsonDecode(l) as Map).cast<String, dynamic>();
              return GoldenImuSample(
                tMs: (m['tMs'] as num).round(),
                vertG: (m['vertG'] as num).toDouble(),
                altM: (m['altM'] as num?)?.toDouble(),
              );
            })
            .toList()
        : const <GoldenImuSample>[];
    return GoldenSession(
      name: name,
      payload: WatchPayload.fromJson(
          (json['payload'] as Map).cast<String, dynamic>()),
      truth: (json['truth'] as Map).cast<String, dynamic>(),
      rawImu: raw,
    );
  }).toList();
}
