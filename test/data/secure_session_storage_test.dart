/// N147: la sessione GoTrue (access + refresh token) viveva in
/// NSUserDefaults via `SharedPreferencesLocalStorage`, cioè in chiaro nel
/// backup del device. `SecureSessionStorage` la sposta nel Keychain e, al
/// primo avvio dopo l'update, migra il valore già scritto lì.
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/remote/secure_session_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sostituto in memoria del Keychain — [SecureKeyValueStore] esiste proprio
/// per non dover far girare `flutter_secure_storage` (platform channel) in
/// un unit test.
class _MemoryStore implements SecureKeyValueStore {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> delete(String key) async => data.remove(key);
}

/// Keychain che lancia su ogni chiamata — è ciò che fa `flutter_secure_storage`
/// quando iOS risponde `errSecInteractionNotAllowed` (device mai sbloccato dopo
/// il boot) o `errSecMissingEntitlement`.
class _ThrowingStore implements SecureKeyValueStore {
  int reads = 0;

  @override
  Future<String?> read(String key) async {
    reads++;
    throw PlatformException(code: '-25308', message: 'errSecInteractionNotAllowed');
  }

  @override
  Future<void> write(String key, String value) async =>
      throw PlatformException(code: '-25308', message: 'errSecInteractionNotAllowed');

  @override
  Future<void> delete(String key) async =>
      throw PlatformException(code: '-25308', message: 'errSecInteractionNotAllowed');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String key = 'sb-xwjmljzunlhhexthtsuf-auth-token';

  test('persist/read/remove passano dal Keychain store (N147)', () async {
    SharedPreferences.setMockInitialValues({});
    final _MemoryStore store = _MemoryStore();
    final SecureSessionStorage storage = SecureSessionStorage(persistSessionKey: key, store: store);

    await storage.initialize();
    expect(await storage.hasAccessToken(), isFalse);

    await storage.persistSession('{"access_token":"a"}');
    expect(store.data[key], '{"access_token":"a"}');
    expect(await storage.accessToken(), '{"access_token":"a"}');

    await storage.removePersistedSession();
    expect(await storage.hasAccessToken(), isFalse);
  });

  test('al primo avvio migra la sessione da SharedPreferences e la cancella da lì', () async {
    SharedPreferences.setMockInitialValues({key: '{"access_token":"legacy"}'});
    final _MemoryStore store = _MemoryStore();
    final SecureSessionStorage storage = SecureSessionStorage(persistSessionKey: key, store: store);

    await storage.initialize();

    expect(await storage.accessToken(), '{"access_token":"legacy"}');
    expect((await SharedPreferences.getInstance()).containsKey(key), isFalse);
  });

  test('Keychain che lancia: nessun metodo propaga, si degrada a "nessuna sessione"', () async {
    SharedPreferences.setMockInitialValues({key: '{"access_token":"legacy"}'});
    final _ThrowingStore store = _ThrowingStore();
    final SecureSessionStorage storage = SecureSessionStorage(persistSessionKey: key, store: store);

    // `supabase_flutter` awaita questi tre dentro `SupabaseAuth.initialize()`
    // senza try/catch: se propagassero, `Supabase.initialize` lancerebbe e
    // `runApp` non verrebbe mai chiamata (app morta al lancio).
    await storage.initialize();
    expect(await storage.hasAccessToken(), isFalse);
    expect(await storage.accessToken(), isNull);
    expect(store.reads, greaterThan(0), reason: 'il Keychain è stato davvero interrogato');

    await storage.persistSession('{"access_token":"a"}');
    await storage.removePersistedSession();

    // La migrazione non ha consumato il residuo legacy: al prossimo avvio
    // (Keychain di nuovo leggibile) riprova.
    expect((await SharedPreferences.getInstance()).containsKey(key), isTrue);
  });
}
