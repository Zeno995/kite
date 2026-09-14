import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:kite/config/legal_urls.dart';
import 'package:kite/data/iap/entitlement_api.dart';
import 'package:kite/data/iap/iap_providers.dart';
import 'package:kite/data/iap/iap_store.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/ui/foundation/icons.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/foundation/tokens.dart';
import 'package:kite/ui/foundation/widgets/legal_links.dart';
import 'package:kite/ui/screens/paywall/paywall_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import '../support/fake_entitlement_api.dart';
import '../support/fake_iap_store.dart';

User _fakeUser(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-08-04T00:00:00.000Z',
);

/// Registra gli URL aperti dal paywall invece di lanciarli davvero: nessun
/// canale di piattaforma in un widget test (stesso seam di E9.5).
class _RecordingOpener {
  final List<Uri> opened = <Uri>[];

  Future<bool> call(Uri url) async {
    opened.add(url);
    return true;
  }
}

/// La superficie di default 800×600 non basta al paywall (banner + griglia
/// 2×2 + footer): stessa tecnica di `_useTallSurface` in
/// `test/ui/profile_paywall_test.dart:247`.
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(402, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  group('yearlySavingPct — lo sconto si calcola dai prezzi dello store', () {
    test('4,99 €/mese vs 34,99 €/anno → 42%', () {
      final IapCatalog catalog = IapCatalog(
        products: <ProductDetails>[fakeMonthly(), fakeYearly()],
        notFoundIds: const <String>{},
      );
      expect(yearlySavingPct(catalog), 42);
    });

    test('catalogo incompleto → null (nessuno sconto inventato)', () {
      final IapCatalog catalog = IapCatalog(
        products: <ProductDetails>[fakeMonthly()],
        notFoundIds: <String>{KiteProducts.yearlyId},
      );
      expect(yearlySavingPct(catalog), isNull);
    });

    test('valute diverse → null (il confronto non avrebbe senso)', () {
      final ProductDetails yearlyUsd = ProductDetails(
        id: KiteProducts.yearlyId,
        title: 'Kite Pro yearly',
        description: 'AI coach, deep trends, spot intelligence, GPX export.',
        price: r'$39.99',
        rawPrice: 39.99,
        currencyCode: 'USD',
        currencySymbol: r'$',
      );
      final IapCatalog catalog = IapCatalog(
        products: <ProductDetails>[fakeMonthly(), yearlyUsd],
        notFoundIds: const <String>{},
      );
      expect(yearlySavingPct(catalog), isNull);
    });
  });

  group('PaywallScreen (ui-spec §3 11.1, N128)', () {
    late FakeIapStore store;
    late FakeEntitlementApi api;
    late _RecordingOpener opener;

    setUp(() {
      store = FakeIapStore();
      api = FakeEntitlementApi();
      opener = _RecordingOpener();
    });

    tearDown(() => store.dispose());

    Widget wrap({User? user, List<Override> extra = const []}) {
      return ProviderScope(
        overrides: [
          iapStoreProvider.overrideWithValue(store),
          entitlementApiProvider.overrideWithValue(api),
          authUserProvider.overrideWith((ref) => Stream<User?>.value(user ?? _fakeUser('u1'))),
          iapRestoreWindowProvider.overrideWithValue(Duration.zero),
          urlOpenerProvider.overrideWithValue(opener.call),
          ...extra,
        ],
        child: MaterialApp(theme: kiteDarkTheme, home: const PaywallScreen()),
      );
    }

    testWidgets('i prezzi arrivano dallo store, non dal codice', (tester) async {
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      // Formattati e localizzati da StoreKit (`ProductDetails.price`).
      expect(find.text('4,99 €'), findsOneWidget);
      expect(find.text('34,99 €'), findsOneWidget);
      // Il vecchio listino mock non esiste più da nessuna parte.
      expect(find.text('39 €'), findsNothing);
      expect(find.textContaining('−42%'), findsOneWidget);

      // Il banner ANTEPRIMA se ne va con il mock.
      expect(find.textContaining('ANTEPRIMA'), findsNothing);
      // Nessuna promessa di trial: nessuna introductory offer è configurata.
      expect(find.textContaining('FREE FOR'), findsNothing);
      expect(find.textContaining('TRIAL'), findsNothing);
      // La riga che prometteva una gestione inesistente dentro l'app.
      expect(find.textContaining('Cancel in two taps'), findsNothing);
      // GPX export è un beneficio Pro: non può comparire nella frase della
      // fascia gratuita (guardia che stava nel gruppo mock cancellato qui).
      expect(find.textContaining('GPX export.'), findsNothing);
      // Obbligo App Review 3.1.2: durata e rinnovo dichiarati.
      expect(find.textContaining('Auto-renewing subscription'), findsOneWidget);
    });

    testWidgets('l\'amber "signal" resta solo del CTA, mai di un\'icona beneficio', (
      tester,
    ) async {
      // Guardia della batch-review S11 (ui-spec §1.3 "one signal"), spostata
      // qui insieme alla schermata: le 4 icone della griglia sono violet o
      // cyan, l'unico amber è il bottone.
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      final Iterable<KiteIcon> icons = tester.widgetList<KiteIcon>(find.byType(KiteIcon));
      expect(icons, isNotEmpty);
      for (final KiteIcon icon in icons) {
        expect(icon.color, isNot(KiteColors.dark.signal));
      }

      final ElevatedButton cta = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
      expect(
        cta.style?.backgroundColor?.resolve(const <WidgetState>{}),
        KiteColors.dark.signal,
      );
    });

    testWidgets('il CTA compra il piano selezionato (annuale di default)', (tester) async {
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('paywall-cta')));
      await tester.pumpAndSettle();

      expect(store.boughtProductIds, [KiteProducts.yearlyId]);
    });

    testWidgets('selezionando il mensile il CTA compra il mensile', (tester) async {
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('paywall-monthly-card')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('paywall-cta')));
      await tester.pumpAndSettle();

      expect(store.boughtProductIds, [KiteProducts.monthlyId]);
    });

    testWidgets('"Restore purchases" esiste e chiama davvero lo store (App Review 3.1.1)', (
      tester,
    ) async {
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('paywall-restore')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('paywall-restore')));
      await tester.pumpAndSettle();

      expect(store.restoreCalls, 1);
      // Niente da ripristinare: lo si dice, non si finge un successo.
      expect(
        find.text('No purchase to restore on this Apple ID.'),
        findsOneWidget,
      );
    });

    testWidgets('Termini e Privacy aprono gli URL di LegalUrls', (tester) async {
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('paywall-terms')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('paywall-privacy')));
      await tester.pumpAndSettle();

      expect(opener.opened, [LegalUrls.terms, LegalUrls.privacy]);
    });

    testWidgets('store senza prodotti: messaggio onesto, nessun prezzo, nessun CTA', (
      tester,
    ) async {
      store.products = <ProductDetails>[fakeMonthly()];
      store.notFoundIds = <String>{KiteProducts.yearlyId};
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('paywall-store-error')), findsOneWidget);
      expect(
        find.text('Prices are not available right now. Try again in a moment.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('paywall-cta')), findsNothing);
      expect(find.text('4,99 €'), findsNothing);
      expect(find.text('34,99 €'), findsNothing);
      // La fascia "gratis per sempre" resta: è vera anche senza store.
      expect(find.text('Tracking stays free. Forever.'), findsOneWidget);
    });

    testWidgets('con abbonamento attivo il paywall dice cosa hai, non cosa comprare', (
      tester,
    ) async {
      api.premium = true;
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('paywall-active-banner')), findsOneWidget);
      expect(find.text('You’re on Kite Pro.'), findsOneWidget);
      expect(find.byKey(const ValueKey('paywall-cta')), findsNothing);
      expect(find.byKey(const ValueKey('paywall-restore')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('paywall-manage')));
      await tester.pumpAndSettle();
      expect(opener.opened.single.toString(), 'https://apps.apple.com/account/subscriptions');
    });

    testWidgets('acquisto verificato: il footer lo dice', (tester) async {
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      store.controller.add([fakePurchase()]);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('paywall-status')), findsOneWidget);
      expect(find.text('You’re on Kite Pro.'), findsOneWidget);
    });

    testWidgets('errore di rete durante la verifica: lo stato lo dice', (tester) async {
      api.verifyError =
          const EntitlementVerificationException(EntitlementFailure.network);
      _useTallSurface(tester);
      await tester.pumpWidget(wrap());
      await tester.pumpAndSettle();

      store.controller.add([fakePurchase()]);
      await tester.pumpAndSettle();

      expect(
        find.text(
          'No connection. Nothing is lost: we finish the purchase as soon as you are back online.',
        ),
        findsOneWidget,
      );
    });
  });
}
