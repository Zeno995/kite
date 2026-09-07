import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/session_providers.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/speed_stats.dart';
import 'package:kite/ui/screens/session/jump_stats.dart';

Jump _jump({required int tMs, required double h}) =>
    Jump(tTakeoffMs: tMs, airtimeMs: 2000, heightM: h, landingPeakG: 1.8);

SessionListItem _session(String id, List<Jump> jumps) => SessionListItem(
  id: id,
  sport: Sport.wing,
  startedAt: DateTime(2026, 1, 1),
  durationS: 600,
  spotName: null,
  spotId: null,
  feeling: null,
  metrics: SessionMetrics(
    speed: const SpeedStats(
      maxSpeedMs: 0,
      avgMovingSpeedMs: 0,
      distanceM: 0,
      movingTimeS: 0,
    ),
    jumps: jumps,
    maneuvers: const [],
    foil: null,
    issues: const [],
  ),
  visibility: 'private',
  syncStatus: 'local',
  syncError: null,
  publishedAt: null,
  fingerprint: id.hashCode,
);

void main() {
  test('previousBestExcludingJump esclude solo il salto indicato, non tutta la sua sessione', () {
    final Jump target = _jump(tMs: 1000, h: 9.0);
    final List<SessionListItem> sessions = [
      _session('s1', [target, _jump(tMs: 5000, h: 8.5)]),
      _session('s2', [_jump(tMs: 1000, h: 7.0)]),
    ];
    expect(previousBestExcludingJump(sessions, 's1', target), 8.5);
  });

  test('previousBestExcludingJump → null quando non esiste nessun altro salto', () {
    final Jump target = _jump(tMs: 1000, h: 9.0);
    expect(
      previousBestExcludingJump([
        _session('s1', [target]),
      ], 's1', target),
      isNull,
    );
  });

  test('popSpeedKtAt usa il punto più vicino al decollo e null su traccia vuota', () {
    final List<TrackPoint> track = [
      for (int i = 0; i < 1000; i++)
        TrackPoint(tMs: i * 1000, lat: 45, lon: 12, speedMs: i.toDouble()),
    ];
    // 10.400 ms → punto 10 (10 m/s) = 19.44 kt.
    expect(popSpeedKtAt(track, 10400)!, closeTo(19.438, 0.01));
    expect(popSpeedKtAt(const [], 10400), isNull);
  });
}
