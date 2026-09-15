import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/speed_stats.dart';
import 'package:kite/metrics/track_distance.dart';

import '../fixtures/synth.dart';

void main() {
  test('traccia vuota → tutto zero', () {
    final s = computeSpeedStats([]);
    expect(s.maxSpeedMs, 0);
    expect(s.avgMovingSpeedMs, 0);
    expect(s.distanceM, 0);
    expect(s.movingTimeS, 0);
  });

  test('max, media in movimento, distanza e tempo su traccia nota', () {
    // 3 punti a 1s di distanza, spostamento 0.001° lat ≈ 111.2 m ciascuno.
    // Il punto fermo (0.5 m/s) non conta né per la media, né per il tempo in
    // movimento, né per la DISTANZA: quel tratto è jitter, non strada fatta.
    // `accuracyM` dichiarata: `null` significa "coordinata non valida" per il
    // producer (cfr. `cleanTrack`), e da N165 la distanza lo rispetta anche
    // quando la traccia arriva qui senza passare da `cleanTrack`.
    final List<TrackPoint> track = <TrackPoint>[
      const TrackPoint(tMs: 0, lat: 43.000, lon: 10.0, speedMs: 10, accuracyM: 5),
      const TrackPoint(tMs: 1000, lat: 43.001, lon: 10.0, speedMs: 14, accuracyM: 5),
      const TrackPoint(tMs: 2000, lat: 43.002, lon: 10.0, speedMs: 0.5, accuracyM: 5),
    ];
    final SpeedStats s = computeSpeedStats(track);
    expect(s.maxSpeedMs, 14);
    expect(s.avgMovingSpeedMs, closeTo(12, 0.001)); // (10+14)/2
    expect(s.distanceM, closeTo(111.2, 2), reason: 'solo il primo intervallo è in movimento');
    expect(s.movingTimeS, 1);
  });

  test('round-trip JSON', () {
    const s = SpeedStats(maxSpeedMs: 1, avgMovingSpeedMs: 2, distanceM: 3, movingTimeS: 4);
    expect(SpeedStats.fromJson(s.toJson()).toJson(), s.toJson());
  });

  // A54 — da fermo il jitter non è distanza
  test('300 s di jitter da fermo: distanza e tempo in movimento restano a zero', () {
    final SynthSession s = buildStationaryJitterSession(seconds: 300);
    final SpeedStats stats = computeSpeedStats(s.payload.track);
    expect(stats.distanceM, s.expectedDistanceM);
    expect(stats.movingTimeS, s.expectedMovingTimeS);
    expect(stats.avgMovingSpeedMs, 0);
  });

  // A53 — un buco temporale non è tempo in movimento
  test('buco GPS di 600 s: il gap non viene accreditato come tempo in movimento', () {
    final SynthSession s = buildGpsGapSession(gapS: 600);
    final SpeedStats stats = computeSpeedStats(s.payload.track);
    expect(stats.movingTimeS, s.expectedMovingTimeS); // 1798, non 2398
    expect(stats.distanceM, closeTo(17980, 50),
        reason: 'i due tratti a 10 m/s, senza inventare il tratto mancante');
  });

  // N165 — la distanza e' la stessa regola condivisa col watch
  test('dropout GPS: il segmento oltre soglia non entra nella distanza', () {
    // Stessa geometria del test 'max, media...' ma con 91 s di buco in mezzo:
    // la distanza resta quella dei due tratti misurati (N165).
    final track = [
      const TrackPoint(tMs: 0, lat: 43.000, lon: 10.0, speedMs: 10, accuracyM: 5),
      const TrackPoint(tMs: 1000, lat: 43.001, lon: 10.0, speedMs: 10, accuracyM: 5),
      const TrackPoint(tMs: 92000, lat: 43.010, lon: 10.0, speedMs: 10, accuracyM: 5),
      const TrackPoint(tMs: 93000, lat: 43.011, lon: 10.0, speedMs: 10, accuracyM: 5),
    ];
    final s = computeSpeedStats(track);
    expect(s.distanceM, closeTo(222.4, 2), reason: '111.2 m + 111.2 m, il buco non conta');
  });

  // N165 (fix round 2, rilievo 2) — movingTimeS e distanceM leggono lo stesso
  // intervallo misurato: devono includerne ed escluderne gli stessi segmenti.
  // Finche' il predicato era duplicato a mano in computeSpeedStats, un cambio
  // della regola gap/fermo poteva aggiornare la distanza e lasciare indietro
  // il tempo in movimento senza che nessun test se ne accorgesse.
  test('movingTimeS e distanceM contano esattamente gli stessi segmenti', () {
    // Una traccia che attraversa tutti i casi del predicato: coppia normale,
    // fermo, buco oltre soglia ma sotto i 30 s che il brief proponeva, buco
    // esattamente alla soglia, tempo fermo, tempo arretrato. Il buco da 10 s
    // c'e' apposta: e' il caso in cui una regola divergente fra i due calcoli
    // si vedrebbe, e senza di lui il test non varrebbe niente.
    const List<TrackPoint> track = <TrackPoint>[
      TrackPoint(tMs: 0, lat: 43.000, lon: 10.0, speedMs: 10, accuracyM: 5),
      TrackPoint(tMs: 1000, lat: 43.001, lon: 10.0, speedMs: 10, accuracyM: 5),
      TrackPoint(tMs: 2000, lat: 43.0011, lon: 10.0, speedMs: 0.4, accuracyM: 5),
      TrackPoint(tMs: 12000, lat: 43.002, lon: 10.0, speedMs: 10, accuracyM: 5),
      TrackPoint(tMs: 17000, lat: 43.003, lon: 10.0, speedMs: 10, accuracyM: 5),
      TrackPoint(tMs: 17000, lat: 43.004, lon: 10.0, speedMs: 10, accuracyM: 5),
      TrackPoint(tMs: 16000, lat: 43.005, lon: 10.0, speedMs: 10, accuracyM: 5),
    ];

    // Riferimento indipendente: il tempo dei soli segmenti che il predicato
    // condiviso accetta. Se computeSpeedStats tornasse a duplicarlo a mano,
    // o se la regola cambiasse solo da un lato, questi due numeri divergono.
    int expectedMovingMs = 0;
    for (int i = 1; i < track.length; i++) {
      if (distanceSegmentCounts(track[i - 1], track[i])) {
        expectedMovingMs += track[i].tMs - track[i - 1].tMs;
      }
    }
    expect(expectedMovingMs, 6000,
        reason: '1 s misurato + i 5 s del segmento esattamente alla soglia; '
            'il buco da 10 s e i due campioni non crescenti restano fuori');

    final SpeedStats s = computeSpeedStats(track);
    expect(s.movingTimeS, expectedMovingMs ~/ 1000);

    // E la distanza e' quella degli stessi due segmenti: 111,2 m + 111,2 m.
    expect(s.distanceM, closeTo(222.4, 2));
  });
}
