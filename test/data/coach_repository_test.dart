import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/coach/coach_repository.dart';
import 'package:kite/data/session_providers.dart';
import 'package:kite/domain/coach_models.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/maneuver.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/metrics/foil_metrics.dart';
import 'package:kite/metrics/speed_stats.dart';

SessionListItem _session({
  required String id,
  required DateTime startedAt,
  int durationS = 3600,
  double maxJumpM = 6,
  double maxSpeedMs = 12,
  int foilTimeS = 1800,
  int pumpCount = 40,
  bool gybeSuccess = true,
  String? spotName = 'Lo Stagnone',
}) {
  return SessionListItem(
    id: id,
    sport: Sport.wing,
    startedAt: startedAt,
    durationS: durationS,
    spotName: spotName,
    spotId: null,
    feeling: null,
    visibility: 'private',
    syncStatus: 'local',
    syncError: null,
    publishedAt: null,
    fingerprint: 0,
    metrics: SessionMetrics(
      speed: SpeedStats(
        maxSpeedMs: maxSpeedMs,
        avgMovingSpeedMs: maxSpeedMs / 2,
        distanceM: 12000,
        movingTimeS: durationS,
      ),
      jumps: [
        Jump(tTakeoffMs: 1000, airtimeMs: 2400, heightM: maxJumpM, landingPeakG: 2.1),
      ],
      maneuvers: [
        Maneuver(
          tStartMs: 0,
          tEndMs: 2000,
          kind: ManeuverKind.gybe,
          success: gybeSuccess,
          entrySpeedMs: 10,
          exitSpeedMs: 9,
        ),
      ],
      foil: FoilMetrics(foilTimeS: foilTimeS, foilRatio: 0.5, pumpCount: pumpCount),
      issues: const [],
    ),
  );
}

/// Fake [CoachApi] — nessuna rete, stessa tecnica dei fake di
/// `test/data/spot_repository_test.dart`.
class _FakeCoachApi implements CoachApi {
  Map<String, dynamic>? lastBody;
  Map<String, dynamic> response = <String, dynamic>{
    'cached': false,
    'model': 'deepseek-chat',
    'createdAt': '2026-09-05T10:00:00.000Z',
    'insights': <Map<String, dynamic>>[
      {'kind': 'pattern', 'headline': 'Atterri più duro in toeside', 'body': 'Dettaglio.'},
    ],
  };
  Object? throwOnInvoke;

  Map<String, dynamic>? consentRow;
  final List<bool> consentWrites = <bool>[];

  @override
  Future<Map<String, dynamic>> invokeCoach(Map<String, dynamic> body) async {
    lastBody = body;
    final Object? failure = throwOnInvoke;
    if (failure != null) throw failure;
    return response;
  }

  @override
  Future<Map<String, dynamic>?> fetchConsent(String userId) async => consentRow;

  @override
  Future<void> writeConsent({required String userId, required bool granted}) async {
    consentWrites.add(granted);
    consentRow = granted
        ? <String, dynamic>{'opted_in_at': '2026-09-05T10:00:00.000Z', 'revoked_at': null}
        : <String, dynamic>{
            'opted_in_at': '2026-09-05T10:00:00.000Z',
            'revoked_at': '2026-09-05T11:00:00.000Z',
          };
  }
}

void main() {
  final DateTime now = DateTime(2026, 9, 5, 12);

  group('buildCoachMetrics (E10.3)', () {
    test('aggrega solo numeri: nessun nome di spot, id o data nel payload', () {
      final Map<String, num> metrics = buildCoachMetrics(
        [
          _session(id: 'a', startedAt: now.subtract(const Duration(days: 2))),
          _session(id: 'b', startedAt: now.subtract(const Duration(days: 9)), maxJumpM: 8.42),
        ],
        now: now,
      );

      expect(metrics['sessions'], 2);
      expect(metrics['days'], 30);
      expect(metrics['maxJumpM'], 8.42);
      expect(metrics['hoursOnWater'], 2);
      // Data honesty + privacy: nessuna chiave fuori dalla whitelist server.
      expect(metrics.keys.any((String k) => k.toLowerCase().contains('spot')), isFalse);
      expect(metrics.keys.any((String k) => k.toLowerCase().contains('id')), isFalse);
      expect(metrics.values.every((num v) => v.isFinite), isTrue);
    });

    test('esclude le sessioni fuori finestra e non inventa metriche assenti', () {
      final Map<String, num> metrics = buildCoachMetrics(
        [
          _session(id: 'recente', startedAt: now.subtract(const Duration(days: 3))),
          _session(id: 'vecchia', startedAt: now.subtract(const Duration(days: 90)), maxJumpM: 99),
        ],
        now: now,
      );
      expect(metrics['sessions'], 1);
      expect(metrics['maxJumpM'], 6);
      expect(metrics.containsKey('gustKn'), isFalse);
    });

    test('senza salti né foil non emette le chiavi corrispondenti', () {
      final SessionListItem bare = SessionListItem(
        id: 'bare',
        sport: Sport.kite,
        startedAt: now.subtract(const Duration(days: 1)),
        durationS: 1800,
        spotName: null,
        spotId: null,
        feeling: null,
        visibility: 'private',
        syncStatus: 'local',
        syncError: null,
        publishedAt: null,
        fingerprint: 0,
        metrics: const SessionMetrics(
          speed: SpeedStats(maxSpeedMs: 0, avgMovingSpeedMs: 0, distanceM: 0, movingTimeS: 0),
          jumps: [],
          maneuvers: [],
          foil: null,
          issues: [],
        ),
      );
      final Map<String, num> metrics = buildCoachMetrics([bare], now: now);
      expect(metrics['sessions'], 1);
      expect(metrics.containsKey('maxJumpM'), isFalse);
      expect(metrics.containsKey('foilPct'), isFalse);
      expect(metrics.containsKey('pumpPerMin'), isFalse);
    });

    test('una manovra non giudicabile resta fuori dal tasso di riuscita', () {
      final SessionListItem s = _session(
        id: 'a',
        startedAt: now.subtract(const Duration(days: 1)),
      );
      final SessionListItem unjudged = SessionListItem(
        id: 'b',
        sport: s.sport,
        startedAt: s.startedAt,
        durationS: s.durationS,
        spotName: s.spotName,
        spotId: null,
        feeling: null,
        visibility: 'private',
        syncStatus: 'local',
        syncError: null,
        publishedAt: null,
        fingerprint: 0,
        metrics: SessionMetrics(
          speed: s.metrics.speed,
          jumps: s.metrics.jumps,
          maneuvers: const [
            Maneuver(
              tStartMs: 0,
              tEndMs: 2000,
              kind: ManeuverKind.gybe,
              success: null,
              entrySpeedMs: null,
              exitSpeedMs: null,
            ),
          ],
          foil: s.metrics.foil,
          issues: const [],
        ),
      );
      final Map<String, num> metrics = buildCoachMetrics([s, unjudged], now: now);
      // 1 gybe riuscita su 1 giudicabile: la manovra senza esito misurato non
      // è un fallimento (A52), quindi non abbassa la percentuale a 50.
      expect(metrics['gybeSuccessPct'], 100);
    });
  });

  group('CoachRepository (E10.3)', () {
    test('insights invia scope/level/sport e metriche, mai il nome dello spot', () async {
      final _FakeCoachApi api = _FakeCoachApi();
      final CoachRepository repo = CoachRepository(api);

      final CoachResult result = await repo.insights(
        sessions: [_session(id: 'a', startedAt: now.subtract(const Duration(days: 1)))],
        sport: Sport.wing,
        level: 'intermediate',
        now: now,
      );

      expect(result.insights.single.kind, CoachInsightKind.pattern);
      expect(result.cached, isFalse);
      final Map<String, dynamic> body = api.lastBody!;
      expect(body['scope'], 'period');
      expect(body['scopeKey'], 'period:30');
      expect(body['level'], 'intermediate');
      expect(body['sport'], 'wing');
      expect(body['locale'], 'it');
      expect(body.containsKey('question'), isFalse);
      expect(body.toString().contains('Stagnone'), isFalse);
    });

    test('answer manda scope chat con la domanda e ritorna un solo insight', () async {
      final _FakeCoachApi api = _FakeCoachApi();
      api.response = <String, dynamic>{
        'cached': false,
        'model': 'deepseek-chat',
        'createdAt': '2026-09-05T10:00:00.000Z',
        'insights': <Map<String, dynamic>>[
          {'kind': 'answer', 'headline': 'Vento in calo', 'body': 'Serve più portanza.'},
        ],
      };
      final CoachRepository repo = CoachRepository(api);

      final CoachInsight answer = await repo.answer(
        question: 'Perché cala il foil time?',
        sessions: [_session(id: 'a', startedAt: now.subtract(const Duration(days: 1)))],
        sport: Sport.wing,
        level: 'intermediate',
        now: now,
      );

      expect(answer.kind, CoachInsightKind.answer);
      expect(answer.body, 'Serve più portanza.');
      expect(api.lastBody!['scope'], 'chat');
      expect(api.lastBody!['question'], 'Perché cala il foil time?');
      expect((api.lastBody!['scopeKey'] as String).startsWith('chat:'), isTrue);
    });

    test('traduce gli stati HTTP in eccezioni tipizzate', () async {
      final _FakeCoachApi api = _FakeCoachApi();
      final CoachRepository repo = CoachRepository(api);
      final List<SessionListItem> sessions = [
        _session(id: 'a', startedAt: now.subtract(const Duration(days: 1))),
      ];

      api.throwOnInvoke = const CoachHttpStatus(402);
      await expectLater(
        repo.insights(sessions: sessions, sport: Sport.wing, level: 'intermediate', now: now),
        throwsA(isA<CoachPremiumRequiredException>()),
      );
      api.throwOnInvoke = const CoachHttpStatus(403);
      await expectLater(
        repo.insights(sessions: sessions, sport: Sport.wing, level: 'intermediate', now: now),
        throwsA(isA<CoachConsentRequiredException>()),
      );
      api.throwOnInvoke = const CoachHttpStatus(429);
      await expectLater(
        repo.insights(sessions: sessions, sport: Sport.wing, level: 'intermediate', now: now),
        throwsA(isA<CoachQuotaExceededException>()),
      );
      api.throwOnInvoke = const CoachHttpStatus(502);
      await expectLater(
        repo.insights(sessions: sessions, sport: Sport.wing, level: 'intermediate', now: now),
        throwsA(isA<CoachUnavailableException>()),
      );
    });

    test('una risposta senza insight utilizzabili è un errore, non una lista vuota', () async {
      final _FakeCoachApi api = _FakeCoachApi();
      api.response = <String, dynamic>{'cached': false, 'insights': <Map<String, dynamic>>[]};
      final CoachRepository repo = CoachRepository(api);
      await expectLater(
        repo.insights(
          sessions: [_session(id: 'a', startedAt: now.subtract(const Duration(days: 1)))],
          sport: Sport.wing,
          level: 'intermediate',
          now: now,
        ),
        throwsA(isA<CoachUnavailableException>()),
      );
    });

    test('consenso: assente -> false, concesso -> true, revocato -> false', () async {
      final _FakeCoachApi api = _FakeCoachApi();
      final CoachRepository repo = CoachRepository(api);

      expect(await repo.hasConsent('u1'), isFalse);
      await repo.grantConsent('u1');
      expect(api.consentWrites, [true]);
      expect(await repo.hasConsent('u1'), isTrue);
      await repo.revokeConsent('u1');
      expect(api.consentWrites, [true, false]);
      expect(await repo.hasConsent('u1'), isFalse);
    });
  });
}
