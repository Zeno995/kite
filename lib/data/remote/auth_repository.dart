/// Sign in with Apple, wired to Supabase auth (T8 — ui-spec community auth).
///
/// **Due seam di testabilità**, una per lato del flusso:
///
/// - Supabase: `GoTrueClient`/`SupabaseClient` are concrete classes with
///   constructors that stand up real HTTP/storage machinery — there's no
///   clean way to hand a test a fake one. Instead [AuthRepository] depends
///   on [AuthClient], an interface covering only the four members it
///   actually calls (`signInWithIdToken`, `signOut`, `onAuthStateChange`,
///   `currentUser`). The public constructor takes a `SupabaseClient` and
///   wraps it in the real [_GoTrueAuthClient] adapter;
///   [AuthRepository.withAuthClient] is the `@visibleForTesting` seam unit
///   tests use to inject a fake, hitting no network at all.
/// - Apple: `SignInWithApple.getAppleIDCredential` is a static over a
///   platform channel, so `signInWithApple()` itself was untestable (N10) —
///   [AppleCredentialGetter] makes it an injectable parameter. In produzione
///   lo costruisce [appleCredentialGetterFor], che sceglie flusso nativo o
///   web in base alla piattaforma (A92); il default dei costruttori è il
///   solo flusso nativo, per i test che non iniettano nulla.
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';
import '../../platform/host_platform.dart';
import '../providers.dart';
import 'apple_auth_config.dart';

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

/// Why the Apple flow couldn't produce a Supabase session — the UI maps it
/// to copy via `AppLocalizations.authError` (E7.3); `data/` never carries
/// prose.
enum AuthErrorCode { noIdentityToken }

/// Thrown when Apple's own flow succeeds but doesn't hand back what Supabase
/// needs (missing identity token) — distinct from
/// [SignInWithAppleAuthorizationException] (Apple-side cancel/failure) and
/// [AuthException] (Supabase-side rejection), but caught the same way by
/// callers that just want "did it work".
class AuthRepositoryException implements Exception {
  const AuthRepositoryException(this.code);

  final AuthErrorCode code;

  @override
  String toString() => 'AuthRepositoryException(${code.name})';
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

/// Seam sul plugin nativo (N10): `SignInWithApple.getAppleIDCredential` è
/// uno static che parla via platform channel, quindi qualunque test che
/// arrivasse al login moriva lì. Iniettando la funzione, un test può
/// verificare che ad Apple vada il nonce **hashato** e a Supabase quello
/// **raw** senza toccare il canale nativo; in produzione il default resta
/// [_nativeAppleCredential].
typedef AppleCredentialGetter =
    Future<AuthorizationCredentialAppleID> Function({required String nonce});

/// Scope richiesti ad Apple: l'email per l'account Supabase, il nome per
/// riempire il profilo alla primissima autorizzazione (A91).
const List<AppleIDAuthorizationScopes> _kAppleScopes = [
  AppleIDAuthorizationScopes.email,
  AppleIDAuthorizationScopes.fullName,
];

/// Flusso nativo iOS. Resta il default dei costruttori per i test che non
/// iniettano nulla; in produzione passa sempre da
/// [appleCredentialGetterFor], che sceglie il flusso in base alla
/// piattaforma.
Future<AuthorizationCredentialAppleID> _nativeAppleCredential({
  required String nonce,
}) => SignInWithApple.getAppleIDCredential(
  scopes: _kAppleScopes,
  nonce: nonce,
);

/// Sign in with Apple non è utilizzabile su questa piattaforma con questa
/// configurazione (A92). Tipo dedicato — e non la `Exception` generica del
/// plugin — così il login sheet può decidere di non mostrare affatto il
/// bottone e il log dice *perché*, invece di far girare un RIPROVA che non
/// riuscirà mai.
class AppleSignInUnavailableException implements Exception {
  const AppleSignInUnavailableException(this.reason);

  final String reason;

  @override
  String toString() => 'AppleSignInUnavailableException: $reason';
}

/// Getter di credenziali Apple adatto alla piattaforma ospite.
///
/// - iOS: flusso nativo, nessuna opzione web (passarle sarebbe innocuo ma
///   inutile).
/// - Android: flusso web, che **richiede** `webAuthenticationOptions`; se il
///   Services ID non è configurato si fallisce subito con un tipo
///   riconoscibile invece di lasciar lanciare al plugin una `Exception` nuda.
/// - Tutto il resto: non offerto.
AppleCredentialGetter appleCredentialGetterFor({
  required KiteHostPlatform host,
  required AppleAuthConfig config,
}) {
  return ({required String nonce}) async {
    switch (host) {
      case KiteHostPlatform.ios:
        return _nativeAppleCredential(nonce: nonce);
      case KiteHostPlatform.android:
        final WebAuthenticationOptions? options = config.webOptions;
        if (options == null) {
          throw const AppleSignInUnavailableException(
            'APPLE_SERVICE_ID non configurato: su Android il flusso web è '
            'obbligatorio.',
          );
        }
        return SignInWithApple.getAppleIDCredential(
          scopes: _kAppleScopes,
          nonce: nonce,
          webAuthenticationOptions: options,
        );
      case KiteHostPlatform.other:
        throw const AppleSignInUnavailableException(
          'Piattaforma senza Sign in with Apple.',
        );
    }
  };
}

/// Nome completo così come Apple lo restituisce, normalizzato, o `null` se
/// Apple non l'ha dato (A91).
///
/// Apple consegna `givenName`/`familyName` **solo alla primissima
/// autorizzazione** di questa app per quell'Apple ID: se lo buttiamo via
/// non torna più, nemmeno con logout/login, e all'utente sembra di averlo
/// già fornito. Vale la pena leggerlo anche quando è parziale (solo nome,
/// solo cognome).
@visibleForTesting
String? appleDisplayName(AuthorizationCredentialAppleID credential) {
  final String joined = <String?>[credential.givenName, credential.familyName]
      .whereType<String>()
      .map((String part) => part.trim())
      .where((String part) => part.isNotEmpty)
      .join(' ');
  final String collapsed = joined.replaceAll(RegExp(r'\s+'), ' ').trim();
  return collapsed.isEmpty ? null : collapsed;
}

/// Dove finisce il nome che un provider d'identità restituisce al primo
/// login (Apple una volta sola, Google a ogni accesso — E12.4 riusa questo
/// stesso sink). Iniettato invece che letto qui dentro perché
/// `AuthRepository` vive in `data/remote` e non deve conoscere
/// `SharedPreferences`; il cablaggio reale è in `authRepositoryProvider`.
typedef ProviderNameSink = Future<void> Function(String fullName);

/// Regola "il provider riempie il vuoto, non sovrascrive una scelta": se
/// l'utente ha già digitato un nome (onboarding step 4 o Profilo → identità)
/// quello vince. Funzione a sé, non un `if` dentro una closure, così ha un
/// test suo.
Future<void> storeProviderDisplayName(
  KitePreferences prefs,
  String fullName,
) async {
  final String current = prefs.displayName?.trim() ?? '';
  if (current.isNotEmpty) return;
  await prefs.setDisplayName(fullName);
}

class AuthRepository {
  AuthRepository(
    SupabaseClient client, {
    AppleCredentialGetter? getAppleCredential,
    ProviderNameSink? onProviderFullName,
  }) : _auth = _GoTrueAuthClient(client.auth),
       _getAppleCredential = getAppleCredential ?? _nativeAppleCredential,
       _onProviderFullName = onProviderFullName;

  @visibleForTesting
  AuthRepository.withAuthClient(
    this._auth, {
    AppleCredentialGetter? getAppleCredential,
    ProviderNameSink? onProviderFullName,
  }) : _getAppleCredential = getAppleCredential ?? _nativeAppleCredential,
       _onProviderFullName = onProviderFullName;

  final AuthClient _auth;
  final AppleCredentialGetter _getAppleCredential;
  final ProviderNameSink? _onProviderFullName;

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
        await _getAppleCredential(nonce: hashedNonce);

    final String? idToken = credential.identityToken;
    if (idToken == null) {
      throw const AuthRepositoryException(AuthErrorCode.noIdentityToken);
    }

    // PRIMA di signInWithIdToken: è quella chiamata a far emettere
    // authUserProvider, e profileBootstrapProvider legge prefs.displayName
    // in quell'istante (profile_repository.dart, pushOnboardingProfileIfNeeded).
    // Scrivere dopo l'await significherebbe scrivere troppo tardi.
    final String? fullName = appleDisplayName(credential);
    final ProviderNameSink? sink = _onProviderFullName;
    if (fullName != null && sink != null) {
      try {
        await sink(fullName);
      } catch (e, st) {
        // Un nome non salvato è un fastidio; un login fallito è un muro.
        KiteLog.w(
          'auth',
          'Nome Apple non salvato nelle preferenze',
          error: e,
          stackTrace: st,
        );
      }
    }

    await _auth.signInWithIdToken(
      provider: OAuthProvider.apple,
      idToken: idToken,
      nonce: rawNonce,
    );
  }

  /// Authorization code Apple **fresco**, usato solo dalla cancellazione
  /// account: `POST /auth/revoke` di Apple lo esige, e quello ottenuto al
  /// login è già stato consumato da Supabase. Passa dallo stesso seam
  /// [AppleCredentialGetter] di [signInWithApple], quindi i test lo
  /// iniettano senza toccare il plugin nativo. Lancia
  /// [SignInWithAppleAuthorizationException] se l'utente annulla: il
  /// chiamante lo tratta come "revoca non possibile", mai come "non
  /// cancellare".
  Future<String> requestAppleAuthorizationCode() async {
    final AuthorizationCredentialAppleID credential =
        await _getAppleCredential(nonce: hashNonce(generateRawNonce()));
    return credential.authorizationCode;
  }

  Future<void> signOut() => _auth.signOut();
}
