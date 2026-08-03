import 'package:flutter_test/flutter_test.dart';
import 'package:kite/metrics/error_detector.dart';
import 'package:kite/metrics/jump_refiner.dart';
import 'package:kite/metrics/maneuver_detector.dart';
import '../fixtures/synth.dart';

void main() {
  test('atterraggio duro (5.5g) rilevato', () {
    final s = buildKiteSession(jumpCount: 1, hardLanding: true);
    final jumps = refineJumps(onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu);
    final issues = detectIssues(
        jumps: jumps,
        maneuvers: detectManeuvers(s.payload.track),
        track: s.payload.track,
        imu: s.payload.imu);
    expect(issues.where((i) => i.kind == IssueKind.hardLanding), hasLength(1));
  });

  test('atterraggio morbido (3.0g) → nessun hardLanding', () {
    final s = buildKiteSession(jumpCount: 1);
    final jumps = refineJumps(onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu);
    final issues = detectIssues(
        jumps: jumps,
        maneuvers: detectManeuvers(s.payload.track),
        track: s.payload.track,
        imu: s.payload.imu);
    expect(issues.where((i) => i.kind == IssueKind.hardLanding), isEmpty);
  });

  test('touchdown in virata rilevato sulla sessione wing', () {
    final s = buildWingSession(touchdownInTurn: true);
    final issues = detectIssues(
        jumps: const [],
        maneuvers: detectManeuvers(s.payload.track),
        track: s.payload.track,
        imu: s.payload.imu);
    expect(issues.where((i) => i.kind == IssueKind.touchdownInTurn), isNotEmpty);
  });

  test('wing senza touchdown → nessun touchdownInTurn', () {
    final s = buildWingSession();
    final issues = detectIssues(
        jumps: const [],
        maneuvers: detectManeuvers(s.payload.track),
        track: s.payload.track,
        imu: s.payload.imu);
    expect(issues.where((i) => i.kind == IssueKind.touchdownInTurn), isEmpty);
  });

  test('sessione kite sana (bordi dritti, virate, atterraggi morbidi) → nessun issue', () {
    final s = buildKiteSession();
    final jumps = refineJumps(onDevice: s.payload.jumpsOnDevice, imu: s.payload.imu);
    final maneuvers = detectManeuvers(s.payload.track);
    final issues = detectIssues(
        jumps: jumps, maneuvers: maneuvers, track: s.payload.track, imu: s.payload.imu);
    expect(issues, isEmpty);
  });

  test('round-trip JSON', () {
    const i = RidingIssue(kind: IssueKind.hardLanding, tMs: 1234);
    expect(RidingIssue.fromJson(i.toJson()).toJson(), i.toJson());
  });
}
