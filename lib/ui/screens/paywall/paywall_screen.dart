/// S11 Paywall (ui-spec §3 11.1). Il nome della classe è congelato:
/// `router.dart` lo monta sulla route `/paywall` come `MaterialPage`
/// fullscreen-dialog, raggiunta dalla card abbonamento del Profilo.
///
/// **Non è più un mock (N128).** Ogni cifra su questa schermata viene da
/// StoreKit: `ProductDetails.price` è già formattato e localizzato da Apple
/// per lo storefront dell'utente, quindi non esiste alcuna costante di
/// prezzo nel codice — 4,99 €/mese e 34,99 €/anno sono valori configurati in
/// App Store Connect, non qui. Anche lo sconto dell'annuale è calcolato dai
/// due `rawPrice` ([yearlySavingPct]) invece di essere scritto a mano. Se il
/// catalogo non arriva, questa schermata mostra il perché e **nessun prezzo**:
/// mai una cifra di ripiego.
///
/// Cosa serve ad App Review, e sta qui perché senza rifiuterebbero la build:
/// acquisto reale (3.1.1), **ripristino acquisti** (3.1.1: chi cambia iPhone
/// deve riavere ciò che ha pagato), durata e rinnovo dichiarati, link a
/// Termini e Privacy (3.1.2). Nessuna promessa di trial: non esiste alcuna
/// introductory offer configurata.
///
/// La copy dei benefici, della fascia gratuita e di ogni stato vive qui sotto
/// come costante: è testo, non dato, e non ha più senso che stia in
/// `data/mock/` — quel blocco è stato cancellato con questo task. Come le
/// altre schermate riscritte in E10 (Coach, trend, spot, alert) le stringhe
/// nascono qui e non nell'ARB: sarà E7 a localizzarle in blocco.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../../../config/legal_urls.dart';
import '../../../core/kite_log.dart';
import '../../../data/iap/iap_providers.dart';
import '../../../data/iap/iap_store.dart';
import '../../../data/iap/purchase_controller.dart';
import '../../foundation/icons.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/legal_links.dart';
import '../../foundation/widgets/login_sheet.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../shell/router.dart';

/// Pagina di gestione degli abbonamenti dell'App Store. È l'unico posto in
/// cui Apple consente di disdire: dirlo apertamente è più onesto della vecchia
/// riga "Cancel in two taps, in this app.", che prometteva una gestione che
/// non è mai esistita (N128).
final Uri _kManageSubscriptions = Uri.parse('https://apps.apple.com/account/subscriptions');

// ── Copy ────────────────────────────────────────────────────────────────
//
// Ogni etichetta passata a un widget sta in una costante e non inline: è la
// stessa convenzione delle altre schermate di E10 (`coach_consent_sheet.
// dart`), e tiene la copy in un blocco solo invece che sparsa nel layout.

const String _kCloseA11yLabel = 'Close';
const String _kFreeTitle = 'Tracking stays free. Forever.';
const String _kFreeTail = 'No trial, no limits, no card.';
const String _kHeadline = 'Pro is for riders who want the why, not just the what.';
const String _kSubhead = "Four things raw numbers can't give you.";
const String _kMonthlyLabel = 'MONTHLY';
const String _kYearlyLabel = 'YEARLY';
const String _kLoadingPrices = 'Loading prices…';
const String _kGoProLabel = 'Go Pro';
const String _kRestoreLabel = 'Restore purchases';
const String _kActiveTitle = 'You’re on Kite Pro.';
const String _kManageLabel = 'Manage subscription';
const String _kTermsLabel = 'Terms';
const String _kPrivacyLabel = 'Privacy';

/// Requisito App Review 3.1.2: durata, rinnovo automatico e dove si disdice,
/// detti esplicitamente.
const String _kRenewalDisclosure =
    'Auto-renewing subscription. It renews unless you cancel at least 24 h before the '
    'end of the period. Manage or cancel in the App Store.';

/// Ciò che resta gratis per sempre (spec §3/§9). GPX export NON è qui: è un
/// beneficio Pro.
const List<String> _kFreeFeatures = <String>[
  'Jumps',
  'Height',
  'Airtime',
  'Foil time',
  'Speed',
  'Full history',
];

class _Benefit {
  const _Benefit(this.title, this.body);

  final String title;
  final String body;
}

/// Griglia 2×2, allineata a spec §9 (coach, trend, spot intelligence, GPX).
const List<_Benefit> _kBenefits = <_Benefit>[
  _Benefit('AI Coach', 'Patterns and progression pulled from your own sessions.'),
  _Benefit('Deep trends', 'Season-long charts beyond the free 30-day window.'),
  _Benefit(
    'Spot intelligence',
    'Best periods at your spots, from your history and the community.',
  ),
  _Benefit('GPX export', 'Take any track with you, in the format every tool reads.'),
];

/// Sconto dell'annuale rispetto a dodici mensilità, **calcolato dai prezzi
/// dello store**. Se domani il listino cambia in App Store Connect, o l'utente
/// è su un altro storefront, la percentuale segue da sola. `null` quando non è
/// calcolabile (un piano manca, valute diverse, prezzi non positivi): in quel
/// caso l'etichetta non mostra sconto, mai uno inventato.
int? yearlySavingPct(IapCatalog catalog) {
  final ProductDetails? monthly = catalog.monthly;
  final ProductDetails? yearly = catalog.yearly;
  if (monthly == null || yearly == null) return null;
  if (monthly.currencyCode != yearly.currencyCode) return null;
  final double twelveMonths = monthly.rawPrice * 12;
  if (twelveMonths <= 0 || yearly.rawPrice <= 0) return null;
  final double saving = (twelveMonths - yearly.rawPrice) / twelveMonths * 100;
  if (saving <= 0) return null;
  return saving.round();
}

void _goBack(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(KiteRoutes.profile);
  }
}

/// Perché non ci sono prezzi. Nessuno di questi rami produce una cifra.
String _storeErrorMessage(Object error) {
  if (error is StoreUnavailableException) {
    return switch (error.reason) {
      StoreUnavailableReason.unsupportedPlatform =>
        'In-app purchases are not available on this device.',
      StoreUnavailableReason.storeDisabled =>
        'In-app purchases are turned off on this device. Check Screen Time restrictions, then try again.',
      StoreUnavailableReason.productsMissing =>
        'Prices are not available right now. Try again in a moment.',
    };
  }
  return 'Prices are not available right now. Try again in a moment.';
}

/// La copy dei fallimenti vive qui e non nel controller (E10.14): il
/// controller espone una condizione, la schermata sceglie come raccontarla.
String _failureMessage(PurchaseState state) {
  final String base = switch (state.failure) {
    PurchaseFailure.storeUnavailable => 'The App Store is not available on this device.',
    PurchaseFailure.notSignedIn =>
      'Sign in first: your subscription is tied to your Kite account.',
    PurchaseFailure.storeError => 'The App Store could not complete the purchase.',
    PurchaseFailure.network =>
      'No connection. Nothing is lost: we finish the purchase as soon as you are back online.',
    PurchaseFailure.invalidTransaction => 'We could not confirm this purchase with Apple.',
    // Temporaneo lato nostro (allowlist di `verify_purchase` da aggiornare):
    // la transazione resta aperta, quindi non si dice all'utente che ha
    // perso l'acquisto.
    PurchaseFailure.unknownProduct =>
      'We cannot confirm this subscription yet. It will be confirmed automatically.',
    PurchaseFailure.alreadyLinked =>
      'This subscription is already linked to another Kite account.',
    PurchaseFailure.server =>
      'We could not reach Kite. The purchase will be confirmed automatically.',
    PurchaseFailure.notActive => 'That subscription is no longer active.',
    PurchaseFailure.nothingToRestore => 'No purchase to restore on this Apple ID.',
    null => 'Something went wrong.',
  };
  final String? store = state.storeMessage;
  return store == null || store.isEmpty ? base : '$base $store';
}

/// `null` quando non c'è niente da dire (idle, o annullato dall'utente:
/// chiudere il foglio di pagamento non è un errore e non merita un messaggio).
String? _statusMessage(PurchaseState state) => switch (state.phase) {
  PurchasePhase.idle || PurchasePhase.cancelled => null,
  PurchasePhase.buying => 'Opening the App Store…',
  PurchasePhase.pending => 'Waiting for approval. Nothing has been charged yet.',
  PurchasePhase.verifying => 'Confirming your purchase…',
  PurchasePhase.restoring => 'Looking for previous purchases…',
  PurchasePhase.success => _kActiveTitle,
  PurchasePhase.failed => _failureMessage(state),
};

final class PaywallScreen extends ConsumerStatefulWidget {
  const PaywallScreen({super.key});

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  /// Annuale preselezionato: è il piano consigliato (ui-spec §3 11.1).
  String _selectedId = KiteProducts.yearlyId;

  Future<void> _goPro(IapCatalog catalog) async {
    final ProductDetails? product = catalog.byId(_selectedId);
    if (product == null) return;
    // L'abbonamento vive su un account Kite (E10.11): senza login non c'è
    // dove scriverlo, e un ripristino su un altro iPhone non troverebbe nulla.
    if (!await ensureSignedIn(context, ref)) return;
    if (!mounted) return;
    await ref.read(purchaseControllerProvider.notifier).buy(product);
  }

  Future<void> _restore() async {
    if (!await ensureSignedIn(context, ref)) return;
    if (!mounted) return;
    await ref.read(purchaseControllerProvider.notifier).restore();
  }

  Future<void> _open(Uri url) async {
    bool ok = false;
    try {
      ok = await ref.read(urlOpenerProvider)(url);
    } catch (e, st) {
      KiteLog.w('paywall', 'apertura di $url non riuscita', error: e, stackTrace: st);
    }
    if (ok || !mounted) return;
    // Mai un tap che non fa niente: se il browser non si apre, l'indirizzo
    // resta almeno copiabile.
    final KiteColors colors = context.kiteColors;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(url.toString(), style: KiteText.note(color: colors.textPrimary)),
          backgroundColor: colors.bgRaised,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final AsyncValue<IapCatalog> catalog = ref.watch(iapCatalogProvider);
    final bool premium = ref.watch(premiumEntitlementProvider).valueOrNull ?? false;
    final PurchaseState purchase = ref.watch(purchaseControllerProvider);

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, KiteSpacing.s1, KiteSpacing.s5, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [_CloseButton(colors: colors, onTap: () => _goBack(context))],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  KiteSpacing.s5,
                  KiteSpacing.s2,
                  KiteSpacing.s5,
                  KiteSpacing.s4,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _FreeBanner(colors: colors, features: _kFreeFeatures),
                    const SizedBox(height: 22),
                    Text(
                      _kHeadline,
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontWeight: FontWeight.w700,
                        fontSize: 27,
                        height: 1.14,
                        letterSpacing: -0.03 * 27,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _kSubhead,
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontWeight: FontWeight.w400,
                        fontSize: 12.5,
                        height: 1.55,
                        color: colors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 18),
                    _BenefitGrid(colors: colors, benefits: _kBenefits),
                  ],
                ),
              ),
            ),
            _Footer(
              colors: colors,
              catalog: catalog,
              premium: premium,
              purchase: purchase,
              selectedId: _selectedId,
              onSelect: (String id) => setState(() => _selectedId = id),
              onGoPro: _goPro,
              onRestore: _restore,
              onOpen: _open,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Close button ─────────────────────────────────────────────────────────

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.colors, required this.onTap});

  final KiteColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: _kCloseA11yLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: colors.hairlineStrong),
                borderRadius: BorderRadius.circular(4),
              ),
              child: KiteIcon.close(color: colors.textSecondary, size: 15),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Free-tier reassurance banner ────────────────────────────────────────

/// Minuscolizza l'iniziale per l'uso a metà frase, lasciando stare gli
/// acronimi (`GPX export` resta tale, non diventa `gPX export`).
bool _looksLikeAcronymStart(String s) {
  if (s.length < 2) return false;
  bool isUpper(String ch) => ch.toUpperCase() == ch && ch.toLowerCase() != ch;
  return isUpper(s[0]) && isUpper(s[1]);
}

String _sentenceCaseFeature(String feature) {
  if (feature.isEmpty || _looksLikeAcronymStart(feature)) return feature;
  return feature[0].toLowerCase() + feature.substring(1);
}

String _freeFeaturesSentence(List<String> features) {
  if (features.isEmpty) return '';
  final String first = features.first;
  final String rest = features.skip(1).map(_sentenceCaseFeature).join(', ');
  return rest.isEmpty ? '$first.' : '$first, $rest.';
}

class _FreeBanner extends StatelessWidget {
  const _FreeBanner({required this.colors, required this.features});

  final KiteColors colors;
  final List<String> features;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: colors.ok.withValues(alpha: 0.07),
        border: Border.all(color: colors.ok.withValues(alpha: 0.45)),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '✓',
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: colors.ok,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _kFreeTitle,
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                    height: 1.3,
                    color: colors.ok,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  '${_freeFeaturesSentence(features)} $_kFreeTail',
                  style: TextStyle(
                    fontFamily: 'Archivo',
                    fontWeight: FontWeight.w400,
                    fontSize: 12,
                    height: 1.5,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── 2×2 benefit grid ────────────────────────────────────────────────────

class _BenefitVisual {
  const _BenefitVisual(this.icon, this.borderColor);

  final Widget icon;
  final Color borderColor;
}

/// Amber resta riservato al solo CTA (ui-spec §1.3 "one signal"): le icone dei
/// benefici sono violet (Coach) o cyan.
_BenefitVisual _benefitVisual(String title, KiteColors colors) {
  switch (title) {
    case 'AI Coach':
      return _BenefitVisual(
        KiteIcon.coach(color: colors.coach, size: 19),
        colors.coach.withValues(alpha: 0.35),
      );
    case 'Deep trends':
      return _BenefitVisual(KiteIcon.trends(color: colors.measure, size: 19), colors.hairline);
    case 'Spot intelligence':
      return _BenefitVisual(KiteIcon.wind(color: colors.measure, size: 19), colors.hairline);
    case 'GPX export':
      return _BenefitVisual(KiteIcon.jump(color: colors.measure, size: 19), colors.hairline);
    default:
      return _BenefitVisual(
        KiteIcon.coach(color: colors.textSecondary, size: 19),
        colors.hairline,
      );
  }
}

class _BenefitGrid extends StatelessWidget {
  const _BenefitGrid({required this.colors, required this.benefits});

  final KiteColors colors;
  final List<_Benefit> benefits;

  @override
  Widget build(BuildContext context) {
    final List<Widget> cards = [
      for (final _Benefit b in benefits) _BenefitCard(colors: colors, benefit: b),
    ];
    final List<Widget> rows = [];
    for (var i = 0; i < cards.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: 8));
      final bool hasSecond = i + 1 < cards.length;
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: cards[i]),
            const SizedBox(width: 8),
            Expanded(child: hasSecond ? cards[i + 1] : const SizedBox.shrink()),
          ],
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

class _BenefitCard extends StatelessWidget {
  const _BenefitCard({required this.colors, required this.benefit});

  final KiteColors colors;
  final _Benefit benefit;

  @override
  Widget build(BuildContext context) {
    final _BenefitVisual visual = _benefitVisual(benefit.title, colors);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      decoration: BoxDecoration(
        border: Border.all(color: visual.borderColor),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          visual.icon,
          const SizedBox(height: 11),
          Text(
            benefit.title,
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w600,
              fontSize: 13.5,
              height: 1.2,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            benefit.body,
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w400,
              fontSize: 11.5,
              height: 1.45,
              color: colors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Sticky footer ───────────────────────────────────────────────────────

class _Footer extends StatelessWidget {
  const _Footer({
    required this.colors,
    required this.catalog,
    required this.premium,
    required this.purchase,
    required this.selectedId,
    required this.onSelect,
    required this.onGoPro,
    required this.onRestore,
    required this.onOpen,
  });

  final KiteColors colors;
  final AsyncValue<IapCatalog> catalog;
  final bool premium;
  final PurchaseState purchase;
  final String selectedId;
  final ValueChanged<String> onSelect;
  final Future<void> Function(IapCatalog catalog) onGoPro;
  final Future<void> Function() onRestore;
  final Future<void> Function(Uri url) onOpen;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgInk,
        border: Border(top: BorderSide(color: colors.hairline)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, 14, KiteSpacing.s5, KiteSpacing.s2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (premium) ..._activeBlock() else ..._purchaseBlock(),
            const SizedBox(height: 10),
            _LegalRow(colors: colors, onOpen: onOpen),
          ],
        ),
      ),
    );
  }

  /// Abbonamento attivo: qui non c'è niente da vendere. Si dice cosa si ha e
  /// dove si gestisce.
  List<Widget> _activeBlock() {
    return [
      Container(
        key: const ValueKey('paywall-active-banner'),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: colors.coach.withValues(alpha: 0.1),
          border: Border.all(color: colors.coach.withValues(alpha: 0.55)),
          borderRadius: BorderRadius.circular(KiteRadii.r2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _kActiveTitle,
              style: TextStyle(
                fontFamily: 'Archivo',
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
                height: 1.3,
                color: colors.coach,
              ),
            ),
            const SizedBox(height: 8),
            _LinkText(
              key: const ValueKey('paywall-manage'),
              colors: colors,
              label: _kManageLabel,
              onTap: () => onOpen(_kManageSubscriptions),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _purchaseBlock() {
    final String? status = _statusMessage(purchase);
    final Widget? statusLine = status == null
        ? null
        : Padding(
            key: const ValueKey('paywall-status'),
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              status,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Archivo',
                fontWeight: FontWeight.w400,
                fontSize: 11.5,
                height: 1.45,
                color: purchase.phase == PurchasePhase.failed ? colors.alert : colors.textSecondary,
              ),
            ),
          );

    return catalog.when(
      loading: () => [
        MonoLabel(_kLoadingPrices, color: colors.textTertiary, textAlign: TextAlign.center),
        ?statusLine,
      ],
      error: (Object error, StackTrace _) => [
        Text(
          _storeErrorMessage(error),
          key: const ValueKey('paywall-store-error'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Archivo',
            fontWeight: FontWeight.w400,
            fontSize: 12,
            height: 1.5,
            color: colors.textSecondary,
          ),
        ),
        ?statusLine,
      ],
      data: (IapCatalog value) {
        final int? saving = yearlySavingPct(value);
        final ProductDetails? monthly = value.monthly;
        final ProductDetails? yearly = value.yearly;
        return [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _PriceCard(
                  cardKey: const ValueKey('paywall-monthly-card'),
                  colors: colors,
                  label: _kMonthlyLabel,
                  // Mai `null`: `iapCatalogProvider` fallisce se un piano
                  // manca, quindi qui entrambi ci sono.
                  price: monthly!.price,
                  selected: selectedId == KiteProducts.monthlyId,
                  recommended: false,
                  onTap: () => onSelect(KiteProducts.monthlyId),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: _PriceCard(
                  cardKey: const ValueKey('paywall-yearly-card'),
                  colors: colors,
                  label: saving == null ? _kYearlyLabel : '$_kYearlyLabel · −$saving%',
                  price: yearly!.price,
                  selected: selectedId == KiteProducts.yearlyId,
                  recommended: true,
                  onTap: () => onSelect(KiteProducts.yearlyId),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // L'unico elemento amber della schermata (ui-spec §1.3).
          KitePrimaryButton(
            key: const ValueKey('paywall-cta'),
            colors: colors,
            label: _kGoProLabel,
            onPressed: purchase.isBusy ? null : () => onGoPro(value),
          ),
          const SizedBox(height: 8),
          KiteOutlineButton(
            key: const ValueKey('paywall-restore'),
            colors: colors,
            label: _kRestoreLabel,
            onPressed: purchase.isBusy ? null : onRestore,
          ),
          ?statusLine,
          const SizedBox(height: 10),
          Text(
            _kRenewalDisclosure,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w400,
              fontSize: 10,
              height: 1.5,
              color: colors.textTertiary,
            ),
          ),
        ];
      },
    );
  }
}

/// Termini e Privacy: obbligatori accanto a un abbonamento (App Review
/// 3.1.2). Se in questa build i documenti non sono pubblicati, mostriamo
/// l'indirizzo di contatto invece di due link che darebbero 404.
class _LegalRow extends StatelessWidget {
  const _LegalRow({required this.colors, required this.onOpen});

  final KiteColors colors;
  final Future<void> Function(Uri url) onOpen;

  @override
  Widget build(BuildContext context) {
    if (!LegalUrls.published) {
      return MonoLabel(
        'Terms and privacy: ${LegalUrls.supportEmail}',
        color: colors.textTertiary,
        textAlign: TextAlign.center,
      );
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _LinkText(
          key: const ValueKey('paywall-terms'),
          colors: colors,
          label: _kTermsLabel,
          onTap: () => onOpen(LegalUrls.terms),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KiteSpacing.s3),
          child: Text(
            '·',
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontSize: 10,
              color: colors.textTertiary,
            ),
          ),
        ),
        _LinkText(
          key: const ValueKey('paywall-privacy'),
          colors: colors,
          label: _kPrivacyLabel,
          onTap: () => onOpen(LegalUrls.privacy),
        ),
      ],
    );
  }
}

/// Tap target ≥48 (ui-spec §4) con etichetta piccola: il padding verticale fa
/// il lavoro, il testo resta della dimensione del footer.
class _LinkText extends StatelessWidget {
  const _LinkText({super.key, required this.colors, required this.label, required this.onTap});

  final KiteColors colors;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      link: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 4),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w500,
              fontSize: 10,
              letterSpacing: 0.08 * 10,
              decoration: TextDecoration.underline,
              decorationColor: colors.textTertiary,
              color: colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _PriceCard extends StatelessWidget {
  const _PriceCard({
    required this.cardKey,
    required this.colors,
    required this.label,
    required this.price,
    required this.selected,
    required this.recommended,
    required this.onTap,
  });

  final Key cardKey;
  final KiteColors colors;
  final String label;

  /// Già formattato e localizzato da StoreKit: non lo tocchiamo.
  final String price;

  final bool selected;

  /// Annuale: violet come piano consigliato (ui-spec §3 11.1).
  final bool recommended;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color accent = recommended ? colors.coach : colors.textTertiary;
    return Semantics(
      button: true,
      selected: selected,
      label: '$label, $price',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          key: cardKey,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: recommended ? colors.coach.withValues(alpha: 0.1) : colors.bgSurface,
            border: Border.all(
              color: selected
                  ? (recommended ? colors.coach : colors.textSecondary)
                  : colors.hairline,
              width: selected ? 1.6 : 1,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w500,
                  fontSize: 9,
                  letterSpacing: 0.12 * 9,
                  color: accent,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                price,
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w600,
                  fontSize: 19,
                  color: recommended ? colors.coach : colors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
