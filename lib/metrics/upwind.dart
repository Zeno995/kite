import 'dart:math';

import '../domain/session_wind.dart';
import '../domain/track_point.dart';
import 'geo.dart';
import 'maneuver_detector.dart';
import 'thresholds.dart';
import 'track_analysis.dart';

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

  /// La statistica poggia su abbastanza punti di bolina ([kMinUpwindPoints])
  /// da essere presentabile come misura. È l'unica soglia di onestà della
  /// bolina, e vale insieme per la persistenza (`metrics_engine.dart`) e per
  /// la UI (`session_detail_screen.dart`): finché viveva dentro il widget, il
  /// blob persistito e sincronizzato poteva contenere una VMG che l'app si
  /// rifiutava di mostrare (fix round 1 di E2.8).
  bool get isReliable => pointCount >= kMinUpwindPoints;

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
  TrackAnalysis? analysis,
}) {
  // Stessa geometria delle manovre, per costruzione: l'heading è quello di
  // `maneuver_detector.headings` (fix round 1 — la copia locale poteva
  // divergere da una correzione al bearing applicata a un file solo).
  // E2.9: quando il chiamante passa l'analisi già fatta la riusa, fondendo
  // le due passate in una sola per sessione (N266).
  final List<double> hs = analysis?.headings ?? headings(track);
  final List<int> keep = <int>[];
  final List<int> run = <int>[];

  // Maschera booleana costruita una volta, invece di scorrere tutte le
  // finestre di manovra per ogni punto (O(N×M) → O(N + M log M), N266).
  final List<bool> excluded = List<bool>.filled(track.length, false);
  if (excludeRanges.isNotEmpty) {
    final List<(int, int)> ranges = List<(int, int)>.of(excludeRanges)
      ..sort((a, b) => a.$1.compareTo(b.$1));
    var r = 0;
    for (var i = 0; i < track.length; i++) {
      final int t = track[i].tMs;
      while (r < ranges.length && ranges[r].$2 < t) {
        r++;
      }
      if (r < ranges.length && t >= ranges[r].$1) excluded[i] = true;
    }
  }

  void flush() {
    if (run.length >= kMinUpwindRunPoints) keep.addAll(run);
    run.clear();
  }

  for (int i = 1; i < track.length; i++) {
    final TrackPoint p = track[i];
    final bool qualifies = !excluded[i] &&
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
