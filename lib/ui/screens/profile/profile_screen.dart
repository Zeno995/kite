/// S11 Profile & settings (ui-spec §3 10.1). Rewritten in place by the S11
/// screen-agent; class name below is frozen (referenced by `router.dart`,
/// the `YOU` tab branch).
///
/// MIXED per ui-spec §3 10.1's own classification: identity, PB stats,
/// units/language/appearance/privacy/export settings values and Watch
/// pairing status are all REAL (local) — `profileStatsProvider`
/// (`data/session_providers.dart`) for the PB grid, `preferencesProvider`
/// (`data/providers.dart`) for the identity caption + Units/Lingua row
/// values; il nome dello spot di casa nella caption e nella riga `Home spot`
/// arriva da `spotInfoRealProvider` (E4.2 — prima era un lookup nel mock).
/// La card "Kite Pro" è REALE da E10.15: legge `premiumEntitlementProvider`
/// (`data/iap/iap_providers.dart`), cioè la RPC `public.has_premium()`.
/// Nessun prezzo e nessuna data di rinnovo: quelli li conosce solo lo store,
/// e stanno nel Paywall.
///
/// **Display name**: profilo remoto (`myProfileProvider`) se l'utente è
/// loggato e online, altrimenti il nome inserito in onboarding
/// (`KitePreferences.displayName`), altrimenti `kRiderFallbackName` —
/// stessa regola di Home (A67).
///
/// **App version**: `appVersionLabelProvider` (package_info_plus) — real
/// `CFBundleShortVersionString`/`CFBundleVersion` from the bundle, never a
/// hardcoded literal (N173; the mockup's own footnote, `v2.4.0 (418)`, was
/// a fabricated build number that would have misrepresented this
/// codebase's actual state).
///
/// **Gear/Quiver link (S10's flagged gap)**: `gear_screen.dart`'s own report
/// explicitly deferred "wiring Profile → `/gear`" to this task ("still S11's
/// stub with no navigation of its own yet ... belongs to that task, not this
/// one"). The mockup itself draws no such settings row — this is an
/// additive row (`Gear / Quiver` → `context.push(KiteRoutes.gear)`),
/// appended after the mockup's own 7 settings rows, closing that gap.
///
/// **Watch app status (A103 — REAL)**: `watchStatusProvider` (E3.12,
/// `platform/watch_status.dart`) reads `WCSession` via the
/// `kite/watch_status` channel — `PAIRED`/`NOT PAIRED`/`APP NOT INSTALLED`,
/// or `—` when the state is unsupported or not yet known. Never the old
/// hardcoded `ULTRA 2` with a static green dot.
///
/// **Account row (T8 — REAL)**: added between the identity header and the
/// PB grid, not part of the mockup. Reads `authUserProvider`
/// (`data/remote/supabase_providers.dart`) — `null` (offline *or* signed
/// out, both render identically per spec §8) shows the exact guest copy
/// `"OSPITE" / "Accedi per pubblicare e seguire altri rider"` and opens
/// `ensureSignedIn`'s login sheet on tap; a signed-in `User` shows their
/// email (username/display-name completion is T12's job, `profiles.username`
/// is `null` until then) with a static green dot — tapping it opens the
/// account sheet (E4.1 — logout, `signOutAction`).
///
/// **Measurement & tolerance row**: the one settings row with real
/// interaction — opens a bottom sheet (`showModalBottomSheet`, same
/// elevation/shape convention `session_detail_screen.dart`'s "ALL N JUMPS"
/// sheet uses) containing the canonical [ToleranceNote] boxed copy, exactly
/// as required ("never hidden in a tooltip", ui-spec §4).
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import '../../../core/kite_log.dart';
import '../../../data/app_info_providers.dart';
import '../../../data/community/profile_repository.dart';
import '../../../data/community/spot_repository.dart';
import '../../../data/iap/iap_providers.dart';
import '../../../data/providers.dart';
import '../../../data/remote/auth_actions.dart';
import '../../../data/remote/supabase_providers.dart';
import '../../../data/session_providers.dart';
import '../../../data/sync/sync_service.dart';
import '../../../domain/community_models.dart';
import '../../../domain/units.dart';
import '../../../export/session_export.dart';
import '../../../l10n/app_localizations.dart';
import '../../../platform/host_platform.dart';
import '../../../platform/watch_status.dart';
import '../../foundation/format.dart';
import '../../foundation/icons.dart';
import '../../foundation/l10n_ext.dart';
import '../../foundation/tokens.dart';
import '../../foundation/typography.dart';
import '../../foundation/widgets/choice_sheet.dart';
import '../../foundation/widgets/kite_avatar.dart';
import '../../foundation/widgets/kite_buttons.dart';
import '../../foundation/widgets/kite_context.dart';
import '../../foundation/widgets/legal_links.dart';
import '../../foundation/widgets/login_sheet.dart';
import '../../foundation/widgets/mono_label.dart';
import '../../foundation/widgets/spot_picker_sheet.dart';
import '../../foundation/widgets/tolerance_note.dart';
import '../../shell/router.dart';
import '../alerts/wind_alerts_screen.dart' show kWindAlertsSubtitle, kWindAlertsTitle;
import 'delete_account_sheet.dart';
import 'sync_status_sheet.dart';

/// Footer: solo affermazioni vere — le sessioni vivono nel DB locale (nessun
/// backup iCloud esiste: `Runner.entitlements` non ha ubiquity). La versione
/// arriva da [appVersionLabelProvider] (N173).
///
/// E4.1: il footer non promette più una cancellazione account che non
/// esiste (E9 aggiungerà davvero "Elimina account" e potrà estendere questa
/// frase per spiegare cosa succede ai dati pubblicati).
/// Le tre scelte d'identità che l'onboarding raccoglie una volta sola e che
/// da E4.2 restano modificabili dalle righe settings (A17), più la privacy
/// di default (A75). I `value` sono i literal già scritti in
/// `KitePreferences`; le label escono dall'ARB (E7.5), quindi sono funzioni
/// di [AppLocalizations] e non più liste const di stringhe.
List<ChoiceOption> sportOptions(AppLocalizations l10n) => [
  ChoiceOption('wing', l10n.onboardingSportWing),
  ChoiceOption('kite', l10n.onboardingSportKite),
  ChoiceOption(
    'both',
    l10n.onboardingSportBoth,
    caption: l10n.onboardingSportBothCaption,
  ),
];

List<ChoiceOption> levelOptions(AppLocalizations l10n) => [
  for (final String id in ['learning', 'intermediate', 'advanced'])
    ChoiceOption(id, l10n.levelLabel(id)),
];

/// Stessi valori wire di `kVisibilityValues` in session_detail_screen.dart.
List<ChoiceOption> visibilityOptions(AppLocalizations l10n) => [
  for (final String value in const ['private', 'followers', 'public'])
    ChoiceOption(
      value,
      l10n.visibilityLabel(value),
      caption: l10n.visibilityShort(value),
    ),
];

/// `KitePreferences.units` — l'unico settaggio di questa card con effetto
/// reale sui numeri mostrati (`unitsProvider`, A73).
List<ChoiceOption> unitsOptions(AppLocalizations l10n) => [
  ChoiceOption('metric', l10n.unitsMetric),
  ChoiceOption('imperial', l10n.unitsImperial),
];

/// Tre stati distinti, non due: "nessuno spot impostato" e "spot impostato
/// ma non risolvibile" (offline, errore di rete, riga sparita) sono fatti
/// diversi, e renderli entrambi come `NO HOME SPOT`/`NOT SET` è
/// un'affermazione falsa su un dato che esiste. `loading` sta a sé perché
/// altrimenti il primo frame direbbe la stessa falsità.
enum HomeSpotStatus { notSet, loading, unresolved, resolved }

class HomeSpotLabel {
  const HomeSpotLabel(this.status, [this.name]);

  final HomeSpotStatus status;

  /// Valorizzato solo con [HomeSpotStatus.resolved].
  final String? name;

  /// Testo da mostrare dove prima stava il nome: mai un id grezzo, mai un
  /// default plausibile; `—` quando lo spot c'è ma non si è potuto leggere.
  String display(AppLocalizations l10n) => switch (status) {
    HomeSpotStatus.resolved => name!,
    HomeSpotStatus.notSet => l10n.profileNoHomeSpot,
    HomeSpotStatus.loading || HomeSpotStatus.unresolved => '—',
  };

  /// Solo quando l'errore è già accaduto: in `loading` non c'è ancora nulla
  /// da dichiarare.
  bool get showsError => status == HomeSpotStatus.unresolved;
}

final homeSpotLabelProvider = Provider<HomeSpotLabel>((ref) {
  final String? id = ref.watch(homeSpotIdProvider);
  if (id == null) return const HomeSpotLabel(HomeSpotStatus.notSet);
  // `spotInfoRealProvider` rende `null` sia offline
  // (`spotRepositoryProvider == null`) sia se la riga non esiste più, e
  // propaga gli errori di rete: tutti e tre restano "impostato ma non
  // risolvibile", mai "non impostato".
  final AsyncValue<SpotInfo?> spotAsync = ref.watch(spotInfoRealProvider(id));
  final SpotInfo? info = spotAsync.valueOrNull;
  if (info != null) return HomeSpotLabel(HomeSpotStatus.resolved, info.name);
  if (spotAsync.isLoading) return const HomeSpotLabel(HomeSpotStatus.loading);
  return const HomeSpotLabel(HomeSpotStatus.unresolved);
});

/// `KitePreferences.locale` is `null` (follow the system) or an explicit
/// `'it'`/`'en'` override — resolved to its localized name. Il trailing è mono
/// maiuscolo come ogni altra riga di impostazioni, ma la maiuscola sta
/// nell'ARB (chiavi `*Caption`, convenzione E7): niente `toUpperCase()` su
/// testo localizzato.
String _localeLabel(AppLocalizations l10n, String? locale) => switch (locale) {
  'it' => l10n.languageItalianCaption,
  'en' => l10n.languageEnglishCaption,
  _ => l10n.languageSystemCaption,
};

/// Selettore lingua della riga "Lingua" (E7.1): scrive l'override in
/// [KitePreferences] via [localeProvider], che `KiteApp` osserva — la
/// `MaterialApp` risolve di nuovo la sua locale e l'intera UI cambia lingua
/// senza riavvio.
///
/// Stesso [showChoiceSheet] di Sport/Livello/Privacy/Unità (spunta, stato
/// `selected` annunciato, tap target 48): l'assenza di override è il valore
/// sentinella `'system'`, così `null` di ritorno resta "foglio chiuso senza
/// scegliere" e non si confonde con "segui il sistema".
Future<void> _showLanguageSheet(BuildContext context, WidgetRef ref) async {
  final AppLocalizations l10n = AppLocalizations.of(context);
  final Locale? current = ref.read(localeProvider);
  final String? choice = await showChoiceSheet(
    context,
    title: l10n.languageSheetTitle,
    options: [
      ChoiceOption(
        'system',
        l10n.languageSystem,
        key: const ValueKey('language-option-system'),
      ),
      ChoiceOption(
        'it',
        l10n.languageItalian,
        key: const ValueKey('language-option-it'),
      ),
      ChoiceOption(
        'en',
        l10n.languageEnglish,
        key: const ValueKey('language-option-en'),
      ),
    ],
    selected: current?.languageCode ?? 'system',
  );
  if (choice == null) return;

  try {
    await ref
        .read(localeProvider.notifier)
        .set(choice == 'system' ? null : Locale(choice));
  } catch (e, st) {
    KiteLog.e('profile', 'locale.set fallita', error: e, stackTrace: st);
    if (!context.mounted) return;
    final KiteColors colors = context.kiteColors;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          l10n.errorSaveFailedRetry,
          style: KiteText.note(color: colors.textPrimary),
        ),
        backgroundColor: colors.bgRaised,
      ),
    );
  }
}

void _showToleranceSheet(BuildContext context, KiteColors colors) {
  unawaited(showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.bgRaised,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(KiteSpacing.s5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                AppLocalizations.of(sheetContext).profileToleranceSheetTitle,
                style: KiteText.titleSm(color: colors.textPrimary),
              ),
              const SizedBox(height: KiteSpacing.s4),
              ToleranceNote(colors: colors),
            ],
          ),
        ),
      );
    },
  ));
}

final class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  /// Ancora dell'intestazione `SETTINGS`: l'ingranaggio accanto all'avatar
  /// non apre una schermata a parte (ogni impostazione ha già la sua riga
  /// qui sotto), ci scorre — N84: prima non faceva nulla.
  final GlobalKey _settingsKey = GlobalKey();

  void _scrollToSettings() {
    final BuildContext? ctx = _settingsKey.currentContext;
    if (ctx == null) return;
    unawaited(
      Scrollable.ensureVisible(
        ctx,
        duration: KiteDurations.tick,
        curve: kiteCurve,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    final KitePreferences prefs = ref.watch(preferencesProvider);
    final ProfileStats stats = ref.watch(profileStatsProvider);
    final User? authUser = ref.watch(authUserProvider).valueOrNull;

    // Nome: profilo remoto se loggato e online, altrimenti quello inserito
    // in onboarding, altrimenti il fallback (A67).
    final String riderName = riderDisplayName(
      ref.watch(myProfileProvider).valueOrNull?.displayName ??
          prefs.displayName,
    );

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            KiteSpacing.s5,
            KiteSpacing.s3,
            KiteSpacing.s5,
            KiteSpacing.s8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _IdentityHeader(
                colors: colors,
                prefs: prefs,
                riderName: riderName,
                onSettingsTap: _scrollToSettings,
              ),
              const SizedBox(height: KiteSpacing.s4),
              _AccountRow(
                colors: colors,
                user: authUser,
                onSignInTap: () => ensureSignedIn(context, ref),
                onSignOutTap: () => _showAccountSheet(context, ref, colors),
              ),
              // T12 — real account section (username/display/avatar,
              // follower/following counts). Only rendered signed-in +
              // online (`profileRepositoryProvider` gates it internally) —
              // hidden otherwise, leaving `_AccountRow` above as the sole
              // account surface for guest/offline, unchanged from T8.
              if (authUser != null) ...[
                const SizedBox(height: KiteSpacing.s3),
                _RealIdentitySection(colors: colors, userId: authUser.id),
              ],
              const SizedBox(height: 26),
              _PbGrid(colors: colors, stats: stats),
              const SizedBox(height: 26),
              MonoLabel(
                l10n.profileSettingsCaption,
                key: _settingsKey,
                uppercase: false,
                color: colors.textTertiary,
                // N287 — titolo di sezione.
                isHeader: true,
              ),
              const SizedBox(height: KiteSpacing.s3),
              _SettingsCard(colors: colors, signedIn: authUser != null),
              const SizedBox(height: KiteSpacing.s4),
              _SubscriptionCard(colors: colors),
              const SizedBox(height: KiteSpacing.s4),
              Text(
                l10n.profileVersionFootnote(
                  ref.watch(appVersionLabelProvider).when(
                    data: (String v) => v,
                    loading: () => '—',
                    error: (Object e, StackTrace st) => '—',
                  ),
                  l10n.profileFootnote,
                ),
                style: KiteText.note(color: colors.textTertiary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Identity header ─────────────────────────────────────────────────────

class _IdentityHeader extends ConsumerWidget {
  const _IdentityHeader({
    required this.colors,
    required this.prefs,
    required this.riderName,
    required this.onSettingsTap,
  });

  final KiteColors colors;
  final KitePreferences prefs;

  /// Già risolto dal chiamante (mai vuoto) — vedi `riderDisplayName`.
  final String riderName;
  final VoidCallback onSettingsTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String initial = riderName[0].toUpperCase();
    // Nessun nome inventato: senza uno spot di casa reale (uuid valido e
    // riga letta) la caption lo dichiara, invece di ripiegare sul default
    // dell'onboarding (A17).
    final HomeSpotLabel homeSpot = ref.watch(homeSpotLabelProvider);
    final String caption = l10n.profileIdentityCaption(
      l10n.sportPrefCaption(prefs.sport),
      l10n.levelCaption(prefs.level ?? 'intermediate'),
      homeSpot.display(l10n).toUpperCase(),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 62,
          height: 62,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors.bgRaised,
            border: Border.all(color: colors.hairline),
          ),
          child: Text(
            initial,
            style: TextStyle(
              fontFamily: 'Archivo',
              fontWeight: FontWeight.w700,
              fontSize: 22,
              color: colors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 15),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                riderName,
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontWeight: FontWeight.w700,
                  fontSize: 21,
                  letterSpacing: -0.025 * 21,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                caption,
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w400,
                  fontSize: 10,
                  color: colors.textTertiary,
                ),
              ),
              // La caption dice '—' quando lo spot di casa è impostato ma
              // non si è potuto leggere: solo qui si dichiara che c'è stato
              // un errore, come fa la Home con `_kSpotErrorNote`.
              if (homeSpot.showsError) ...[
                const SizedBox(height: 4),
                Text(
                  l10n.profileHomeSpotError,
                  style: KiteText.note(color: colors.textTertiary),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 10),
        // E4.2 (N84): non più decorativo — scorre alla lista SETTINGS, che
        // resta il posto dove vive ogni impostazione (nessuna schermata
        // separata da aprire). Il riquadro resta 34pt come nel mockup, il
        // bersaglio tappabile è il consueto 48pt. `KiteIcon.gear`'s path is a
        // verbatim transcription of this exact mockup icon (circle +
        // crosshair ticks).
        Semantics(
          button: true,
          label: AppLocalizations.of(context).a11ySettings,
          child: InkWell(
            key: const ValueKey('profile-settings-icon'),
            borderRadius: BorderRadius.circular(4),
            onTap: onSettingsTap,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border.all(color: colors.hairlineStrong),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: KiteIcon.gear(color: colors.textSecondary, size: 17),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ── Account row (REAL — T8, authUserProvider) ───────────────────────────

/// See the library doc comment's "Account row (T8 — REAL)" note. Built on
/// top of [_SettingsRow] (same 48pt tap target, same hairline-bordered
/// wrapper as [_SettingsCard]) rather than a bespoke widget — it *reads* like
/// one more row in the settings list, it's just standalone up here because
/// account state isn't a "setting".
///
/// E4.1: signed-in now opens the account sheet (`onSignOutTap`) instead of
/// being inert — that sheet is where "Esci" (`signOutAction`) lives.
class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.colors,
    required this.user,
    required this.onSignInTap,
    required this.onSignOutTap,
  });

  final KiteColors colors;

  /// `null` covers both "signed out" and "backend not configured" — spec §8
  /// treats them identically, no distinction surfaced here.
  final User? user;
  final VoidCallback onSignInTap;
  final VoidCallback onSignOutTap;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool signedIn = user != null;
    return Container(
      key: const ValueKey('profile-account-row'),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairlineSubtle),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      clipBehavior: Clip.antiAlias,
      child: _SettingsRow(
        colors: colors,
        // Exact guest copy per task spec — do not reword.
        label: signedIn
            ? (user!.email ?? l10n.profileAccountLinked)
            : l10n.profileGuestCaption,
        subtitle: signedIn
            ? l10n.profileCommunityLinked
            : l10n.profileSignInExplainer,
        trailingDotColor: signedIn ? colors.ok : null,
        // N85: la vecchia copy "profilo completo in arrivo" prometteva uno
        // schermo che non esiste; il chevron da solo non fa meglio — non
        // *naviga* da nessuna parte (apre lo sheet di logout sulla stessa
        // schermata), quindi non lo mostriamo più per lo stato collegato.
        // Il tap resta reale (onSignOutTap, E4.1): sparisce solo il segno
        // grafico, non la funzione.
        showChevron: !signedIn,
        onTap: signedIn ? onSignOutTap : onSignInTap,
      ),
    );
  }
}

/// Sheet account: spiega cosa succede alle sessioni in coda, poi "Esci".
/// "Elimina account" arriva in E9 come seconda voce di questa stessa sheet.
Future<void> _showAccountSheet(BuildContext context, WidgetRef ref, KiteColors colors) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.bgRaised,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => _AccountSheet(colors: colors),
  );
}

class _AccountSheet extends ConsumerStatefulWidget {
  const _AccountSheet({required this.colors});

  final KiteColors colors;

  @override
  ConsumerState<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends ConsumerState<_AccountSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _signOut() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await signOutAction(ref);
      if (mounted) Navigator.of(context).pop();
    } catch (e, st) {
      KiteLog.w('account', 'signOutAction fallito', error: e, stackTrace: st);
      if (mounted) {
        setState(
          () => _error = AppLocalizations.of(context).profileSignOutFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = widget.colors;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(KiteSpacing.s5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.profileAccountSheetTitle, style: KiteText.titleSm(color: colors.textPrimary)),
            const SizedBox(height: KiteSpacing.s3),
            Text(
              l10n.profileSignOutExplainer,
              style: KiteText.body(color: colors.textSecondary),
            ),
            if (_error != null) ...[
              const SizedBox(height: KiteSpacing.s3),
              Text(_error!, style: KiteText.note(color: colors.alert)),
            ],
            const SizedBox(height: KiteSpacing.s4),
            Semantics(
              button: true,
              label: l10n.profileSignOut,
              child: InkWell(
                key: const ValueKey('profile-signout-row'),
                onTap: _busy ? null : _signOut,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _busy ? l10n.profileSigningOut : l10n.profileSignOut,
                    style: TextStyle(
                      fontFamily: 'Archivo',
                      fontWeight: FontWeight.w500,
                      fontSize: 13.5,
                      color: colors.alert,
                    ),
                  ),
                ),
              ),
            ),
            Container(height: 1, color: colors.hairlineSubtle),
            Semantics(
              button: true,
              label: l10n.accountDeleteRow,
              child: InkWell(
                key: const ValueKey('profile-delete-account-row'),
                onTap: _busy
                    ? null
                    : () async {
                        // Navigator risolto *prima* dell'await: dopo la
                        // sheet il `context` locale del builder non è più
                        // usabile (use_build_context_synchronously), mentre
                        // `mounted` resta il guard giusto su questo State.
                        final NavigatorState navigator = Navigator.of(context);
                        final bool deleted = await showDeleteAccountSheet(context, colors);
                        if (deleted && mounted) navigator.pop();
                      },
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  alignment: Alignment.centerLeft,
                  child: Text(
                    l10n.accountDeleteRow,
                    style: TextStyle(
                      fontFamily: 'Archivo',
                      fontWeight: FontWeight.w500,
                      fontSize: 13.5,
                      color: colors.alert,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Real identity section (REAL — T12, profile_repository.dart) ────────
//
// Username/display name/avatar + real follower/following counts. Tapping
// the whole row opens [_EditProfileSheet] (avatar picker + both text
// fields, one "Salva" for both). Only ever built when `authUser != null`
// (see the call site in `ProfileScreen.build`) — [profileRepositoryProvider]
// being `null` (offline) is the one remaining reason this hides itself.

class _RealIdentitySection extends ConsumerWidget {
  const _RealIdentitySection({required this.colors, required this.userId});

  final KiteColors colors;
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(profileRepositoryProvider) == null) return const SizedBox.shrink();

    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<Profile?> profileAsync = ref.watch(myProfileProvider);
    final AsyncValue<ProfileCounts> countsAsync = ref.watch(profileCountsProvider(userId));

    final Profile? profile = profileAsync.valueOrNull;
    final ProfileCounts? counts = countsAsync.valueOrNull;
    // N301 — `isLoading` resta vero anche durante un refresh che conserva il
    // valore precedente: solo l'assenza di dati è davvero "sto caricando",
    // altrimenti ogni invalidazione farebbe lampeggiare "—" al posto dello
    // username già noto.
    final bool profileLoading = profile == null && profileAsync.isLoading;
    // N301 — a caricamento finito, senza errore, `null` significa "profilo
    // non recuperato": il trigger `handle_new_user` garantisce che una riga
    // esista sempre per un utente reale, quindi non è un profilo vuoto da
    // riempire e non deve invitare a scegliere uno username.
    final bool unavailable = !profileLoading && profile == null;

    // N310 — data honesty: un errore di rete non diventa "Scegli uno
    // username" né "0 follower". Riga d'errore con RIPROVA che rifà davvero
    // entrambe le fetch.
    if (profileAsync.hasError || countsAsync.hasError || unavailable) {
      return Container(
        key: const ValueKey('profile-identity-error'),
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          border: Border.all(color: colors.hairlineSubtle),
          borderRadius: BorderRadius.circular(KiteRadii.r2),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                l10n.profileUnavailable,
                style: KiteText.note(color: colors.textTertiary),
              ),
            ),
            TextButton(
              key: const ValueKey('profile-identity-retry'),
              onPressed: () {
                ref.invalidate(myProfileProvider);
                ref.invalidate(profileCountsProvider(userId));
              },
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: colors.textPrimary,
                textStyle: const TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w500,
                  fontSize: 10,
                ),
              ),
              child: Text(l10n.commonRetryCaption),
            ),
          ],
        ),
      );
    }

    // N301: durante il caricamento la riga non finge di essere un profilo
    // senza username — e non apre un foglio "Modifica" su campi mai caricati.
    final String usernameLabel = profileLoading
        ? '—'
        : (profile?.username != null
              ? l10n.riderUsernameHandle(profile!.username!)
              : l10n.profilePickUsername);
    // Durante il caricamento i contatori sono `—`, mai 0 (data honesty).
    final String followersLabel = l10n.profileFollowersCount(
      counts == null ? '—' : '${counts.followers}',
    );
    final String followingLabel = l10n.profileFollowingCount(
      counts == null ? '—' : '${counts.following}',
    );
    final TextStyle countsStyle = TextStyle(
      fontFamily: 'IBMPlexMono',
      fontWeight: FontWeight.w400,
      fontSize: 9.5,
      color: colors.textTertiary,
    );

    return Semantics(
      button: !profileLoading,
      // Durante il caricamento la riga non è un bottone: annunciarla ancora
      // come "Modifica profilo" prometterebbe un'azione che non c'è.
      label: profileLoading ? l10n.a11yProfileLoading : l10n.profileEditTitle,
      child: InkWell(
        key: const ValueKey('profile-identity-row'),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
        onTap: profileLoading
            ? null
            : () => showModalBottomSheet<void>(
                context: context,
                backgroundColor: colors.bgRaised,
                isScrollControlled: true,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
                ),
                builder: (BuildContext sheetContext) =>
                    _EditProfileSheet(userId: userId, profile: profile),
              ),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            border: Border.all(color: colors.hairlineSubtle),
            borderRadius: BorderRadius.circular(KiteRadii.r2),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              KiteAvatar(
                colors: colors,
                avatarUrl: profile?.avatarUrl,
                name: profile?.displayLabel ?? kRiderFallbackName,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      usernameLabel,
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    // N53: i due contatori non sono più numeri ciechi —
                    // ognuno apre la sua lista. Restano dentro la riga
                    // "Modifica profilo", quindi il tap va intercettato
                    // qui invece di lasciarlo salire all'InkWell.
                    // `Wrap`, non `Row`: la riga era un solo `Text` che
                    // andava a capo su schermi stretti, e spezzarla in tre
                    // pezzi non deve farla traboccare.
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _CountTapTarget(
                          targetKey: const ValueKey('profile-followers-count'),
                          label: followersLabel,
                          style: countsStyle,
                          onTap: () => context.push(KiteRoutes.followList(userId, followers: true)),
                        ),
                        Text(' · ', style: countsStyle),
                        _CountTapTarget(
                          targetKey: const ValueKey('profile-following-count'),
                          label: followingLabel,
                          style: countsStyle,
                          onTap: () => context.push(KiteRoutes.followList(userId, followers: false)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Text(
                profileLoading ? '—' : l10n.profileEditLink,
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w400,
                  fontSize: 10,
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Un contatore follower/following della riga identità, tappabile.
///
/// Fix round 1 — prima erano due `GestureDetector` avvolti solo attorno al
/// `Text` (fontSize 9.5): il tap target era alto ~14pt, contro il minimo di
/// 48 di ui-spec §1.3/§4. Stessa forma del `_CountCell` della mini-sheet
/// (`mini_profile_sheet.dart`), che quel vincolo lo rispettava già:
/// `HitTestBehavior.opaque` + `BoxConstraints(minHeight: 48, minWidth: 48)`.
/// Il `Center` con i due factor a 1 fa sì che il box si stringa sul testo
/// oltre quei minimi, così i due contatori restano affiancati nel `Wrap`
/// invece di occupare tutta la riga.
class _CountTapTarget extends StatelessWidget {
  const _CountTapTarget({
    required this.targetKey,
    required this.label,
    required this.style,
    required this.onTap,
  });

  final Key targetKey;
  final String label;
  final TextStyle style;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        key: targetKey,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(label, style: style),
          ),
        ),
      ),
    );
  }
}

/// Avatar picker + display name/username fields, one "Salva". Errors from
/// [ProfileValidationException] (unique/banned username, name length) show
/// inline under the relevant field rather than a generic SnackBar — the
/// contract's exact required copy (`errorUsernameTaken`/`errorUsernameRejected`
/// in the ARB, mapped by `KiteL10n.profileError`) is specific enough
/// per-field to warrant that.
class _EditProfileSheet extends ConsumerStatefulWidget {
  const _EditProfileSheet({required this.userId, required this.profile});

  final String userId;
  final Profile? profile;

  @override
  ConsumerState<_EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends ConsumerState<_EditProfileSheet> {
  late final TextEditingController _displayNameController =
      TextEditingController(text: widget.profile?.displayName ?? '');
  late final TextEditingController _usernameController =
      TextEditingController(text: widget.profile?.username ?? '');

  bool _saving = false;
  bool _pickingAvatar = false;
  String? _error;

  /// `widget.profile` è la fotografia del momento in cui il foglio si è
  /// aperto: dopo un upload avatar riuscito è già vecchia (A71).
  /// `myProfileProvider` viene invalidato da ogni azione di mutazione,
  /// quindi è la sola fonte aggiornata.
  Profile? get _liveProfile => ref.read(myProfileProvider).valueOrNull ?? widget.profile;

  @override
  void dispose() {
    _displayNameController.dispose();
    _usernameController.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    if (_pickingAvatar) return;
    setState(() => _pickingAvatar = true);
    try {
      final XFile? file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        // A72: il ridimensionamento avviene già lato piattaforma, così i byte
        // che arrivano a `compressAvatarBytes` non sono mai un bitmap da
        // decine di megapixel.
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
        // Su iOS 14+ (PHPicker) non basta da solo — la sanificazione vera è
        // in `compressAvatarBytes` — ma evita comunque che il plugin chieda
        // il permesso Foto e copi i metadati sui percorsi legacy.
        requestFullMetadata: false,
      );
      if (file == null) return;
      final Uint8List bytes = await file.readAsBytes();
      await uploadAvatarAction(ref, bytes);
    } on ProfileValidationException catch (e) {
      if (mounted) {
        setState(() => _error = AppLocalizations.of(context).profileError(e.code));
      }
    } catch (e, st) {
      // Fix round 1, Important 3 — network/storage failures (upload to the
      // `avatars` bucket, the follow-up `profiles` write) weren't caught at
      // all before this: only the *compression* step's
      // `ProfileValidationException` was, so a flaky connection left the
      // picker spinner just... stop, with no explanation and the old
      // avatar still showing.
      KiteLog.w('avatar', 'upload avatar fallito', error: e, stackTrace: st);
      if (mounted) {
        setState(
          () => _error = AppLocalizations.of(context).errorAvatarUpload,
        );
      }
    } finally {
      if (mounted) setState(() => _pickingAvatar = false);
    }
  }

  Future<void> _removeAvatar() async {
    if (_pickingAvatar) return;
    setState(() {
      _pickingAvatar = true;
      _error = null;
    });
    try {
      await removeAvatarAction(ref);
    } catch (e, st) {
      KiteLog.w('profile', 'rimozione avatar fallita', error: e, stackTrace: st);
      if (mounted) {
        setState(() => _error = AppLocalizations.of(context).errorAvatarRemove);
      }
    } finally {
      if (mounted) setState(() => _pickingAvatar = false);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final Profile? current = _liveProfile;
      final String displayName = _displayNameController.text.trim();
      final String username = _usernameController.text.trim();
      if (displayName.isNotEmpty && displayName != (current?.displayName ?? '')) {
        await setDisplayNameAction(ref, displayName);
      }
      if (username.isNotEmpty && username != (current?.username ?? '')) {
        await claimUsernameAction(ref, username);
      }
      if (mounted) Navigator.of(context).pop();
    } on ProfileValidationException catch (e) {
      if (mounted) {
        setState(() => _error = AppLocalizations.of(context).profileError(e.code));
      }
    } catch (e, st) {
      // Fix round 1, Important 3 — same reasoning as `_pickAvatar`'s
      // identical broadened catch.
      KiteLog.w('profile', 'salvataggio profilo fallito', error: e, stackTrace: st);
      if (mounted) {
        setState(() => _error = AppLocalizations.of(context).errorSaveFailed);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KiteColors colors = context.kiteColors;
    // A71: `watch`, non `widget.profile` — dopo `uploadAvatarAction` il
    // provider è invalidato e il cerchio deve mostrare la nuova immagine
    // senza chiudere e riaprire il foglio.
    final Profile? profile = ref.watch(myProfileProvider).valueOrNull ?? widget.profile;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          KiteSpacing.s5,
          KiteSpacing.s5,
          KiteSpacing.s5,
          KiteSpacing.s5 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.profileEditTitle, style: KiteText.titleSm(color: colors.textPrimary)),
            const SizedBox(height: KiteSpacing.s4),
            Center(
              child: Semantics(
                button: true,
                label: l10n.a11yChangeAvatar,
                child: GestureDetector(
                  onTap: _pickingAvatar ? null : _pickAvatar,
                  child: Opacity(
                    opacity: _pickingAvatar ? 0.5 : 1,
                    child: KiteAvatar(
                      colors: colors,
                      avatarUrl: profile?.avatarUrl,
                      name: profile?.displayLabel ?? kRiderFallbackName,
                      size: 72,
                    ),
                  ),
                ),
              ),
            ),
            // `profile`, non `widget.profile`: la fotografia di apertura è già
            // vecchia dopo un upload (A71) e dopo la rimozione stessa.
            if (profile?.avatarUrl != null) ...[
              const SizedBox(height: KiteSpacing.s3),
              Center(
                child: SizedBox(
                  width: 180,
                  child: KiteOutlineButton(
                    key: const ValueKey('profile-remove-avatar'),
                    colors: colors,
                    label: l10n.profileRemoveAvatar,
                    onPressed: _pickingAvatar ? null : _removeAvatar,
                  ),
                ),
              ),
            ],
            const SizedBox(height: KiteSpacing.s5),
            _EditField(colors: colors, label: l10n.profileNameLabel, controller: _displayNameController),
            const SizedBox(height: KiteSpacing.s3),
            _EditField(colors: colors, label: l10n.profileUsernameLabel, controller: _usernameController),
            if (_error != null) ...[
              const SizedBox(height: KiteSpacing.s3),
              Text(_error!, style: TextStyle(fontFamily: 'Archivo', fontSize: 11.5, color: colors.alert)),
            ],
            const SizedBox(height: KiteSpacing.s5),
            KitePrimaryButton(
              colors: colors,
              label: _saving ? l10n.profileSaving : l10n.profileSave,
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}

class _EditField extends StatelessWidget {
  const _EditField({required this.colors, required this.label, required this.controller});

  final KiteColors colors;
  final String label;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    // N285: la MonoLabel sopra il campo è solo visiva — VoiceOver annunciava
    // "campo di testo" senza sapere quale. `MergeSemantics` + `Semantics`
    // fondono etichetta e campo in un unico nodo ("Nome, campo di testo,
    // <valore>"); la label visiva viene esclusa per non farsi leggere due
    // volte (e in maiuscolo).
    return MergeSemantics(
      child: Semantics(
        label: label,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(child: MonoLabel(label, color: colors.textMuted)),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                // Control boundary (fix round 1, N292 review): a text field
                // border is exactly the case [hairlineStrong]'s docstring
                // names ("campi"), not a decorative divider.
                border: Border.all(color: colors.hairlineStrong),
                borderRadius: BorderRadius.circular(KiteRadii.r2),
              ),
              child: TextField(
                controller: controller,
                style: TextStyle(fontFamily: 'Archivo', fontSize: 13.5, color: colors.textPrimary),
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(vertical: 13),
                  border: InputBorder.none,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── 2×2 PB grid (REAL — profileStatsProvider) ───────────────────────────

class _PbGrid extends ConsumerWidget {
  const _PbGrid({required this.colors, required this.stats});

  final KiteColors colors;
  final ProfileStats stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final UnitFormat units = ref.watch(unitsProvider);
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _PbCell(
                key: const ValueKey('profile-pb-best-height'),
                colors: colors,
                value: stats.bestHeightM == null ? '—' : units.height(stats.bestHeightM!),
                label: l10n.metricBestHeightUnitCaption(units.heightUnit),
                isPb: true,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _PbCell(
                colors: colors,
                value: stats.bestAirtimeS?.toStringAsFixed(2) ?? '—',
                label: l10n.metricBestAirtimeCaption,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _PbCell(
                colors: colors,
                value: stats.topSpeedKt == null ? '—' : units.speedMs(stats.topSpeedKt! / kMsToKt),
                label: l10n.metricTopSpeedCaption(units.speedUnit),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _PbCell(
                colors: colors,
                value: formatHoursValue(stats.hoursOnWater),
                unit: formatHoursUnit(stats.hoursOnWater),
                label: l10n.metricOnWaterCaption,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PbCell extends StatelessWidget {
  const _PbCell({
    super.key,
    required this.colors,
    required this.value,
    this.unit,
    required this.label,
    this.isPb = false,
  });

  final KiteColors colors;
  final String value;
  final String? unit;
  final String label;

  /// Best-height only (ui-spec §1.3 "one signal": amber reserved for
  /// PB/jump data — this is the one amber element on this screen).
  final bool isPb;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isPb ? colors.bgSurface : null,
        border: Border.all(
          color: isPb
              ? colors.signal.withValues(alpha: 0.4)
              : colors.hairlineSubtle,
        ),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text.rich(
            TextSpan(
              text: value,
              style: TextStyle(
                fontFamily: 'IBMPlexMono',
                fontWeight: FontWeight.w600,
                fontSize: 26,
                color: isPb ? colors.signal : colors.textPrimary,
              ),
              children: [
                if (unit != null)
                  TextSpan(
                    text: unit,
                    style: TextStyle(fontSize: 11, color: colors.textTertiary),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w500,
              fontSize: 9,
              letterSpacing: 0.12 * 9,
              color: isPb ? colors.textMuted : colors.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Settings list (REAL rows + 1 additive Gear/Quiver link) ────────────

class _SettingsCard extends ConsumerWidget {
  const _SettingsCard({required this.colors, required this.signedIn});

  final KiteColors colors;

  /// A56: la riga "Blocked users" ha senso solo con una sessione — da
  /// sloggati `blockedProfilesProvider` restituirebbe `[]` comunque, ma
  /// mostrare la riga inviterebbe a un tap che non porta a niente di nuovo.
  final bool signedIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KitePreferences prefs = ref.watch(preferencesProvider);
    final HomeSpotLabel homeSpot = ref.watch(homeSpotLabelProvider);
    // La riga "Watch app" esiste solo dove un Apple Watch può esserci: su
    // Android `watchStatusProvider` non potrebbe che dire "—" (N214).
    final bool isIos = ref.watch(hostPlatformProvider).isIos;

    Future<void> pick({
      required String title,
      required List<ChoiceOption> options,
      required String? selected,
      required Future<void> Function(String) save,
    }) async {
      final String? value = await showChoiceSheet(
        context,
        title: title,
        options: options,
        selected: selected,
      );
      if (value == null || value == selected) return;
      await save(value);
      // `KitePreferences` legge live ma è un Provider costante: invalidarlo
      // fa ricostruire chi lo osserva (caption, homeSpotIdProvider,
      // leaderboardSportProvider) senza riavviare l'app.
      ref.invalidate(preferencesProvider);
    }

    // E4.18 — "qualcosa non è ancora passato al server": la riga esiste solo
    // quando è vero, e sta in cima perché è l'unica qui che chiede un'azione
    // invece di offrire una scelta.
    final SyncQueueStatus queue = syncQueueStatusOf(ref);

    final List<Widget> rows = [
      if (!queue.isEmpty)
        _SettingsRow(
          key: const ValueKey('profile-sync-row'),
          colors: colors,
          label: l10n.syncStatusTitle,
          subtitle: l10n.syncStatusSubtitle,
          trailingText: l10n.syncStatusPendingCaption(queue.total),
          trailingColor: colors.alert,
          trailingDotColor: colors.alert,
          onTap: () => unawaited(showSyncStatusSheet(context, colors)),
        ),
      _SettingsRow(
        key: const ValueKey('profile-sport-row'),
        colors: colors,
        label: l10n.profileSettingsSport,
        trailingText: l10n.sportPrefCaption(prefs.sport),
        onTap: () => unawaited(
          pick(
            title: l10n.profileSportSheetTitle,
            options: sportOptions(l10n),
            selected: prefs.sport ?? 'wing',
            save: prefs.setSport,
          ),
        ),
      ),
      _SettingsRow(
        key: const ValueKey('profile-level-row'),
        colors: colors,
        label: l10n.profileSettingsLevel,
        trailingText: l10n.levelCaption(prefs.level ?? 'intermediate'),
        onTap: () => unawaited(
          pick(
            title: l10n.profileLevelSheetTitle,
            options: levelOptions(l10n),
            selected: prefs.level ?? 'intermediate',
            save: prefs.setLevel,
          ),
        ),
      ),
      _SettingsRow(
        key: const ValueKey('profile-homespot-row'),
        colors: colors,
        label: l10n.profileSettingsHomeSpot,
        // Impostato ma non risolvibile non è "non impostato": il valore
        // diventa '—' e il sottotitolo dichiara l'errore, invece di
        // affermare che non ne hai uno.
        subtitle: homeSpot.showsError
            ? l10n.profileHomeSpotError
            : l10n.profileHomeSpotSubtitle,
        trailingText: homeSpot.status == HomeSpotStatus.notSet
            ? l10n.profileHomeSpotNotSetCaption
            : homeSpot.display(l10n).toUpperCase(),
        onTap: () async {
          final SpotInfo? spot = await showSpotPickerSheet(context, ref);
          if (spot == null) return;
          await prefs.setHomeSpot(spot.id);
          ref.invalidate(preferencesProvider);
        },
      ),
      _SettingsRow(
        key: const ValueKey('profile-privacy-row'),
        colors: colors,
        label: l10n.profileSettingsPrivacy,
        subtitle: l10n.profilePrivacySubtitle,
        trailingText: l10n.visibilityCaption(prefs.defaultVisibility),
        onTap: () => unawaited(
          pick(
            title: l10n.profilePrivacySheetTitle,
            options: visibilityOptions(l10n),
            selected: prefs.defaultVisibility,
            save: prefs.setDefaultVisibility,
          ),
        ),
      ),
      _SettingsRow(
        colors: colors,
        label: l10n.profileSettingsUnits,
        trailingText: l10n.unitsCaption(prefs.units),
        onTap: () => unawaited(
          pick(
            title: l10n.profileUnitsSheetTitle,
            options: unitsOptions(l10n),
            selected: prefs.units,
            save: prefs.setUnits,
          ),
        ),
      ),
      _SettingsRow(
        key: const ValueKey('profile-language-row'),
        colors: colors,
        label: l10n.profileSettingsLanguage,
        trailingText: _localeLabel(l10n, prefs.locale),
        onTap: () => unawaited(_showLanguageSheet(context, ref)),
      ),
      // 'Appearance' rimossa: il tema segue il sistema (main.dart
      // `ThemeMode.system`) e non esiste alcuna preferenza da mostrare.
      if (isIos) _WatchRow(colors: colors),
      _SettingsRow(
        colors: colors,
        label: l10n.profileSettingsTolerance,
        subtitle: l10n.profileToleranceSubtitle,
        onTap: () => _showToleranceSheet(context, colors),
      ),
      _SettingsRow(
        key: const ValueKey('profile-alerts-row'),
        colors: colors,
        label: kWindAlertsTitle,
        subtitle: kWindAlertsSubtitle,
        onTap: () => context.push(KiteRoutes.alerts),
      ),
      _SettingsRow(
        key: const ValueKey('profile-export-row'),
        colors: colors,
        label: l10n.profileSettingsExport,
        subtitle: l10n.profileExportSubtitle,
        trailingText: l10n.profileExportTrailingCaption,
        onTap: () => _runExportAll(context, ref, colors),
      ),
      if (signedIn)
        _SettingsRow(
          key: const ValueKey('profile-blocked-row'),
          colors: colors,
          label: l10n.profileSettingsBlocked,
          onTap: () => context.push(KiteRoutes.blockedUsers),
        ),
      _SettingsRow(
        key: const ValueKey('profile-gear-row'),
        colors: colors,
        label: l10n.profileSettingsGear,
        onTap: () => context.push(KiteRoutes.gear),
      ),
      _SettingsRow(
        key: const ValueKey('profile-legal-row'),
        colors: colors,
        label: l10n.profileLegalRow,
        onTap: () => showLegalSheet(context, colors),
      ),
      _SettingsRow(
        key: const ValueKey('profile-support-row'),
        colors: colors,
        label: l10n.profileSupportRow,
        subtitle: l10n.profileSupportSubtitle,
        onTap: () => showSupportSheet(context, colors),
      ),
    ];

    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairlineSubtle),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Container(height: 1, color: colors.hairlineSubtle),
            rows[i],
          ],
        ],
      ),
    );
  }
}

/// Export completo con avanzamento reale: lo storico può contenere centinaia
/// di sessioni e la scrittura di ognuna è I/O su file, quindi il tap non può
/// restare senza risposta finché non si apre la share sheet. Il dialogo mostra
/// `done / total` così com'è riportato da [SessionExporter.writeAll] (finché
/// il primo conteggio non arriva, `—`: nessuna percentuale inventata) e viene
/// chiuso da `onWritten`, cioè prima del foglio di sistema, per non restarci
/// sotto per tutta la condivisione.
Future<void> _runExportAll(BuildContext context, WidgetRef ref, KiteColors colors) async {
  final ValueNotifier<(int, int)> progress = ValueNotifier<(int, int)>((0, 0));
  final NavigatorState navigator = Navigator.of(context, rootNavigator: true);
  bool dialogOpen = true;
  void closeDialog() {
    if (!dialogOpen) return;
    dialogOpen = false;
    navigator.pop();
  }

  unawaited(
    showDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      builder: (BuildContext _) => _ExportProgressDialog(colors: colors, progress: progress),
    ).then((_) => dialogOpen = false),
  );
  try {
    await exportAllDataAction(
      ref,
      onProgress: (int done, int total) => progress.value = (done, total),
      onWritten: closeDialog,
    );
  } catch (e, st) {
    KiteLog.w('export', 'exportAllDataAction fallita', error: e, stackTrace: st);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          AppLocalizations.of(context).profileExportFailed,
          style: KiteText.note(color: colors.textPrimary),
        ),
        backgroundColor: colors.bgRaised,
      ));
    }
  } finally {
    closeDialog();
    progress.dispose();
  }
}

class _ExportProgressDialog extends StatelessWidget {
  const _ExportProgressDialog({required this.colors, required this.progress});

  final KiteColors colors;
  final ValueNotifier<(int, int)> progress;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: colors.bgRaised,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(KiteRadii.r2)),
      child: Padding(
        padding: const EdgeInsets.all(KiteSpacing.s5),
        child: ValueListenableBuilder<(int, int)>(
          valueListenable: progress,
          builder: (BuildContext context, (int, int) value, Widget? _) {
            final int done = value.$1;
            final int total = value.$2;
            return Column(
              key: const ValueKey('export-progress-dialog'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppLocalizations.of(context).profileExportingTitle,
                  style: KiteText.titleSm(color: colors.textPrimary),
                ),
                const SizedBox(height: KiteSpacing.s2),
                Text(
                  AppLocalizations.of(context).profileExportingSubtitle,
                  style: KiteText.note(color: colors.textSecondary),
                ),
                const SizedBox(height: KiteSpacing.s4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(KiteRadii.r1),
                  child: LinearProgressIndicator(
                    value: total == 0 ? null : done / total,
                    minHeight: 4,
                    backgroundColor: colors.hairlineSubtle,
                    valueColor: AlwaysStoppedAnimation<Color>(colors.textPrimary),
                  ),
                ),
                const SizedBox(height: KiteSpacing.s3),
                Text(
                  total == 0 ? '—' : '$done / $total',
                  style: KiteText.metricMd(color: colors.textSecondary),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    super.key,
    required this.colors,
    required this.label,
    this.subtitle,
    this.trailingText,
    this.trailingColor,
    this.trailingDotColor,
    this.onTap,
    this.showChevron = true,
  });

  final KiteColors colors;
  final String label;
  final String? subtitle;
  final String? trailingText;
  final Color? trailingColor;
  final Color? trailingDotColor;
  final VoidCallback? onTap;

  /// `true` (default) keeps every existing row's behaviour: a `›` only ever
  /// appears alongside a real [onTap] (see `build`'s `hasChevron`). `false`
  /// lets a caller keep [onTap] real while hiding the chevron glyph — the
  /// account row (N85) is tappable (opens the sign-out sheet) but doesn't
  /// *navigate*, so it stopped drawing one.
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final Color valueColor =
        trailingColor ??
        (trailingText != null ? colors.textMuted : colors.textTertiary);
    // Un chevron implica sempre un `onTap` reale (mai un affordance morto);
    // `showChevron: false` lascia il tap ma toglie solo il segno grafico.
    final bool hasChevron = onTap != null && showChevron;

    // N281 — il nodo esclude i figli (altrimenti label, sottotitolo e
    // valore si leggevano due volte, la seconda con il chevron '›' letto
    // per il suo nome Unicode), quindi la label deve dire tutto quel che la
    // riga mostra e riportare la propria azione.
    final String semanticsLabel = [label, ?subtitle, ?trailingText].join(' — ');

    return Semantics(
      button: onTap != null,
      label: semanticsLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontWeight: FontWeight.w500,
                        fontSize: 13,
                        color: colors.textPrimary,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontFamily: 'Archivo',
                          fontWeight: FontWeight.w400,
                          fontSize: 10,
                          height: 1.4,
                          color: colors.textTertiary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (trailingDotColor != null) ...[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: trailingDotColor,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (trailingText != null || hasChevron)
                Text(
                  !hasChevron
                      ? trailingText!
                      : (trailingText == null
                            ? '›'
                            : AppLocalizations.of(
                                context,
                              ).profileTrailingWithChevron(trailingText!)),
                  style: TextStyle(
                    fontFamily: trailingText == null ? 'Archivo' : 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: trailingText == null ? 13 : 11,
                    color: valueColor,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Stato reale del Watch (A103): mai "ULTRA 2" con pallino verde hardcoded.
/// Il tap apre un foglio con le istruzioni per lo stato corrente.
class _WatchRow extends ConsumerWidget {
  const _WatchRow({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final WatchPairing pairing =
        ref.watch(watchStatusProvider).valueOrNull?.pairing ?? WatchPairing.unknown;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final (String text, Color? color) = switch (pairing) {
      WatchPairing.ready => (l10n.watchPairedCaption, colors.ok),
      WatchPairing.notPaired => (l10n.watchNotPairedCaption, colors.alert),
      WatchPairing.appNotInstalled => (
        l10n.watchAppNotInstalledCaption,
        colors.alert,
      ),
      WatchPairing.unsupported || WatchPairing.unknown => ('—', null),
    };
    return _SettingsRow(
      colors: colors,
      label: l10n.profileSettingsWatch,
      trailingText: text,
      trailingColor: color,
      trailingDotColor: color,
      onTap: () => _showWatchHelpSheet(context, colors, pairing),
    );
  }
}

String _watchHelpText(AppLocalizations l10n, WatchPairing pairing) =>
    switch (pairing) {
      WatchPairing.ready => l10n.watchHelpReady,
      WatchPairing.notPaired => l10n.watchHelpNotPaired,
      WatchPairing.appNotInstalled => l10n.watchHelpAppNotInstalled,
      WatchPairing.unsupported => l10n.watchHelpUnsupported,
      WatchPairing.unknown => l10n.watchHelpUnknown,
    };

void _showWatchHelpSheet(BuildContext context, KiteColors colors, WatchPairing pairing) {
  unawaited(showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.bgRaised,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(KiteSpacing.s5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              AppLocalizations.of(sheetContext).profileSettingsWatch,
              style: KiteText.titleSm(color: colors.textPrimary),
            ),
            const SizedBox(height: KiteSpacing.s4),
            Text(
              _watchHelpText(AppLocalizations.of(sheetContext), pairing),
              style: KiteText.note(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    ),
  ));
}

// ── Subscription card (stato reale — links to Paywall) ──────────────────

/// Stato reale dell'abbonamento (E10.15): `premiumEntitlementProvider` è la
/// RPC `public.has_premium()`. Finché non ha risposto — e quando non è
/// raggiungibile — la riga è `—`, mai un "NOT ACTIVE" indovinato: un abbonato
/// che apre il Profilo offline non deve leggere che non è abbonato.
///
/// Fix round 1 (rilievo 3): l'affermazione qui sopra era falsa, perché
/// `premiumEntitlementProvider` inghiottiva ogni eccezione e ritornava
/// `false`, rendendo il ramo `null` raggiungibile solo nel frame di
/// caricamento. Ora il fallimento della RPC è un errore dell'`AsyncValue`,
/// quindi `valueOrNull` è `null` ed è davvero `—`. `NOT ACTIVE` resta per i
/// due casi in cui l'assenza di entitlement è un fatto e non un'ipotesi:
/// utente sloggato e build senza backend.
class _SubscriptionCard extends ConsumerWidget {
  const _SubscriptionCard({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool? premium = ref.watch(premiumEntitlementProvider).valueOrNull;
    final String statusWord = switch (premium) {
      true => l10n.subscriptionActiveCaption,
      false => l10n.subscriptionNotActiveCaption,
      null => '—',
    };
    return Semantics(
      button: true,
      label: l10n.a11ySubscription('Kite Pro', statusWord),
      child: InkWell(
        onTap: () => context.push(KiteRoutes.paywall),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
        child: Container(
          key: const ValueKey('profile-subscription-card'),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          decoration: BoxDecoration(
            border: Border.all(color: colors.coach.withValues(alpha: 0.4)),
            borderRadius: BorderRadius.circular(KiteRadii.r2),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              KiteIcon.coach(color: colors.coach, size: 18),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Kite Pro',
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      statusWord,
                      style: TextStyle(
                        fontFamily: 'IBMPlexMono',
                        fontWeight: FontWeight.w400,
                        fontSize: 10,
                        color: colors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                '›',
                style: TextStyle(
                  fontFamily: 'Archivo',
                  fontSize: 13,
                  color: colors.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
