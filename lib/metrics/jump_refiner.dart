import 'dart:math';

import '../domain/imu_window.dart';
import '../domain/jump.dart';
import 'thresholds.dart';

/// Raffina i salti rilevati on-device dal watch usando le finestre IMU/baro:
/// - scarta airtime fuori dall'intervallo plausibile (falsi positivi da chop
///   sotto soglia, candidati assurdi sopra `kJumpMaxAirtimeMs`)
/// - altezza = fusione pesata baro (delta rispetto alla baseline pre-stacco)
///   e stima on-device
/// - landingPeakG = picco G nella sola finestra di atterraggio (da fine
///   airtime - 500ms in poi), per non catturare il picco dello stacco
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
    final landingWindows = windows
        .where((w) => w.tMs >= j.tTakeoffMs + j.airtimeMs - kJumpLandingWindowPreMs)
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
