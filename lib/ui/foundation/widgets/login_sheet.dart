/// Sign-in bottom sheet + the `ensureSignedIn` gate every community screen
/// (T9 follow, T10 react/comment, T12 leaderboard "You") calls before an
/// action that needs an account. Lives with the sheet (not in `data/`)
/// because it's the one bit of UI orchestration screens actually import —
/// `import '.../foundation/widgets/login_sheet.dart'` is enough to get both.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../../core/kite_log.dart';
import '../../../data/community/spot_repository.dart';
import '../../../data/providers.dart';
import '../../../data/remote/auth_repository.dart';
import '../../../data/remote/supabase_providers.dart';
import '../../../l10n/app_localizations.dart';
import '../tokens.dart';
import '../typography.dart';
import 'kite_buttons.dart';
import 'kite_context.dart';
import 'kite_toggle.dart';
import 'legal_links.dart';

/// `true` immediately if already signed in (no UI shown). Otherwise opens
/// [LoginSheet] and returns its outcome: `true` on a completed sign-in,
/// `false` on cancel, tap-outside dismiss, or offline. Never throws — every
/// sign-in failure is handled inside the sheet itself (silent no-op on user
/// cancel, SnackBar on real failure); callers only ever see the boolean
/// "can I proceed now".
Future<bool> ensureSignedIn(BuildContext context, WidgetRef ref) async {
  if (ref.read(isSignedInProvider)) return true;
  final bool? signedIn = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: context.kiteColors.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => const LoginSheet(),
  );
  // A55: il foglio può essere stato scartato dopo che GoTrue aveva già
  // persistito la sessione (`pop(true)` mai eseguito): la verità è lo stato
  // auth, sincrono, non il risultato della route.
  return signedIn ?? (ref.read(authRepositoryProvider)?.currentUser != null);
}

/// Bottom sheet body. `pop(true)` on a completed sign-in; every other exit
/// (barrier tap, swipe-down, offline with no button to press) leaves the
/// route result `null`, which [ensureSignedIn] then reconciles against the
/// live auth state before answering `false`. While a sign-in is in flight
/// none of those exits fire at all — the sheet isn't dismissible (A55).
class LoginSheet extends ConsumerStatefulWidget {
  const LoginSheet({super.key});

  @override
  ConsumerState<LoginSheet> createState() => _LoginSheetState();
}

class _LoginSheetState extends ConsumerState<LoginSheet> {
  bool _submitting = false;
  late final KitePreferences _prefs = ref.read(preferencesProvider);

  /// Chi ha già accettato in un accesso precedente non deve riaccettare: la
  /// casella nasce spuntata solo in quel caso (N243).
  late bool _consent = _prefs.consentAcceptedAt != null;
  late bool _share = _prefs.shareOnboardingProfile;

  Future<void> _signInWithApple(AuthRepository repo) async {
    // A95/A96: mai `setState` su uno State smontato (foglio già chiuso).
    if (!mounted) return;
    setState(() => _submitting = true);
    // Il consenso è un fatto dell'utente, non del server: si registra qui,
    // prima ancora di parlare con Apple, così un login fallito non lo perde.
    await _prefs.setConsentAccepted(DateTime.now());
    await _prefs.setShareOnboardingProfile(_share);
    try {
      await repo.signInWithApple();
      if (!mounted) return;
      Navigator.of(context).pop(true);
      return;
    } on SignInWithAppleAuthorizationException catch (error) {
      // User-initiated cancel = silent no-op (no SnackBar) per the task
      // contract; any other Apple-side authorization failure still surfaces
      // the SnackBar below.
      if (error.code != AuthorizationErrorCode.canceled) {
        _showRetry();
      }
    } on AppleSignInUnavailableException catch (e, st) {
      // Non è un errore transitorio: RIPROVA non servirebbe a niente (A92).
      KiteLog.w(
        'auth',
        'Sign in with Apple non disponibile',
        error: e,
        stackTrace: st,
      );
      if (mounted) {
        _showSnackBar(AppLocalizations.of(context).loginAppleUnavailable);
      }
    } catch (e, st) {
      // Covers AuthException (Supabase-side rejection) and
      // AuthRepositoryException (missing identity token) alike — both are
      // "real" failures from the user's point of view.
      KiteLog.w('auth', 'sign in with Apple fallito lato Supabase', error: e, stackTrace: st);
      _showRetry();
    }
    if (mounted) setState(() => _submitting = false);
  }

  /// Gemello di [_signInWithApple] per Google (N46): stesso ordine
  /// (consenso registrato prima di parlare col provider), stesso contratto
  /// "annullato = silenzio, fallito = SnackBar".
  Future<void> _signInWithGoogle(AuthRepository repo) async {
    if (!mounted) return;
    setState(() => _submitting = true);
    await _prefs.setConsentAccepted(DateTime.now());
    await _prefs.setShareOnboardingProfile(_share);
    try {
      await repo.signInWithGoogle();
      if (!mounted) return;
      Navigator.of(context).pop(true);
      return;
    } on GoogleSignInUnavailableException catch (e, st) {
      // Gemello esatto del ramo Apple (A92): client id non configurati o
      // piattaforma senza `authenticate()`. Non è transitorio, quindi mai un
      // RIPROVA che non può riuscire.
      KiteLog.w(
        'auth',
        'Google Sign-In non disponibile',
        error: e,
        stackTrace: st,
      );
      if (mounted) {
        _showSnackBar(AppLocalizations.of(context).loginGoogleUnavailable);
      }
    } on GoogleSignInException catch (error, st) {
      switch (error.code) {
        // Annullato dall'utente = silenzio, come per Apple.
        case GoogleSignInExceptionCode.canceled:
          break;
        // Terminali anche questi: il Credential Manager di questo dispositivo
        // non può servire il login (Android senza Google Play Services —
        // Huawei senza GMS, Amazon Fire) oppure i client id OAuth sono
        // sbagliati. È la stessa classe di difetto di A92: RIPROVA non
        // potrebbe mai riuscire, quindi si dice che qui non si può e basta.
        case GoogleSignInExceptionCode.providerConfigurationError:
        case GoogleSignInExceptionCode.clientConfigurationError:
          KiteLog.w(
            'auth',
            'Google Sign-In non utilizzabile su questo dispositivo',
            error: error,
            stackTrace: st,
          );
          if (mounted) {
            _showSnackBar(AppLocalizations.of(context).loginGoogleUnavailable);
          }
        // `interrupted`, `uiUnavailable`, `userMismatch`, `unknownError` e
        // ogni codice futuro: il plugin dichiara l'enum non esaustivo, e
        // questi sono i casi in cui un secondo tentativo ha senso.
        default:
          KiteLog.w(
            'auth',
            'Google Sign-In fallito',
            error: error,
            stackTrace: st,
          );
          _showRetry();
      }
    } catch (e, st) {
      KiteLog.w('auth', 'Google Sign-In fallito', error: e, stackTrace: st);
      _showRetry();
    }
    if (mounted) setState(() => _submitting = false);
  }

  /// Nessuna azione sulla SnackBar: il bottone Apple resta nel foglio, quindi
  /// "riprova" è un secondo tap lì — un'azione sulla SnackBar (che vive nello
  /// Scaffold sottostante) sopravviverebbe alla chiusura del foglio e
  /// finirebbe in un `setState` su uno State smontato (A95/A96).
  void _showRetry() {
    // `mounted` prima di toccare il context: `AppLocalizations.of` fa un
    // lookup di InheritedWidget, illegale su uno State smontato (A95/A96).
    if (!mounted) return;
    _showSnackBar(AppLocalizations.of(context).loginRetryMessage);
  }

  /// Unico punto in cui il foglio costruisce una SnackBar: stessa struttura
  /// (clear + show, `KiteText.note` su `bgRaised`) per il fallimento
  /// riprovabile e per Apple non disponibile — cambia solo il messaggio.
  void _showSnackBar(String message) {
    if (!mounted) return;
    final KiteColors colors = context.kiteColors;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: KiteText.note(color: colors.textPrimary),
          ),
          backgroundColor: colors.bgRaised,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final AuthRepository? repo = ref.watch(authRepositoryProvider);
    final bool backendMissing = repo == null;
    final bool appleAvailable = ref.watch(appleSignInAvailableProvider);
    final bool googleAvailable = ref.watch(googleSignInAvailableProvider);

    // A55: finché la richiesta è in volo il foglio non è scartabile
    // (barriera, swipe-down, back di sistema). `Navigator.pop(true)` dal
    // completamento del sign-in non passa da qui e resta possibile.
    return PopScope(
      canPop: !_submitting,
      child: SafeArea(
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
              Text(
                l10n.loginTitle,
                style: KiteText.titleSm(color: colors.textPrimary),
              ),
              const SizedBox(height: KiteSpacing.s3),
              Text(
                // Data-honesty (global-constraints.md): senza
                // `--dart-define` il backend manca a compile time, NON è uno
                // stato di rete — l'app non ha alcun check di raggiungibilità
                // (A46), quindi `loginOfflineExplainer` nomina la build, mai
                // "offline".
                backendMissing ? l10n.loginOfflineExplainer : l10n.loginExplainer,
                style: KiteText.body(color: colors.textSecondary),
              ),
              if (!backendMissing) ...[
                const SizedBox(height: KiteSpacing.s4),
                _SharePreview(
                  colors: colors,
                  share: _share,
                  onChanged: (bool v) => setState(() => _share = v),
                ),
                const SizedBox(height: KiteSpacing.s4),
                _ConsentCheck(
                  colors: colors,
                  value: _consent,
                  label: l10n.loginConsentLabel,
                  onChanged: (bool v) => setState(() => _consent = v),
                ),
                const SizedBox(height: KiteSpacing.s2),
                LegalLinksRow(colors: colors),
                if (!_consent) ...[
                  const SizedBox(height: KiteSpacing.s2),
                  Text(
                    l10n.loginConsentRequired,
                    style: KiteText.note(color: colors.textMuted),
                  ),
                ],
                if (appleAvailable) ...[
                  const SizedBox(height: KiteSpacing.s5),
                  // Apple mandates the literal black/white of these two HIG
                  // styles for this exact button graphic (not our app's token
                  // palette — token substitutes here would violate the HIG this
                  // button exists to satisfy); everything *around* it (sheet
                  // background, text, spacing, radius) still comes from
                  // KiteColors/KiteSpacing/KiteRadii like every other surface.
                  SizedBox(
                    height: 48,
                    child: Opacity(
                      opacity: (_submitting || !_consent) ? 0.6 : 1,
                      child: SignInWithAppleButton(
                        // Nullable onPressed disables the button's own tap
                        // handling while a request is in flight — no separate
                        // IgnorePointer needed. Stesso meccanismo per il gate
                        // del consenso (N243): senza spunta non si accede.
                        onPressed: (_submitting || !_consent)
                            ? null
                            : () => _signInWithApple(repo),
                        style: isDark
                            ? SignInWithAppleButtonStyle.black
                            : SignInWithAppleButtonStyle.whiteOutlined,
                        borderRadius: BorderRadius.circular(KiteRadii.r1),
                      ),
                    ),
                  ),
                ],
                if (googleAvailable) ...[
                  const SizedBox(height: KiteSpacing.s3),
                  // Bottone custom con i token dell'app invece dell'asset
                  // ufficiale Google: le Google Identity brand guidelines lo
                  // consentono se il testo resta "Sign in with Google". Se la
                  // review Play dovesse contestarlo, si sostituisce con
                  // l'asset ufficiale senza toccare il resto del flusso.
                  KiteOutlineButton(
                    colors: colors,
                    label: l10n.loginGoogleButton,
                    // Stesso gate del bottone Apple: senza consenso non si
                    // accede (N243), e mai due richieste in volo.
                    onPressed: (_submitting || !_consent)
                        ? null
                        : () => _signInWithGoogle(repo),
                  ),
                ],
                // Nessun provider utilizzabile su questa piattaforma: si dice
                // perché, invece di mostrare un bottone che lancerebbe sempre
                // (A92/N46). Con Google disponibile non serve spiegare nulla:
                // il percorso esiste.
                if (!appleAvailable && !googleAvailable) ...[
                  const SizedBox(height: KiteSpacing.s4),
                  Text(
                    l10n.loginNoProviderAvailable,
                    // `textMuted`, non `textTertiary`: qui il fondo è
                    // `bgRaised` e la regola N274 vale anche per questa riga
                    // (test/ui/tokens_test.dart la rende eseguibile).
                    style: KiteText.note(color: colors.textMuted),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Casella di consenso: quadrato + spunta, tap target 48, `Semantics`
/// checkbox (VoiceOver deve poter dire "selezionata"/"non selezionata").
class _ConsentCheck extends StatelessWidget {
  const _ConsentCheck({
    required this.colors,
    required this.value,
    required this.label,
    required this.onChanged,
  });

  final KiteColors colors;
  final bool value;
  final String label;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    // N281 (fix round 1): senza `excludeSemantics` la label del nodo e il
    // `Text(label)` figlio si concatenano — qui sono la STESSA stringa,
    // quindi VoiceOver leggerebbe due volte di fila l'intera frase di
    // consenso/età. `excludeSemantics` scarta anche l'azione dell'InkWell
    // figlio: l'`onTap` va ridichiarata qui (regola valida in tutto il
    // repo, vedi `SpokenAs` e `KiteToggle`). Nessun `button: true`: con
    // `checked` il nodo è una casella di spunta (come il `Checkbox` di
    // Flutter, che non si dichiara bottone), e VoiceOver deve poter dire
    // "selezionata"/"non selezionata", non "bottone".
    return Semantics(
      checked: value,
      label: label,
      onTap: () => onChanged(!value),
      excludeSemantics: true,
      child: InkWell(
        key: const ValueKey('login-consent-check'),
        onTap: () => onChanged(!value),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: value ? colors.ok : null,
                  border: Border.all(color: value ? colors.ok : colors.hairlineStrong),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: value ? Icon(Icons.check, size: 15, color: colors.bgInk) : null,
              ),
              const SizedBox(width: KiteSpacing.s3),
              Expanded(child: Text(label, style: KiteText.body(color: colors.textPrimary))),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cosa dell'onboarding finirà su `profiles` (leggibile dalla community) al
/// primo accesso, con l'interruttore per non pubblicarlo (N247). Elenca i
/// valori veri, non categorie astratte: se il nome non c'è lo dice.
class _SharePreview extends ConsumerWidget {
  const _SharePreview({required this.colors, required this.share, required this.onChanged});

  final KiteColors colors;
  final bool share;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final KitePreferences prefs = ref.watch(preferencesProvider);
    final String? homeSpotId = ref.watch(homeSpotIdProvider);
    // Data honesty: uno spot scelto ma il cui nome non è ancora arrivato (o
    // non arriverà, rete giù) non è "non impostato" — è un dato che non
    // abbiamo, cioè `'—'`, come ovunque nell'app.
    final String homeSpot = homeSpotId == null
        ? l10n.loginShareNotSet
        : ref.watch(spotInfoRealProvider(homeSpotId)).valueOrNull?.name ?? '—';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairlineSubtle),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l10n.loginSharePublicTitle, style: KiteText.body(color: colors.textPrimary)),
          const SizedBox(height: 8),
          Text(
            l10n.loginShareName(prefs.displayName ?? l10n.loginShareNotSet),
            style: KiteText.note(color: colors.textSecondary),
          ),
          Text(
            l10n.loginShareHomeSpot(homeSpot),
            style: KiteText.note(color: colors.textSecondary),
          ),
          Text(l10n.loginShareSportLevel, style: KiteText.note(color: colors.textSecondary)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(l10n.loginShareToggleLabel, style: KiteText.note(color: colors.textPrimary)),
              ),
              KiteToggle(
                key: const ValueKey('login-share-toggle'),
                colors: colors,
                value: share,
                onChanged: onChanged,
                semanticLabel: l10n.loginShareToggleLabel,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
