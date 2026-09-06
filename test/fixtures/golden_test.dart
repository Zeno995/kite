import 'package:flutter_test/flutter_test.dart';
import 'package:kite/metrics/metrics_engine.dart';

import 'golden.dart';

/// Contratto del golden dataset (spec §6/§10): ogni file in
/// `test/fixtures/golden/` è una sessione reale registrata dal Watch, con la
/// verità misurata a mano accanto. Finché il field test (E13) non ne produce
/// nessuno il test si dichiara `skipped`: mai verde per assenza di dati.
void main() {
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
    for (final GoldenSession g in loadGoldenSessions()) {
      expect(g.name, isNotEmpty);
      expect(g.payload.track, isNotEmpty, reason: '${g.name}: traccia vuota');
      expect(g.truth, isNotEmpty, reason: '${g.name}: nessuna verità dichiarata');
    }
  });
}
