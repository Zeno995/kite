import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'dart:convert';

import 'package:kite/metrics/metrics_engine.dart';

import 'golden.dart';
import 'synth.dart';

/// Contratto del golden dataset (spec §6/§10): ogni file in
/// `test/fixtures/golden/` è una sessione reale registrata dal Watch, con la
/// verità misurata a mano accanto. Finché il field test (E13) non ne produce
/// nessuno i test si dichiarano `skipped`: mai verdi per assenza di dati.
void main() {
  test('la cartella dei golden esiste dove il loader la cerca', () {
    // Senza questo test uno skip "nessun golden" sarebbe indistinguibile da un
    // loader che guarda nel posto sbagliato: i quattro test golden resterebbero
    // skipped per sempre senza che nessuno se ne accorga.
    final Directory dir = goldenDirectory();
    expect(dir.existsSync(), isTrue,
        reason: 'cartella non trovata in "${dir.absolute.path}" '
            '(cwd "${Directory.current.path}")');
    expect(File('${dir.path}/README.md').existsSync(), isTrue,
        reason: 'la cartella trovata non è quella del protocollo: '
            'manca README.md in "${dir.absolute.path}"');
  });

  test('golden dataset: il motore riproduce la verità misurata', () {
    final List<GoldenSession> sessions = loadGoldenSessions();
    if (sessions.isEmpty) {
      markTestSkipped(
        'nessun golden in test/fixtures/golden/ — registrarli col protocollo '
        'in test/fixtures/golden/README.md (field test E13)',
      );
      return;
    }
    for (final GoldenSession g in sessions) {
      final r = analyzeSession(g.payload);
      final Map<String, dynamic> truth = g.truth;

      if (truth['jumpCount'] != null) {
        expect(r.metrics.jumps, hasLength(truth['jumpCount'] as int),
            reason: '${g.name}: numero di salti');
      }
      if (truth['bestHeightM'] != null) {
        final double best = r.metrics.jumps.isEmpty
            ? 0
            : r.metrics.jumps.map((j) => j.heightM).reduce((a, b) => a > b ? a : b);
        expect(best, closeTo((truth['bestHeightM'] as num).toDouble(), 0.5),
            reason: '${g.name}: altezza migliore');
      }
      if (truth['distanceM'] != null) {
        expect(r.metrics.speed.distanceM,
            closeTo((truth['distanceM'] as num).toDouble(), (truth['distanceM'] as num) * 0.05),
            reason: '${g.name}: distanza entro il 5%');
      }
      if (truth['maneuverCount'] != null) {
        expect(r.metrics.maneuvers, hasLength(truth['maneuverCount'] as int),
            reason: '${g.name}: numero di manovre');
      }
    }
  });

  test('golden dataset: ogni file dichiara nome, payload e verità', () {
    final List<GoldenSession> sessions = loadGoldenSessions();
    // Senza golden il corpo non asserirebbe nulla: un test che passa per
    // assenza di dati è verde per finta, quindi si dichiara skipped come
    // l'altro.
    if (sessions.isEmpty) {
      markTestSkipped(
        'nessun golden in test/fixtures/golden/ — registrarli col protocollo '
        'in test/fixtures/golden/README.md (field test E13)',
      );
      return;
    }
    for (final GoldenSession g in sessions) {
      expect(g.name, isNotEmpty);
      expect(g.payload.track, isNotEmpty, reason: '${g.name}: traccia vuota');
      expect(g.truth, isNotEmpty, reason: '${g.name}: nessuna verità dichiarata');
    }
  });

  group('il loader fallisce forte invece di dichiararsi vuoto', () {
    late Directory tmp;

    setUp(() => tmp = Directory.systemTemp.createTempSync('kite-golden-'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('cartella inesistente: errore, non lista vuota', () {
      final Directory missing = Directory('${tmp.path}/non-esiste');
      expect(() => loadGoldenSessions(from: missing), throwsStateError);
    });

    test('cartella esistente ma vuota: lista vuota (skip legittimo)', () {
      expect(loadGoldenSessions(from: tmp), isEmpty);
    });

    test('riga IMU malformata: errore, non riga saltata in silenzio', () {
      final payload = buildKiteSession(jumpCount: 1).payload;
      File('${tmp.path}/probe.json').writeAsStringSync(jsonEncode(
          <String, dynamic>{
            'payload': payload.toJson(),
            'truth': <String, dynamic>{'jumpCount': 1},
          }));
      File('${tmp.path}/probe.imu.jsonl').writeAsStringSync(
          '{"tMs":0,"vertG":1.0,"altM":0.0}\n'
          '{"tMs":20,"vertG":\n'); // riga troncata: JSON illeggibile
      expect(() => loadGoldenSessions(from: tmp), throwsA(isA<Exception>()));
    });

    test('golden ben formato: il loader lo legge davvero', () {
      final payload = buildKiteSession(jumpCount: 1).payload;
      File('${tmp.path}/probe.json').writeAsStringSync(jsonEncode(
          <String, dynamic>{
            'payload': payload.toJson(),
            'truth': <String, dynamic>{'jumpCount': 1},
          }));
      File('${tmp.path}/probe.imu.jsonl').writeAsStringSync(
          '{"tMs":0,"vertG":1.0,"altM":0.0}\n'
          '{"tMs":20,"vertG":1.4,"altM":0.1}\n');
      final List<GoldenSession> sessions = loadGoldenSessions(from: tmp);
      expect(sessions, hasLength(1));
      expect(sessions.single.name, 'probe');
      expect(sessions.single.truth['jumpCount'], 1);
      expect(sessions.single.payload.track, isNotEmpty);
      expect(sessions.single.rawImu, hasLength(2));
      expect(sessions.single.rawImu.last.altM, closeTo(0.1, 1e-9));
    });
  });
}
