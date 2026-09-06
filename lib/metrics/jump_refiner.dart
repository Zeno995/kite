import 'dart:math';

import '../domain/imu_window.dart';
import '../domain/jump.dart';
import 'thresholds.dart';

/// Durata coperta da una finestra IMU: `[tMs, tMs + _windowSpanMs)`
/// (`ImuAggregator.swift` emette `tMs = secondo * 1000`).
const int _windowSpanMs = 1000;

/// Inizio del secondo che contiene [tMs].
int _windowStart(int tMs) => (tMs ~/ 1000) * 1000;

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
/// - altezza = fusione fra la stima da finestre (massimo in volo − minimo
///   pre-stacco) e la stima on-device a 50 Hz, pesata da
///   [kJumpWindowBaroWeight]; se nessuna quota è stata misurata resta la sola
///   stima on-device — che vale 0 quando il barometro manca. **Oggi un salto
///   senza quota arriva quindi alla UI come `0,0 m`, non come `—`**: la
///   distinzione fra "misurato zero" e "non misurato" richiede
///   `SessionSummary.baroAvailable`, che in questo repo non esiste ancora
///   (introdotto da E3.9 insieme a `MotionSample.altM: Double?`). Finché non
///   c'è, il ramo "nessuna quota" qui sotto è una difesa provata dai test ma
///   non raggiungibile in produzione, perché il watch non può emettere `nil`;
/// - `landingPeakG` = picco G delle finestre che coprono l'atterraggio,
///   escludendo sempre la finestra dello stacco.
List<Jump> refineJumps({
  required List<Jump> onDevice,
  required List<ImuWindow> imu,
}) {
  final Iterable<Jump> valid = onDevice.where(
      (Jump j) => j.airtimeMs >= kJumpMinAirtimeMs && j.airtimeMs <= kJumpMaxAirtimeMs);
  if (imu.isEmpty) return valid.toList();

  return valid.map((Jump j) {
    // Limite inferiore dell'atterraggio, non l'atterraggio: vedi «Ancora
    // temporale» nel doc di questa funzione.
    final int landingAtLeastMs = j.tTakeoffMs + j.airtimeMs;
    final int takeoffWindowMs = _windowStart(j.tTakeoffMs);

    final double? baseline = _extreme(imu,
        fromMs: j.tTakeoffMs - kJumpPreTakeoffMs,
        toMs: j.tTakeoffMs,
        value: (ImuWindow w) => w.minAltM,
        pick: min);
    final double? peakAlt = _extreme(imu,
        fromMs: j.tTakeoffMs,
        toMs: landingAtLeastMs,
        value: (ImuWindow w) => w.maxAltM,
        pick: max);

    final double heightM;
    if (baseline == null || peakAlt == null) {
      heightM = j.heightM;
    } else {
      final double windowHeight = max(0.0, peakAlt - baseline);
      heightM = j.heightM <= 0
          ? windowHeight
          : kJumpWindowBaroWeight * windowHeight +
              (1 - kJumpWindowBaroWeight) * j.heightM;
    }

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
      final List<ImuWindow> landingWindows = imu
          .where((ImuWindow w) =>
              w.tMs != takeoffWindowMs &&
              w.tMs + _windowSpanMs > landingFrom &&
              w.tMs <= landingAtLeastMs + kJumpPostLandingMs)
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
double? _extreme(
  List<ImuWindow> imu, {
  required int fromMs,
  required int toMs,
  required double? Function(ImuWindow) value,
  required double Function(double, double) pick,
}) {
  double? out;
  for (final ImuWindow w in imu) {
    if (w.tMs + _windowSpanMs <= fromMs || w.tMs > toMs) continue;
    final double? v = value(w);
    if (v == null) continue;
    out = out == null ? v : pick(out, v);
  }
  return out;
}
