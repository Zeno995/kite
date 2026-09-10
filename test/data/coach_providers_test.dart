import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/coach/coach_providers.dart';
// `kCoachMinSessions` è la soglia dichiarata da E10.3, dove vive il
// repository: il gate la applica, non la ridefinisce.
import 'package:kite/data/coach/coach_repository.dart';
import 'package:kite/data/session_providers.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/metrics/speed_stats.dart';

SessionListItem _s(String id, DateTime startedAt, Sport sport) => SessionListItem(
  id: id,
  sport: sport,
  startedAt: startedAt,
  durationS: 3600,
  spotName: 'Lo Stagnone',
  spotId: null,
  feeling: null,
  metrics: const SessionMetrics(
    speed: SpeedStats(maxSpeedMs: 10, avgMovingSpeedMs: 6, distanceM: 8000, movingTimeS: 3000),
    jumps: [],
    maneuvers: [],
    foil: null,
    issues: [],
  ),
  visibility: 'private',
  syncStatus: 'local',
  syncError: null,
  publishedAt: null,
  fingerprint: id.hashCode,
);

void main() {
  final DateTime now = DateTime(2026, 9, 5, 12);

  group('coachGateFor — ordine dei gate (il primo che blocca vince)', () {
    test('offline vince su tutto', () {
      expect(
        coachGateFor(online: false, signedIn: true, premium: true, consent: true, recentSessionCount: 10),
        CoachGate.offline,
      );
    });

    test('sloggato prima di premium', () {
      expect(
        coachGateFor(online: true, signedIn: false, premium: false, consent: false, recentSessionCount: 10),
        CoachGate.signedOut,
      );
    });

    test('senza entitlement premium', () {
      expect(
        coachGateFor(online: true, signedIn: true, premium: false, consent: true, recentSessionCount: 10),
        CoachGate.notPremium,
      );
    });

    test('senza consenso esplicito', () {
      expect(
        coachGateFor(online: true, signedIn: true, premium: true, consent: false, recentSessionCount: 10),
        CoachGate.noConsent,
      );
    });

    test('sotto la soglia minima di sessioni', () {
      expect(
        coachGateFor(online: true, signedIn: true, premium: true, consent: true, recentSessionCount: kCoachMinSessions - 1),
        CoachGate.notEnoughSessions,
      );
    });

    test('esattamente alla soglia: pronto', () {
      expect(
        coachGateFor(online: true, signedIn: true, premium: true, consent: true, recentSessionCount: kCoachMinSessions),
        CoachGate.ready,
      );
    });
  });

  group('coachRecentSessions', () {
    test('tiene solo le sessioni dentro la finestra di 30 giorni', () {
      final List<SessionListItem> all = [
        _s('a', now.subtract(const Duration(days: 1)), Sport.wing),
        _s('b', now.subtract(const Duration(days: 29, hours: 23)), Sport.wing),
        _s('c', now.subtract(const Duration(days: 31)), Sport.kite),
      ];
      final List<SessionListItem> recent = coachRecentSessions(all, now: now);
      expect(recent.map((s) => s.id), ['a', 'b']);
    });
  });

  group('coachSportFor', () {
    test("'wing'/'kite' vincono sul contenuto delle sessioni", () {
      expect(coachSportFor('kite', [_s('a', now, Sport.wing)]), Sport.kite);
      expect(coachSportFor('wing', [_s('a', now, Sport.kite)]), Sport.wing);
    });

    test("'both' segue lo sport della sessione più recente", () {
      expect(
        coachSportFor('both', [_s('a', now, Sport.kite), _s('b', now.subtract(const Duration(days: 3)), Sport.wing)]),
        Sport.kite,
      );
    });

    test('pref assente e nessuna sessione: wing (default onboarding 1.1)', () {
      expect(coachSportFor(null, const []), Sport.wing);
    });
  });

  group('coachLevelFor', () {
    test('accetta solo i tre livelli del DB, altrimenti intermediate', () {
      expect(coachLevelFor('learning'), 'learning');
      expect(coachLevelFor('advanced'), 'advanced');
      expect(coachLevelFor(null), 'intermediate');
      expect(coachLevelFor('pro'), 'intermediate');
    });
  });
}
