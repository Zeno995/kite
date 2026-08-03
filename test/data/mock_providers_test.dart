import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/mock/mock_providers.dart';

void main() {
  late ProviderContainer container;
  setUp(() => container = ProviderContainer());
  tearDown(() => container.dispose());

  test('windNowProvider matches ui-spec §3 2.1 (22 KT, gust 27, SSE)', () {
    final wind = container.read(windNowProvider);
    expect(wind.speedKt, 22);
    expect(wind.gustKt, 27);
    expect(wind.dirLabel, 'SSE');
  });

  test("feedPostsProvider matches Marco Fadda's sample metrics (§3 5.1)", () {
    final posts = container.read(feedPostsProvider);
    final marco = posts.firstWhere((p) => p.authorName == 'Marco Fadda');
    expect(marco.heightM, 7.90);
    expect(marco.topSpeedKt, 24.8);
    expect(marco.pumpPerMin, 44);
    expect(marco.foilTimeLabel, '31:02');
  });

  test('leaderboardEntriesProvider #1 matches the sample (§3 6.1)', () {
    final entries = container.read(leaderboardEntriesProvider);
    final first = entries.firstWhere((e) => e.rank == 1);
    expect(first.name, 'Andrea Bianco');
    expect(first.valueM, 14.80);

    final you = entries.firstWhere((e) => e.isYou);
    expect(you.rank, 14);
    expect(you.valueM, 8.42);
  });

  test('subscriptionStatusProvider matches the Kite Pro sample (§3 10.1)', () {
    final sub = container.read(subscriptionStatusProvider);
    expect(sub.planLabel, 'Kite Pro');
    expect(sub.priceLabel, '39€/YR');
    expect(sub.isActive, isTrue);
  });

  test('paywallPricingProvider matches the sample (§3 11.1)', () {
    final pricing = container.read(paywallPricingProvider);
    expect(pricing.yearlyPriceEur, 39);
    expect(pricing.yearlyDiscountPct, 35);
    expect(pricing.trialDays, 14);
  });
}
