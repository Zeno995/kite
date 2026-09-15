import 'dart:math';

import '../domain/track_point.dart';
import 'maneuver_detector.dart' as maneuver_detector;
import 'speed_stats.dart';
import 'thresholds.dart';

/// Tutto ciò che si ricava dalla sola traccia, calcolato una volta sola e
/// passato ai detector.
///
/// Prima gli heading punto-punto (una `bearingDeg` trigonometrica per
/// punto) venivano ricalcolati quattro volte per ogni `analyzeSession` —
/// dentro `detectManeuvers`, dentro `estimateTravelAxisDeg` chiamata da
/// essa, di nuovo in `detectIssues` e ancora nella statistica di bolina — e
/// `computeSpeedStats` due volte (N266).
///
/// **Review round 1 (rilievo 1):** la prima versione di questo file non
/// chiamava `headings()` — la riscriveva riga per riga (stessa `bearingDeg`,
/// stesso ciclo), duplicando esattamente il pericolo descritto dal dartdoc di
/// `headings()` in `maneuver_detector.dart`: due definizioni dello stesso
/// calcolo in due file, senza un test di parità, si sarebbero potute
/// correggere una sola per volta e far divergere in silenzio manovre e
/// bolina. `TrackAnalysis.of` ora chiama quella funzione (import con prefisso
/// per non entrare in conflitto col campo `headings` di questa classe): un
/// fix al bearing applicato lì si vede automaticamente qui, e
/// `test/metrics/track_analysis_test.dart` blocca una ri-divergenza futura
/// con un test di parità esplicito.
class TrackAnalysis {
  const TrackAnalysis._({
    required this.track,
    required this.headings,
    required this.travelAxisDeg,
    required this.speed,
  });

  final List<TrackPoint> track;

  /// Heading punto-a-punto: `headings[i]` = bearing da `i-1` a `i`
  /// (`headings[0]` replica `headings[1]`, come prima).
  final List<double> headings;

  /// Asse dominante di navigazione in [0, 180), col metodo dell'angolo
  /// doppio. `null` quando nessun punto supera [kMovingSpeedMs]: prima in
  /// quel caso si restituiva `0`, indistinguibile da un asse nord-sud reale.
  final double? travelAxisDeg;

  final SpeedStats speed;

  factory TrackAnalysis.of(List<TrackPoint> track) {
    // `headings()` di maneuver_detector.dart: nessuna seconda `bearingDeg`
    // per punto qui (review round 1, rilievo 1 — vedi dartdoc sopra).
    final List<double> hs = maneuver_detector.headings(track);
    var s = 0.0;
    var c = 0.0;
    var moving = 0;
    for (var i = 1; i < track.length; i++) {
      if (track[i].speedMs < kMovingSpeedMs) continue;
      final double r = hs[i] * pi / 180;
      s += sin(2 * r);
      c += cos(2 * r);
      moving++;
    }
    return TrackAnalysis._(
      track: track,
      headings: hs,
      travelAxisDeg: moving == 0 || (s == 0 && c == 0)
          ? null
          : ((atan2(s, c) / 2) * 180 / pi + 360) % 180,
      speed: computeSpeedStats(track),
    );
  }
}
