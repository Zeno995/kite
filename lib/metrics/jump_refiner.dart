import 'dart:math';

import '../domain/imu_window.dart';
import '../domain/jump.dart';
import '../domain/track_point.dart';
import 'imu_index.dart';
import 'thresholds.dart';

/// Durata coperta da una finestra IMU: `[tMs, tMs + _windowSpanMs)`
/// (`ImuAggregator.swift` emette `tMs = secondo * 1000`).
const int _windowSpanMs = 1000;

/// Inizio del secondo che contiene [tMs].
int _windowStart(int tMs) => (tMs ~/ 1000) * 1000;

/// Altezza di una parabola con [airtimeMs] di volo: `h = g·t²/8`. Stima
/// indipendente dal barometro, usata come secondo termine della fusione e
/// come base del tetto di plausibilità.
double ballisticHeightM(int airtimeMs) {
  if (airtimeMs <= 0) return 0;
  final double t = airtimeMs / 1000;
  return kGravityMs2 * t * t / 8;
}

/// Tetto di plausibilità dell'altezza per un salto con [airtimeMs] di volo
/// misurato. La base non è `ballisticHeightM(airtimeMs)` ma la balistica del
/// **volo massimo compatibile con la misura**: `airtimeMs` conta solo la
/// caduta libera e fra lo spike di stacco e il suo inizio c'è una latenza non
/// misurata fino a [kJumpFreefallLatencyMaxMs] (vedi «Ancora temporale» nel
/// doc di [refineJumps]). Un tetto sul solo `airtimeMs` troncherebbe i salti
/// corti veri: cfr. il doc di [kJumpMaxBallisticRatio].
double _plausibleCeilingM(int airtimeMs) =>
    kJumpMaxBallisticRatio * ballisticHeightM(airtimeMs + kJumpFreefallLatencyMaxMs);

/// Velocità GPS più vicina a [tMs], se esiste un fix entro
/// [kJumpTakeoffSpeedWindowMs]; `null` se la traccia non dice nulla su quel
/// momento.
///
/// [track] è ordinata per `tMs` (garanzia di `cleanTrack`, come già assume
/// `ImuIndex`): qui basta una ricerca binaria del punto d'inserimento e il
/// confronto dei due vicini, invece di scorrere l'intera traccia per ogni
/// candidato. Con 22 salti su ~11.000 punti lo scan lineare valeva ~240k
/// iterazioni a sessione — lo stesso ordine di grandezza degli scan IMU che
/// questo task ha indicizzato altrove (review round 1, rilievo 3: N266
/// dichiarava chiuso anche questo file, ma lo lasciava O(J×N)).
double? _speedNear(List<TrackPoint> track, int tMs) {
  if (track.isEmpty) return null;
  var lo = 0;
  var hi = track.length;
  while (lo < hi) {
    final int mid = (lo + hi) >> 1;
    if (track[mid].tMs < tMs) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  // `lo` è il primo indice con `tMs` ≥ del cercato (o `track.length` se
  // nessuno): il vicino più prossimo è lì o subito prima. Il confronto
  // sinistra-poi-destra con `<` stretto riproduce, a parità di distanza,
  // la stessa scelta del vecchio scan in ordine crescente (primo trovato
  // vince).
  double? speedMs;
  int bestDeltaMs = kJumpTakeoffSpeedWindowMs + 1;
  for (final int i in <int>[lo - 1, lo]) {
    if (i < 0 || i >= track.length) continue;
    final int delta = (track[i].tMs - tMs).abs();
    if (delta < bestDeltaMs) {
      bestDeltaMs = delta;
      speedMs = track[i].speedMs;
    }
  }
  return bestDeltaMs <= kJumpTakeoffSpeedWindowMs ? speedMs : null;
}

/// Raffina i salti rilevati on-device dal watch usando le finestre IMU/baro.
///
/// **Ancora temporale (leggere prima di usare `airtimeMs` come durata).**
/// Dal contratto del watch (`JumpDetector.swift`, N227) `airtimeMs` è il solo
/// tempo di volo — dal primo campione in caduta libera all'atterraggio —
/// mentre `tTakeoffMs` è l'istante dello spike di stacco. Fra i due c'è la
/// latenza spike→freefall (0…`jumpFreefallWindowMs` = 500 ms, tipicamente
/// 100-400), che non è misurata e non viaggia nel payload. Quindi:
///
///     tTakeoffMs + airtimeMs  ==  istante di atterraggio − latenza
///
/// cioè un **limite inferiore** dell'atterraggio, non l'atterraggio: qui la
/// variabile si chiama `landingAtLeastMs` proprio perché nessun consumatore
/// possa scambiarla per l'istante d'impatto, e il vincolo resta finché il
/// payload non porta l'istante di freefall (`schemaVersion 2`, fuori da E3).
/// Ogni finestra costruita su quell'espressione parte troppo presto; le due
/// difese sono la finestra di atterraggio che non contiene mai il secondo
/// dello stacco (A51, chiuso in questo task) e, quando quel vincolo non lascia
/// nessuna finestra, il fallback sulla misura on-device a 50 Hz.
///
/// Tutte le selezioni di finestre sono per **sovrapposizione** con un
/// intervallo, mai per confronto fra un istante e il `tMs` di inizio finestra:
/// lo stacco e l'atterraggio cadono quasi sempre in mezzo a un secondo, e un
/// confronto secco escludeva proprio la finestra che contiene l'evento
/// (N218) o includeva quella dello stacco al posto di quella
/// dell'atterraggio (A51).
///
/// - airtime fuori da `[kJumpMinAirtimeMs, kJumpMaxAirtimeMs]` → scartato;
/// - altezza = fusione fra la stima barometrica (finestre + on-device) e la
///   stima balistica ricavata dall'airtime, limitata dal tetto di
///   plausibilità (`_plausibleCeilingM`). Fusione e tetto valgono **anche
///   quando non c'è nessuna finestra IMU** (aggregazione fallita, payload di
///   una build watch precedente): la balistica dipende solo dall'airtime, e
///   quello è proprio il caso in cui la stima barometrica on-device è meno
///   controllabile, non uno da lasciare passare intatto; senza nessuna quota
///   misurata resta 0 e la UI mostra `—`. **Quel `—` arriva con E3.9**: la
///   distinzione fra "misurato zero" e "non misurato" richiede
///   `SessionSummary.baroAvailable`, che in questo repo non esiste ancora
///   (introdotto da E3.9 insieme a `MotionSample.altM: Double?`). Finché non
///   c'è, un salto senza quota arriva alla UI come `0,0 m` e il ramo
///   "nessuna quota" qui sotto è una difesa provata dai test ma non
///   raggiungibile in produzione, perché il watch non può emettere `nil`;
/// - un candidato con velocità GPS sotto [kJumpMinTakeoffSpeedMs] attorno
///   allo stacco viene scartato;
/// - `landingPeakG` = picco G delle finestre che coprono l'atterraggio,
///   escludendo sempre la finestra dello stacco.
List<Jump> refineJumps({
  required List<Jump> onDevice,
  required List<ImuWindow> imu,
  required List<TrackPoint> track,
  ImuIndex? imuIndex,
}) {
  final Iterable<Jump> valid = onDevice.where((Jump j) {
    if (j.airtimeMs < kJumpMinAirtimeMs || j.airtimeMs > kJumpMaxAirtimeMs) return false;
    // Sanity check GPS (spec §3/§4): se la traccia dice che il rider era
    // fermo allo stacco, non c'era nessun salto. Se non dice niente, il
    // candidato resta: l'assenza di prove non è una prova.
    final double? speedMs = _speedNear(track, j.tTakeoffMs);
    return speedMs == null || speedMs >= kJumpMinTakeoffSpeedMs;
  });

  // E2.9: l'indice condiviso (una scansione ordinata per l'intera sessione)
  // sostituisce lo scan lineare di `imu` che prima ripartiva da capo per
  // ogni salto (N266). Nessun ritorno anticipato quando `imu` è vuota:
  // senza finestre la baseline e l'apice restano `null`, la stima
  // barometrica ricade su quella on-device e fusione e tetto si applicano
  // lo stesso; `landingPeakG` resta quello on-device perché nessuna
  // finestra di atterraggio esiste.
  final ImuIndex index = imuIndex ?? ImuIndex(imu);
  return valid.map((Jump j) {
    // Limite inferiore dell'atterraggio, non l'atterraggio: vedi «Ancora
    // temporale» nel doc di questa funzione.
    final int landingAtLeastMs = j.tTakeoffMs + j.airtimeMs;
    final int takeoffWindowMs = _windowStart(j.tTakeoffMs);

    final double? baseline = _extreme(index,
        fromMs: j.tTakeoffMs - kJumpPreTakeoffMs,
        toMs: j.tTakeoffMs,
        value: (ImuWindow w) => w.minAltM,
        pick: min);
    final double? peakAlt = _extreme(index,
        fromMs: j.tTakeoffMs,
        toMs: landingAtLeastMs,
        value: (ImuWindow w) => w.maxAltM,
        pick: max);

    final double baroHeight;
    if (baseline == null || peakAlt == null) {
      baroHeight = j.heightM;
    } else {
      final double windowHeight = max(0.0, peakAlt - baseline);
      baroHeight = j.heightM <= 0
          ? windowHeight
          : kJumpWindowBaroWeight * windowHeight +
              (1 - kJumpWindowBaroWeight) * j.heightM;
    }
    final double ballistic = ballisticHeightM(j.airtimeMs);
    // Nessuna quota misurata (barometro assente o negato): l'altezza non
    // esiste e non la si sostituisce con la balistica. Resta 0; sarà la
    // sessione a dichiararlo con `summary.baroAvailable == false`, che
    // arriva con E3.9 (vedi il doc di questa funzione).
    final double heightM = baroHeight <= 0
        ? 0
        : min(kJumpBallisticWeight * ballistic + (1 - kJumpBallisticWeight) * baroHeight,
            _plausibleCeilingM(j.airtimeMs));

    // Inizio della finestra di atterraggio: mai prima della metà del volo,
    // così un salto corto non va a pescare il picco dello stacco.
    final int landingFrom =
        max(j.tTakeoffMs + j.airtimeMs ~/ 2, landingAtLeastMs - kJumpLandingWindowPreMs);
    final double landingPeak;
    if (_windowStart(landingAtLeastMs) == takeoffWindowMs) {
      // Stacco e limite inferiore dell'atterraggio nello stesso secondo:
      // quella finestra ha un solo `vertPeakG` ed è quello dello stacco.
      // L'impatto vero, con la latenza spike→freefall, può cadere nel secondo
      // dopo; ma le finestre da 1 s non sanno dire *quale* picco sia
      // l'impatto, e prenderne una a caso significherebbe attribuire al
      // salto un g che non è il suo. Vale quindi la misura on-device, presa a
      // 50 Hz nella finestra d'impatto vera dal watch.
      landingPeak = j.landingPeakG;
    } else {
      final List<ImuWindow> landingWindows = index
          .range(landingFrom - _windowSpanMs, landingAtLeastMs + kJumpPostLandingMs)
          .where((ImuWindow w) =>
              w.tMs != takeoffWindowMs && w.tMs + _windowSpanMs > landingFrom)
          .toList();
      landingPeak = landingWindows.isEmpty
          ? j.landingPeakG
          : landingWindows.map((ImuWindow w) => w.vertPeakG).reduce(max);
    }

    return Jump(
      tTakeoffMs: j.tTakeoffMs,
      airtimeMs: j.airtimeMs,
      heightM: heightM,
      landingPeakG: landingPeak,
    );
  }).toList();
}

/// Estremo di [value] sulle finestre che si sovrappongono a
/// `[fromMs, toMs]`, oppure `null` se nessuna di esse ha una quota misurata.
///
/// [index] restringe già la scansione alle finestre nell'intorno
/// (`[fromMs - _windowSpanMs, toMs]`, un superset di quelle che si
/// sovrappongono davvero); il filtro qui sotto resta identico a prima per
/// tagliare il bordo esatto, non per correggere `index.range` (N266).
double? _extreme(
  ImuIndex index, {
  required int fromMs,
  required int toMs,
  required double? Function(ImuWindow) value,
  required double Function(double, double) pick,
}) {
  double? out;
  for (final ImuWindow w in index.range(fromMs - _windowSpanMs, toMs)) {
    if (w.tMs + _windowSpanMs <= fromMs || w.tMs > toMs) continue;
    final double? v = value(w);
    if (v == null) continue;
    out = out == null ? v : pick(out, v);
  }
  return out;
}
