import 'package:flutter_test/flutter_test.dart';
import 'package:kite/metrics/maneuver_detector.dart';
import '../fixtures/synth.dart';

void main() {
  test('asse di navigazione della sessione kite ≈ 90°', () {
    final s = buildKiteSession();
    final axis = estimateTravelAxisDeg(s.payload.track);
    expect(axis, closeTo(90, 10));
  });

  test('rileva le 3 virate della sessione kite a 4 bordi', () {
    final s = buildKiteSession();
    final ms = detectManeuvers(s.payload.track);
    expect(ms, hasLength(s.expectedManeuvers));
    for (final m in ms) {
      expect(m.entrySpeedMs, greaterThan(0));
      expect(m.exitSpeedMs, greaterThan(0));
      // uscita a 12 m/s dopo virata a 6 m/s: sempre "riuscita"
      expect(m.success, isTrue);
    }
  });

  test('traccia rettilinea → nessuna manovra', () {
    final s = buildKiteSession();
    // solo il primo bordo (60 punti): nessuna virata
    final straight = s.payload.track.take(60).toList();
    expect(detectManeuvers(straight), isEmpty);
  });

  test('VMG di bolina è positiva e inferiore alla velocità piena', () {
    final s = buildKiteSession();
    // convenzione del modulo: vento = asse di navigazione + 90°
    final vmg = upwindVmgMs(s.payload.track, 180);
    expect(vmg, greaterThanOrEqualTo(0));
    expect(vmg, lessThan(12));
  });
}
