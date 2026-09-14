import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient, User;

import '../../core/kite_log.dart';
import '../remote/supabase_providers.dart';
import 'entitlement_api.dart';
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

/// `null` quando il backend non è configurato (stesso contratto offline-first
/// di `syncApiProvider`/`authRepositoryProvider`): senza Supabase non
/// esiste alcun entitlement da leggere né da scrivere.
final entitlementApiProvider = Provider<EntitlementApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseEntitlementApi(client);
});

/// Il gate premium di tutta la fase 3 (Coach E10.4, trend E10.5, spot
/// intelligence E10.6, alert vento E10.8).
///
/// La fonte è `public.has_premium()`: la verità sta sul server, dove
/// scrivono `verify_purchase` (E10.12) e le notifiche Apple (E10.13). Il
/// client non ha nessun modo di dirsi premium da solo.
///
/// `false` — non un errore — per l'utente sloggato e senza backend: lì non
/// esiste proprio un entitlement da leggere, e dirlo non è un'ipotesi.
///
/// Fix round 1 (rilievo 3 della review di E10.15): quando la chiamata
/// **fallisce** lo stato è invece *ignoto*, e prima veniva appiattito a
/// `false`. Un abbonato offline si vedeva così dire che non è abbonato — la
/// card del Profilo leggeva `NOT ACTIVE` e il paywall gli riproponeva
/// l'acquisto. Ora l'eccezione arriva all'`AsyncValue` come errore: chi deve
/// *mostrare* lo stato distingue i tre casi (`ACTIVE` / `NOT ACTIVE` / `—`),
/// mentre i gate premium restano chiusi da soli perché leggono
/// `valueOrNull ?? false` — un errore non apre nulla e non fa esplodere
/// nessuna schermata. Il fallimento resta anche nei log, così un backend
/// rotto non passa inosservato.
final premiumEntitlementProvider = FutureProvider<bool>((ref) async {
  final EntitlementApi? api = ref.watch(entitlementApiProvider);
  final User? user = ref.watch(authUserProvider).valueOrNull;
  if (api == null || user == null) return false;
  try {
    return await api.hasPremium();
  } catch (e, st) {
    KiteLog.w(
      'iap',
      'has_premium() non raggiungibile: stato dell\'abbonamento ignoto',
      error: e,
      stackTrace: st,
    );
    rethrow;
  }
});

/// Quanto `PurchaseController.restore` aspetta le transazioni sullo stream
/// prima di dire che non c'era nulla da ripristinare. È un provider e non una
/// costante perché i test lo azzerano: nessun test deve attendere secondi
/// reali. Sei secondi coprono con margine la latenza di StoreKit anche in
/// rete lenta.
final iapRestoreWindowProvider = Provider<Duration>((ref) => const Duration(seconds: 6));
