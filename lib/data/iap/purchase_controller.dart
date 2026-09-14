/// Macchina a stati dell'acquisto e del ripristino. Vive qui e non nel
/// paywall perché lo stream di StoreKit non è legato a una schermata: una
/// transazione approvata da un genitore con "Ask to Buy", o rimasta in sospeso
/// dall'avvio precedente, arriva anche se il paywall è chiuso.
///
/// Due invarianti da non rompere mai:
///
/// 1. **`completePurchase` solo dopo che il server ha concesso l'entitlement,
///    o quando riprovare è inutile.** Finché una transazione non è chiusa,
///    StoreKit la ripropone a ogni avvio: è la nostra rete di sicurezza
///    contro le verifiche perse per rete assente. Chiuderla prima significa
///    un utente che ha pagato e non ha il premium.
/// 2. **Nessuna copy in questo file.** Lo stato espone un `PurchaseFailure`;
///    la frase da mostrare la sceglie la UI (E10.15). Così la stessa
///    condizione può essere raccontata in modo diverso nel paywall e altrove
///    senza duplicare logica.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../core/kite_log.dart';
import '../remote/supabase_providers.dart';
import 'entitlement_api.dart';
import 'iap_providers.dart';
import 'iap_store.dart';

enum PurchasePhase {
  idle,

  /// Foglio di pagamento aperto.
  buying,

  /// In attesa di approvazione esterna (Ask to Buy, conferma bancaria).
  pending,

  /// Transazione ottenuta, in corso la verifica lato server.
  verifying,

  restoring,
  success,

  /// L'utente ha chiuso il foglio di pagamento: non è un errore.
  cancelled,

  failed,
}

enum PurchaseFailure {
  /// Nessuno store su questa piattaforma, o backend non configurato.
  storeUnavailable,

  /// L'abbonamento è legato a un account Kite: senza login non c'è dove
  /// scriverlo.
  notSignedIn,

  /// StoreKit ha rifiutato o interrotto l'operazione.
  storeError,

  /// Verifica non riuscita per rete: la transazione resta aperta.
  network,

  /// Verifica rifiutata dal server in modo definitivo: la transazione non è
  /// valida (firma, bundle id) e riproporla darebbe sempre lo stesso esito.
  invalidTransaction,

  /// Il server non conosce questo prodotto (403 `unknown_product`): è una
  /// misconfigurazione dell'allowlist di `verify_purchase`, non un difetto
  /// della transazione. È quindi **temporaneo**: la transazione resta aperta
  /// e verrà riverificata quando l'allowlist sarà aggiornata, altrimenti un
  /// utente che ha pagato un prodotto nuovo perderebbe l'acquisto per sempre.
  unknownProduct,

  /// Lo stesso abbonamento Apple è già di un altro account Kite.
  alreadyLinked,

  /// Errore lato server: la transazione resta aperta.
  server,

  /// Transazione valida ma abbonamento scaduto o rimborsato.
  notActive,

  /// `restorePurchases` non ha restituito alcun abbonamento.
  nothingToRestore,
}

class PurchaseState {
  const PurchaseState({required this.phase, this.failure, this.storeMessage, this.productId});

  final PurchasePhase phase;
  final PurchaseFailure? failure;

  /// Messaggio grezzo di StoreKit, già localizzato da Apple. Mostrato solo
  /// come dettaglio secondario: è testo di sistema, non copy nostra.
  final String? storeMessage;

  final String? productId;

  bool get isBusy =>
      phase == PurchasePhase.buying ||
      phase == PurchasePhase.pending ||
      phase == PurchasePhase.verifying ||
      phase == PurchasePhase.restoring;

  static const PurchaseState idle = PurchaseState(phase: PurchasePhase.idle);
}

final purchaseControllerProvider =
    NotifierProvider<PurchaseController, PurchaseState>(PurchaseController.new);

class PurchaseController extends Notifier<PurchaseState> {
  StreamSubscription<List<PurchaseDetails>>? _subscription;

  /// Completato dalla prima transazione ripristinata, così [restore] sa se
  /// c'era davvero qualcosa da ripristinare invece di indovinarlo.
  Completer<void>? _restoreSignal;

  @override
  PurchaseState build() {
    final IapStore? store = ref.watch(iapStoreProvider);
    if (store != null) {
      _subscription = store.purchaseStream.listen(
        (List<PurchaseDetails> purchases) => unawaited(_handle(purchases)),
        onError: (Object e, StackTrace st) {
          KiteLog.e('iap', 'purchaseStream in errore', error: e, stackTrace: st);
          state = const PurchaseState(
            phase: PurchasePhase.failed,
            failure: PurchaseFailure.storeError,
          );
        },
      );
    }
    ref.onDispose(() {
      unawaited(_subscription?.cancel());
      _subscription = null;
    });
    return PurchaseState.idle;
  }

  /// Torna allo stato neutro dopo che la UI ha mostrato esito o errore.
  void reset() => state = PurchaseState.idle;

  Future<void> buy(ProductDetails product) async {
    final IapStore? store = ref.read(iapStoreProvider);
    if (store == null) {
      state = const PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.storeUnavailable,
      );
      return;
    }
    if (ref.read(authUserProvider).valueOrNull == null) {
      state = const PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.notSignedIn,
      );
      return;
    }

    state = PurchaseState(phase: PurchasePhase.buying, productId: product.id);
    try {
      final bool started = await store.buy(product);
      if (!started) {
        KiteLog.w('iap', 'StoreKit non ha aperto il foglio di pagamento per ${product.id}');
        state = PurchaseState(
          phase: PurchasePhase.failed,
          failure: PurchaseFailure.storeError,
          productId: product.id,
        );
      }
    } catch (e, st) {
      KiteLog.e('iap', 'buy(${product.id}) ha sollevato', error: e, stackTrace: st);
      state = PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.storeError,
        productId: product.id,
      );
    }
  }

  /// Obbligatorio per App Review (guideline 3.1.1): senza questo, chi cambia
  /// iPhone o reinstalla non ha modo di riavere ciò che ha già pagato.
  Future<void> restore() async {
    final IapStore? store = ref.read(iapStoreProvider);
    if (store == null) {
      state = const PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.storeUnavailable,
      );
      return;
    }
    if (ref.read(authUserProvider).valueOrNull == null) {
      // Il ripristino lega l'abbonamento Apple a un account Kite: senza
      // account non c'è nulla da legare.
      state = const PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.notSignedIn,
      );
      return;
    }

    final Completer<void> signal = Completer<void>();
    _restoreSignal = signal;
    state = const PurchaseState(phase: PurchasePhase.restoring);
    try {
      await store.restorePurchases();
    } catch (e, st) {
      KiteLog.e('iap', 'restorePurchases ha sollevato', error: e, stackTrace: st);
      _restoreSignal = null;
      state = const PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.storeError,
      );
      return;
    }

    // `restorePurchases` ritorna appena StoreKit ha accettato la richiesta:
    // le transazioni arrivano dopo, sullo stream. Aspettiamo una finestra
    // limitata e poi diciamo la verità — mai un "ripristinato!" senza che
    // nulla sia stato ripristinato.
    await signal.future.timeout(ref.read(iapRestoreWindowProvider), onTimeout: () {});
    _restoreSignal = null;
    if (!signal.isCompleted && state.phase == PurchasePhase.restoring) {
      state = const PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.nothingToRestore,
      );
    }
  }

  Future<void> _handle(List<PurchaseDetails> purchases) async {
    for (final PurchaseDetails purchase in purchases) {
      await switch (purchase.status) {
        PurchaseStatus.pending => _onPending(purchase),
        PurchaseStatus.canceled => _onCancelled(purchase),
        PurchaseStatus.error => _onStoreError(purchase),
        PurchaseStatus.purchased || PurchaseStatus.restored => _verify(purchase),
      };
    }
  }

  Future<void> _onPending(PurchaseDetails purchase) async {
    state = PurchaseState(phase: PurchasePhase.pending, productId: purchase.productID);
  }

  Future<void> _onCancelled(PurchaseDetails purchase) async {
    state = PurchaseState(phase: PurchasePhase.cancelled, productId: purchase.productID);
    await _finish(purchase);
  }

  Future<void> _onStoreError(PurchaseDetails purchase) async {
    final IAPError? error = purchase.error;
    KiteLog.w('iap', 'transazione in errore: ${error?.code} ${error?.message}');
    state = PurchaseState(
      phase: PurchasePhase.failed,
      failure: PurchaseFailure.storeError,
      storeMessage: error?.message,
      productId: purchase.productID,
    );
    // Una transazione in errore va comunque chiusa, altrimenti StoreKit la
    // ripropone a ogni avvio e l'utente vede lo stesso errore per sempre.
    await _finish(purchase);
  }

  Future<void> _verify(PurchaseDetails purchase) async {
    final EntitlementApi? api = ref.read(entitlementApiProvider);
    if (api == null) {
      // Backend non configurato: non chiudiamo la transazione, così quando
      // l'app avrà di nuovo un backend la ritroverà.
      KiteLog.e('iap', 'transazione da verificare ma nessun backend configurato');
      state = PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.storeUnavailable,
        productId: purchase.productID,
      );
      _signalRestore();
      return;
    }

    state = PurchaseState(phase: PurchasePhase.verifying, productId: purchase.productID);
    try {
      final PremiumStatus status = await api.verify(purchase.verificationData.serverVerificationData);
      await _finish(purchase);
      ref.invalidate(premiumEntitlementProvider);
      state = status.active
          ? PurchaseState(phase: PurchasePhase.success, productId: purchase.productID)
          : PurchaseState(
              phase: PurchasePhase.failed,
              failure: PurchaseFailure.notActive,
              productId: purchase.productID,
            );
    } on EntitlementVerificationException catch (e, st) {
      KiteLog.w('iap', 'verifica rifiutata (${e.failure.name})', error: e, stackTrace: st);
      final PurchaseFailure failure = switch (e.failure) {
        EntitlementFailure.authRequired => PurchaseFailure.notSignedIn,
        EntitlementFailure.invalidTransaction => PurchaseFailure.invalidTransaction,
        EntitlementFailure.unknownProduct => PurchaseFailure.unknownProduct,
        EntitlementFailure.alreadyLinked => PurchaseFailure.alreadyLinked,
        EntitlementFailure.network => PurchaseFailure.network,
        EntitlementFailure.server => PurchaseFailure.server,
      };
      // Definitivo → chiudiamo (riproporla darebbe lo stesso esito per
      // sempre). Temporaneo → la lasciamo aperta: StoreKit la riproporrà al
      // prossimo avvio e allora l'entitlement verrà concesso.
      //
      // `unknownProduct` sta fra i temporanei di proposito: il 403 dice che
      // il prodotto manca dall'allowlist server, cioè che siamo noi a doverla
      // aggiornare. Chiudere la transazione qui brucerebbe l'acquisto di chi
      // ha pagato per un prodotto pubblicato su App Store Connect prima che
      // il server lo conoscesse.
      const Set<PurchaseFailure> permanent = {
        PurchaseFailure.invalidTransaction,
        PurchaseFailure.alreadyLinked,
      };
      if (permanent.contains(failure)) {
        await _finish(purchase);
      }
      state = PurchaseState(
        phase: PurchasePhase.failed,
        failure: failure,
        productId: purchase.productID,
      );
    } catch (e, st) {
      KiteLog.e('iap', 'verifica fallita in modo inatteso', error: e, stackTrace: st);
      state = PurchaseState(
        phase: PurchasePhase.failed,
        failure: PurchaseFailure.server,
        productId: purchase.productID,
      );
    }
    _signalRestore();
  }

  void _signalRestore() {
    final Completer<void>? signal = _restoreSignal;
    if (signal != null && !signal.isCompleted) signal.complete();
  }

  Future<void> _finish(PurchaseDetails purchase) async {
    if (!purchase.pendingCompletePurchase) return;
    final IapStore? store = ref.read(iapStoreProvider);
    if (store == null) return;
    try {
      await store.completePurchase(purchase);
    } catch (e, st) {
      // Non rialziamo: l'entitlement è già stato concesso, e una transazione
      // non chiusa verrà semplicemente riproposta (e riverificata, il che è
      // idempotente lato server). Ma va vista nei log.
      KiteLog.e('iap', 'completePurchase fallita', error: e, stackTrace: st);
    }
  }
}
