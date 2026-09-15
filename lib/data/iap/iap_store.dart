/// Confine fra l'app e StoreKit. Tutto ciò che tocca `in_app_purchase` vive
/// qui dietro [IapStore], così i test (paywall compreso) girano con
/// `FakeIapStore` senza canali di piattaforma — stessa separazione che
/// `weather_providers.dart` usa fra `WeatherApi` e `SupabaseWeatherApi`.
///
/// Regola di data honesty per tutto E10: i prezzi NON esistono nel codice.
/// L'unica fonte è `ProductDetails.price`, già formattato e localizzato da
/// StoreKit per lo storefront dell'utente. Se il catalogo non arriva, il
/// paywall mostra un errore, mai una cifra.
library;

import 'package:in_app_purchase/in_app_purchase.dart';

/// Identificatori dei prodotti auto-renewable creati in App Store Connect
/// (vedi il prerequisito [UTENTE] di E10.15). Gli stessi id stanno in
/// `ios/Kite.storekit` per il test locale e nell'allowlist della Edge
/// Function `verify_purchase` (E10.12).
abstract final class KiteProducts {
  static const String monthlyId = 'com.enzocorsiero.kite.pro.monthly';
  static const String yearlyId = 'com.enzocorsiero.kite.pro.yearly';
  static const Set<String> all = <String>{monthlyId, yearlyId};

  /// Reference name del gruppo di abbonamento in App Store Connect: i due
  /// piani devono stare nello stesso gruppo, altrimenti l'utente può
  /// ritrovarsi con due abbonamenti attivi insieme.
  static const String subscriptionGroup = 'kite_pro';
}

/// Perché il catalogo non è disponibile. Nessuno di questi casi produce un
/// prezzo di ripiego: il paywall mostra lo stato corrispondente.
enum StoreUnavailableReason {
  /// Piattaforma senza StoreKit (Android di E12, test, desktop).
  unsupportedPlatform,

  /// `InAppPurchase.isAvailable()` falso: acquisti disattivati dal device
  /// (restrizioni Screen Time) o store irraggiungibile.
  storeDisabled,

  /// Lo store risponde ma non conosce uno dei due id (prodotto non ancora
  /// approvato, o bundle id sbagliato).
  productsMissing,
}

class StoreUnavailableException implements Exception {
  const StoreUnavailableException(this.reason, [this.detail]);

  final StoreUnavailableReason reason;
  final String? detail;

  @override
  String toString() => 'StoreUnavailableException(${reason.name}${detail == null ? '' : ', $detail'})';
}

/// I due piani letti dallo store, più gli id che lo store non conosce.
class IapCatalog {
  const IapCatalog({required this.products, required this.notFoundIds});

  final List<ProductDetails> products;
  final Set<String> notFoundIds;

  ProductDetails? byId(String id) {
    for (final ProductDetails p in products) {
      if (p.id == id) return p;
    }
    return null;
  }

  ProductDetails? get monthly => byId(KiteProducts.monthlyId);
  ProductDetails? get yearly => byId(KiteProducts.yearlyId);

  /// `true` solo con entrambi i piani: il paywall non mostra mai un solo
  /// prezzo lasciando intendere che l'altro esista.
  bool get isComplete => monthly != null && yearly != null;
}

/// Contratto minimo verso StoreKit: solo ciò che il paywall usa davvero.
abstract interface class IapStore {
  Future<bool> isAvailable();
  Future<IapCatalog> queryProducts(Set<String> ids);

  /// Emette ogni transazione osservata da StoreKit, comprese quelle
  /// arrivate fuori dall'app (rinnovo, "Ask to Buy" approvato, ripristino).
  Stream<List<PurchaseDetails>> get purchaseStream;

  /// `false` se StoreKit ha rifiutato di aprire il foglio di pagamento.
  Future<bool> buy(ProductDetails product);

  Future<void> restorePurchases();

  /// Da chiamare SOLO dopo aver concesso l'entitlement lato server:
  /// finché la transazione non è finita, StoreKit la ripropone a ogni
  /// avvio (è la nostra rete di sicurezza contro le verifiche perse).
  Future<void> completePurchase(PurchaseDetails purchase);
}

class InAppPurchaseIapStore implements IapStore {
  InAppPurchaseIapStore(this._iap);

  final InAppPurchase _iap;

  @override
  Future<bool> isAvailable() => _iap.isAvailable();

  @override
  Future<IapCatalog> queryProducts(Set<String> ids) async {
    final ProductDetailsResponse response = await _iap.queryProductDetails(ids);
    final IAPError? error = response.error;
    if (error != null) {
      throw StoreUnavailableException(
        StoreUnavailableReason.storeDisabled,
        '${error.code}: ${error.message}',
      );
    }
    return IapCatalog(
      products: response.productDetails,
      notFoundIds: response.notFoundIDs.toSet(),
    );
  }

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => _iap.purchaseStream;

  @override
  Future<bool> buy(ProductDetails product) =>
      _iap.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: product));

  @override
  Future<void> restorePurchases() => _iap.restorePurchases();

  @override
  Future<void> completePurchase(PurchaseDetails purchase) => _iap.completePurchase(purchase);
}
