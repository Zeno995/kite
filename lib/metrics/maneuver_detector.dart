import 'dart:math';

import '../domain/maneuver.dart';
import '../domain/track_point.dart';
import 'geo.dart';
import 'thresholds.dart';

/// LIMITE NOTO (spec, vincoli globali): la direzione del vento è stimata
/// dall'asse di navigazione a meno di 180°. L'etichetta tack/gybe usa la
/// convenzione vento = asse + 90° e può risultare invertita; la UI futura
/// permetterà la correzione manuale.

/// Heading punto-a-punto della traccia (grado i = bearing da i-1 a i).
List<double> _headings(List<TrackPoint> track) {
  final out = <double>[0];
  for (var i = 1; i < track.length; i++) {
    out.add(bearingDeg(
        track[i - 1].lat, track[i - 1].lon, track[i].lat, track[i].lon));
  }
  if (track.isNotEmpty) out[0] = out.length > 1 ? out[1] : 0;
  return out;
}

/// Asse dominante di navigazione in [0, 180), stimato con il metodo
/// dell'angolo doppio (statistica assiale).
double estimateTravelAxisDeg(List<TrackPoint> track) {
  var s = 0.0, c = 0.0;
  final hs = _headings(track);
  for (var i = 1; i < track.length; i++) {
    if (track[i].speedMs < kMovingSpeedMs) continue;
    final h = hs[i] * pi / 180;
    s += sin(2 * h);
    c += cos(2 * h);
  }
  if (s == 0 && c == 0) return 0;
  return ((atan2(s, c) / 2) * 180 / pi + 360) % 180;
}

/// Media velocità dei [n] punti prima/dopo l'indice dato (esclusо).
double _avgSpeed(List<TrackPoint> track, int from, int to) {
  var sum = 0.0;
  var count = 0;
  for (var i = max(0, from); i < min(track.length, to); i++) {
    sum += track[i].speedMs;
    count++;
  }
  return count == 0 ? 0 : sum / count;
}

List<Maneuver> detectManeuvers(List<TrackPoint> track) {
  if (track.length < 12) return const [];
  final hs = _headings(track);
  final windDeg = (estimateTravelAxisDeg(track) + 90) % 360;
  final out = <Maneuver>[];
  var i = 1;
  while (i < track.length) {
    // cerca una finestra ≤ kManeuverWindowMs in cui l'heading cambia oltre soglia
    var j = i + 1;
    var found = -1;
    while (j < track.length &&
        track[j].tMs - track[i].tMs <= kManeuverWindowMs) {
      if (angleDiffDeg(hs[i], hs[j]) >= kManeuverHeadingDeg) {
        found = j;
      }
      j++;
    }
    if (found == -1) {
      i++;
      continue;
    }
    // estende fino a heading stabile (variazione <10° per punto)
    var end = found;
    while (end + 1 < track.length && angleDiffDeg(hs[end], hs[end + 1]) > 10) {
      end++;
    }
    final entry = _avgSpeed(track, i - 5, i);
    final exit = _avgSpeed(track, end + 1, end + 6);
    final midHeading = hs[i + (end - i) ~/ 2];
    final kind = angleDiffDeg(midHeading, windDeg) <= 90
        ? ManeuverKind.tack
        : ManeuverKind.gybe;
    out.add(Maneuver(
      tStartMs: track[i].tMs,
      tEndMs: track[end].tMs,
      kind: kind,
      success: entry > 0 && exit / entry >= kManeuverSuccessSpeedRatio,
      entrySpeedMs: entry,
      exitSpeedMs: exit,
    ));
    i = end + 6; // salta oltre la manovra e la finestra di uscita
  }
  return out;
}

/// VMG media verso il vento stimato, sui punti che navigano entro 75° dal
/// vento (bolina). Restituisce 0 se non c'è bolina nella traccia.
double upwindVmgMs(List<TrackPoint> track, double windDeg) {
  final hs = _headings(track);
  var sum = 0.0;
  var count = 0;
  for (var i = 1; i < track.length; i++) {
    if (track[i].speedMs < kMovingSpeedMs) continue;
    final toWind = angleDiffDeg(hs[i], windDeg);
    if (toWind <= 75) {
      sum += track[i].speedMs * cos(toWind * pi / 180);
      count++;
    }
  }
  return count == 0 ? 0 : sum / count;
}
