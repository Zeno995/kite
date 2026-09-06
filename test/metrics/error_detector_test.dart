import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/imu_window.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/maneuver.dart';
import 'package:kite/domain/session_wind.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/metrics/error_detector.dart';
import 'package:kite/metrics/jump_refiner.dart';
import 'package:kite/metrics/maneuver_detector.dart';
import 'package:kite/metrics/upwind.dart';
import '../fixtures/imu_producibility.dart';
import '../fixtures/synth.dart';
import '../fixtures/upwind.dart';

/// Virata di 8 s come una sola manovra, senza passare dal rilevatore.
const Maneuver _turn = Maneuver(
    tStartMs: 0,
    tEndMs: 8000,
    kind: ManeuverKind.gybe,
    success: true,
    entrySpeedMs: 8,
    exitSpeedMs: 7);

/// Finestra con estremi espliciti: `minAltM != maxAltM`, il caso che le
/// fixture kite/wing non producono mai.
ImuWindow _w(int tMs, {required double minAlt, required double maxAlt}) =>
    ImuWindow(
        tMs: tMs,
        vertPeakG: 1.1,
        vertRmsG: 0.1,
        baroAltM: maxAlt,
        baroMinAltM: minAlt,
        baroMaxAltM: maxAlt);

void main() {
  test('atterraggio duro (5.5g) rilevato', () {
    final s = buildKiteSession(jumpCount: 1, hardLanding: true);
    final List<Jump> jumps = refineJumps(
        onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu, track: s.payload.track);
    final issues = detectIssues(
        sport: Sport.kite,
        jumps: jumps,
        maneuvers: detectManeuvers(s.payload.track),
        track: s.payload.track,
        imu: s.payload.imu,
        wind: null);
    expect(issues.where((i) => i.kind == IssueKind.hardLanding), hasLength(1));
  });

  test('atterraggio morbido (3.0g) → nessun hardLanding', () {
    final s = buildKiteSession(jumpCount: 1);
    final List<Jump> jumps = refineJumps(
        onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu, track: s.payload.track);
    final issues = detectIssues(
        sport: Sport.kite,
        jumps: jumps,
        maneuvers: detectManeuvers(s.payload.track),
        track: s.payload.track,
        imu: s.payload.imu,
        wind: null);
    expect(issues.where((i) => i.kind == IssueKind.hardLanding), isEmpty);
  });

  test('touchdown in virata rilevato sulla sessione wing', () {
    final s = buildWingSession(touchdownInTurn: true);
    final issues = detectIssues(
        sport: Sport.wing,
        jumps: const [],
        maneuvers: detectManeuvers(s.payload.track),
        track: s.payload.track,
        imu: s.payload.imu,
        wind: null);
    expect(issues.where((i) => i.kind == IssueKind.touchdownInTurn), isNotEmpty);
  });

  test('wing senza touchdown → nessun touchdownInTurn', () {
    final s = buildWingSession();
    final issues = detectIssues(
        sport: Sport.wing,
        jumps: const [],
        maneuvers: detectManeuvers(s.payload.track),
        track: s.payload.track,
        imu: s.payload.imu,
        wind: null);
    expect(issues.where((i) => i.kind == IssueKind.touchdownInTurn), isEmpty);
  });

  test('sessione kite sana (bordi dritti, virate, atterraggi morbidi) → nessun issue', () {
    final s = buildKiteSession();
    final List<Jump> jumps = refineJumps(
        onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu, track: s.payload.track);
    final maneuvers = detectManeuvers(s.payload.track);
    final issues = detectIssues(
        sport: Sport.kite,
        jumps: jumps,
        maneuvers: maneuvers,
        track: s.payload.track,
        imu: s.payload.imu,
        wind: null);
    expect(issues, isEmpty);
  });

  // Il rilevatore misura entrata e fondo con lo stesso stimatore: senza
  // questo, `maxAltM` in entrata contro `minAltM` sul fondo somma le due code
  // dell'oscillazione barometrica e la soglia di 0,5 m scatta sul rumore.
  test('oscillazione baro dentro il secondo (min 0.6 / max 1.2, quota stabile)'
      ' → nessun touchdownInTurn', () {
    final List<ImuWindow> imu = <ImuWindow>[
      for (int s = 0; s <= 8; s++) _w(s * 1000, minAlt: 0.6, maxAlt: 1.2),
    ];
    // Anche queste finestre a mano devono essere producibili a 1 Hz: due
    // letture per secondo, la seconda in coda (vedi imu_producibility.dart).
    expectProducibleAt1Hz(imu);
    final issues = detectIssues(
        sport: Sport.wing,
        jumps: const [],
        maneuvers: const [_turn],
        track: const [],
        imu: imu,
        wind: null);
    expect(issues.where((i) => i.kind == IssueKind.touchdownInTurn), isEmpty,
        reason: 'la quota non è mai scesa: 1.2 − 0.6 è ampiezza di rumore, '
            'non un touch-down');
  });

  test('caduta vera a metà virata con min/max distinti → touchdownInTurn', () {
    final List<ImuWindow> imu = <ImuWindow>[
      for (int s = 0; s <= 8; s++)
        s >= 3 && s <= 5
            ? _w(s * 1000, minAlt: 0.0, maxAlt: 0.2)
            : _w(s * 1000, minAlt: 0.6, maxAlt: 1.2),
    ];
    // Anche queste finestre a mano devono essere producibili a 1 Hz: due
    // letture per secondo, la seconda in coda (vedi imu_producibility.dart).
    expectProducibleAt1Hz(imu);
    final issues = detectIssues(
        sport: Sport.wing,
        jumps: const [],
        maneuvers: const [_turn],
        track: const [],
        imu: imu,
        wind: null);
    expect(issues.where((i) => i.kind == IssueKind.touchdownInTurn),
        hasLength(1));
  });

  test('finestre senza quota misurata → nessun touchdownInTurn', () {
    final List<ImuWindow> imu = <ImuWindow>[
      for (int s = 0; s <= 8; s++)
        ImuWindow(tMs: s * 1000, vertPeakG: 1.1, vertRmsG: 0.1, baroAltM: null),
    ];
    // Anche queste finestre a mano devono essere producibili a 1 Hz: due
    // letture per secondo, la seconda in coda (vedi imu_producibility.dart).
    expectProducibleAt1Hz(imu);
    final issues = detectIssues(
        sport: Sport.wing,
        jumps: const [],
        maneuvers: const [_turn],
        track: const [],
        imu: imu,
        wind: null);
    expect(issues.where((i) => i.kind == IssueKind.touchdownInTurn), isEmpty);
  });

  test('touchdown in virata non viene valutato sulle sessioni kite (N226)', () {
    final SynthSession s = buildWingSession(touchdownInTurn: true);
    // stessa traccia e stesse finestre IMU, dichiarate come sessione kite:
    // il touch-down è un concetto del wing, sul kite è un braccio abbassato
    final List<RidingIssue> asKite = detectIssues(
      sport: Sport.kite,
      jumps: const [],
      maneuvers: detectManeuvers(s.payload.track),
      track: s.payload.track,
      imu: s.payload.imu,
      wind: null,
    );
    expect(asKite.where((i) => i.kind == IssueKind.touchdownInTurn), isEmpty);

    final List<RidingIssue> asWing = detectIssues(
      sport: Sport.wing,
      jumps: const [],
      maneuvers: detectManeuvers(s.payload.track),
      track: s.payload.track,
      imu: s.payload.imu,
      wind: null,
    );
    expect(asWing.where((i) => i.kind == IssueKind.touchdownInTurn), isNotEmpty);
  });

  test('senza vento reale la bolina non viene giudicata (N225)', () {
    final SynthSession s = buildKiteSession();
    final List<RidingIssue> issues = detectIssues(
      sport: Sport.kite,
      jumps: const [],
      maneuvers: detectManeuvers(s.payload.track),
      track: s.payload.track,
      imu: s.payload.imu,
      wind: null,
    );
    expect(issues.where((i) => i.kind == IssueKind.lowUpwindVmg), isEmpty);
  });

  test('bolina larga (70° dal vento) → lowUpwindVmg; bolina stretta (45°) → nessuna issue',
      () {
    const SessionWind north =
        SessionWind(fromDeg: 0, source: WindSource.forecastAxis);

    final UpwindStats wide =
        computeUpwindStats(track: upwindTrack(legAngleDeg: 70), wind: north);
    expect(detectUpwindIssue(wind: north, upwind: wide), isNotNull);

    final UpwindStats tight =
        computeUpwindStats(track: upwindTrack(legAngleDeg: 45), wind: north);
    expect(detectUpwindIssue(wind: north, upwind: tight), isNull);
  });

  test('round-trip JSON', () {
    const i = RidingIssue(kind: IssueKind.hardLanding, tMs: 1234);
    expect(RidingIssue.fromJson(i.toJson()).toJson(), i.toJson());
  });
}
