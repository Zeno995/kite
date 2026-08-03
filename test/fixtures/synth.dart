import 'dart:math';

import 'package:kite/domain/imu_window.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/domain/watch_payload.dart';

/// Sessione sintetica con ground truth nota per costruzione.
/// Deterministica: nessuna casualità, così i test sono ripetibili.
class SynthSession {
  final WatchPayload payload;
  final List<Jump> expectedJumps;
  final int expectedManeuvers;
  final double travelAxisDeg;
  final int expectedFoilTimeS;
  final int expectedPumpCount;

  const SynthSession({
    required this.payload,
    required this.expectedJumps,
    required this.expectedManeuvers,
    required this.travelAxisDeg,
    this.expectedFoilTimeS = 0,
    this.expectedPumpCount = 0,
  });
}

class _Walker {
  double lat = 43.0;
  double lon = 10.0;
  int tMs = 0;
  final track = <TrackPoint>[];
  final imu = <ImuWindow>[];

  /// Avanza di un secondo alla velocità/heading dati, aggiungendo un punto
  /// traccia e una finestra IMU.
  void step({
    required double speedMs,
    required double headingDeg,
    double vertPeakG = 1.0,
    double vertRmsG = 0.3,
    double baroAltM = 0.0,
  }) {
    final h = headingDeg * pi / 180;
    // Approssimazione locale: 1° lat ≈ 111111 m; 1° lon ≈ 111111*cos(lat) m.
    lat += speedMs * cos(h) / 111111;
    lon += speedMs * sin(h) / (111111 * cos(lat * pi / 180));
    track.add(TrackPoint(
        tMs: tMs, lat: lat, lon: lon, speedMs: speedMs, accuracyM: 5, baroAltM: baroAltM));
    imu.add(ImuWindow(
        tMs: tMs, vertPeakG: vertPeakG, vertRmsG: vertRmsG, baroAltM: baroAltM));
    tMs += 1000;
  }
}

/// Kite: bordi alternati est/ovest (heading 90/270) a 12 m/s, virate di 8s,
/// [jumpCount] salti da 3 m / 800 ms distribuiti sui bordi.
SynthSession buildKiteSession({int jumpCount = 2, bool hardLanding = false}) {
  final w = _Walker();
  final jumps = <Jump>[];
  const legSeconds = 60;
  const legs = 4;
  for (var leg = 0; leg < legs; leg++) {
    final heading = leg.isEven ? 90.0 : 270.0;
    for (var s = 0; s < legSeconds; s++) {
      final wantJump = jumps.length < jumpCount && leg < jumpCount && s == 30;
      if (wantJump) {
        final takeoffMs = w.tMs;
        // secondo di stacco: picco G e inizio salita baro
        w.step(speedMs: 12, headingDeg: heading, vertPeakG: 4.5, vertRmsG: 0.1, baroAltM: 1.5);
        // apice
        w.step(speedMs: 11, headingDeg: heading, vertPeakG: 1.2, vertRmsG: 0.05, baroAltM: 3.0);
        // atterraggio
        w.step(
            speedMs: 10,
            headingDeg: heading,
            vertPeakG: hardLanding ? 5.5 : 3.0,
            vertRmsG: 0.2,
            baroAltM: 0.0);
        jumps.add(Jump(
            tTakeoffMs: takeoffMs,
            airtimeMs: 800,
            heightM: 2.6, // stima on-device volutamente più bassa del baro (3.0)
            landingPeakG: hardLanding ? 5.5 : 3.0));
      } else {
        w.step(speedMs: 12, headingDeg: heading);
      }
    }
    if (leg < legs - 1) {
      // virata: 8 secondi di rotazione graduale verso l'heading opposto
      final from = leg.isEven ? 90.0 : 270.0;
      final to = leg.isEven ? 270.0 : 90.0;
      for (var s = 0; s < 8; s++) {
        final frac = (s + 1) / 8;
        // interpolazione lineare 90↔270: l'heading passa per sud (180)
        final heading = (from + (to - from) * frac + 360) % 360;
        w.step(speedMs: 6, headingDeg: heading, vertRmsG: 0.2);
      }
    }
  }
  final payload = WatchPayload(
    summary: SessionSummary(
        id: 'synth-kite-1',
        sport: Sport.kite,
        startedAt: DateTime.utc(2026, 8, 1, 10, 30),
        durationS: w.tMs ~/ 1000),
    track: w.track,
    imu: w.imu,
    jumpsOnDevice: jumps,
  );
  return SynthSession(
    payload: payload,
    expectedJumps: jumps,
    expectedManeuvers: legs - 1,
    travelAxisDeg: 90,
  );
}

/// Wing: segmenti alternati on-foil (5 m/s, rms 0.05, 40s) e off-foil
/// (2 m/s, rms 0.2, 20s), con [pumpBursts] burst di pumping (3.5 m/s,
/// rms 0.3, 5s) tra i segmenti; le virate (4 m/s, rms 0.1) restano on-foil.
SynthSession buildWingSession(
    {int foilSegments = 2, int pumpBursts = 2, bool touchdownInTurn = false}) {
  final w = _Walker();
  const foilSeconds = 40;
  var pumpDone = 0;
  for (var seg = 0; seg < foilSegments; seg++) {
    final heading = seg.isEven ? 90.0 : 270.0;
    // off-foil in dislocamento: rms 0.2 = sopra soglia foil (0.15) ma sotto
    // soglia pump (0.25), così non conta né come volo né come pumping
    for (var s = 0; s < 20; s++) {
      w.step(speedMs: 2.0, headingDeg: heading, vertRmsG: 0.2);
    }
    // pumping per salire sul foil
    if (pumpDone < pumpBursts) {
      for (var s = 0; s < 5; s++) {
        w.step(speedMs: 3.5, headingDeg: heading, vertRmsG: 0.3);
      }
      pumpDone++;
    }
    // in volo sul foil
    for (var s = 0; s < foilSeconds; s++) {
      w.step(speedMs: 5.0, headingDeg: heading, vertRmsG: 0.05, baroAltM: 0.6);
    }
    if (seg < foilSegments - 1) {
      // virata di 8s; con touchdown la quota baro crolla a metà manovra
      final from = seg.isEven ? 90.0 : 270.0;
      final to = seg.isEven ? 270.0 : 90.0;
      for (var s = 0; s < 8; s++) {
        final frac = (s + 1) / 8;
        final heading = (from + (to - from) * frac + 360) % 360;
        final baro = touchdownInTurn && s >= 3 && s <= 5 ? 0.0 : 0.6;
        w.step(speedMs: 4.0, headingDeg: heading, vertRmsG: 0.1, baroAltM: baro);
      }
    }
  }
  // Nota su pumping e soglia foil: 3.5 m/s ≥ kFoilMinSpeedMs (3.0) ma
  // rms 0.3 > kFoilMaxRmsG (0.15) → il burst NON conta come foil time.
  final payload = WatchPayload(
    summary: SessionSummary(
        id: 'synth-wing-1',
        sport: Sport.wing,
        startedAt: DateTime.utc(2026, 8, 2, 15, 0),
        durationS: w.tMs ~/ 1000),
    track: w.track,
    imu: w.imu,
    jumpsOnDevice: const [],
  );
  return SynthSession(
    payload: payload,
    expectedJumps: const [],
    expectedManeuvers: foilSegments - 1,
    travelAxisDeg: 90,
    // le virate (8s, rms 0.1, ≥3 m/s) restano sul foil: contano nel foil time
    expectedFoilTimeS: foilSegments * foilSeconds + (foilSegments - 1) * 8,
    expectedPumpCount: pumpBursts,
  );
}
