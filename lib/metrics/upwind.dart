import 'dart:math';

import '../domain/session_wind.dart';
import '../domain/track_point.dart';
import 'geo.dart';
import 'thresholds.dart';

/// Statistica di bolina della sessione: quanto il rider guadagna verso il
/// vento e con che angolo. Spec §3 la elenca fra le metriche Must del
/// wingfoil ("VMG/angolo al vento") e l'onboarding la promette
/// esplicitamente; finora esisteva solo come booleano interno (N223).
class UpwindStats {
  /// Componente della velocità diretta verso il vento, media sui punti di
  /// bolina (m/s).
  final double vmgMs;

  /// Angolo medio dal vento dei punti di bolina (gradi): il "quanto stretto
  /// punta" del rider. 40-45° è ottimo, oltre 60° è largo.
  final double avgAngleDeg;

  /// Velocità media **degli stessi punti** che producono [vmgMs]: è il
  /// riferimento corretto per l'efficienza, non la media di sessione (che
  /// include i bordi di lasco e rendeva l'efficienza strutturalmente bassa,
  /// N225).
  final double avgSpeedMs;

  /// Punti di bolina qualificanti (appartenenti a tratti sostenuti, non
  /// picchi isolati di rumore).
  final int pointCount;

  const UpwindStats({
    required this.vmgMs,
    required this.avgAngleDeg,
    required this.avgSpeedMs,
    required this.pointCount,
  });

  /// `vmg / velocità` sugli stessi punti: coincide con il coseno
  /// dell'angolo medio dal vento. 0,71 ≈ 45°, 0,50 ≈ 60°, 0,34 ≈ 70°.
  double get efficiency => avgSpeedMs <= 0 ? 0 : vmgMs / avgSpeedMs;

  Map<String, dynamic> toJson() => {
        'vmgMs': vmgMs,
        'avgAngleDeg': avgAngleDeg,
        'avgSpeedMs': avgSpeedMs,
        'pointCount': pointCount,
      };

  factory UpwindStats.fromJson(Map<String, dynamic> j) => UpwindStats(
        vmgMs: (j['vmgMs'] as num).toDouble(),
        avgAngleDeg: (j['avgAngleDeg'] as num).toDouble(),
        avgSpeedMs: (j['avgSpeedMs'] as num).toDouble(),
        pointCount: (j['pointCount'] as num).toInt(),
      );
}

/// Heading punto-a-punto (grado i = bearing da i-1 a i). Duplicato minimo di
/// quello di `maneuver_detector.dart`: E2.9 (motore in una passata sola) li
/// unifica.
List<double> _headings(List<TrackPoint> track) {
  final List<double> out = <double>[0];
  for (int i = 1; i < track.length; i++) {
    out.add(bearingDeg(
        track[i - 1].lat, track[i - 1].lon, track[i].lat, track[i].lon));
  }
  if (track.isNotEmpty) out[0] = out.length > 1 ? out[1] : 0;
  return out;
}

/// Statistica di bolina sui punti che navigano entro [kUpwindConeDeg] dal
/// vento **reale** [wind] e che appartengono a un tratto di almeno
/// [kMinUpwindRunPoints] punti consecutivi in cono.
///
/// Il vincolo sul tratto consecutivo è ciò che distingue un bordo di bolina
/// da un picco di rumore: con bordi al traverso e un jitter di heading di
/// ±20° (realistico a 1 Hz), i punti dentro il cono sono singoli e
/// alternati — sommati producevano una "bolina" inesistente e un falso
/// positivo strutturale (N225).
///
/// [excludeRanges] sono coppie `(tStartMs, tEndMs)` incluse, tipicamente le
/// finestre di manovra: una virata attraversa per definizione la prua
/// contro vento.
UpwindStats computeUpwindStats({
  required List<TrackPoint> track,
  required SessionWind wind,
  List<(int, int)> excludeRanges = const <(int, int)>[],
}) {
  final List<double> hs = _headings(track);
  final List<int> keep = <int>[];
  final List<int> run = <int>[];

  void flush() {
    if (run.length >= kMinUpwindRunPoints) keep.addAll(run);
    run.clear();
  }

  for (int i = 1; i < track.length; i++) {
    final TrackPoint p = track[i];
    final bool excluded =
        excludeRanges.any(((int, int) r) => p.tMs >= r.$1 && p.tMs <= r.$2);
    final bool qualifies = !excluded &&
        p.speedMs >= kMovingSpeedMs &&
        angleDiffDeg(hs[i], wind.fromDeg) <= kUpwindConeDeg;
    if (qualifies) {
      run.add(i);
    } else {
      flush();
    }
  }
  flush();

  if (keep.isEmpty) {
    return const UpwindStats(
        vmgMs: 0, avgAngleDeg: 0, avgSpeedMs: 0, pointCount: 0);
  }
  double vmgSum = 0;
  double angleSum = 0;
  double speedSum = 0;
  for (final int i in keep) {
    final double toWind = angleDiffDeg(hs[i], wind.fromDeg);
    vmgSum += track[i].speedMs * cos(toWind * pi / 180);
    angleSum += toWind;
    speedSum += track[i].speedMs;
  }
  final int n = keep.length;
  return UpwindStats(
    vmgMs: vmgSum / n,
    avgAngleDeg: angleSum / n,
    avgSpeedMs: speedSum / n,
    pointCount: n,
  );
}
