import 'dart:math';

import 'package:kite/domain/track_point.dart';

/// Generatori di tracce di bolina condivisi da `upwind_test.dart` e
/// `error_detector_test.dart`: un solo generatore, così le due suite
/// giudicano la stessa geometria.

/// Traccia di bolina reale: bordi alternati a ±[legAngleDeg] dal vento (che
/// soffia da nord, 0°), a [speedMs], con virate istantanee fra un bordo e
/// l'altro. Deterministica: nessuna casualità.
List<TrackPoint> upwindTrack({
  required double legAngleDeg,
  double speedMs = 8,
  int legSeconds = 60,
  int legs = 4,
}) {
  double lat = 43.0;
  double lon = 10.0;
  int tMs = 0;
  final List<TrackPoint> out = <TrackPoint>[];
  for (int leg = 0; leg < legs; leg++) {
    // vento da nord ⇒ bolina = prua verso nord, a legAngleDeg dal vento
    final double heading = leg.isEven ? legAngleDeg : 360 - legAngleDeg;
    final double h = heading * pi / 180;
    for (int s = 0; s < legSeconds; s++) {
      lat += speedMs * cos(h) / 111111;
      lon += speedMs * sin(h) / (111111 * cos(lat * pi / 180));
      out.add(TrackPoint(
          tMs: tMs, lat: lat, lon: lon, speedMs: speedMs, accuracyM: 5));
      tMs += 1000;
    }
  }
  return out;
}

/// Bordi al traverso (90° dal vento) con rumore di heading: è il caso che
/// generava il falso positivo strutturale N225 (i soli punti "in cono"
/// erano le deviazioni di 15-20° dovute al rumore GPS).
List<TrackPoint> beamReachWithJitter({double jitterDeg = 20}) {
  double lat = 43.0;
  double lon = 10.0;
  int tMs = 0;
  final List<TrackPoint> out = <TrackPoint>[];
  for (int leg = 0; leg < 4; leg++) {
    final double base = leg.isEven ? 90.0 : 270.0;
    for (int s = 0; s < 60; s++) {
      // jitter deterministico: alterna +/- ampiezza piena, il caso peggiore
      final double heading = base + (s.isEven ? jitterDeg : -jitterDeg);
      final double h = heading * pi / 180;
      lat += 10 * cos(h) / 111111;
      lon += 10 * sin(h) / (111111 * cos(lat * pi / 180));
      out.add(
          TrackPoint(tMs: tMs, lat: lat, lon: lon, speedMs: 10, accuracyM: 5));
      tMs += 1000;
    }
  }
  return out;
}
