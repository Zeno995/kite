import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:kite/data/iap/iap_providers.dart';
import 'package:kite/data/iap/iap_store.dart';

import '../support/fake_iap_store.dart';

void main() {
  test('KiteProducts: gli id sono quelli creati in App Store Connect', () {
    expect(KiteProducts.monthlyId, 'com.enzocorsiero.kite.pro.monthly');
    expect(KiteProducts.yearlyId, 'com.enzocorsiero.kite.pro.yearly');
    expect(KiteProducts.all, {KiteProducts.monthlyId, KiteProducts.yearlyId});
  });

  test('IapCatalog espone i due piani per id e sa se è completo', () {
    final IapCatalog full = IapCatalog(
      products: <ProductDetails>[fakeMonthly(), fakeYearly()],
      notFoundIds: const <String>{},
    );
    expect(full.monthly?.id, KiteProducts.monthlyId);
    expect(full.yearly?.id, KiteProducts.yearlyId);
    expect(full.isComplete, isTrue);
    // Il prezzo NON è mai calcolato da noi: arriva già formattato e
    // localizzato da StoreKit (`ProductDetails.price`).
    expect(full.yearly?.price, '34,99 €');

    final IapCatalog partial = IapCatalog(
      products: <ProductDetails>[fakeMonthly()],
      notFoundIds: <String>{KiteProducts.yearlyId},
    );
    expect(partial.yearly, isNull);
    expect(partial.isComplete, isFalse);
  });

  test('iapCatalogProvider chiede allo store esattamente i due id', () async {
    final FakeIapStore store = FakeIapStore();
    addTearDown(store.dispose);
    final ProviderContainer container = ProviderContainer(
      overrides: [iapStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    final IapCatalog catalog = await container.read(iapCatalogProvider.future);
    expect(store.queryCalls, 1);
    expect(catalog.products.map((ProductDetails p) => p.id).toSet(), KiteProducts.all);
  });

  test('iapCatalogProvider: store assente → StoreUnavailableException(unsupportedPlatform)', () async {
    final ProviderContainer container = ProviderContainer(
      overrides: [iapStoreProvider.overrideWithValue(null)],
    );
    addTearDown(container.dispose);

    await expectLater(
      container.read(iapCatalogProvider.future),
      throwsA(isA<StoreUnavailableException>()
          .having((StoreUnavailableException e) => e.reason, 'reason', StoreUnavailableReason.unsupportedPlatform)),
    );
  });

  test('iapCatalogProvider: acquisti disabilitati sul device → storeDisabled', () async {
    final FakeIapStore store = FakeIapStore(available: false);
    addTearDown(store.dispose);
    final ProviderContainer container = ProviderContainer(
      overrides: [iapStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    await expectLater(
      container.read(iapCatalogProvider.future),
      throwsA(isA<StoreUnavailableException>()
          .having((StoreUnavailableException e) => e.reason, 'reason', StoreUnavailableReason.storeDisabled)),
    );
  });

  test('iapCatalogProvider: prodotti non trovati → productsMissing (mai prezzi inventati)', () async {
    final FakeIapStore store = FakeIapStore(
      products: <ProductDetails>[fakeMonthly()],
      notFoundIds: <String>{KiteProducts.yearlyId},
    );
    addTearDown(store.dispose);
    final ProviderContainer container = ProviderContainer(
      overrides: [iapStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    await expectLater(
      container.read(iapCatalogProvider.future),
      throwsA(isA<StoreUnavailableException>()
          .having((StoreUnavailableException e) => e.reason, 'reason', StoreUnavailableReason.productsMissing)),
    );
  });

  test('il file StoreKit di debug dichiara gli stessi due id e i prezzi decisi', () {
    // ios/Kite.storekit serve solo al simulatore, ma se diverge dagli id
    // del codice il test manuale mente: qui lo si tiene allineato.
    final String raw = File('ios/Kite.storekit').readAsStringSync();
    final Map<String, dynamic> conf = jsonDecode(raw) as Map<String, dynamic>;
    final List<dynamic> groups = conf['subscriptionGroups'] as List<dynamic>;
    final List<dynamic> subs = (groups.single as Map<String, dynamic>)['subscriptions'] as List<dynamic>;
    final Map<String, String> prices = {
      for (final dynamic s in subs)
        (s as Map<String, dynamic>)['productID'] as String: s['displayPrice'] as String,
    };
    expect(prices.keys.toSet(), KiteProducts.all);
    expect(prices[KiteProducts.monthlyId], '4.99');
    expect(prices[KiteProducts.yearlyId], '34.99');
  });
}
