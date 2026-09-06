import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

User _user(String id, {String? email}) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  email: email,
  createdAt: '2026-08-04T00:00:00.000Z',
);

Session _session(User user) =>
    Session(accessToken: 'test-access-token', tokenType: 'bearer', user: user);

/// Fake implementing [AuthClient] — the minimal seam `auth_repository.dart`'s
/// library doc comment documents specifically so tests like this one can
/// exercise `AuthRepository`'s nonce/state-mapping logic without a real
/// `GoTrueClient` (no network, no platform channel, no async storage).
class _FakeAuthClient implements AuthClient {
  @override
  User? currentUser;

  int signOutCalls = 0;
  final StreamController<AuthState> _controller =
      StreamController<AuthState>.broadcast();

  void emit(AuthState state) => _controller.add(state);

  @override
  Stream<AuthState> get onAuthStateChange => _controller.stream;

  @override
  Future<void> signOut() async {
    signOutCalls++;
  }

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? nonce,
  }) => throw UnimplementedError('not exercised by these tests');

  Future<void> close() => _controller.close();
}

/// Registra ogni chiamata a `signInWithIdToken` — serve a verificare *cosa*
/// arriva a Supabase (identity token e nonce **raw**) mentre ad Apple va il
/// nonce **hashato** (N10): senza la seam [AppleCredentialGetter] questo
/// percorso era coperto solo dal field test.
class _RecordingAuthClient implements AuthClient {
  final List<String> idTokens = [];
  final List<String?> nonces = [];

  @override
  User? get currentUser => null;

  @override
  Stream<AuthState> get onAuthStateChange => const Stream.empty();

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? nonce,
  }) async {
    idTokens.add(idToken);
    nonces.add(nonce);
    return AuthResponse();
  }

  @override
  Future<void> signOut() async {}
}

void main() {
  group('generateRawNonce / hashNonce', () {
    test('two consecutive raw nonces differ (Random.secure, not fixed)', () {
      expect(generateRawNonce(), isNot(generateRawNonce()));
    });

    test('default length is 32, charset stays URL-safe', () {
      final String raw = generateRawNonce();
      expect(raw.length, 32);
      expect(RegExp(r'^[0-9A-Za-z\-._]+$').hasMatch(raw), isTrue);
    });

    test('respects a custom length', () {
      expect(generateRawNonce(length: 8).length, 8);
    });

    test(
      'hashNonce returns the sha256 hex digest, never the raw value itself',
      () {
        const String raw = 'fixed-raw-nonce-for-this-test';
        final String hashed = hashNonce(raw);

        // raw ≠ hash — Apple must only ever see the hashed value.
        expect(hashed, isNot(raw));
        // sha256 correctness — matches an independently computed digest.
        expect(hashed, sha256.convert(utf8.encode(raw)).toString());
        expect(hashed.length, 64); // sha256 hex digest length
        // Deterministic — same raw input always hashes to the same value
        // (Supabase re-derives this same hash server-side to verify Apple's
        // identity token `nonce` claim).
        expect(hashNonce(raw), hashed);
      },
    );
  });

  group('AuthRepository (built on a fake AuthClient — no network)', () {
    late _FakeAuthClient fake;
    late AuthRepository repo;

    setUp(() {
      fake = _FakeAuthClient();
      repo = AuthRepository.withAuthClient(fake);
    });

    tearDown(() => fake.close());

    test('currentUser forwards to the underlying client', () {
      expect(repo.currentUser, isNull);
      fake.currentUser = _user('u1');
      expect(repo.currentUser, fake.currentUser);
    });

    test('signOut forwards to the underlying client', () async {
      await repo.signOut();
      expect(fake.signOutCalls, 1);
    });

    test('userChanges maps a signedIn AuthState to its session user', () async {
      final User u1 = _user('u1', email: 'rider@example.com');
      final Future<User?> first = repo.userChanges.first;
      fake.emit(AuthState(AuthChangeEvent.signedIn, _session(u1)));
      expect(await first, u1);
    });

    test('userChanges emits null on signedOut (no session)', () async {
      final User u1 = _user('u1');
      final List<User?> events = <User?>[];
      final StreamSubscription<User?> sub = repo.userChanges.listen(events.add);

      fake.emit(AuthState(AuthChangeEvent.signedIn, _session(u1)));
      fake.emit(const AuthState(AuthChangeEvent.signedOut, null));
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(events, [u1, null]);
    });

    test('userChanges is distinct by user id — a same-user event (e.g. token '
        'refresh) does not re-emit', () async {
      final User u1 = _user('u1');
      final List<User?> events = <User?>[];
      final StreamSubscription<User?> sub = repo.userChanges.listen(events.add);

      fake.emit(AuthState(AuthChangeEvent.signedIn, _session(u1)));
      fake.emit(AuthState(AuthChangeEvent.tokenRefreshed, _session(u1)));
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(events, [u1]);
    });

    test(
      'userChanges re-emits when the signed-in user id actually changes',
      () async {
        final User u1 = _user('u1');
        final User u2 = _user('u2');
        final List<User?> events = <User?>[];
        final StreamSubscription<User?> sub = repo.userChanges.listen(
          events.add,
        );

        fake.emit(AuthState(AuthChangeEvent.signedIn, _session(u1)));
        fake.emit(AuthState(AuthChangeEvent.signedIn, _session(u2)));
        await Future<void>.delayed(Duration.zero);
        await sub.cancel();

        expect(events, [u1, u2]);
      },
    );
  });

  group('AuthRepository.signInWithApple (seam AppleCredentialGetter — N10)', () {
    test('nonce hash ad Apple, raw a Supabase, idToken passato (N10)', () async {
      final _RecordingAuthClient client = _RecordingAuthClient();
      String? nonceSeenByApple;
      final AuthRepository repo = AuthRepository.withAuthClient(
        client,
        getAppleCredential: ({required String nonce}) async {
          nonceSeenByApple = nonce;
          return const AuthorizationCredentialAppleID(
            userIdentifier: 'apple-uid',
            givenName: null,
            familyName: null,
            email: null,
            authorizationCode: 'code',
            identityToken: 'id-token',
            state: null,
          );
        },
      );

      await repo.signInWithApple();

      expect(client.idTokens, ['id-token']);
      expect(client.nonces.single, isNotNull);
      expect(hashNonce(client.nonces.single!), nonceSeenByApple);
    });

    test('identityToken assente → AuthRepositoryException, nessuna chiamata a Supabase', () async {
      final _RecordingAuthClient client = _RecordingAuthClient();
      final AuthRepository repo = AuthRepository.withAuthClient(
        client,
        getAppleCredential: ({required String nonce}) async =>
            const AuthorizationCredentialAppleID(
              userIdentifier: 'apple-uid',
              givenName: null,
              familyName: null,
              email: null,
              authorizationCode: 'code',
              identityToken: null,
              state: null,
            ),
      );

      await expectLater(repo.signInWithApple(), throwsA(isA<AuthRepositoryException>()));
      expect(client.idTokens, isEmpty);
    });
  });
}
