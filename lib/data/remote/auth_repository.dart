/// Sign in with Apple, wired to Supabase auth (T8 — ui-spec community auth).
///
/// **Testability seam**: `GoTrueClient`/`SupabaseClient` are concrete classes
/// with constructors that stand up real HTTP/storage machinery — there's no
/// clean way to hand a test a fake one. Instead [AuthRepository] depends on
/// [AuthClient], an interface covering only the four members it actually
/// calls (`signInWithIdToken`, `signOut`, `onAuthStateChange`, `currentUser`).
/// The public constructor still matches the task contract exactly
/// (`AuthRepository(SupabaseClient client)`) and wraps it in the real
/// [_GoTrueAuthClient] adapter; [AuthRepository.withAuthClient] is the
/// `@visibleForTesting` seam unit tests use to inject a fake, hitting no
/// network at all.
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Minimal auth surface [AuthRepository] needs — see the library doc comment
/// for why this exists instead of depending on `GoTrueClient` directly.
abstract interface class AuthClient {
  User? get currentUser;

  Stream<AuthState> get onAuthStateChange;

  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? nonce,
  });

  Future<void> signOut();
}

/// The one real implementation — forwards every call to a live
/// `SupabaseClient.auth` (`GoTrueClient`).
class _GoTrueAuthClient implements AuthClient {
  _GoTrueAuthClient(this._auth);

  final GoTrueClient _auth;

  @override
  User? get currentUser => _auth.currentUser;

  @override
  Stream<AuthState> get onAuthStateChange => _auth.onAuthStateChange;

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? nonce,
  }) => _auth.signInWithIdToken(
    provider: provider,
    idToken: idToken,
    nonce: nonce,
  );

  @override
  Future<void> signOut() => _auth.signOut();
}

/// Thrown when Apple's own flow succeeds but doesn't hand back what Supabase
/// needs (missing identity token) — distinct from
/// [SignInWithAppleAuthorizationException] (Apple-side cancel/failure) and
/// [AuthException] (Supabase-side rejection), but caught the same way by
/// callers that just want "did it work".
class AuthRepositoryException implements Exception {
  const AuthRepositoryException(this.message);

  final String message;

  @override
  String toString() => 'AuthRepositoryException: $message';
}

/// Charset lifted from Supabase's own Sign in with Apple + Flutter guide —
/// alphanumeric plus `-._`, all URL-safe, no padding concerns.
const String _nonceCharset =
    '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._';

/// Cryptographically random raw nonce (`dart:math`'s `Random.secure`).
/// Exposed (not private) so a unit test can assert `generateRawNonce() !=`
/// `generateRawNonce()` and length/charset without going through the full
/// Apple + Supabase round trip.
@visibleForTesting
String generateRawNonce({int length = 32}) {
  final Random random = Random.secure();
  return List<String>.generate(
    length,
    (_) => _nonceCharset[random.nextInt(_nonceCharset.length)],
  ).join();
}

/// SHA-256 hex digest of [raw] — this is what gets sent to Apple as the
/// authorization request's `nonce`; the *raw* value goes to Supabase's
/// `signInWithIdToken` so it can verify the identity token's `nonce` claim
/// hashes back to the same value (replay-attack mitigation).
@visibleForTesting
String hashNonce(String raw) => sha256.convert(utf8.encode(raw)).toString();

class AuthRepository {
  AuthRepository(SupabaseClient client)
    : _auth = _GoTrueAuthClient(client.auth);

  @visibleForTesting
  AuthRepository.withAuthClient(this._auth);

  final AuthClient _auth;

  /// Signed-in user, `null` when signed out — re-derived from
  /// [AuthClient.onAuthStateChange] (a `BehaviorSubject` on the real
  /// `GoTrueClient`, so new listeners immediately get the current state, not
  /// just future changes) and de-duplicated by user id so an unrelated
  /// `AuthChangeEvent` (e.g. a token refresh) doesn't re-emit the same user.
  Stream<User?> get userChanges => _auth.onAuthStateChange
      .map((AuthState state) => state.session?.user)
      .distinct((User? previous, User? next) => previous?.id == next?.id);

  /// Eventi auth grezzi, senza de-duplica per user id: `syncResumeProvider`
  /// ha bisogno anche di `tokenRefreshed` (stesso utente, token nuovo) per
  /// riattivare un worker in pausa (A12) — `userChanges`, `.distinct` per
  /// id, lo filtrerebbe.
  Stream<AuthState> get authEvents => _auth.onAuthStateChange;

  User? get currentUser => _auth.currentUser;

  /// Native Sign in with Apple → Supabase session. Flow: generate a raw
  /// nonce, hash it for Apple (Apple never sees the raw value), request the
  /// native credential, then trade its identity token (+ the *raw* nonce) for
  /// a Supabase session via `signInWithIdToken`.
  ///
  /// Throws [SignInWithAppleAuthorizationException] (code
  /// [AuthorizationErrorCode.canceled] on user cancel), [AuthException]
  /// (Supabase-side rejection), or [AuthRepositoryException] (Apple returned
  /// no identity token) — callers distinguish "user cancelled" from "real
  /// failure" by checking for that specific exception/code, per the login
  /// sheet's cancel-is-silent / failure-shows-retry contract.
  Future<void> signInWithApple() async {
    final String rawNonce = generateRawNonce();
    final String hashedNonce = hashNonce(rawNonce);

    final AuthorizationCredentialAppleID credential =
        await SignInWithApple.getAppleIDCredential(
          scopes: const [
            AppleIDAuthorizationScopes.email,
            AppleIDAuthorizationScopes.fullName,
          ],
          nonce: hashedNonce,
        );

    final String? idToken = credential.identityToken;
    if (idToken == null) {
      throw const AuthRepositoryException(
        'Apple non ha restituito un identity token.',
      );
    }

    await _auth.signInWithIdToken(
      provider: OAuthProvider.apple,
      idToken: idToken,
      nonce: rawNonce,
    );
  }

  Future<void> signOut() => _auth.signOut();
}
