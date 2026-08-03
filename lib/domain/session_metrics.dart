import '../metrics/error_detector.dart';
import '../metrics/foil_metrics.dart';
import '../metrics/speed_stats.dart';
import 'jump.dart';
import 'maneuver.dart';

class SessionMetrics {
  final SpeedStats speed;
  final List<Jump> jumps;
  final List<Maneuver> maneuvers;
  final FoilMetrics? foil;
  final List<RidingIssue> issues;

  const SessionMetrics({
    required this.speed,
    required this.jumps,
    required this.maneuvers,
    required this.foil,
    required this.issues,
  });

  Map<String, dynamic> toJson() => {
        'speed': speed.toJson(),
        'jumps': jumps.map((j) => j.toJson()).toList(),
        'maneuvers': maneuvers.map((m) => m.toJson()).toList(),
        'foil': foil?.toJson(),
        'issues': issues.map((i) => i.toJson()).toList(),
      };

  factory SessionMetrics.fromJson(Map<String, dynamic> j) => SessionMetrics(
        speed: SpeedStats.fromJson((j['speed'] as Map).cast<String, dynamic>()),
        jumps: (j['jumps'] as List)
            .map((e) => Jump.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        maneuvers: (j['maneuvers'] as List)
            .map((e) => Maneuver.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        foil: j['foil'] == null
            ? null
            : FoilMetrics.fromJson((j['foil'] as Map).cast<String, dynamic>()),
        issues: (j['issues'] as List)
            .map((e) => RidingIssue.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
      );
}
