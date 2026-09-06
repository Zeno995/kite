/// N147: la sessione GoTrue (access + refresh token) viveva in
/// NSUserDefaults via `SharedPreferencesLocalStorage`, cioè in chiaro nel
/// backup del device. `SecureSessionStorage` la sposta nel Keychain e, al
/// primo avvio dopo l'update, migra il valore già scritto lì.
library;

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
}
