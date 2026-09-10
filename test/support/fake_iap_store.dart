import 'dart:async';

import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:kite/data/iap/iap_store.dart';

/// Store StoreKit finto, guidato dal test: nessun canale di piattaforma,
/// nessuna rete. Le liste pubbliche registrano le chiamate così i test
/// possono asserire *cosa* è stato chiesto allo store, non solo l'esito.
class FakeIapStore implements IapStore {
  FakeIapStore({
    this.available = true,
    List<ProductDetails>? products,
    Set<String>? notFoundIds,
    this.queryError,
  })  : products = products ?? <ProductDetails>[fakeMonthly(), fakeYearly()],
        notFoundIds = notFoundIds ?? <String>{};

  bool available;
  List<ProductDetails> products;
  Set<String> notFoundIds;

  /// Se valorizzato, [queryProducts] lo rilancia (simula un errore StoreKit).
  Object? queryError;

  final StreamController<List<PurchaseDetails>> controller =
      StreamController<List<PurchaseDetails>>.broadcast();

  final List<String> boughtProductIds = <String>[];
  final List<String> completedPurchaseIds = <String>[];
  int restoreCalls = 0;
  int queryCalls = 0;

  /// Quando `false`, [buy] ritorna `false` (StoreKit ha rifiutato di aprire
  /// il foglio di pagamento) senza emettere nulla sullo stream.
  bool buySucceeds = true;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<IapCatalog> queryProducts(Set<String> ids) async {
    queryCalls++;
    final Object? err = queryError;
    if (err != null) throw err;
    return IapCatalog(
      products: <ProductDetails>[for (final ProductDetails p in products) if (ids.contains(p.id)) p],
      notFoundIds: notFoundIds,
    );
  }

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => controller.stream;

  @override
  Future<bool> buy(ProductDetails product) async {
    boughtProductIds.add(product.id);
    return buySucceeds;
  }

  @override
  Future<void> restorePurchases() async {
    restoreCalls++;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    completedPurchaseIds.add(purchase.purchaseID ?? purchase.productID);
  }

  void dispose() => controller.close();
}

ProductDetails fakeMonthly() => ProductDetails(
      id: 'com.enzocorsiero.kite.pro.monthly',
      title: 'Kite Pro mensile',
      description: 'Coach, trend, spot intelligence, export GPX.',
      price: '4,99 €',
      rawPrice: 4.99,
      currencyCode: 'EUR',
      currencySymbol: '€',
    );

ProductDetails fakeYearly() => ProductDetails(
      id: 'com.enzocorsiero.kite.pro.yearly',
      title: 'Kite Pro annuale',
      description: 'Coach, trend, spot intelligence, export GPX.',
      price: '34,99 €',
      rawPrice: 34.99,
      currencyCode: 'EUR',
      currencySymbol: '€',
    );

/// Transazione StoreKit 2 finta: `serverVerificationData` è il JWS che il
/// client inoltra a `verify_purchase` (in_app_purchase_storekit mette lì
/// `receiptData`, cioè la `jwsRepresentation` della transazione).
PurchaseDetails fakePurchase({
  String productId = 'com.enzocorsiero.kite.pro.yearly',
  String jws = 'header.payload.signature',
  PurchaseStatus status = PurchaseStatus.purchased,
  String purchaseId = '2000000900000001',
  bool pendingComplete = true,
}) {
  final PurchaseDetails details = PurchaseDetails(
    purchaseID: purchaseId,
    productID: productId,
    verificationData: PurchaseVerificationData(
      localVerificationData: '{}',
      serverVerificationData: jws,
      source: 'app_store',
    ),
    transactionDate: '1788000000000',
    status: status,
  );
  details.pendingCompletePurchase = pendingComplete;
  return details;
}
