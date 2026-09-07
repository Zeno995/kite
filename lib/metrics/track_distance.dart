import '../domain/track_point.dart';
import 'geo.dart';
import 'thresholds.dart';

/// Un fix entra nel calcolo della distanza solo se supera lo stesso filtro
/// punto-punto di `cleanTrack`: accuratezza **nota** ed entro
/// [kMaxGpsAccuracyM] (`accuracyM == null` è il modo in cui il producer
/// codifica `horizontalAccuracy < 0`, cioè una coordinata non valida —
/// `LocationSampleMapper.map`), velocità nel dominio fisico.
///
/// Ripeterlo qui serve a due cose: la distanza non cambia a seconda che il
/// chiamante abbia già ripulito la traccia, e il watch — che non ha
/// `cleanTrack`, perché i fix gli arrivano dal mapper senza filtro di
/// accuratezza — può applicare la stessa identica regola in
/// `DistanceAccumulator`.
bool usableForDistance(TrackPoint p) =>
    p.accuracyM != null &&
    p.accuracyM! <= kMaxGpsAccuracyM &&
    p.speedMs >= 0 &&
    p.speedMs <= kMaxPlausibleSpeedMs;

/// Il segmento fra due fix utilizzabili conta solo se il tempo avanza, il buco
/// resta entro [kMaxSampleGapMs] (A53: oltre, del tratto non si sa nulla) e il
/// rider si stava muovendo (A54: da fermo lo spostamento fra due fix è jitter
/// GPS a 1 Hz, che sommato per tutta una pausa a riva vale chilometri mai
/// percorsi — e quel numero finisce nel tile distanza e nel backend community,
/// `sync_api.dart` `distance_m`).
///
/// **È il predicato unico dell'intervallo misurato**, non solo della distanza:
/// `computeSpeedStats` lo usa anche per accreditare `movingTimeS`. Distanza e
/// tempo in movimento sono due letture dello stesso intervallo, quindi devono
/// includerne ed escluderne esattamente gli stessi; cambiare la regola qui le
/// aggiorna insieme (guardia: `speed_stats_test.dart`, «movingTimeS e
/// distanceM contano esattamente gli stessi segmenti»).
bool distanceSegmentCounts(TrackPoint a, TrackPoint b) {
  final int dtMs = b.tMs - a.tMs;
  return dtMs > 0 && dtMs <= kMaxSampleGapMs && b.speedMs >= kMovingSpeedMs;
}

/// Distanza percorsa: somma degli archi haversine fra fix consecutivi
/// utilizzabili, saltando i segmenti che scavalcano un dropout GPS o un fermo.
/// Un fix scartato non spezza la catena: l'ancora resta l'ultimo fix buono.
///
/// È la regola unica della distanza, condivisa con il watch
/// (`ios/KiteWatchCore/Sources/KiteWatchCore/DistanceAccumulator.swift`): i due
/// motori sono verificati sugli stessi byte da
/// `test/fixtures/cross/gps_dropout_track.json` (N165). Cambiarla qui senza
/// cambiarla lì fa fallire i due test gemelli.
double trackDistanceM(List<TrackPoint> track) {
  double total = 0;
  TrackPoint? last;
  for (final TrackPoint p in track) {
    if (!usableForDistance(p)) continue;
    if (last != null && distanceSegmentCounts(last, p)) {
      total += haversineM(last.lat, last.lon, p.lat, p.lon);
    }
    last = p;
  }
  return total;
}
