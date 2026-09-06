import 'dart:math';

import 'package:kite/domain/imu_window.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/domain/watch_payload.dart';

/// Sessione sintetica con ground truth nota per costruzione.
/// Deterministica: il solo rumore è un [Random] con seme fisso, così i test
/// sono ripetibili byte per byte.
class SynthSession {
  final WatchPayload payload;
  final List<Jump> expectedJumps;
  final int expectedManeuvers;
  final double travelAxisDeg;
  final int expectedFoilTimeS;
  final int expectedPumpCount;

  /// Distanza percorsa (m), nota per costruzione: la somma di `speedMs · dt`
  /// su ogni passo emesso dal walker, cioè esattamente il cammino che il
  /// rider sintetico ha fatto. Vale 0 solo dove il rider **non si è mosso**
  /// (traccia stazionaria: il jitter GPS è rumore, non cammino), mai per
  /// "non calcolato": ogni builder la valorizza.
  final double expectedDistanceM;

  /// Secondi con velocità ≥ soglia di movimento e senza buchi temporali.
  final int expectedMovingTimeS;

  /// `true` solo se la sessione contiene bordi di bolina veri (nessuno dei
  /// builder attuali li produce: servono a documentare l'assenza).
  final bool expectedUpwind;

  const SynthSession({
    required this.payload,
    required this.expectedJumps,
    required this.expectedManeuvers,
    required this.travelAxisDeg,
    this.expectedFoilTimeS = 0,
    this.expectedPumpCount = 0,
    this.expectedDistanceM = 0,
    this.expectedMovingTimeS = 0,
    this.expectedUpwind = false,
  });
}

class _Walker {
  _Walker({this.clockOffsetMs = 0, this.imuDropEveryN = 0});

  /// Sfasamento costante fra l'orologio della traccia e il confine di
  /// secondo: modella la realtà (i fix GPS arrivano quando arrivano, le
  /// finestre IMU sono sempre allineate al secondo — `ImuAggregator.swift`).
  final int clockOffsetMs;

  /// Se > 0, in ogni gruppo di [imuDropEveryN] secondi la quarta finestra IMU
  /// non viene emessa (consegna CoreMotion interrotta a intermittenza).
  /// Vale quindi solo per [imuDropEveryN] ≥ 4: sotto, nessuna finestra cade.
  final int imuDropEveryN;

  double lat = 43.0;
  double lon = 10.0;
  int tMs = 0;

  /// Cammino percorso finora (m): somma di `speedMs · dt` sui passi emessi.
  /// È la ground truth della distanza, indipendente da come il motore la
  /// calcola (haversine sui punti) e dalle soglie di `thresholds.dart`.
  double distanceM = 0;

  var _windowIndex = 0;
  final track = <TrackPoint>[];
  final imu = <ImuWindow>[];

  int get clockMs => tMs + clockOffsetMs;

  /// Avanza di [dtMs] alla velocità/heading dati, aggiungendo un punto
  /// traccia e (salvo dropout) la finestra IMU del secondo corrispondente.
  void step({
    required double speedMs,
    required double headingDeg,
    double vertPeakG = 1.0,
    double vertRmsG = 0.3,
    double baroAltM = 0.0,
    double? baroMinAltM,
    double? baroMaxAltM,
    double accuracyM = 5,
    int dtMs = 1000,
  }) {
    final double h = headingDeg * pi / 180;
    final double d = speedMs * dtMs / 1000;
    // Approssimazione locale: 1° lat ≈ 111111 m; 1° lon ≈ 111111*cos(lat) m.
    lat += d * cos(h) / 111111;
    lon += d * sin(h) / (111111 * cos(lat * pi / 180));
    distanceM += d;
    track.add(TrackPoint(
        tMs: clockMs,
        lat: lat,
        lon: lon,
        speedMs: speedMs,
        accuracyM: accuracyM,
        baroAltM: baroAltM));
    final bool drop = imuDropEveryN > 0 && _windowIndex % imuDropEveryN == 3;
    if (!drop) {
      imu.add(ImuWindow(
          tMs: (clockMs ~/ 1000) * 1000,
          vertPeakG: vertPeakG,
          vertRmsG: vertRmsG,
          baroAltM: baroAltM,
          baroMinAltM: baroMinAltM ?? baroAltM,
          baroMaxAltM: baroMaxAltM ?? baroAltM));
    }
    _windowIndex++;
    tMs += dtMs;
  }

  /// Buco GPS/IMU: il prossimo punto emesso cade esattamente [ms] dopo
  /// l'ultimo, senza nulla nel mezzo (accuratezza degradata, orologio che
  /// avanza comunque).
  void skip(int ms) {
    final int lastMs = track.isEmpty ? clockMs : track.last.tMs;
    tMs = lastMs - clockOffsetMs + ms;
  }
}

/// Kite: bordi alternati est/ovest (heading 90/270) a 12 m/s, virate di 8 s,
/// [jumpCount] salti distribuiti sui bordi.
///
/// [jumpAirtimeMs] 1600 ms con [jumpHeightM] 3,0 m è una coppia fisicamente
/// coerente (parabola: h ≈ g·t²/8 = 3,1 m) e copre almeno due finestre IMU,
/// così la baseline pre-stacco e l'apice cadono in finestre distinte —
/// l'accoppiata 800 ms / 3,0 m usata prima era impossibile e nascondeva il
/// difetto di baseline del refiner (N315).
SynthSession buildKiteSession({
  int jumpCount = 2,
  bool hardLanding = false,
  int jumpAirtimeMs = 1600,
  double jumpHeightM = 3.0,
  int clockOffsetMs = 0,
}) {
  final w = _Walker(clockOffsetMs: clockOffsetMs);
  final jumps = <Jump>[];
  const legSeconds = 60;
  const legs = 4;
  for (var leg = 0; leg < legs; leg++) {
    final heading = leg.isEven ? 90.0 : 270.0;
    for (var s = 0; s < legSeconds; s++) {
      final wantJump = jumps.length < jumpCount && leg < jumpCount && s == 30;
      if (wantJump) {
        final int takeoffMs = w.clockMs;
        // Secondo dello stacco: pop, salita e apice. `CMAltimeter` consegna a
        // ~1 Hz, quindi dentro un secondo la finestra riassume al più DUE
        // letture distinte: qui la quota a terra prima del pop (0,0) e
        // l'apice (jumpHeightM), che essendo l'ultima è anche il
        // sample-and-hold di fine secondo. È l'apice il valore che il vecchio
        // refiner usava come baseline (N315): con la sola quota di fine
        // secondo la baseline è già a mezz'aria e l'altezza collassa.
        w.step(
            speedMs: 12,
            headingDeg: heading,
            vertPeakG: 4.5,
            vertRmsG: 0.1,
            baroAltM: jumpHeightM,
            baroMinAltM: 0.0,
            baroMaxAltM: jumpHeightM);
        // Secondo dell'atterraggio: due letture anche qui — quota in discesa
        // (1,5) e suolo (0,0), quest'ultima di fine secondo.
        w.step(
            speedMs: 11,
            headingDeg: heading,
            vertPeakG: hardLanding ? 5.5 : 3.0,
            vertRmsG: 0.2,
            baroAltM: 0.0,
            baroMinAltM: 0.0,
            baroMaxAltM: 1.5);
        // Secondo successivo: crociera.
        w.step(speedMs: 10, headingDeg: heading, vertPeakG: 1.2, vertRmsG: 0.05);
        jumps.add(Jump(
            tTakeoffMs: takeoffMs,
            airtimeMs: jumpAirtimeMs,
            heightM: jumpHeightM - 0.4, // stima on-device volutamente più bassa del baro
            landingPeakG: hardLanding ? 5.5 : 3.0));
      } else {
        w.step(speedMs: 12, headingDeg: heading);
      }
    }
    if (leg < legs - 1) {
      final from = leg.isEven ? 90.0 : 270.0;
      final to = leg.isEven ? 270.0 : 90.0;
      for (var s = 0; s < 8; s++) {
        final frac = (s + 1) / 8;
        final heading = (from + (to - from) * frac + 360) % 360;
        w.step(speedMs: 6, headingDeg: heading, vertRmsG: 0.2);
      }
    }
  }
  return SynthSession(
    payload: _payload(w,
        id: 'synth-kite-1',
        sport: Sport.kite,
        jumps: jumps,
        startedAt: DateTime.utc(2026, 8, 1, 10, 30)),
    expectedJumps: jumps,
    expectedManeuvers: legs - 1,
    travelAxisDeg: 90,
    expectedDistanceM: w.distanceM,
    expectedMovingTimeS: w.track.length - 1,
  );
}

/// Wing: segmenti alternati on-foil (5 m/s, rms 0.05, 40 s) e off-foil
/// (2 m/s, rms 0.2, 20 s), con [pumpBursts] burst di pumping (3.5 m/s,
/// rms 0.3, 5 s); le virate (4 m/s, rms 0.1) restano on-foil.
/// [imuDropEveryN] ≥ 4 buca la quarta finestra IMU di ogni gruppo di N secondi.
SynthSession buildWingSession({
  int foilSegments = 2,
  int pumpBursts = 2,
  bool touchdownInTurn = false,
  int imuDropEveryN = 0,
}) {
  final w = _Walker(imuDropEveryN: imuDropEveryN);
  const foilSeconds = 40;
  var pumpDone = 0;
  for (var seg = 0; seg < foilSegments; seg++) {
    final heading = seg.isEven ? 90.0 : 270.0;
    // off-foil in dislocamento: rms 0.2 = sopra soglia foil (0.15) ma sotto
    // soglia pump (0.25), così non conta né come volo né come pumping
    for (var s = 0; s < 20; s++) {
      w.step(speedMs: 2.0, headingDeg: heading, vertRmsG: 0.2);
    }
    // pumping per salire sul foil: 3.5 m/s ≥ kFoilMinSpeedMs (3.0) ma
    // rms 0.3 > kFoilMaxRmsG (0.15) → il burst NON conta come foil time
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
      // virata di 8 s; con touchdown la quota baro crolla a metà manovra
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
  return SynthSession(
    payload: _payload(w,
        id: 'synth-wing-1',
        sport: Sport.wing,
        jumps: const [],
        startedAt: DateTime.utc(2026, 8, 2, 15)),
    expectedJumps: const [],
    expectedManeuvers: foilSegments - 1,
    travelAxisDeg: 90,
    // le virate (8 s, rms 0.1, ≥3 m/s) restano sul foil: contano nel foil time
    expectedFoilTimeS: foilSegments * foilSeconds + (foilSegments - 1) * 8,
    expectedPumpCount: pumpBursts,
    expectedDistanceM: w.distanceM,
    expectedMovingTimeS: w.track.length - 1,
  );
}

/// Rider fermo in spiaggia col watch acceso: solo jitter GPS. La verità è
/// "nessuna manovra, nessuna distanza, nessun tempo in movimento".
SynthSession buildStationaryJitterSession({int seconds = 300, double jitterM = 3}) {
  final rnd = Random(1789);
  final track = <TrackPoint>[];
  final imu = <ImuWindow>[];
  for (var s = 0; s < seconds; s++) {
    final dLat = (rnd.nextDouble() - 0.5) * 2 * jitterM / 111111;
    final dLon = (rnd.nextDouble() - 0.5) * 2 * jitterM / (111111 * cos(43 * pi / 180));
    track.add(TrackPoint(
        tMs: s * 1000,
        lat: 43.0 + dLat,
        lon: 10.0 + dLon,
        speedMs: rnd.nextDouble() * 0.5,
        accuracyM: 6,
        baroAltM: 0));
    imu.add(ImuWindow(tMs: s * 1000, vertPeakG: 1.05, vertRmsG: 0.05, baroAltM: 0));
  }
  return SynthSession(
    payload: WatchPayload(
      summary: SessionSummary(
          id: 'synth-idle-1',
          sport: Sport.kite,
          startedAt: DateTime.utc(2026, 8, 3, 9),
          durationS: seconds),
      track: track,
      imu: imu,
      jumpsOnDevice: const [],
    ),
    expectedJumps: const [],
    expectedManeuvers: 0,
    travelAxisDeg: 0,
    // il rider è fermo: 0 è la distanza misurata, non un campo non calcolato
    expectedDistanceM: 0,
    expectedMovingTimeS: 0,
  );
}

/// Wing foiler che strambata larga: rotazione a [degPerSecond] gradi al
/// secondo (tipico su foil), sotto la soglia di stabilità punto-punto.
SynthSession buildSlowTurnSession({double degPerSecond = 8}) {
  final w = _Walker();
  for (var s = 0; s < 40; s++) {
    w.step(speedMs: 8, headingDeg: 90);
  }
  final int turnSteps = (180 / degPerSecond).round();
  for (var s = 1; s <= turnSteps; s++) {
    w.step(speedMs: 7, headingDeg: (90 + degPerSecond * s) % 360, vertRmsG: 0.1);
  }
  for (var s = 0; s < 40; s++) {
    w.step(speedMs: 8, headingDeg: 270);
  }
  return SynthSession(
    payload: _payload(w,
        id: 'synth-slowturn-1',
        sport: Sport.wing,
        jumps: const [],
        startedAt: DateTime.utc(2026, 8, 4, 11)),
    expectedJumps: const [],
    expectedManeuvers: 1,
    travelAxisDeg: 90,
    expectedDistanceM: w.distanceM,
    expectedMovingTimeS: w.track.length - 1,
  );
}

/// Due bordi dritti con rumore di heading realistico (fix GPS a 1 Hz su un
/// bordo a 10 m/s): nessuna bolina, ma abbastanza jitter da far entrare
/// punti nel cono di bolina se il vento è stimato come asse+90°.
SynthSession buildHeadingJitterSession({double jitterDeg = 20}) {
  final rnd = Random(4242);
  final w = _Walker();
  double jitter() => (rnd.nextDouble() - 0.5) * 2 * jitterDeg;
  for (var s = 0; s < 60; s++) {
    w.step(speedMs: 10, headingDeg: (90 + jitter() + 360) % 360);
  }
  for (var s = 1; s <= 8; s++) {
    w.step(speedMs: 6, headingDeg: (90 + 22.5 * s) % 360, vertRmsG: 0.2);
  }
  for (var s = 0; s < 60; s++) {
    w.step(speedMs: 10, headingDeg: (270 + jitter() + 360) % 360);
  }
  return SynthSession(
    payload: _payload(w,
        id: 'synth-jitter-1',
        sport: Sport.kite,
        jumps: const [],
        startedAt: DateTime.utc(2026, 8, 5, 14)),
    expectedJumps: const [],
    expectedManeuvers: 1,
    travelAxisDeg: 90,
    expectedDistanceM: w.distanceM,
    expectedMovingTimeS: w.track.length - 1,
  );
}

/// Sessione con un buco GPS di [gapS] secondi (accuratezza degradata, punti
/// scartati a monte): prima e dopo il buco il rider è in movimento.
SynthSession buildGpsGapSession({int gapS = 600}) {
  final w = _Walker();
  for (var s = 0; s < 900; s++) {
    w.step(speedMs: 10, headingDeg: 90);
  }
  w.skip(gapS * 1000);
  for (var s = 0; s < 900; s++) {
    w.step(speedMs: 10, headingDeg: 90);
  }
  return SynthSession(
    payload: _payload(w,
        id: 'synth-gap-1',
        sport: Sport.wing,
        jumps: const [],
        startedAt: DateTime.utc(2026, 8, 6, 12)),
    expectedJumps: const [],
    expectedManeuvers: 0,
    travelAxisDeg: 90,
    // il rider non si sposta durante il buco (nessun punto emesso): la
    // distanza vera è solo quella dei 1800 passi a 10 m/s
    expectedDistanceM: w.distanceM,
    // 1798 intervalli da 1 s: il buco non conta come tempo in movimento
    expectedMovingTimeS: 1798,
  );
}

/// [startedAt] è distinto per builder: i test che ordinano le sessioni per
/// data (`SessionDao.allSessions`) devono poter distinguere due fixture
/// inserite nello stesso database.
WatchPayload _payload(
  _Walker w, {
  required String id,
  required Sport sport,
  required List<Jump> jumps,
  required DateTime startedAt,
}) =>
    WatchPayload(
      summary: SessionSummary(
          id: id,
          sport: sport,
          startedAt: startedAt,
          durationS: w.clockMs ~/ 1000),
      track: w.track,
      imu: w.imu,
      jumpsOnDevice: jumps,
    );
