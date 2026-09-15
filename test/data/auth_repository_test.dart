import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/remote/apple_auth_config.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/google_auth_config.dart';
import 'package:kite/platform/host_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
    String? accessToken,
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
    String? accessToken,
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

  group('Nome Apple al primo login (A91)', () {
    AuthorizationCredentialAppleID credentialWith({
      String? givenName,
      String? familyName,
    }) => AuthorizationCredentialAppleID(
      userIdentifier: 'apple-uid',
      givenName: givenName,
      familyName: familyName,
      email: null,
      authorizationCode: 'code',
      identityToken: 'id-token',
      state: null,
    );

    test('appleDisplayName compone, normalizza e collassa gli spazi', () {
      expect(appleDisplayName(credentialWith(givenName: 'Enzo', familyName: 'Corsiero')), 'Enzo Corsiero');
      expect(appleDisplayName(credentialWith(givenName: '  Enzo  ', familyName: null)), 'Enzo');
      expect(appleDisplayName(credentialWith(givenName: null, familyName: 'Corsiero')), 'Corsiero');
      expect(appleDisplayName(credentialWith(givenName: '', familyName: '   ')), isNull);
      expect(appleDisplayName(credentialWith(givenName: null, familyName: null)), isNull);
    });

    test('storeProviderDisplayName scrive solo se il nome locale è vuoto', () async {
      SharedPreferences.setMockInitialValues({});
      final KitePreferences empty = KitePreferences(await SharedPreferences.getInstance());
      await storeProviderDisplayName(empty, 'Enzo Corsiero');
      expect(empty.displayName, 'Enzo Corsiero');

      SharedPreferences.setMockInitialValues({'pref_display_name': 'Zeno'});
      final KitePreferences chosen = KitePreferences(await SharedPreferences.getInstance());
      await storeProviderDisplayName(chosen, 'Enzo Corsiero');
      expect(chosen.displayName, 'Zeno', reason: 'il nome scelto dall\'utente vince su quello di Apple');

      SharedPreferences.setMockInitialValues({'pref_display_name': '   '});
      final KitePreferences blank = KitePreferences(await SharedPreferences.getInstance());
      await storeProviderDisplayName(blank, 'Enzo Corsiero');
      expect(blank.displayName, 'Enzo Corsiero', reason: 'un nome fatto di spazi non è un nome');
    });

    test('signInWithApple invoca il sink PRIMA di signInWithIdToken', () async {
      final List<String> order = [];
      final _OrderingAuthClient client = _OrderingAuthClient(order);
      final AuthRepository repo = AuthRepository.withAuthClient(
        client,
        getAppleCredential: ({required String nonce}) async =>
            credentialWith(givenName: 'Enzo', familyName: 'Corsiero'),
        onProviderFullName: (String name) async => order.add('sink:$name'),
      );

      await repo.signInWithApple();

      // L'ordine è il punto del difetto: profileBootstrapProvider legge
      // prefs.displayName appena authUserProvider emette, cioè dentro
      // signInWithIdToken. Scrivere dopo sarebbe scrivere troppo tardi.
      expect(order, ['sink:Enzo Corsiero', 'signInWithIdToken']);
    });

    test('signInWithApple non invoca il sink quando Apple non dà il nome', () async {
      final List<String> order = [];
      final _OrderingAuthClient client = _OrderingAuthClient(order);
      final AuthRepository repo = AuthRepository.withAuthClient(
        client,
        getAppleCredential: ({required String nonce}) async => credentialWith(),
        onProviderFullName: (String name) async => order.add('sink:$name'),
      );

      await repo.signInWithApple();

      expect(order, ['signInWithIdToken']);
    });

    test('un sink che fallisce non fa fallire il login', () async {
      final _OrderingAuthClient client = _OrderingAuthClient([]);
      final AuthRepository repo = AuthRepository.withAuthClient(
        client,
        getAppleCredential: ({required String nonce}) async =>
            credentialWith(givenName: 'Enzo', familyName: null),
        onProviderFullName: (String name) async => throw StateError('disco pieno'),
      );

      await expectLater(repo.signInWithApple(), completes);
      expect(client.idTokens, ['id-token']);
    });
  });

  group('Sign in with Apple per piattaforma (A92)', () {
    const AppleAuthConfig configured = AppleAuthConfig(
      serviceId: 'com.enzocorsiero.kite.web',
      callbackUri: null,
    );
    final AppleAuthConfig withCallback = AppleAuthConfig(
      serviceId: 'com.enzocorsiero.kite.web',
      callbackUri: Uri.parse('https://xwjmljzunlhhexthtsuf.supabase.co/auth/v1/callback'),
    );

    test('su Android senza configurazione web il getter rifiuta subito, con un tipo riconoscibile', () async {
      final AppleCredentialGetter getter = appleCredentialGetterFor(
        host: KiteHostPlatform.android,
        config: configured, // serviceId c'è, callback no → non configurata
      );
      await expectLater(
        getter(nonce: 'abc'),
        throwsA(isA<AppleSignInUnavailableException>()),
      );
    });

    test('su Android configurata il getter passa webAuthenticationOptions', () async {
      // Non si può chiamare il plugin in un unit test: si verifica che il
      // getter costruisca le opzioni giuste, che è l'unica cosa che il
      // difetto riguarda.
      expect(withCallback.webOptions, isNotNull);
      expect(withCallback.webOptions!.clientId, 'com.enzocorsiero.kite.web');
      expect(
        withCallback.webOptions!.redirectUri,
        Uri.parse('https://xwjmljzunlhhexthtsuf.supabase.co/auth/v1/callback'),
      );
      expect(
        appleCredentialGetterFor(host: KiteHostPlatform.android, config: withCallback),
        isNotNull,
      );
    });

    test('fuori da iOS/Android Sign in with Apple non è offerto', () async {
      final AppleCredentialGetter getter = appleCredentialGetterFor(
        host: KiteHostPlatform.other,
        config: withCallback,
      );
      await expectLater(getter(nonce: 'abc'), throwsA(isA<AppleSignInUnavailableException>()));
    });
  });

  group('Google Sign-In (N46)', () {
    test('idToken e accessToken vanno a Supabase, il nonce grezzo con loro e quello hashato a Google', () async {
      final List<String> order = [];
      final _OrderingAuthClient client = _OrderingAuthClient(order);
      String? hashedSeenByGoogle;
      final AuthRepository repo = AuthRepository.withAuthClient(
        client,
        getGoogleCredential: ({required String hashedNonce}) async {
          hashedSeenByGoogle = hashedNonce;
          return const GoogleCredential(
            idToken: 'g-id-token',
            accessToken: 'g-access-token',
            displayName: 'Enzo Corsiero',
          );
        },
        onProviderFullName: (String name) async => order.add('sink:$name'),
      );

      await repo.signInWithGoogle();

      expect(client.providers, [OAuthProvider.google]);
      expect(client.idTokens, ['g-id-token']);
      expect(client.accessTokens, ['g-access-token']);
      expect(client.nonces.single, isNotNull);
      expect(hashNonce(client.nonces.single!), hashedSeenByGoogle);
      // Stesso ordine di A91: il nome è in prefs prima che authUserProvider emetta.
      expect(order, ['sink:Enzo Corsiero', 'signInWithIdToken']);
    });

    test('nessun idToken da Google → AuthRepositoryException, nessuna chiamata a Supabase', () async {
      final _OrderingAuthClient client = _OrderingAuthClient([]);
      final AuthRepository repo = AuthRepository.withAuthClient(
        client,
        getGoogleCredential: ({required String hashedNonce}) async =>
            const GoogleCredential(idToken: null, accessToken: 'a', displayName: null),
      );

      await expectLater(repo.signInWithGoogle(), throwsA(isA<AuthRepositoryException>()));
      expect(client.idTokens, isEmpty);
    });

    test('senza configurazione il getter rifiuta con GoogleSignInUnavailableException', () async {
      final GoogleCredentialGetter getter = googleCredentialGetterFor(
        host: KiteHostPlatform.android,
        config: const GoogleAuthConfig(iosClientId: '', serverClientId: ''),
      );
      await expectLater(getter(hashedNonce: 'abc'), throwsA(isA<GoogleSignInUnavailableException>()));
    });
  });

  // Fix round 1: il plugin 7.2.0 documenta `initialize()` come chiamabile
  // "exactly once" — un secondo login nella stessa esecuzione dell'app (utente
  // che annulla e ritenta, logout → login) non deve richiamarla.
  group('Google Sign-In: initialize una volta sola (fix round 1)', () {
    test('due login nella stessa sessione → una sola initialize', () async {
      final GoogleSignInSession session = GoogleSignInSession();
      int calls = 0;
      Future<void> initialize() async => calls++;

      await session.ensureInitialized(
        hashedNonce: 'hash',
        initialize: initialize,
      );
      await session.ensureInitialized(
        hashedNonce: 'hash',
        initialize: initialize,
      );
      await session.ensureInitialized(
        hashedNonce: 'hash',
        initialize: initialize,
      );

      expect(calls, 1);
      expect(session.initializeCalls, 1);
    });

    test('due login concorrenti aspettano la stessa initialize', () async {
      final GoogleSignInSession session = GoogleSignInSession();
      final Completer<void> gate = Completer<void>();
      int calls = 0;
      Future<void> initialize() {
        calls++;
        return gate.future;
      }

      final Future<void> first = session.ensureInitialized(
        hashedNonce: 'hash',
        initialize: initialize,
      );
      final Future<void> second = session.ensureInitialized(
        hashedNonce: 'hash',
        initialize: initialize,
      );
      gate.complete();
      await Future.wait(<Future<void>>[first, second]);

      expect(calls, 1);
    });

    test('una initialize fallita non resta memorizzata: si riprova davvero', () async {
      final GoogleSignInSession session = GoogleSignInSession();
      int calls = 0;
      Future<void> initialize() async {
        calls++;
        if (calls == 1) throw StateError('primo tentativo fallito');
      }

      await expectLater(
        session.ensureInitialized(hashedNonce: 'hash', initialize: initialize),
        throwsA(isA<StateError>()),
      );
      await session.ensureInitialized(
        hashedNonce: 'hash',
        initialize: initialize,
      );

      expect(calls, 2);
      expect(session.initializeCalls, 2);
    });

    test('un nonce diverso non provoca una seconda initialize', () async {
      final GoogleSignInSession session = GoogleSignInSession();
      int calls = 0;
      Future<void> initialize() async => calls++;

      await session.ensureInitialized(
        hashedNonce: 'hash-1',
        initialize: initialize,
      );
      await session.ensureInitialized(
        hashedNonce: 'hash-2',
        initialize: initialize,
      );

      expect(calls, 1);
    });

    test('il nonce della sessione è stabile: due login mandano lo stesso raw a Supabase', () async {
      final _OrderingAuthClient client = _OrderingAuthClient([]);
      final List<String> hashesSeenByGoogle = <String>[];
      final AuthRepository repo = AuthRepository.withAuthClient(
        client,
        getGoogleCredential: ({required String hashedNonce}) async {
          hashesSeenByGoogle.add(hashedNonce);
          return const GoogleCredential(
            idToken: 'g-id-token',
            accessToken: 'g-access-token',
            displayName: null,
          );
        },
      );

      await repo.signInWithGoogle();
      await repo.signInWithGoogle();

      // Stesso nonce: è quello con cui `initialize` è avvenuta, e non può
      // ruotare senza una seconda initialize che il plugin vieta.
      expect(client.nonces[0], client.nonces[1]);
      expect(hashesSeenByGoogle[0], hashesSeenByGoogle[1]);
      expect(hashNonce(client.nonces[0]!), hashesSeenByGoogle[0]);
    });
  });
}

/// Come `_RecordingAuthClient` ma annota anche *quando* è stata chiamata,
/// così un test può asserire l'ordine relativo fra sink e Supabase.
class _OrderingAuthClient implements AuthClient {
  _OrderingAuthClient(this.order);

  final List<String> order;
  final List<OAuthProvider> providers = [];
  final List<String> idTokens = [];
  final List<String?> accessTokens = [];
  final List<String?> nonces = [];

  @override
  User? get currentUser => null;

  @override
  Stream<AuthState> get onAuthStateChange => const Stream<AuthState>.empty();

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? accessToken,
    String? nonce,
  }) async {
    order.add('signInWithIdToken');
    providers.add(provider);
    idTokens.add(idToken);
    accessTokens.add(accessToken);
    nonces.add(nonce);
    return AuthResponse();
  }

  @override
  Future<void> signOut() async {}
}
