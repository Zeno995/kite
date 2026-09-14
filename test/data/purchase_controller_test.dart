import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:kite/data/iap/entitlement_api.dart';
import 'package:kite/data/iap/iap_providers.dart';
import 'package:kite/data/iap/purchase_controller.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import '../support/fake_entitlement_api.dart';
import '../support/fake_iap_store.dart';

/// Stesso fixture utente di `test/ui/profile_paywall_test.dart:95`.
User _fakeUser(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-08-04T00:00:00.000Z',
);

/// Attende la prima emissione di [authUserProvider] prima di restituire il
/// container: uno `StreamProvider` parte sempre in `AsyncLoading`, e senza
/// questa attesa ogni lettura successiva vedrebbe un utente sloggato
/// (stessa attesa di `test/data/profile_repository_test.dart:940`).
Future<ProviderContainer> _container({
  required FakeIapStore store,
  required FakeEntitlementApi api,
  User? user,
  Duration restoreWindow = Duration.zero,
}) async {
  final ProviderContainer container = ProviderContainer(
    overrides: [
      iapStoreProvider.overrideWithValue(store),
      entitlementApiProvider.overrideWithValue(api),
      authUserProvider.overrideWith((ref) => Stream<User?>.value(user)),
      iapRestoreWindowProvider.overrideWithValue(restoreWindow),
    ],
  );
  addTearDown(container.dispose);
  await container.read(authUserProvider.future);
  return container;
}

/// Lascia girare i microtask che lo stream di StoreKit mette in coda.
Future<void> _drain() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  group('premiumEntitlementProvider', () {
    test('false senza utente: nessuna chiamata al server', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi(premium: true);
      final ProviderContainer container = await _container(store: store, api: api);

      expect(await container.read(premiumEntitlementProvider.future), isFalse);
      expect(api.hasPremiumCalls, 0);
    });

    test('true quando has_premium() dice true', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi(premium: true);
      final ProviderContainer container =
          await _container(store: store, api: api, user: _fakeUser('u1'));

      expect(await container.read(premiumEntitlementProvider.future), isTrue);
      expect(api.hasPremiumCalls, 1);
    });

    // Fix round 1 (rilievo 3 della review di E10.15): offline lo stato è
    // *ignoto*, non `false`. Prima l'eccezione veniva inghiottita e un
    // abbonato offline leggeva "NOT ACTIVE" nel Profilo e si vedeva
    // riproporre l'acquisto nel paywall.
    test('offline: errore (stato ignoto), mai un false indovinato', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api =
          FakeEntitlementApi(hasPremiumError: Exception('network down'));
      final ProviderContainer container =
          await _container(store: store, api: api, user: _fakeUser('u1'));

      await expectLater(
        container.read(premiumEntitlementProvider.future),
        throwsA(isA<Exception>()),
      );
      // I gate premium leggono `valueOrNull ?? false`: un errore non apre
      // niente e non fa esplodere nessuna schermata.
      expect(container.read(premiumEntitlementProvider).hasError, isTrue);
      expect(container.read(premiumEntitlementProvider).valueOrNull ?? false, isFalse);
    });

    test('senza backend configurato (entitlementApiProvider null) → false', () async {
      final ProviderContainer container = ProviderContainer(
        overrides: [
          entitlementApiProvider.overrideWithValue(null),
          authUserProvider.overrideWith((ref) => Stream<User?>.value(_fakeUser('u1'))),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authUserProvider.future);

      expect(await container.read(premiumEntitlementProvider.future), isFalse);
    });
  });

  group('PurchaseController.buy', () {
    test('sloggato: nessun acquisto avviato, failure notSignedIn', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final ProviderContainer container =
          await _container(store: store, api: FakeEntitlementApi());

      await container.read(purchaseControllerProvider.notifier).buy(fakeYearly());

      expect(store.boughtProductIds, isEmpty);
      expect(container.read(purchaseControllerProvider).failure, PurchaseFailure.notSignedIn);
    });

    test('avvia l’acquisto del prodotto scelto', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final ProviderContainer container = await _container(
        store: store,
        api: FakeEntitlementApi(),
        user: _fakeUser('u1'),
      );

      await container.read(purchaseControllerProvider.notifier).buy(fakeYearly());

      expect(store.boughtProductIds, ['com.enzocorsiero.kite.pro.yearly']);
      expect(container.read(purchaseControllerProvider).phase, PurchasePhase.buying);
    });

    test('StoreKit rifiuta di aprire il foglio di pagamento → failure storeError', () async {
      final FakeIapStore store = FakeIapStore()..buySucceeds = false;
      addTearDown(store.dispose);
      final ProviderContainer container = await _container(
        store: store,
        api: FakeEntitlementApi(),
        user: _fakeUser('u1'),
      );

      await container.read(purchaseControllerProvider.notifier).buy(fakeMonthly());

      expect(container.read(purchaseControllerProvider).failure, PurchaseFailure.storeError);
    });
  });

  group('PurchaseController — stream delle transazioni', () {
    test('acquisto riuscito: JWS a verify_purchase, transazione chiusa, premium aggiornato', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi();
      final ProviderContainer container = await _container(
        store: store,
        api: api,
        user: _fakeUser('u1'),
      );
      // Il controller si iscrive allo stream alla prima lettura.
      container.read(purchaseControllerProvider);
      expect(await container.read(premiumEntitlementProvider.future), isFalse);

      api.premium = true;
      store.controller.add([fakePurchase(jws: 'header.payload.firma')]);
      await _drain();

      expect(api.verifiedJws, ['header.payload.firma']);
      expect(store.completedPurchaseIds, ['2000000900000001']);
      expect(container.read(purchaseControllerProvider).phase, PurchasePhase.success);
      expect(await container.read(premiumEntitlementProvider.future), isTrue);
    });

    test('pending (Ask to Buy): nessuna verifica, nessuna chiusura, stato pending', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi();
      final ProviderContainer container = await _container(
        store: store,
        api: api,
        user: _fakeUser('u1'),
      );
      container.read(purchaseControllerProvider);

      store.controller.add([fakePurchase(status: PurchaseStatus.pending)]);
      await _drain();

      expect(api.verifiedJws, isEmpty);
      expect(store.completedPurchaseIds, isEmpty);
      expect(container.read(purchaseControllerProvider).phase, PurchasePhase.pending);
    });

    test('annullato dall’utente: transazione chiusa, nessun messaggio d’errore', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final ProviderContainer container = await _container(
        store: store,
        api: FakeEntitlementApi(),
        user: _fakeUser('u1'),
      );
      container.read(purchaseControllerProvider);

      store.controller.add([fakePurchase(status: PurchaseStatus.canceled)]);
      await _drain();

      final PurchaseState state = container.read(purchaseControllerProvider);
      expect(state.phase, PurchasePhase.cancelled);
      expect(state.failure, isNull);
      expect(store.completedPurchaseIds, ['2000000900000001']);
    });

    test('rete assente durante la verifica: transazione NON chiusa (StoreKit la riproporrà)', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi(
        verifyError: const EntitlementVerificationException(EntitlementFailure.network),
      );
      final ProviderContainer container = await _container(
        store: store,
        api: api,
        user: _fakeUser('u1'),
      );
      container.read(purchaseControllerProvider);

      store.controller.add([fakePurchase()]);
      await _drain();

      expect(container.read(purchaseControllerProvider).failure, PurchaseFailure.network);
      expect(store.completedPurchaseIds, isEmpty);
    });

    test('403 invalid_transaction: transazione chiusa (riproporla non servirebbe a nulla)', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi(
        verifyError: const EntitlementVerificationException(EntitlementFailure.invalidTransaction),
      );
      final ProviderContainer container = await _container(
        store: store,
        api: api,
        user: _fakeUser('u1'),
      );
      container.read(purchaseControllerProvider);

      store.controller.add([fakePurchase()]);
      await _drain();

      expect(container.read(purchaseControllerProvider).failure, PurchaseFailure.invalidTransaction);
      expect(store.completedPurchaseIds, ['2000000900000001']);
    });

    test('403 unknown_product: failure dedicata, transazione NON chiusa (allowlist server da aggiornare)', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi(
        verifyError: const EntitlementVerificationException(EntitlementFailure.unknownProduct),
      );
      final ProviderContainer container = await _container(
        store: store,
        api: api,
        user: _fakeUser('u1'),
      );
      container.read(purchaseControllerProvider);

      store.controller.add([fakePurchase()]);
      await _drain();

      expect(container.read(purchaseControllerProvider).failure, PurchaseFailure.unknownProduct);
      expect(store.completedPurchaseIds, isEmpty);
    });

    test('409 already_linked: failure dedicata, transazione chiusa', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi(
        verifyError: const EntitlementVerificationException(EntitlementFailure.alreadyLinked),
      );
      final ProviderContainer container = await _container(
        store: store,
        api: api,
        user: _fakeUser('u1'),
      );
      container.read(purchaseControllerProvider);

      store.controller.add([fakePurchase()]);
      await _drain();

      expect(container.read(purchaseControllerProvider).failure, PurchaseFailure.alreadyLinked);
      expect(store.completedPurchaseIds, ['2000000900000001']);
    });

    test('transazione in errore da StoreKit: messaggio dello store conservato', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final ProviderContainer container = await _container(
        store: store,
        api: FakeEntitlementApi(),
        user: _fakeUser('u1'),
      );
      container.read(purchaseControllerProvider);

      final PurchaseDetails errored = fakePurchase(status: PurchaseStatus.error)
        ..error = IAPError(
          source: 'app_store',
          code: 'storekit_generic',
          message: 'Impossibile connettersi ad iTunes Store',
        );
      store.controller.add([errored]);
      await _drain();

      final PurchaseState state = container.read(purchaseControllerProvider);
      expect(state.failure, PurchaseFailure.storeError);
      expect(state.storeMessage, 'Impossibile connettersi ad iTunes Store');
      expect(store.completedPurchaseIds, ['2000000900000001']);
    });

    test('verifica ok ma abbonamento non attivo (scaduto) → failure notActive', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi(
        verifyResult: const PremiumStatus(active: false, productId: 'com.enzocorsiero.kite.pro.yearly'),
      );
      final ProviderContainer container = await _container(
        store: store,
        api: api,
        user: _fakeUser('u1'),
      );
      container.read(purchaseControllerProvider);

      store.controller.add([fakePurchase(status: PurchaseStatus.restored)]);
      await _drain();

      expect(container.read(purchaseControllerProvider).failure, PurchaseFailure.notActive);
    });
  });

  group('PurchaseController.restore', () {
    test('ripristina un abbonamento: restorePurchases chiamata, JWS verificato, success', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final FakeEntitlementApi api = FakeEntitlementApi();
      final ProviderContainer container = await _container(
        store: store,
        api: api,
        user: _fakeUser('u1'),
        restoreWindow: const Duration(seconds: 2),
      );
      container.read(purchaseControllerProvider);

      final Future<void> restoring =
          container.read(purchaseControllerProvider.notifier).restore();
      await _drain();
      api.premium = true;
      store.controller.add([
        fakePurchase(status: PurchaseStatus.restored, jws: 'restored.jws.firma'),
      ]);
      await restoring;

      expect(store.restoreCalls, 1);
      expect(api.verifiedJws, ['restored.jws.firma']);
      expect(container.read(purchaseControllerProvider).phase, PurchasePhase.success);
    });

    test('niente da ripristinare: messaggio onesto, non un finto successo', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final ProviderContainer container = await _container(
        store: store,
        api: FakeEntitlementApi(),
        user: _fakeUser('u1'),
      );
      container.read(purchaseControllerProvider);

      await container.read(purchaseControllerProvider.notifier).restore();

      expect(store.restoreCalls, 1);
      expect(container.read(purchaseControllerProvider).failure, PurchaseFailure.nothingToRestore);
    });

    test('sloggato: nessun ripristino tentato', () async {
      final FakeIapStore store = FakeIapStore();
      addTearDown(store.dispose);
      final ProviderContainer container =
          await _container(store: store, api: FakeEntitlementApi());

      await container.read(purchaseControllerProvider.notifier).restore();

      expect(store.restoreCalls, 0);
      expect(container.read(purchaseControllerProvider).failure, PurchaseFailure.notSignedIn);
    });
  });
}
