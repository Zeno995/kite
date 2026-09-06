import 'dart:math';

import '../domain/imu_window.dart';
import '../domain/jump.dart';
import 'thresholds.dart';

/// Raffina i salti rilevati on-device dal watch usando le finestre IMU/baro:
/// - scarta airtime fuori dall'intervallo plausibile (falsi positivi da chop
///   sotto soglia, candidati assurdi sopra `kJumpMaxAirtimeMs`)
/// - altezza = fusione pesata baro (delta rispetto alla baseline pre-stacco)
///   e stima on-device
/// - landingPeakG = picco G nella sola finestra di atterraggio, per non
///   catturare il picco dello stacco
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
/// cioè un **limite inferiore** dell'atterraggio, non l'atterraggio. Ogni
/// finestra costruita su quell'espressione parte troppo presto; qui la
/// finestra di atterraggio è perciò vincolata a non contenere mai il secondo
/// dello stacco (vedi sotto). La correzione piena dell'ancora richiede
/// l'istante di freefall nel payload (`schemaVersion 2`, escluso da E3) ed è
/// il difetto A51, assegnato al task E2.6: fino ad allora nessun consumatore
/// può trattare `tTakeoffMs + airtimeMs` come l'istante di atterraggio.
List<Jump> refineJumps({
  required List<Jump> onDevice,
  required List<ImuWindow> imu,
}) {
  final Iterable<Jump> valid = onDevice.where(
      (Jump j) => j.airtimeMs >= kJumpMinAirtimeMs && j.airtimeMs <= kJumpMaxAirtimeMs);
  if (imu.isEmpty) return valid.toList();

  return valid.map((j) {
    final windows = imu
        .where((w) =>
            w.tMs >= j.tTakeoffMs - kJumpPreTakeoffMs &&
            w.tMs <= j.tTakeoffMs + j.airtimeMs + kJumpPostLandingMs)
        .toList();
    if (windows.isEmpty) return j;

    final baseline = windows.first.baroAltM;
    final peakAlt = windows.map((w) => w.baroAltM).reduce(max);
    final baroHeight = max(0.0, peakAlt - baseline);
    // Inizio della finestra di atterraggio: ancora (sottostimata, vedi il doc
    // della funzione) meno il margine. Il secondo `where` è il vincolo duro
    // che quella sottostima rende necessario: con finestre IMU da 1 s, una
    // soglia abbassata dalla latenza può arrivare a includere la finestra
    // dello stacco, e il picco di stacco (4-5 g) diventerebbe `landingPeakG`
    // — `hardLanding` falso e grade sbagliato. La finestra che contiene lo
    // stacco ha `tMs` = inizio di quel secondo, cioè <= `tTakeoffMs`: la si
    // esclude sempre. Se stacco e atterraggio cadono nello stesso secondo la
    // lista resta vuota e vale il fallback su `j.landingPeakG`, che dopo E2.3
    // è già il massimo dell'impatto misurato a 50 Hz.
    final int landingFromMs =
        j.tTakeoffMs + j.airtimeMs - kJumpLandingWindowPreMs;
    final landingWindows = windows
        .where((w) => w.tMs >= landingFromMs && w.tMs > j.tTakeoffMs)
        .toList();
    final landingPeak = landingWindows.isEmpty
        ? j.landingPeakG
        : landingWindows.map((w) => w.vertPeakG).reduce(max);
    return Jump(
      tTakeoffMs: j.tTakeoffMs,
      airtimeMs: j.airtimeMs,
      heightM: kJumpBaroWeight * baroHeight + (1 - kJumpBaroWeight) * j.heightM,
      landingPeakG: landingPeak,
    );
  }).toList();
}
