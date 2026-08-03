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

/// Media velocità dei punti nell'intervallo [from, to) (estremo to escluso).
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
    // cerca, in una finestra ≤ kManeuverWindowMs, il primo punto in cui
    // l'heading si è spostato oltre soglia rispetto a track[i]
    var j = i + 1;
    var found = -1;
    while (j < track.length &&
        track[j].tMs - track[i].tMs <= kManeuverWindowMs) {
      if (angleDiffDeg(hs[i], hs[j]) >= kManeuverHeadingDeg) {
        found = j;
        break; // prima soglia superata, non l'ultima: evita finestre gonfiate
      }
      j++;
    }
    if (found == -1) {
      i++;
      continue;
    }
    // l'inizio reale della manovra è il primo punto (i, found] in cui
    // l'heading punto-punto rompe la stabilità del bordo dritto, non track[i]
    // stesso (che è solo il punto da cui è partita la ricerca della soglia)
    var start = found;
    for (var k = i + 1; k <= found; k++) {
      if (angleDiffDeg(hs[k - 1], hs[k]) > kHeadingStableDeg) {
        start = k;
        break;
      }
    }
    // estende fino a heading stabile (variazione ≤ kHeadingStableDeg per punto)
    var end = start;
    while (end + 1 < track.length &&
        angleDiffDeg(hs[end], hs[end + 1]) > kHeadingStableDeg) {
      end++;
    }
    final entry = _avgSpeed(
        track, start - kManeuverSpeedWindowPoints, start);
    final exit = _avgSpeed(
        track, end + 1, end + 1 + kManeuverSpeedWindowPoints);
    final midHeading = hs[start + (end - start) ~/ 2];
    // LIMITE NOTO: vedi commento di modulo sopra (vento a meno di 180°).
    final kind = angleDiffDeg(midHeading, windDeg) <= 90
        ? ManeuverKind.tack
        : ManeuverKind.gybe;
    out.add(Maneuver(
      tStartMs: track[start].tMs,
      tEndMs: track[end].tMs,
      kind: kind,
      success: entry > 0 && exit / entry >= kManeuverSuccessSpeedRatio,
      entrySpeedMs: entry,
      exitSpeedMs: exit,
    ));
    i = end + kManeuverSkipPoints; // salta oltre la manovra e la finestra di uscita
  }
  return out;
}

/// Media VMG di bolina e numero di punti qualificanti che l'hanno prodotta.
typedef UpwindVmgStats = ({double vmgMs, int count});

/// VMG media verso il vento stimato e numero di punti qualificanti, sui
/// punti che navigano entro kUpwindConeDeg° dal vento (bolina) e che non
/// cadono in nessuno dei [excludeRanges] (coppie [tStartMs, tEndMs] incluse,
/// tipicamente le finestre di manovra: le virate lente attraversano per
/// definizione la prua contro vento e sporcherebbero altrimenti la
/// statistica di bolina "vera"). vmgMs è 0 se non ci sono punti qualificanti.
UpwindVmgStats upwindVmgStats(
  List<TrackPoint> track,
  double windDeg, {
  List<(int, int)> excludeRanges = const [],
}) {
  final hs = _headings(track);
  var sum = 0.0;
  var count = 0;
  for (var i = 1; i < track.length; i++) {
    if (track[i].speedMs < kMovingSpeedMs) continue;
    final tMs = track[i].tMs;
    if (excludeRanges.any((r) => tMs >= r.$1 && tMs <= r.$2)) continue;
    final toWind = angleDiffDeg(hs[i], windDeg);
    if (toWind <= kUpwindConeDeg) {
      sum += track[i].speedMs * cos(toWind * pi / 180);
      count++;
    }
  }
  return (vmgMs: count == 0 ? 0 : sum / count, count: count);
}

/// VMG media verso il vento stimato, sui punti che navigano entro
/// kUpwindConeDeg° dal vento (bolina). Restituisce 0 se non c'è bolina
/// nella traccia. Scorciatoia su [upwindVmgStats] per i chiamanti che non
/// necessitano del conteggio dei punti.
double upwindVmgMs(List<TrackPoint> track, double windDeg) =>
    upwindVmgStats(track, windDeg).vmgMs;
