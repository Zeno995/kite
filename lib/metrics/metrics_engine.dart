import '../domain/session_metrics.dart';
import '../domain/sport.dart';
import '../domain/track_point.dart';
import '../domain/watch_payload.dart';
import 'clean_track.dart';
import 'error_detector.dart';
import 'foil_metrics.dart';
import 'jump_refiner.dart';
import 'maneuver_detector.dart';
import 'speed_stats.dart';

({SessionMetrics metrics, List<TrackPoint> cleanedTrack}) analyzeSession(
    WatchPayload payload) {
  final track = cleanTrack(payload.track);
  final jumps = refineJumps(
      onDevice: payload.jumpsOnDevice, imu: payload.imu, track: track);
  final maneuvers = detectManeuvers(track);
  final metrics = SessionMetrics(
    speed: computeSpeedStats(track),
    jumps: jumps,
    maneuvers: maneuvers,
    foil: payload.summary.sport == Sport.wing
        ? computeFoilMetrics(track: track, imu: payload.imu)
        : null,
    issues: detectIssues(
        jumps: jumps, maneuvers: maneuvers, track: track, imu: payload.imu),
  );
  return (metrics: metrics, cleanedTrack: track);
}
