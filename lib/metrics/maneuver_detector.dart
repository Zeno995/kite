import 'dart:math';

import '../domain/maneuver.dart';
import '../domain/session_wind.dart';
import '../domain/track_point.dart';
import 'geo.dart';
import 'thresholds.dart';
import 'track_analysis.dart';

/// La direzione del vento **non** si stima dalla traccia: arriva dal
/// forecast dello spot all'ora della sessione (`SessionWind`, E1.10 +
/// `metrics/wind.dart`). Senza vento le manovre vengono rilevate lo stesso
/// — sono virate osservate — ma restano senza etichetta tack/gybe (N222).

/// Heading punto-a-punto della traccia (grado i = bearing da i-1 a i).
///
/// Pubblica perché `upwind.dart` misura la bolina sugli **stessi** heading su
/// cui questo file rileva le manovre: due definizioni di heading in due file
/// diversi si sarebbero potute correggere una sola per volta, facendo
/// divergere in silenzio manovre e bolina (fix round 1 di E2.8). E2.9
/// (motore in una passata sola) elimina anche la doppia chiamata.
List<double> headings(List<TrackPoint> track) {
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
  final hs = headings(track);
  for (var i = 1; i < track.length; i++) {
    if (track[i].speedMs < kMovingSpeedMs) continue;
    final h = hs[i] * pi / 180;
    s += sin(2 * h);
    c += cos(2 * h);
  }
  if (s == 0 && c == 0) return 0;
  return ((atan2(s, c) / 2) * 180 / pi + 360) % 180;
}

/// Media della velocità dei soli punti **in movimento** nell'intervallo
/// [from, to) (estremo escluso). `null` quando l'intervallo non contiene
/// punti in movimento: una finestra vuota (manovra che arriva a fine
/// traccia) o tutta ferma (rider che si ferma subito dopo l'ultima virata)
/// non ha una velocità media, e restituire 0 marcava per sempre come
/// "fallita" una manovra riuscita (A52).
double? _avgMovingSpeed(List<TrackPoint> track, int from, int to) {
  var sum = 0.0;
  var count = 0;
  for (var i = max(0, from); i < min(track.length, to); i++) {
    if (track[i].speedMs < kMovingSpeedMs) continue;
    sum += track[i].speedMs;
    count++;
  }
  return count == 0 ? null : sum / count;
}

/// Vero se, a partire da [k], l'heading resta entro [kHeadingStableDeg] per
/// [kManeuverStablePoints] punti consecutivi: è così che si riconosce il
/// bordo nuovo dopo la rotazione. Guardare il solo delta punto-punto (come
/// prima) chiudeva la manovra al primo punto di una virata lenta (N224).
/// A meno di [kManeuverStablePoints] punti dalla fine della traccia non c'è
/// abbastanza materiale per dichiarare la stabilità: `false`, e sarà il
/// chiamante a chiudere la manovra sull'ultimo punto.
bool _isStableFrom(List<double> hs, int k) {
  final int last = k + kManeuverStablePoints - 1;
  if (last >= hs.length) return false;
  for (var m = k + 1; m <= last; m++) {
    if (angleDiffDeg(hs[k], hs[m]) > kHeadingStableDeg) return false;
  }
  return true;
}

List<Maneuver> detectManeuvers(
  List<TrackPoint> track, {
  SessionWind? wind,
  TrackAnalysis? analysis,
}) {
  if (track.length < 12) return const [];
  // E2.9: quando il chiamante ha già calcolato headings/asse per l'intera
  // sessione (`TrackAnalysis`), li riusa invece di ricalcolarli (N266).
  final List<double> hs = analysis?.headings ?? headings(track);
  final List<Maneuver> out = <Maneuver>[];
  var i = 1;
  while (i < track.length) {
    // A14: da fermo l'heading è puro rumore GPS (la posizione oscilla di
    // qualche metro fra un fix e l'altro e il bearing salta di 180°). Un
    // punto sotto la soglia di movimento non può aprire una manovra.
    if (track[i].speedMs < kMovingSpeedMs) {
      i++;
      continue;
    }
    // cerca, in una finestra ≤ kManeuverWindowMs, il primo punto in
    // movimento in cui l'heading si è spostato oltre soglia rispetto a
    // track[i]
    var found = -1;
    for (var j = i + 1;
        j < track.length && track[j].tMs - track[i].tMs <= kManeuverWindowMs;
        j++) {
      if (track[j].speedMs < kMovingSpeedMs) continue;
      if (angleDiffDeg(hs[i], hs[j]) >= kManeuverHeadingDeg) {
        found = j;
        break; // prima soglia superata, non l'ultima: evita finestre gonfiate
      }
    }
    if (found == -1) {
      i++;
      continue;
    }
    // N224: l'inizio è il primo punto che ha lasciato l'heading di entrata,
    // misurato sulla rotazione CUMULATA rispetto a hs[i] — in una virata
    // lenta il delta punto-punto non supera mai kHeadingStableDeg e il
    // vecchio criterio faceva coincidere inizio e fine (durata zero).
    var start = found;
    for (var k = i + 1; k <= found; k++) {
      if (angleDiffDeg(hs[i], hs[k]) > kHeadingStableDeg) {
        start = k;
        break;
      }
    }
    // La manovra finisce dove il rider ritrova un bordo dritto, oppure dove
    // si ferma (dopo, l'heading è di nuovo solo rumore).
    var end = track.length - 1;
    for (var k = found; k < track.length; k++) {
      if (track[k].speedMs < kMovingSpeedMs) {
        end = max(start, k - 1);
        break;
      }
      if (_isStableFrom(hs, k)) {
        end = k;
        break;
      }
    }
    if (track[end].tMs - track[start].tMs < kManeuverMinDurationMs) {
      i = found + 1;
      continue;
    }
    final double? entry =
        _avgMovingSpeed(track, start - kManeuverSpeedWindowPoints, start);
    final double? exit =
        _avgMovingSpeed(track, end + 1, end + 1 + kManeuverSpeedWindowPoints);
    if (entry == null) {
      // nessuna velocità di ingresso misurata: non è una manovra osservata
      i = end + kManeuverSkipPoints;
      continue;
    }
    final double midHeading = hs[start + (end - start) ~/ 2];
    // Senza vento noto non si etichetta.
    final ManeuverKind? kind =
        wind == null ? null : _kindFor(midHeading, wind);
    // due manovre non possono sovrapporsi: se il salto di ricerca non è
    // bastato (traccia irregolare) la seconda è lo stesso evento
    if (out.isEmpty || track[start].tMs > out.last.tEndMs) {
      out.add(Maneuver(
        tStartMs: track[start].tMs,
        tEndMs: track[end].tMs,
        kind: kind,
        success:
            exit == null ? null : exit / entry >= kManeuverSuccessSpeedRatio,
        entrySpeedMs: entry,
        exitSpeedMs: exit,
      ));
    }
    i = end + kManeuverSkipPoints; // salta oltre la manovra e la sua uscita
  }
  return out;
}

/// Tack = la prua attraversa il settore da cui viene il vento; gybe = il
/// settore opposto.
ManeuverKind _kindFor(double midHeading, SessionWind wind) =>
    angleDiffDeg(midHeading, wind.fromDeg) <= 90
        ? ManeuverKind.tack
        : ManeuverKind.gybe;

/// Etichetta tack/gybe **le manovre già rilevate**, senza rilevarle di
/// nuovo: usa lo stesso heading centrale di [detectManeuvers] (il bearing a
/// metà della finestra della manovra sulla stessa traccia) e restituisce
/// copie in cui cambia solo `kind`.
///
/// Serve al percorso in cui il vento arriva **dopo** l'ingest
/// (`SessionEnricher` → `relabelWithWind`): lì la traccia disponibile è
/// quella persistita, arrotondata da `encodeTrackCompact` a 6 decimali di
/// lat/lon e 2 di velocità. Rilanciare `detectManeuvers` su quell'input
/// arrotondato poteva restituire manovre diverse da quelle salvate —
/// conteggio, `tStartMs`/`tEndMs` ed `success` compresi — e le issue già
/// scritte (ancorate ai tMs delle manovre originali) sarebbero rimaste
/// appese al nulla. Qui i tempi e l'esito misurati all'ingest restano
/// intoccati per costruzione (N222, fix round 1).
///
/// `kind` resta `null` per una manovra i cui tMs non trovano più nessun
/// punto nella traccia (traccia riscritta o troncata): un'etichetta
/// indovinata sarebbe peggio di nessuna etichetta.
List<Maneuver> labelManeuvers({
  required List<Maneuver> maneuvers,
  required List<TrackPoint> track,
  required SessionWind wind,
}) {
  if (maneuvers.isEmpty) return const <Maneuver>[];
  final List<double> hs = headings(track);
  final List<Maneuver> out = <Maneuver>[];
  // Le manovre sono ordinate e non si sovrappongono: un cursore solo basta
  // per tutte, senza riscandire la traccia una volta per manovra.
  var cursor = 0;
  for (final Maneuver m in maneuvers) {
    while (cursor < track.length && track[cursor].tMs < m.tStartMs) {
      cursor++;
    }
    var end = cursor - 1;
    for (var i = cursor; i < track.length && track[i].tMs <= m.tEndMs; i++) {
      end = i;
    }
    out.add(
      end < cursor
          ? m.withKind(null)
          : m.withKind(_kindFor(hs[cursor + (end - cursor) ~/ 2], wind)),
    );
    cursor = end < cursor ? cursor : end;
  }
  return out;
}
