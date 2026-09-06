import 'dart:math';

import '../domain/track_point.dart';
import 'geo.dart';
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
    final List<double> headings = List<double>.filled(track.length, 0);
    var s = 0.0;
    var c = 0.0;
    var moving = 0;
    for (var i = 1; i < track.length; i++) {
      final double h = bearingDeg(
          track[i - 1].lat, track[i - 1].lon, track[i].lat, track[i].lon);
      headings[i] = h;
      if (track[i].speedMs < kMovingSpeedMs) continue;
      final double r = h * pi / 180;
      s += sin(2 * r);
      c += cos(2 * r);
      moving++;
    }
    if (headings.length > 1) headings[0] = headings[1];
    return TrackAnalysis._(
      track: track,
      headings: headings,
      travelAxisDeg: moving == 0 || (s == 0 && c == 0)
          ? null
          : ((atan2(s, c) / 2) * 180 / pi + 360) % 180,
      speed: computeSpeedStats(track),
    );
  }
}
