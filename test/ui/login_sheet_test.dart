import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/platform/host_platform.dart';
import 'package:kite/ui/foundation/typography.dart';
import 'package:kite/ui/foundation/widgets/kite_buttons.dart';
import 'package:kite/ui/foundation/widgets/login_sheet.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:sign_in_with_apple_platform_interface/sign_in_with_apple_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../support/pump_localized.dart';

/// Seam ufficiale del plugin federato: `SignInWithApple.getAppleIDCredential`
/// delega a `SignInWithApplePlatform.instance`. Il Completer permette di
/// tenere "in volo" la credenziale Apple o di completarla subito.
class _FakeApplePlatform extends SignInWithApplePlatform
    with MockPlatformInterfaceMixin {
  Completer<AuthorizationCredentialAppleID>? _credential;

  /// Creato pigramente al primo uso, cioè dentro il corpo del test: un
  /// `Completer` costruito in `setUp` nascerebbe nella zona *esterna* a
  /// `FakeAsync`, e la microtask che ne consegna il valore non verrebbe mai
  /// drenata da `pump`/`pumpAndSettle` — la credenziale resterebbe in volo
  /// per tutto il test.
  Completer<AuthorizationCredentialAppleID> get credential =>
      _credential ??= Completer<AuthorizationCredentialAppleID>();

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<AuthorizationCredentialAppleID> getAppleIDCredential({
    required List<AppleIDAuthorizationScopes> scopes,
    WebAuthenticationOptions? webAuthenticationOptions,
    String? nonce,
    String? state,
  }) => credential.future;

  @override
  Future<CredentialState> getCredentialState(String userIdentifier) async =>
      CredentialState.authorized;
}

const AuthorizationCredentialAppleID _kCredential =
    AuthorizationCredentialAppleID(
      userIdentifier: 'apple-user',
      givenName: null,
      familyName: null,
      authorizationCode: 'code',
      email: null,
      identityToken: 'id-token',
      state: null,
    );

User _user(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-08-04T00:00:00.000Z',
);

/// `signInWithIdToken` resta in volo finché il test non completa [signIn];
/// `currentUser` diventa non-null solo dopo — come il vero GoTrue, che
/// persiste la sessione al completamento della POST /token.
class _InFlightAuthClient implements AuthClient {
  final Completer<AuthResponse> signIn = Completer();
  User? _user;

  @override
  User? get currentUser => _user;

  void setUser(User? user) => _user = user;

  @override
  Stream<AuthState> get onAuthStateChange => const Stream.empty();

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? accessToken,
    String? nonce,
  }) async {
    final AuthResponse response = await signIn.future;
    _user = response.user;
    return response;
  }

  @override
  Future<void> signOut() async {}
}

/// Bare-bones [AuthClient] — the sheet's tests never touch a real Supabase
/// session, so `signInWithIdToken` just succeeds. Il lato Apple è iniettato
/// separatamente via [AppleCredentialGetter] (N10), il che rende testabile
/// anche il percorso "tap → pop(true)" e quello d'errore.
class _FakeAuthClient implements AuthClient {
  @override
  User? get currentUser => null;

  @override
  Stream<AuthState> get onAuthStateChange => const Stream.empty();

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? accessToken,
    String? nonce,
  }) async => AuthResponse();

  @override
  Future<void> signOut() async {}
}

/// A trigger button wired to the real `ensureSignedIn` helper, same shape as
/// how a future community screen (T9/T10/T12) would call it from a real
/// `onPressed`. [onResult] captures the awaited outcome so the test can
/// assert on it without threading a `Completer` through `pumpWidget`.
Widget _harness({
  required List<Override> overrides,
  required void Function(bool) onResult,
}) {
  return localizedApp(
    // Il gating per piattaforma del bottone Apple (A92) ha il suo gruppo in
    // fondo al file: qui la piattaforma è iOS, cioè il flusso nativo che
    // questi test esercitano davvero. Senza questo override girerebbero
    // sull'`android` di default di flutter_test, dove il bottone non c'è.
    overrides: [
      hostPlatformProvider.overrideWithValue(KiteHostPlatform.ios),
      ...overrides,
    ],
    home: Consumer(
      builder: (BuildContext context, WidgetRef ref, _) {
        return Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                final bool result = await ensureSignedIn(context, ref);
                onResult(result);
              },
              child: const Text('trigger'),
            ),
          ),
        );
      },
    ),
  );
}

/// Prefs di un device qualunque, con solo le chiavi che il test dichiara.
Future<KitePreferences> _prefsWith(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues({'onboarding_done': true, ...values});
  return KitePreferences(await SharedPreferences.getInstance());
}

void main() {
  /// Prefs di chi ha già accettato in un accesso precedente: la casella nasce
  /// spuntata e il bottone Apple è abilitato, così i test che erano qui prima
  /// di E9.6 continuano a esercitare quello che esercitavano.
  late KitePreferences returning;

  setUp(() async {
    returning = await _prefsWith({
      'pref_consent_at': '2026-08-01T09:00:00.000Z',
      'pref_age_confirmed_at': '2026-08-01T09:00:00.000Z',
    });
  });

  group('ensureSignedIn / LoginSheet', () {
    testWidgets(
      'already signed in: resolves true immediately, no sheet shown',
      (tester) async {
        bool? result;
        await tester.pumpWidget(
          _harness(
            overrides: [
              preferencesProvider.overrideWithValue(returning),
              isSignedInProvider.overrideWithValue(true),
            ],
            onResult: (bool r) => result = r,
          ),
        );

        await tester.tap(find.text('trigger'));
        await tester.pumpAndSettle();

        expect(result, isTrue);
        expect(find.byType(LoginSheet), findsNothing);
      },
    );

    testWidgets(
      'backend not configured: sheet says the BUILD lacks a backend (not '
      '"offline"), no Apple button, tap-outside dismiss resolves false',
      (tester) async {
        bool? result;
        await tester.pumpWidget(
          _harness(
            overrides: [preferencesProvider.overrideWithValue(returning)],
            onResult: (bool r) => result = r,
          ),
        );

        await tester.tap(find.text('trigger'));
        await tester.pumpAndSettle();

        final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
        expect(find.text(l10n.loginTitle), findsOneWidget);
        expect(find.text(l10n.loginOfflineExplainer), findsOneWidget);
        // A46: nessun check di rete esiste, quindi "serve una connessione"
        // sarebbe una bugia — la copy deve parlare della build.
        expect(find.textContaining('connection'), findsNothing);
        expect(find.byType(SignInWithAppleButton), findsNothing);

        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        expect(result, isFalse);
      },
    );

    testWidgets(
      'backend configured + signed out: sheet shows the community copy + '
      'Apple button, and tap-outside dismiss resolves false',
      (tester) async {
        bool? result;
        final AuthRepository repo = AuthRepository.withAuthClient(
          _FakeAuthClient(),
        );

        await tester.pumpWidget(
          _harness(
            overrides: [
              preferencesProvider.overrideWithValue(returning),
              authRepositoryProvider.overrideWithValue(repo),
            ],
            onResult: (bool r) => result = r,
          ),
        );

        await tester.tap(find.text('trigger'));
        await tester.pumpAndSettle();

        final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
        expect(
          find.textContaining(l10n.loginExplainer.substring(0, 20)),
          findsOneWidget,
        );
        expect(find.byType(SignInWithAppleButton), findsOneWidget);

        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        expect(result, isFalse);
      },
    );

    testWidgets('tap su Apple con credenziale valida: pop(true), ensureSignedIn resolve true', (tester) async {
      bool? result;
      final AuthRepository repo = AuthRepository.withAuthClient(
        _FakeAuthClient(),
        getAppleCredential: ({required String nonce}) async =>
            const AuthorizationCredentialAppleID(
              userIdentifier: 'u',
              givenName: null,
              familyName: null,
              email: null,
              authorizationCode: 'c',
              identityToken: 'tok',
              state: null,
            ),
      );

      await tester.pumpWidget(
        _harness(
          overrides: [
              preferencesProvider.overrideWithValue(returning),
              authRepositoryProvider.overrideWithValue(repo),
            ],
          onResult: (bool r) => result = r,
        ),
      );

      await tester.tap(find.text('trigger'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SignInWithAppleButton));
      await tester.pumpAndSettle();

      expect(result, isTrue);
    });

    testWidgets('errore Apple non-cancel: SnackBar loginRetryMessage senza azione', (tester) async {
      final AuthRepository repo = AuthRepository.withAuthClient(
        _FakeAuthClient(),
        getAppleCredential: ({required String nonce}) async =>
            throw const SignInWithAppleAuthorizationException(
              code: AuthorizationErrorCode.failed,
              message: 'boom',
            ),
      );

      await tester.pumpWidget(
        _harness(
          overrides: [
              preferencesProvider.overrideWithValue(returning),
              authRepositoryProvider.overrideWithValue(repo),
            ],
          onResult: (_) {},
        ),
      );

      await tester.tap(find.text('trigger'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SignInWithAppleButton));
      await tester.pumpAndSettle();

      final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
      expect(
        find.text(l10n.loginRetryMessage),
        findsOneWidget,
      );
      // A95/A96: nessuna SnackBarAction — la SnackBar vive nello Scaffold
      // sottostante e sopravvivrebbe alla chiusura del foglio; si riprova con
      // un secondo tap sul bottone Apple, che resta nel foglio.
      expect(find.byType(SnackBarAction), findsNothing);
    });

    testWidgets(
      'fix round 1: Apple non disponibile → SnackBar loginAppleUnavailable '
      '(stessa costruzione di _showRetry, solo il messaggio cambia)',
      (tester) async {
        final AuthRepository repo = AuthRepository.withAuthClient(
          _FakeAuthClient(),
          getAppleCredential: ({required String nonce}) async =>
              throw const AppleSignInUnavailableException('no provider'),
        );

        await tester.pumpWidget(
          _harness(
            overrides: [
              preferencesProvider.overrideWithValue(returning),
              authRepositoryProvider.overrideWithValue(repo),
            ],
            onResult: (_) {},
          ),
        );

        await tester.tap(find.text('trigger'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SignInWithAppleButton));
        await tester.pumpAndSettle();

        final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
        expect(find.text(l10n.loginAppleUnavailable), findsOneWidget);
        expect(find.text(l10n.loginRetryMessage), findsNothing);
        // A92: non è transitorio, quindi niente azione RIPROVA — come per
        // l'altro ramo, la SnackBar è sola copy.
        expect(find.byType(SnackBarAction), findsNothing);
      },
    );
  });

  group('LoginSheet — A55/A95/A96', () {
    late _FakeApplePlatform apple;

    setUp(() {
      apple = _FakeApplePlatform();
      SignInWithApplePlatform.instance = apple;
    });

    testWidgets(
      'A55: con la richiesta in volo il foglio non si chiude (PopScope); al '
      'completamento ensureSignedIn risolve true',
      (tester) async {
        apple.credential.complete(_kCredential);
        final _InFlightAuthClient auth = _InFlightAuthClient();
        bool? result;
        await tester.pumpWidget(
          _harness(
            overrides: [
              preferencesProvider.overrideWithValue(returning),
              authRepositoryProvider.overrideWithValue(
                AuthRepository.withAuthClient(auth),
              ),
            ],
            onResult: (bool r) => result = r,
          ),
        );
        await tester.tap(find.text('trigger'));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(SignInWithAppleButton));
        await tester.pump();

        // Tap sulla barriera mentre la POST /token è in volo: ignorato.
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();
        expect(find.byType(LoginSheet), findsOneWidget);
        expect(result, isNull);

        auth.signIn.complete(
          AuthResponse(
            session: Session(
              accessToken: 't',
              tokenType: 'bearer',
              user: _user('me'),
            ),
            user: _user('me'),
          ),
        );
        await tester.pumpAndSettle();

        expect(result, isTrue);
        expect(find.byType(LoginSheet), findsNothing);
      },
    );

    testWidgets(
      'A55: foglio chiuso dopo che la sessione è già persistita → ensureSignedIn '
      'riconcilia con currentUser e risolve true',
      (tester) async {
        final _InFlightAuthClient auth = _InFlightAuthClient();
        bool? result;
        await tester.pumpWidget(
          _harness(
            overrides: [
              preferencesProvider.overrideWithValue(returning),
              authRepositoryProvider.overrideWithValue(
                AuthRepository.withAuthClient(auth),
              ),
            ],
            onResult: (bool r) => result = r,
          ),
        );
        await tester.tap(find.text('trigger'));
        await tester.pumpAndSettle();

        auth.setUser(_user('me'));
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        expect(result, isTrue);
      },
    );

    testWidgets(
      'A95/A96: sign-in fallito → SnackBar senza azione, foglio ancora aperto, '
      'nessuna eccezione anche dopo la chiusura',
      (tester) async {
        apple.credential.complete(_kCredential);
        final _InFlightAuthClient auth = _InFlightAuthClient();
        bool? result;
        await tester.pumpWidget(
          _harness(
            overrides: [
              preferencesProvider.overrideWithValue(returning),
              authRepositoryProvider.overrideWithValue(
                AuthRepository.withAuthClient(auth),
              ),
            ],
            onResult: (bool r) => result = r,
          ),
        );
        await tester.tap(find.text('trigger'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SignInWithAppleButton));
        await tester.pump();

        auth.signIn.completeError(const AuthException('rejected'));
        await tester.pumpAndSettle();

        final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
        expect(
          find.text(l10n.loginRetryMessage),
          findsOneWidget,
        );
        expect(find.byType(SnackBarAction), findsNothing);
        expect(find.byType(LoginSheet), findsOneWidget);

        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        expect(result, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('consenso, età minima e trasparenza (N243/N247)', () {
    final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));

    testWidgets('senza spunta il bottone Apple è disabilitato e nessun consenso viene registrato', (tester) async {
      final KitePreferences prefs = await _prefsWith({'pref_display_name': 'Luca Ferrari'});
      await tester.pumpWidget(
        _harness(
          overrides: [
            preferencesProvider.overrideWithValue(prefs),
            authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient())),
          ],
          onResult: (_) {},
        ),
      );
      await tester.tap(find.text('trigger'));
      await tester.pumpAndSettle();

      expect(find.text(l10n.loginConsentLabel), findsOneWidget);
      expect(
        tester.widget<SignInWithAppleButton>(find.byType(SignInWithAppleButton)).onPressed,
        isNull,
      );
      expect(prefs.consentAcceptedAt, isNull);
      expect(prefs.ageConfirmedAt, isNull);
    });

    testWidgets('la spunta abilita l accesso e registra i due timestamp', (tester) async {
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(
        _harness(
          overrides: [
            preferencesProvider.overrideWithValue(prefs),
            authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient())),
          ],
          onResult: (_) {},
        ),
      );
      await tester.tap(find.text('trigger'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('login-consent-check')));
      await tester.pump();
      expect(
        tester.widget<SignInWithAppleButton>(find.byType(SignInWithAppleButton)).onPressed,
        isNotNull,
      );

      await tester.tap(find.byType(SignInWithAppleButton));
      await tester.pumpAndSettle();

      // Registrati prima di parlare con Apple: se il login fallisce il
      // consenso resta comunque quello che l'utente ha dato, con la sua ora.
      expect(prefs.consentAcceptedAt, isNotNull);
      expect(prefs.ageConfirmedAt, prefs.consentAcceptedAt);
    });

    testWidgets('dice cosa diventerà pubblico e lascia disattivarlo (N247)', (tester) async {
      final KitePreferences prefs = await _prefsWith({'pref_display_name': 'Luca Ferrari'});
      await tester.pumpWidget(
        _harness(
          overrides: [
            preferencesProvider.overrideWithValue(prefs),
            authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient())),
          ],
          onResult: (_) {},
        ),
      );
      await tester.tap(find.text('trigger'));
      await tester.pumpAndSettle();

      expect(find.text(l10n.loginSharePublicTitle), findsOneWidget);
      expect(find.text(l10n.loginShareName('Luca Ferrari')), findsOneWidget);
      expect(find.text(l10n.loginShareHomeSpot(l10n.loginShareNotSet)), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('login-consent-check')));
      await tester.tap(find.byKey(const ValueKey('login-share-toggle')));
      await tester.pump();
      await tester.tap(find.byType(SignInWithAppleButton));
      await tester.pumpAndSettle();

      expect(prefs.shareOnboardingProfile, isFalse);
    });

    testWidgets(
      'N281 (fix round 1): la casella di consenso si annuncia una volta sola, come casella spuntabile',
      (tester) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        final KitePreferences prefs = await _prefsWith({});
        await tester.pumpWidget(
          _harness(
            overrides: [
              preferencesProvider.overrideWithValue(prefs),
              authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient())),
            ],
            onResult: (_) {},
          ),
        );
        await tester.tap(find.text('trigger'));
        await tester.pumpAndSettle();

        final Finder check = find.byKey(const ValueKey('login-consent-check'));
        SemanticsNode node = tester.getSemantics(check);

        // Il difetto: `Semantics(label: X, child: Text(X))` senza
        // `excludeSemantics` concatena label e contenuto del figlio, quindi
        // l'intera frase di consenso/età veniva letta due volte di fila.
        expect(node.label, l10n.loginConsentLabel);
        // Il separatore che Flutter usa concatenando è '\n', non uno
        // spazio: si conta la frase, non si cerca una spaziatura.
        expect(l10n.loginConsentLabel.allMatches(node.label).length, 1);
        expect(
          node,
          isSemantics(
            hasCheckedState: true,
            isChecked: false,
            hasTapAction: true,
            // Casella, non bottone: VoiceOver deve dire "non selezionata".
            isButton: false,
          ),
        );

        // `excludeSemantics` scarta l'azione dell'InkWell figlio: quella
        // ridichiarata sul nodo deve funzionare davvero.
        tester.semantics.tap(find.semantics.byLabel(l10n.loginConsentLabel));
        await tester.pump();
        node = tester.getSemantics(check);
        expect(node.label, l10n.loginConsentLabel);
        expect(node, isSemantics(hasCheckedState: true, isChecked: true, hasTapAction: true));
        handle.dispose();
      },
    );
  });

  group('Bottone Apple gatato per piattaforma (A92)', () {
    // N46: da quando esiste anche Google, la riga sotto al posto del bottone
    // non parla più di Apple — compare solo quando NESSUN provider è
    // utilizzabile, ed è quella che lo dice (`loginNoProviderAvailable`).
    // `loginAppleUnavailable` resta la copy della SnackBar di
    // AppleSignInUnavailableException, coperta dal gruppo qui sopra.
    testWidgets('Android senza APPLE_SERVICE_ID né client id Google: nessun bottone Apple, spiegazione al posto suo', (tester) async {
      await pumpLocalized(
        tester,
        // In produzione il foglio vive dentro `showModalBottomSheet`, che gli
        // dà sia un `Material` (per gli InkWell) sia un'altezza illimitata
        // (`isScrollControlled`): montarlo nudo come `home` non ha né l'uno
        // né l'altra. Lo `Scaffold` + scroll view è l'equivalente minimo.
        home: const Scaffold(
          body: SingleChildScrollView(child: LoginSheet()),
        ),
        overrides: [
          preferencesProvider.overrideWithValue(returning),
          supabaseClientProvider.overrideWithValue(null),
          authRepositoryProvider.overrideWithValue(
            AuthRepository.withAuthClient(_FakeAuthClient()),
          ),
          hostPlatformProvider.overrideWithValue(KiteHostPlatform.android),
          appleSignInAvailableProvider.overrideWithValue(false),
          googleSignInAvailableProvider.overrideWithValue(false),
        ],
      );
      await tester.pumpAndSettle();

      final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.byType(SignInWithAppleButton), findsNothing);
      expect(find.text(l10n.loginNoProviderAvailable), findsOneWidget);
    });

    testWidgets('iOS: il bottone Apple resta', (tester) async {
      await pumpLocalized(
        tester,
        // In produzione il foglio vive dentro `showModalBottomSheet`, che gli
        // dà sia un `Material` (per gli InkWell) sia un'altezza illimitata
        // (`isScrollControlled`): montarlo nudo come `home` non ha né l'uno
        // né l'altra. Lo `Scaffold` + scroll view è l'equivalente minimo.
        home: const Scaffold(
          body: SingleChildScrollView(child: LoginSheet()),
        ),
        overrides: [
          preferencesProvider.overrideWithValue(returning),
          authRepositoryProvider.overrideWithValue(
            AuthRepository.withAuthClient(_FakeAuthClient()),
          ),
          hostPlatformProvider.overrideWithValue(KiteHostPlatform.ios),
          appleSignInAvailableProvider.overrideWithValue(true),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.byType(SignInWithAppleButton), findsOneWidget);
      expect(
        find.text(lookupAppLocalizations(const Locale('en')).loginAppleUnavailable),
        findsNothing,
      );
    });
  });

  group('Bottone Google (N46)', () {
    // Stesso montaggio del gruppo A92: in produzione il foglio vive dentro
    // `showModalBottomSheet`, che gli dà un `Material` e un'altezza
    // illimitata.
    Future<void> pumpSheet(
      WidgetTester tester, {
      required KiteHostPlatform host,
      required bool appleAvailable,
      required bool googleAvailable,
    }) => pumpLocalized(
      tester,
      home: const Scaffold(body: SingleChildScrollView(child: LoginSheet())),
      overrides: [
        preferencesProvider.overrideWithValue(returning),
        authRepositoryProvider.overrideWithValue(
          AuthRepository.withAuthClient(_FakeAuthClient()),
        ),
        hostPlatformProvider.overrideWithValue(host),
        appleSignInAvailableProvider.overrideWithValue(appleAvailable),
        googleSignInAvailableProvider.overrideWithValue(googleAvailable),
      ],
    );

    testWidgets('Android con Google configurato e Apple no: un solo bottone, quello Google', (tester) async {
      await pumpSheet(
        tester,
        host: KiteHostPlatform.android,
        appleAvailable: false,
        googleAvailable: true,
      );
      await tester.pumpAndSettle();

      final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.byType(SignInWithAppleButton), findsNothing);
      expect(find.text(KiteText.uppercase(l10n.loginGoogleButton)), findsOneWidget);
      expect(find.text(l10n.loginNoProviderAvailable), findsNothing);
    });

    testWidgets('nessun provider disponibile: nessun bottone, una riga che lo dice', (tester) async {
      await pumpSheet(
        tester,
        host: KiteHostPlatform.android,
        appleAvailable: false,
        googleAvailable: false,
      );
      await tester.pumpAndSettle();

      final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.byType(SignInWithAppleButton), findsNothing);
      expect(find.byType(KiteOutlineButton), findsNothing);
      expect(find.text(l10n.loginNoProviderAvailable), findsOneWidget);
    });

    // Fix round 1: un Google che non può funzionare su questo dispositivo non
    // deve mai finire nel RIPROVA generico (stessa classe di difetto di A92).
    Future<void> pumpAndTapGoogle(
      WidgetTester tester,
      Object error,
    ) async {
      final AuthRepository repo = AuthRepository.withAuthClient(
        _FakeAuthClient(),
        getGoogleCredential: ({required String hashedNonce}) async =>
            throw error,
      );
      await pumpLocalized(
        tester,
        home: const Scaffold(body: SingleChildScrollView(child: LoginSheet())),
        overrides: [
          preferencesProvider.overrideWithValue(returning),
          authRepositoryProvider.overrideWithValue(repo),
          hostPlatformProvider.overrideWithValue(KiteHostPlatform.android),
          appleSignInAvailableProvider.overrideWithValue(false),
          googleSignInAvailableProvider.overrideWithValue(true),
        ],
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(KiteOutlineButton));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'GoogleSignInUnavailableException → copy dedicata, mai RIPROVA',
      (tester) async {
        await pumpAndTapGoogle(
          tester,
          const GoogleSignInUnavailableException('client id mancanti'),
        );

        final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
        expect(find.text(l10n.loginGoogleUnavailable), findsOneWidget);
        expect(find.text(l10n.loginRetryMessage), findsNothing);
        expect(find.byType(SnackBarAction), findsNothing);
      },
    );

    testWidgets(
      'Android senza Google Play Services (providerConfigurationError) → copy '
      'dedicata, mai RIPROVA',
      (tester) async {
        await pumpAndTapGoogle(
          tester,
          const GoogleSignInException(
            code: GoogleSignInExceptionCode.providerConfigurationError,
            description: 'no GMS on this device',
          ),
        );

        final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
        expect(find.text(l10n.loginGoogleUnavailable), findsOneWidget);
        expect(find.text(l10n.loginRetryMessage), findsNothing);
      },
    );

    testWidgets(
      'errore transitorio (interrupted) → RIPROVA, che qui può riuscire',
      (tester) async {
        await pumpAndTapGoogle(
          tester,
          const GoogleSignInException(
            code: GoogleSignInExceptionCode.interrupted,
          ),
        );

        final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
        expect(find.text(l10n.loginRetryMessage), findsOneWidget);
        expect(find.text(l10n.loginGoogleUnavailable), findsNothing);
      },
    );

    testWidgets('annullato dall utente → nessuna SnackBar', (tester) async {
      await pumpAndTapGoogle(
        tester,
        const GoogleSignInException(code: GoogleSignInExceptionCode.canceled),
      );

      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('iOS con entrambi: Apple sopra, Google sotto', (tester) async {
      await pumpSheet(
        tester,
        host: KiteHostPlatform.ios,
        appleAvailable: true,
        googleAvailable: true,
      );
      await tester.pumpAndSettle();

      final Offset apple = tester.getTopLeft(find.byType(SignInWithAppleButton));
      final Offset google = tester.getTopLeft(find.byType(KiteOutlineButton));
      expect(apple.dy, lessThan(google.dy));
    });
  });
}
