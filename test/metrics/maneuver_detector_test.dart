import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/maneuver.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/geo.dart';
import 'package:kite/metrics/maneuver_detector.dart';
import '../fixtures/synth.dart';

/// Istanti (tMs) in cui l'heading punto-punto della traccia esce dalla
/// stabilità (bordo dritto) per la prima volta: individua l'inizio "vero"
/// di ogni virata direttamente dalla geometria della fixture, indipendente
/// da qualunque assunzione sulla durata dei bordi (che varia leg per leg
/// per via dei salti inseriti). Un fronte di salita (stabile → instabile),
/// non ogni punto interno alla virata (che resta instabile per più punti).
List<int> _trueTurnStartTimesMs(List<TrackPoint> track) {
  const stabilityDeg = 5.0; // ben sopra il rumore in float, ben sotto i ~22°/pt di virata
  final starts = <int>[];
  var wasStable = true;
  for (var i = 2; i < track.length; i++) {
    final hPrev = bearingDeg(
        track[i - 2].lat, track[i - 2].lon, track[i - 1].lat, track[i - 1].lon);
    final h = bearingDeg(
        track[i - 1].lat, track[i - 1].lon, track[i].lat, track[i].lon);
    final stable = angleDiffDeg(hPrev, h) <= stabilityDeg;
    if (wasStable && !stable) {
      starts.add(track[i].tMs);
    }
    wasStable = stable;
  }
  return starts;
}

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

    final trueStarts = _trueTurnStartTimesMs(s.payload.track);
    expect(trueStarts, hasLength(s.expectedManeuvers));

    for (var k = 0; k < ms.length; k++) {
      final m = ms[k];
      expect(m.entrySpeedMs, greaterThan(0));
      expect(m.exitSpeedMs, greaterThan(0));
      // uscita a 12 m/s dopo virata a 6 m/s: sempre "riuscita"
      expect(m.success, isTrue);
      // le virate passano per sud/180°, cioè per il vento sotto la
      // convenzione del modulo (asse 90° + 90°): sono sempre tack
      expect(m.kind, ManeuverKind.tack);
      // l'inizio rilevato non deve essere anticipato/gonfiato: entro 2s
      // dall'inizio reale della virata calcolato dalla geometria
      expect((m.tStartMs - trueStarts[k]).abs(), lessThanOrEqualTo(2000));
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
