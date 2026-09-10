import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../core/kite_log.dart';
import 'iap_store.dart';

/// `null` fuori da iOS/macOS: `InAppPurchase.instance` asserisce se nessuna
/// implementazione di piattaforma è registrata, quindi non va nemmeno
/// costruita (Android arriverà con E12 e la sua implementazione Play).
/// Sovrascritto nei test con `FakeIapStore`.
final iapStoreProvider = Provider<IapStore?>((ref) {
  final bool supported =
      defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS;
  if (!supported) return null;
  return InAppPurchaseIapStore(InAppPurchase.instance);
});

/// Catalogo StoreKit: unica fonte dei prezzi mostrati nel paywall. Fallisce
/// (non ripiega su valori nostri) quando lo store non è utilizzabile — il
/// paywall trasforma l'errore in uno stato leggibile (E10.15).
final iapCatalogProvider = FutureProvider<IapCatalog>((ref) async {
  final IapStore? store = ref.watch(iapStoreProvider);
  if (store == null) {
    throw const StoreUnavailableException(StoreUnavailableReason.unsupportedPlatform);
  }
  if (!await store.isAvailable()) {
    throw const StoreUnavailableException(StoreUnavailableReason.storeDisabled);
  }
  final IapCatalog catalog = await store.queryProducts(KiteProducts.all);
  if (!catalog.isComplete) {
    KiteLog.e(
      'iap',
      'catalogo StoreKit incompleto: mancano ${catalog.notFoundIds.join(", ")}',
    );
    throw StoreUnavailableException(
      StoreUnavailableReason.productsMissing,
      catalog.notFoundIds.join(','),
    );
  }
  return catalog;
});
