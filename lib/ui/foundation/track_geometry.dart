/// Geometria condivisa dalle due mappe traccia (Session detail 3.1 e la card
/// "ultima sessione" della Home). Puro Dart, nessuna dipendenza da Flutter:
/// serve a togliere dal `paint()` il lavoro O(N) e O(J×N) che N254 misura
/// (10.800 punti, 20 salti → 2,7 ms per frame di solo calcolo).
library;

import '../../domain/track_point.dart';

/// Al massimo [maxPoints] punti, equispaziati per indice, con primo e ultimo
/// sempre conservati. Un plate da 170px non può mostrare più dettaglio di
/// così — sotto i ~400 segmenti la polilinea è già più densa dei pixel
/// disponibili — quindi il taglio non nasconde nulla di visibile; non è una
/// semplificazione dei dati (le metriche non passano di qui), solo del
/// disegno.
List<TrackPoint> subsampleTrack(List<TrackPoint> track, {int maxPoints = 400}) {
  if (maxPoints < 2 || track.length <= maxPoints) return track;
  final int last = track.length - 1;
  return <TrackPoint>[
    for (int i = 0; i < maxPoints - 1; i++) track[(i * last) ~/ (maxPoints - 1)],
    track[last],
  ];
}

/// Indice del punto con [TrackPoint.tMs] più vicino a [tMs], via ricerca
/// binaria: la traccia è ordinata per tempo per costruzione (l'ingest la
/// scrive in ordine di campionamento). Sostituisce il `reduce` lineare che
/// ogni salto ripeteva su tutta la traccia. `-1` su traccia vuota.
int nearestTrackIndex(List<TrackPoint> track, int tMs) {
  if (track.isEmpty) return -1;
  int lo = 0;
  int hi = track.length - 1;
  while (lo < hi) {
    final int mid = lo + (hi - lo) ~/ 2;
    if (track[mid].tMs < tMs) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  if (lo > 0 && (track[lo - 1].tMs - tMs).abs() <= (track[lo].tMs - tMs).abs()) {
    return lo - 1;
  }
  return lo;
}
