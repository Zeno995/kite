import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kite/data/community/leaderboard_providers.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/domain/sport.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Fake [LeaderboardApi] — no network, hits none of `supabase_flutter`,
/// same technique `test/data/feed_repository_test.dart`'s `FakeFeedApi`
/// uses for [FeedApi].
class FakeLeaderboardApi implements LeaderboardApi {
  final List<Map<String, dynamic>> rows = [];
  Map<String, dynamic>? myRankRow;
  final List<String> callLog = [];

  @override
  Future<List<Map<String, dynamic>>> fetchLeaderboard({
    required String period,
    required String sport,
    required String metric,
    String? spotId,
    int limit = 50,
  }) async {
    callLog.add('fetchLeaderboard:$period:$sport:$metric:$spotId');
    final List<Map<String, dynamic>> sorted = List.of(rows)
      ..sort((a, b) => (a['rank'] as int).compareTo(b['rank'] as int));
    return sorted.take(limit).toList();
  }

  @override
  Future<Map<String, dynamic>?> fetchMyRank({
    required String period,
    required String sport,
    required String metric,
    String? spotId,
  }) async {
    callLog.add('fetchMyRank:$period:$sport:$metric:$spotId');
    return myRankRow;
  }
}

Map<String, dynamic> _row({
  required int rank,
  required String userId,
  String? displayName,
  String? username,
  required double value,
}) => {'rank': rank, 'user_id': userId, 'username': username, 'display_name': displayName, 'value': value};

void main() {
  group('LeaderboardRepository.fetch — signed out', () {
    test('never calls get_my_rank, You is always null', () async {
      final FakeLeaderboardApi api = FakeLeaderboardApi()
        ..rows.addAll([
          _row(rank: 1, userId: 'u1', displayName: 'Andrea Bianco', value: 14.80),
          _row(rank: 2, userId: 'u2', displayName: 'Sofia Marino', value: 13.20),
        ]);
      final LeaderboardRepository repo = LeaderboardRepository(api);

      final LeaderboardPage page = await repo.fetch(
        period: LeaderboardPeriod.month,
        metric: LeaderboardMetric.height,
        sport: Sport.kite,
      );

      expect(page.you, isNull);
      expect(page.entries, hasLength(2));
      expect(api.callLog.any((c) => c.startsWith('fetchMyRank')), isFalse);
    });
  });

  group('LeaderboardRepository.fetch — ordering', () {
    test('entries come back rank-ascending regardless of server row order', () async {
      final FakeLeaderboardApi api = FakeLeaderboardApi()
        ..rows.addAll([
          _row(rank: 3, userId: 'u3', displayName: 'Kim Larsen', value: 12.95),
          _row(rank: 1, userId: 'u1', displayName: 'Andrea Bianco', value: 14.80),
          _row(rank: 2, userId: 'u2', displayName: 'Sofia Marino', value: 13.20),
        ]);
      final LeaderboardRepository repo = LeaderboardRepository(api);

      final LeaderboardPage page = await repo.fetch(
        period: LeaderboardPeriod.month,
        metric: LeaderboardMetric.height,
        sport: Sport.kite,
      );

      expect(page.entries.map((e) => e.rank).toList(), [1, 2, 3]);
      expect(page.entries.map((e) => e.name).toList(), ['Andrea Bianco', 'Sofia Marino', 'Kim Larsen']);
    });

    test('display_name wins over username; falls back to "Rider" when both are blank', () async {
      final FakeLeaderboardApi api = FakeLeaderboardApi()
        ..rows.addAll([
          _row(rank: 1, userId: 'u1', displayName: 'Andrea Bianco', username: 'andreab', value: 10),
          _row(rank: 2, userId: 'u2', displayName: null, username: 'sofiam', value: 9),
          _row(rank: 3, userId: 'u3', displayName: null, username: null, value: 8),
        ]);
      final LeaderboardRepository repo = LeaderboardRepository(api);

      final LeaderboardPage page = await repo.fetch(
        period: LeaderboardPeriod.week,
        metric: LeaderboardMetric.speed,
        sport: Sport.wing,
      );

      expect(page.entries[0].name, 'Andrea Bianco');
      expect(page.entries[1].name, 'sofiam');
      expect(page.entries[2].name, 'Rider');
    });

    test('jumpsCount is always null — no such column server-side (data honesty)', () async {
      final FakeLeaderboardApi api = FakeLeaderboardApi()
        ..rows.add(_row(rank: 1, userId: 'u1', displayName: 'Andrea Bianco', value: 10));
      final LeaderboardRepository repo = LeaderboardRepository(api);

      final LeaderboardPage page = await repo.fetch(
        period: LeaderboardPeriod.all,
        metric: LeaderboardMetric.distance,
        sport: Sport.kite,
      );

      expect(page.entries.single.jumpsCount, isNull);
    });
  });

  group('LeaderboardRepository.fetch — signed in', () {
    test('You row is synthesized from get_my_rank with name "You"', () async {
      final FakeLeaderboardApi api = FakeLeaderboardApi()
        ..rows.add(_row(rank: 1, userId: 'other', displayName: 'Andrea Bianco', value: 14.80))
        ..myRankRow = {'rank': 14, 'value': 8.42};
      final LeaderboardRepository repo = LeaderboardRepository(api);

      final LeaderboardPage page = await repo.fetch(
        period: LeaderboardPeriod.month,
        metric: LeaderboardMetric.height,
        sport: Sport.wing,
        currentUserId: 'me',
      );

      expect(page.you, isNotNull);
      expect(page.you!.name, 'You');
      expect(page.you!.rank, 14);
      expect(page.you!.valueM, 8.42);
      expect(page.you!.isYou, isTrue);
      expect(page.you!.jumpsCount, isNull);
      expect(page.you!.weekDeltaLabel, isNull);
    });

    test('signed in but not ranked: You stays null, same as the mock\'s youEntry == null case', () async {
      final FakeLeaderboardApi api = FakeLeaderboardApi()..myRankRow = null;
      final LeaderboardRepository repo = LeaderboardRepository(api);

      final LeaderboardPage page = await repo.fetch(
        period: LeaderboardPeriod.week,
        metric: LeaderboardMetric.foilTime,
        sport: Sport.wing,
        currentUserId: 'me',
      );

      expect(page.you, isNull);
    });

    test('the signed-in user\'s own row is filtered out of entries — never shown twice', () async {
      final FakeLeaderboardApi api = FakeLeaderboardApi()
        ..rows.addAll([
          _row(rank: 1, userId: 'other', displayName: 'Andrea Bianco', value: 14.80),
          _row(rank: 5, userId: 'me', displayName: 'My Own Name', value: 10),
        ])
        ..myRankRow = {'rank': 5, 'value': 10};
      final LeaderboardRepository repo = LeaderboardRepository(api);

      final LeaderboardPage page = await repo.fetch(
        period: LeaderboardPeriod.month,
        metric: LeaderboardMetric.height,
        sport: Sport.kite,
        currentUserId: 'me',
      );

      expect(page.entries.map((e) => e.name), isNot(contains('My Own Name')));
      expect(page.entries, hasLength(1));
      expect(page.you!.rank, 5);
    });
  });

  group('LeaderboardPeriod/LeaderboardMetric wire values', () {
    test('period wire values match the get_leaderboard/get_my_rank contract', () {
      expect(LeaderboardPeriod.week.wire, 'week');
      expect(LeaderboardPeriod.month.wire, 'month');
      expect(LeaderboardPeriod.all.wire, 'all');
    });

    test('metric wire values match the leaderboard_mv contract', () {
      expect(LeaderboardMetric.height.wire, 'max_jump_m');
      expect(LeaderboardMetric.airtime.wire, 'total_airtime_s');
      expect(LeaderboardMetric.speed.wire, 'max_speed_kn');
      expect(LeaderboardMetric.distance.wire, 'distance_m');
      expect(LeaderboardMetric.foilTime.wire, 'foil_time_s');
    });
  });

  test('leaderboardSportProvider: "both" apre su wing ma resta scrivibile e persistente (A36)', () async {
    SharedPreferences.setMockInitialValues({'pref_sport': 'both'});
    final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
    final ProviderContainer container = ProviderContainer(
      overrides: [preferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    expect(container.read(leaderboardSportProvider), Sport.wing);

    await container.read(leaderboardSportProvider.notifier).select(Sport.kite);
    expect(container.read(leaderboardSportProvider), Sport.kite);
    expect(prefs.leaderboardSport, 'kite');

    // Un nuovo container legge la scelta persistita, non più il default.
    final ProviderContainer reopened = ProviderContainer(
      overrides: [preferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(reopened.dispose);
    expect(reopened.read(leaderboardSportProvider), Sport.kite);
  });
}
