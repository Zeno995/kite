/// Geometria condivisa dalle due mappe traccia (Session detail 3.1 e la card
/// "ultima sessione" della Home). Puro Dart, nessuna dipendenza da Flutter:
/// serve a togliere dal `paint()` il lavoro O(N) e O(J×N) che N254 misura
/// (10.800 punti, 20 salti → 2,7 ms per frame di solo calcolo).
library;

import '../../domain/jump.dart';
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

/// Punti di stacco dei salti, cercati **sulla traccia intera** e non su quella
/// sottocampionata da [subsampleTrack].
///
/// Fix round 1 (review E6.10): agganciare i pallini alla polilinea disegnata
/// li spostava fino a mezzo passo di campionamento. Su 2 h a 1 Hz ridotte a
/// 400 punti il passo è 18 s: ±9 s, cioè ~100 m a 12 m/s, ~10–20 px su un
/// plate da 170 px (peggio sulla Home, che campiona a 200). Una polilinea si
/// può semplificare senza perdite visibili, la posizione di un marker
/// fattuale no: l'indice si calcola sempre su [track] completa, poi il punto
/// risultante viene proiettato con la stessa proiezione della polilinea.
///
/// Costo O(J·log N) una volta sola, non per frame. I salti fuori da una
/// traccia vuota vengono semplicemente omessi (nessun marker inventato).
List<TrackPoint> jumpTakeoffPoints(List<TrackPoint> track, List<Jump> jumps) {
  if (track.isEmpty || jumps.isEmpty) return const <TrackPoint>[];
  return <TrackPoint>[
    for (final Jump jump in jumps) track[nearestTrackIndex(track, jump.tTakeoffMs)],
  ];
}
