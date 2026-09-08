import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/ui/foundation/widgets/login_sheet.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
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
    overrides: overrides,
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

void main() {
  group('ensureSignedIn / LoginSheet', () {
    testWidgets(
      'already signed in: resolves true immediately, no sheet shown',
      (tester) async {
        bool? result;
        await tester.pumpWidget(
          _harness(
            overrides: [isSignedInProvider.overrideWithValue(true)],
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
          _harness(overrides: [], onResult: (bool r) => result = r),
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
            overrides: [authRepositoryProvider.overrideWithValue(repo)],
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
          overrides: [authRepositoryProvider.overrideWithValue(repo)],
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
          overrides: [authRepositoryProvider.overrideWithValue(repo)],
          onResult: (_) {},
        ),
      );

      await tester.tap(find.text('trigger'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SignInWithAppleButton));
      await tester.pumpAndSettle();

      final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
      expect(
        find.text('${l10n.loginRetryMessage} ${l10n.commonRetry}.'),
        findsOneWidget,
      );
      // A95/A96: nessuna SnackBarAction — la SnackBar vive nello Scaffold
      // sottostante e sopravvivrebbe alla chiusura del foglio; si riprova con
      // un secondo tap sul bottone Apple, che resta nel foglio.
      expect(find.byType(SnackBarAction), findsNothing);
    });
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
          find.text('${l10n.loginRetryMessage} ${l10n.commonRetry}.'),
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
}
