import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';
import '../remote/supabase_providers.dart';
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

/// Il gate premium di tutta la fase 3 (Coach E10.4, trend E10.5, spot
/// intelligence E10.6, alert vento E10.8).
///
/// La fonte è `public.has_premium()` (E10.11): la verità sta sul server,
/// dove scrivono `verify_purchase` (E10.12) e le notifiche Apple (E10.13).
/// Il client non ha nessun modo di dirsi premium da solo.
///
/// `false` — non un errore — per l'utente sloggato, senza backend e quando
/// la chiamata fallisce: il premium è un di più, la sua indisponibilità non
/// deve mai far esplodere una schermata. Ogni fallimento resta però nei log,
/// così un backend rotto non passa inosservato.
///
/// Nota d'ordine: E10.14 (client IAP) sposterà questa lettura dietro
/// `EntitlementApi`, che aggiunge la verifica dello scontrino; la firma
/// pubblica (`FutureProvider<bool>`) e il contratto qui sopra non cambiano.
final premiumEntitlementProvider = FutureProvider<bool>((ref) async {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  final User? user = ref.watch(authUserProvider).valueOrNull;
  if (client == null || user == null) return false;
  try {
    final Object? active = await client.rpc<Object?>('has_premium');
    return active == true;
  } catch (e, st) {
    KiteLog.w(
      'iap',
      'has_premium() non raggiungibile: premium considerato assente',
      error: e,
      stackTrace: st,
    );
    return false;
  }
});
