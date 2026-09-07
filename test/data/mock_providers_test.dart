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

  test('subscriptionStatusProvider è inattivo e senza rinnovo/prezzo inventati (E5.1)', () {
    final sub = container.read(subscriptionStatusProvider);
    expect(sub.planLabel, 'Kite Pro');
    expect(sub.isActive, isFalse);
    expect(sub.renewsOnLabel, isEmpty);
    expect(sub.priceLabel, isEmpty);
  });

  test('paywallPricingProvider riflette il listino deciso (34,99 €/anno, 4,99 €/mese)', () {
    final pricing = container.read(paywallPricingProvider);
    expect(pricing.monthlyPriceEur, 4.99);
    expect(pricing.yearlyPriceEur, 34.99);
    expect(pricing.yearlyDiscountPct, 42);
  });

  test('paywallFreeFeaturesProvider non promette GPX export gratis', () {
    expect(container.read(paywallFreeFeaturesProvider), isNot(contains('GPX export')));
  });
}
