import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/maneuver.dart';
import 'package:kite/domain/session_wind.dart';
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

/// Traccia che finisce subito dopo una virata, con il rider fermo (jitter
/// GPS sotto la soglia di movimento) fino allo stop: riproduce lo scenario
/// A52 (ultima strambata, poi 20 s da fermo prima di premere stop).
List<TrackPoint> _turnThenStopped(SynthSession s, {int stoppedSeconds = 20}) {
  final List<TrackPoint> track = s.payload.track.toList();
  // taglia esattamente alla fine della prima virata: 60 s di bordo + 8 s di
  // virata, poi solo lo stop. La finestra d'uscita
  // (kManeuverSpeedWindowPoints punti) deve cadere tutta nel tratto da
  // fermo: bastano pochi secondi di bordo nuovo perché la velocità di
  // uscita sia davvero misurata — e allora la manovra è giudicabile per
  // davvero, non è più il caso A52.
  final List<TrackPoint> cut = track.take(68).toList();
  final TrackPoint last = cut.last;
  for (int k = 1; k <= stoppedSeconds; k++) {
    cut.add(TrackPoint(
      tMs: last.tMs + k * 1000,
      // deriva di pochi metri, alternata: heading da fermo = rumore puro
      lat: last.lat + (k.isEven ? 0.00003 : -0.00002),
      lon: last.lon + (k.isEven ? -0.00002 : 0.00003),
      speedMs: 0.4,
      accuracyM: 5,
    ));
  }
  return cut;
}

void main() {
  test('asse di navigazione della sessione kite ≈ 90°', () {
    final SynthSession s = buildKiteSession();
    final double axis = estimateTravelAxisDeg(s.payload.track);
    expect(axis, closeTo(90, 10));
  });

  test('rileva le 3 virate della sessione kite a 4 bordi', () {
    final SynthSession s = buildKiteSession();
    final List<Maneuver> ms = detectManeuvers(s.payload.track);
    expect(ms, hasLength(s.expectedManeuvers));

    final List<int> trueStarts = _trueTurnStartTimesMs(s.payload.track);
    expect(trueStarts, hasLength(s.expectedManeuvers));

    for (int k = 0; k < ms.length; k++) {
      final Maneuver m = ms[k];
      expect(m.entrySpeedMs, isNotNull);
      expect(m.exitSpeedMs, isNotNull);
      expect(m.success, isTrue);
      expect((m.tStartMs - trueStarts[k]).abs(), lessThanOrEqualTo(2000));
      // la virata sintetica dura 8 s: fine e inizio devono racchiuderla
      expect(m.tEndMs - m.tStartMs, greaterThanOrEqualTo(6000));
    }
  });

  test('traccia rettilinea → nessuna manovra', () {
    final SynthSession s = buildKiteSession();
    expect(detectManeuvers(s.payload.track.take(60).toList()), isEmpty);
  });

  test('rider fermo con jitter GPS → zero manovre fantasma (A14)', () {
    final SynthSession s = buildStationaryJitterSession(seconds: 300, jitterM: 6);
    expect(detectManeuvers(s.payload.track), isEmpty);
  });

  test('manovra a fine traccia: uscita assente, mai exit 0 e success false (A52)', () {
    final List<TrackPoint> track = _turnThenStopped(buildKiteSession(jumpCount: 0));
    final List<Maneuver> ms = detectManeuvers(track);

    expect(ms, hasLength(1));
    final Maneuver m = ms.single;
    // il rider si ferma dopo la virata: nessuna velocità di uscita misurata
    expect(m.exitSpeedMs, isNull);
    expect(m.success, isNull, reason: 'senza uscita non si può dire se è riuscita');
    expect(m.entrySpeedMs, isNotNull);
    // la manovra non deve inglobare i 20 s da fermo
    expect(m.tEndMs - m.tStartMs, lessThanOrEqualTo(12000));
  });

  test('virata lenta (8°/s): una sola manovra, di durata reale (N224)', () {
    final SynthSession s = buildSlowTurnSession(degPerSecond: 8);
    final List<Maneuver> ms = detectManeuvers(s.payload.track);

    expect(ms, hasLength(1), reason: 'una virata sola, non due doppioni');
    final Maneuver m = ms.single;
    // 180° a 8°/s ≈ 22 s: la manovra deve durare quanto la rotazione
    expect(m.tEndMs - m.tStartMs, greaterThanOrEqualTo(18000));
    expect(m.entrySpeedMs, isNotNull);
    expect(m.exitSpeedMs, isNotNull);
  });

  test('round-trip JSON con success/exit assenti (A52)', () {
    const Maneuver m = Maneuver(
      tStartMs: 1000,
      tEndMs: 9000,
      kind: ManeuverKind.gybe,
      success: null,
      entrySpeedMs: 8.5,
      exitSpeedMs: null,
    );
    expect(Maneuver.fromJson(m.toJson()).toJson(), m.toJson());
    expect(Maneuver.fromJson(m.toJson()).success, isNull);
  });

  test('VMG di bolina è positiva e inferiore alla velocità piena', () {
    final SynthSession s = buildKiteSession();
    final double vmg = upwindVmgMs(s.payload.track, 180);
    expect(vmg, greaterThanOrEqualTo(0));
    expect(vmg, lessThan(12));
  });

  test('senza vento le manovre restano non classificate (N222)', () {
    final SynthSession s = buildKiteSession();
    final List<Maneuver> ms = detectManeuvers(s.payload.track);
    expect(ms, isNotEmpty);
    expect(ms.every((Maneuver m) => m.kind == null), isTrue,
        reason: 'tack/gybe senza vento reale è una moneta truccata');
  });

  test('lo stesso tracciato con venti opposti dà etichette opposte (N222)', () {
    final SynthSession s = buildKiteSession();
    // bordi 90/270, virate che passano per sud: con vento da sud le virate
    // attraversano il vento (tack), con vento da nord sono strambate.
    final List<Maneuver> south = detectManeuvers(s.payload.track,
        wind: const SessionWind(fromDeg: 180, source: WindSource.forecastAxis));
    final List<Maneuver> north = detectManeuvers(s.payload.track,
        wind: const SessionWind(fromDeg: 0, source: WindSource.forecastAxis));

    expect(south.map((Maneuver m) => m.kind), everyElement(ManeuverKind.tack));
    expect(north.map((Maneuver m) => m.kind), everyElement(ManeuverKind.gybe));
    // il vento cambia solo l'etichetta, non i tempi
    expect(south.map((Maneuver m) => m.tStartMs).toList(),
        north.map((Maneuver m) => m.tStartMs).toList());
  });
}
