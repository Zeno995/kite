import 'dart:math';

import '../domain/imu_window.dart';
import '../domain/jump.dart';
import '../domain/maneuver.dart';
import '../domain/track_point.dart';
import 'maneuver_detector.dart';
import 'speed_stats.dart';
import 'thresholds.dart';

enum IssueKind {
  hardLanding,
  touchdownInTurn,
  lowUpwindVmg;

  static IssueKind fromName(String name) => IssueKind.values.byName(name);
}

class RidingIssue {
  final IssueKind kind;
  final int tMs;

  const RidingIssue({required this.kind, required this.tMs});

  Map<String, dynamic> toJson() => {'kind': kind.name, 'tMs': tMs};

  factory RidingIssue.fromJson(Map<String, dynamic> j) =>
      RidingIssue(kind: IssueKind.fromName(j['kind'] as String), tMs: j['tMs'] as int);
}

List<RidingIssue> detectIssues({
  required List<Jump> jumps,
  required List<Maneuver> maneuvers,
  required List<TrackPoint> track,
  required List<ImuWindow> imu,
}) {
  final issues = <RidingIssue>[];

  for (final j in jumps) {
    if (j.landingPeakG >= kHardLandingG) {
      issues.add(RidingIssue(
          kind: IssueKind.hardLanding, tMs: j.tTakeoffMs + j.airtimeMs));
    }
  }

  for (final m in maneuvers) {
    final windows =
        imu.where((w) => w.tMs >= m.tStartMs && w.tMs <= m.tEndMs).toList();
    if (windows.length < 2) continue;
    final entryAlt = windows.first.baroAltM;
    final minAlt = windows.map((w) => w.baroAltM).reduce(min);
    if (entryAlt - minAlt >= kTurnTouchdownDropM) {
      issues.add(RidingIssue(kind: IssueKind.touchdownInTurn, tMs: m.tStartMs));
    }
  }

  if (track.length >= 12) {
    final windDeg = (estimateTravelAxisDeg(track) + 90) % 360;
    final vmg = upwindVmgMs(track, windDeg);
    final avg = computeSpeedStats(track).avgMovingSpeedMs;
    if (vmg > 0 && avg > 0 && vmg / avg < kLowVmgRatio) {
      issues.add(RidingIssue(kind: IssueKind.lowUpwindVmg, tMs: 0));
    }
  }

  return issues;
}
