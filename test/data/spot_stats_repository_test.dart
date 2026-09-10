import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/community/spot_stats_repository.dart';
import 'package:kite/domain/sport.dart';

class _FakeSpotStatsApi implements SpotStatsApi {
  _FakeSpotStatsApi({this.stats, this.sessions = const []});

  final Map<String, dynamic>? stats;
  final List<Map<String, dynamic>> sessions;
  final List<DateTime> sinceCalls = [];

  @override
  Future<Map<String, dynamic>?> fetchStats(String spotId, {int? utcOffsetSeconds}) async => stats;

  @override
  Future<List<Map<String, dynamic>>> fetchTodaySessions(String spotId, DateTime since) async {
    sinceCalls.add(since);
    return sessions;
  }
}

void main() {
  test('SpotStats.fromRow legge la riga soppressa senza inventare numeri', () async {
    final SpotStatsRepository repo = SpotStatsRepository(
      _FakeSpotStatsApi(
        stats: {
          'riders_count': null,
          'sessions_count': null,
          'sessions_30d': null,
          'best_hour_start': null,
          'best_hour_end': null,
          'best_month': null,
          'record_jump_m': null,
          'record_speed_kn': null,
          'suppressed': true,
        },
      ),
    );

    final SpotStats? stats = await repo.stats('spot-1');
    expect(stats, isNotNull);
    expect(stats!.suppressed, isTrue);
    expect(stats.ridersCount, isNull);
    expect(stats.recordJumpM, isNull);
    expect(stats.bestWindowLabel, isNull);
  });

  test('SpotStats.fromRow costruisce la fascia oraria e il mese migliori', () async {
    final SpotStatsRepository repo = SpotStatsRepository(
      _FakeSpotStatsApi(
        stats: {
          'riders_count': 12,
          'sessions_count': 88,
          'sessions_30d': 9,
          'best_hour_start': 15,
          'best_hour_end': 18,
          'best_month': 7,
          'record_jump_m': 9.5,
          'record_speed_kn': 31.2,
          'suppressed': false,
        },
      ),
    );

    final SpotStats stats = (await repo.stats('spot-1'))!;
    expect(stats.suppressed, isFalse);
    expect(stats.ridersCount, 12);
    expect(stats.sessions30d, 9);
    expect(stats.bestWindowLabel, '15:00–18:00');
    // Il mese resta un numero: il nome localizzato lo costruisce la UI con
    // `KiteFormat.monthName` (in italiano LUGLIO, in inglese JULY).
    expect(stats.bestMonth, 7);
    expect(stats.recordJumpM, 9.5);
    expect(stats.recordSpeedKn, 31.2);
  });

  test('todaySessions: la finestra parte dalla mezzanotte locale', () async {
    final _FakeSpotStatsApi api = _FakeSpotStatsApi(
      sessions: [
        {
          'session_id': 's1',
          'user_id': 'u1',
          'display_name': 'Marco Fadda',
          'username': 'marco',
          'avatar_url': null,
          'sport': 'wing',
          'started_at': '2026-09-05T09:00:00.000Z',
          'duration_s': 5400,
          'max_jump_m': 7.9,
          'foil_time_s': 1862.0,
        },
      ],
    );
    final SpotStatsRepository repo = SpotStatsRepository(api);
    final DateTime now = DateTime(2026, 9, 5, 14, 30);

    final List<SpotTodaySession> rows = await repo.todaySessions('spot-1', now: now);

    expect(api.sinceCalls.single, DateTime(2026, 9, 5));
    expect(rows.single.riderName, 'Marco Fadda');
    expect(rows.single.sport, Sport.wing);
    expect(rows.single.maxJumpM, 7.9);
    expect(rows.single.foilTimeLabel, '31:02');
  });

  test('riga senza display_name ricade sullo username, mai su un nome inventato', () async {
    final SpotStatsRepository repo = SpotStatsRepository(
      _FakeSpotStatsApi(
        sessions: [
          {
            'session_id': 's1',
            'user_id': 'u1',
            'display_name': null,
            'username': 'kite_luca',
            'avatar_url': null,
            'sport': 'kite',
            'started_at': '2026-09-05T09:00:00.000Z',
            'duration_s': 3600,
            'max_jump_m': null,
            'foil_time_s': null,
          },
        ],
      ),
    );

    final List<SpotTodaySession> rows = await repo.todaySessions('spot-1', now: DateTime(2026, 9, 5, 14));
    expect(rows.single.riderName, 'kite_luca');
    expect(rows.single.maxJumpM, isNull);
    expect(rows.single.foilTimeLabel, isNull);
  });
}
