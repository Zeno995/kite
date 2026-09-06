import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/foundation/widgets/login_sheet.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: kiteDarkTheme,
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

        expect(find.text('Accedi'), findsOneWidget);
        expect(find.textContaining('compilata senza backend'), findsOneWidget);
        // A46: nessun check di rete esiste, quindi "serve una connessione"
        // sarebbe una bugia — la copy deve parlare della build.
        expect(find.textContaining('Serve una connessione'), findsNothing);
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

        expect(
          find.textContaining(
            'Serve un account per pubblicare e seguire altri rider',
          ),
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

    testWidgets('errore Apple non-cancel: SnackBar "Accesso non riuscito." con RIPROVA', (tester) async {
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

      expect(find.text('Accesso non riuscito.'), findsOneWidget);
      expect(find.text('RIPROVA'), findsOneWidget);
    });
  });
}
