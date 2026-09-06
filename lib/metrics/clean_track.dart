import '../domain/track_point.dart';
import 'geo.dart';
import 'thresholds.dart';

/// Pulisce la traccia GPS prima di qualunque metrica.
///
/// Tre passate, in quest'ordine:
/// 1. **scarto dei fix non utilizzabili** — accuratezza assente o oltre
///    soglia, velocità negativa o impossibile. `accuracyM == null` NON è
///    "il watch non l'ha detto": è il valore con cui il producer codifica
///    `CLLocation.horizontalAccuracy < 0`, cioè "questa coordinata non è
///    valida" (`LocationProvider.swift:47`, `LocationSampleMapper.map`);
/// 2. **plausibilità geometrica** — uno spostamento che implicherebbe più di
///    [kMaxPlausibleSpeedMs] rispetto all'ultimo punto *tenuto* è un salto di
///    posizione, non un tratto percorso; stesso trattamento per un orologio
///    fermo o che va all'indietro;
/// 3. **filtro mediano a finestra 3 sulla velocità**, applicato a TUTTI i
///    punti, bordi compresi: sui due estremi la finestra è quella "spostata"
///    (`[p0,p1,p2]` e `[pn-3,pn-2,pn-1]`). Replicare il punto di bordo
///    (`[p0,p0,p1]`) non servirebbe a niente — la mediana di `[30,30,10]` è
///    ancora 30, cioè lo spike sopravvivrebbe esattamente come prima.
List<TrackPoint> cleanTrack(List<TrackPoint> raw) {
  final List<TrackPoint> plausible = <TrackPoint>[];
  for (final TrackPoint p in raw) {
    final double? accuracyM = p.accuracyM;
    if (accuracyM == null || accuracyM > kMaxGpsAccuracyM) continue;
    if (p.speedMs < 0 || p.speedMs > kMaxPlausibleSpeedMs) continue;
    if (plausible.isNotEmpty) {
      final TrackPoint prev = plausible.last;
      final int dtMs = p.tMs - prev.tMs;
      if (dtMs <= 0) continue;
      final double stepM = haversineM(prev.lat, prev.lon, p.lat, p.lon);
      if (stepM / (dtMs / 1000) > kMaxPlausibleSpeedMs) continue;
    }
    plausible.add(p);
  }
  if (plausible.length < 3) return plausible;

  final int last = plausible.length - 1;
  final List<TrackPoint> out = <TrackPoint>[];
  for (var i = 0; i <= last; i++) {
    final int centre = i == 0 ? 1 : (i == last ? last - 1 : i);
    final List<double> window = <double>[
      plausible[centre - 1].speedMs,
      plausible[centre].speedMs,
      plausible[centre + 1].speedMs,
    ]..sort();
    out.add(plausible[i].copyWith(speedMs: window[1]));
  }
  return out;
}
