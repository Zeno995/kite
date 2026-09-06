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
    // `foil` è null sia per il kite (metrica che non esiste) sia per una
    // sessione wing senza finestre IMU (N319): in entrambi i casi la UI
    // mostra `—`, mai uno zero.
    foil: payload.summary.sport == Sport.wing
        ? computeFoilMetrics(track: track, imu: payload.imu)
        : null,
    issues: detectIssues(
        jumps: jumps, maneuvers: maneuvers, track: track, imu: payload.imu),
  );
  return (metrics: metrics, cleanedTrack: track);
}
