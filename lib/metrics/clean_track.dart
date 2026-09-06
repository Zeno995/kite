import '../domain/track_point.dart';
import 'geo.dart';
import 'thresholds.dart';

/// Quanti punti consecutivi — coerenti fra loro — devono risultare
/// inconciliabili con l'ultimo punto tenuto prima di concludere che il fix
/// sbagliato è l'ancora, non i punti.
///
/// Serve contro l'avvelenamento dell'ancora: il primo punto di una traccia
/// non è validato contro nessuno (non ha un predecessore), e un fix in cache
/// arriva in testa proprio come un punto buono — `LocationProvider.swift:45`
/// lo clampa a `tMs = 0` e la riga 46 trasforma `speed == -1` in `0`, quindi
/// passa sia il gate di accuratezza sia quello di velocità. Senza re-ancoraggio
/// ogni punto reale successivo verrebbe scartato finché `stepM/dt` non scende
/// sotto [kMaxPlausibleSpeedMs]: con una cache a 2 km sono ~55 s di traccia
/// persi in silenzio, a 20 km ~500 s.
///
/// 3 è il compromesso: un solo outlier isolato (il caso comune) continua a
/// essere scartato senza toccare l'ancora, mentre l'ancora avvelenata viene
/// smontata dopo aver perso al massimo 2 punti reali. La coerenza reciproca
/// fra i punti scartati è richiesta: tre fix sparsi e incompatibili anche fra
/// loro non sono "la traccia vera contro un'ancora sbagliata", sono rumore.
const int _kAnchorRejectStreak = 3;

/// Vero se lo spostamento [from] → [to] è compatibile con
/// [kMaxPlausibleSpeedMs]. Falso anche a orologio fermo o all'indietro
/// (`dtMs <= 0`): niente divisione per zero, nessun punto raggiungibile.
bool _reachable(TrackPoint from, TrackPoint to) {
  final int dtMs = to.tMs - from.tMs;
  if (dtMs <= 0) return false;
  final double stepM = haversineM(from.lat, from.lon, to.lat, to.lon);
  return stepM / (dtMs / 1000) <= kMaxPlausibleSpeedMs;
}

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
///    fermo o che va all'indietro. L'ancora però non è infallibile: dopo
///    [_kAnchorRejectStreak] scarti consecutivi e coerenti fra loro è
///    l'ancora a essere il fix sbagliato, viene rimossa e il punto corrente
///    viene rivalidato contro quella precedente (o accettato, se non ce n'è
///    più nessuna);
/// 3. **filtro mediano a finestra 3 sulla velocità**, applicato a TUTTI i
///    punti, bordi compresi: sui due estremi la finestra è quella "spostata"
///    (`[p0,p1,p2]` e `[pn-3,pn-2,pn-1]`). Replicare il punto di bordo
///    (`[p0,p0,p1]`) non servirebbe a niente — la mediana di `[30,30,10]` è
///    ancora 30, cioè lo spike sopravvivrebbe esattamente come prima.
List<TrackPoint> cleanTrack(List<TrackPoint> raw) {
  final List<TrackPoint> plausible = <TrackPoint>[];
  // Ultimo punto scartato dal gate geometrico e lunghezza della serie di
  // scarti consecutivi coerenti fra loro (candidata "traccia vera").
  TrackPoint? rejected;
  int rejectStreak = 0;
  for (final TrackPoint p in raw) {
    final double? accuracyM = p.accuracyM;
    if (accuracyM == null || accuracyM > kMaxGpsAccuracyM) continue;
    if (p.speedMs < 0 || p.speedMs > kMaxPlausibleSpeedMs) continue;
    if (plausible.isNotEmpty) {
      final TrackPoint anchor = plausible.last;
      final int dtMs = p.tMs - anchor.tMs;
      // Orologio fermo o all'indietro: è il timestamp a essere inutilizzabile,
      // non l'ancora — lo scarto non entra nella serie.
      if (dtMs <= 0) continue;
      if (!_reachable(anchor, p)) {
        rejectStreak =
            (rejected != null && _reachable(rejected, p)) ? rejectStreak + 1 : 1;
        rejected = p;
        if (rejectStreak < _kAnchorRejectStreak) continue;
        // L'ancora è l'outlier: la si rimuove e si riparte da [p], rivalidato
        // contro il punto tenuto precedente se esiste.
        plausible.removeLast();
        rejected = null;
        rejectStreak = 0;
        if (plausible.isNotEmpty && !_reachable(plausible.last, p)) continue;
      }
    }
    plausible.add(p);
    rejected = null;
    rejectStreak = 0;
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
