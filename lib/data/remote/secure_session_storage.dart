/// Sessione GoTrue (access + refresh token) nel Keychain invece che in
/// NSUserDefaults (N147): il default di supabase_flutter è
/// `SharedPreferencesLocalStorage`, cioè un plist in chiaro incluso nei
/// backup del device. Al primo avvio dopo l'update questa implementazione
/// migra il valore già scritto lì e lo rimuove, così una sessione valida
/// non si perde e la copia insicura non resta indietro.
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Seam sul Keychain: `flutter_secure_storage` parla via platform channel,
/// che in un unit test non esiste. [SecureSessionStorage] dipende da questa
/// interfaccia minima, non dal plugin.
abstract interface class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// L'unica implementazione reale — Keychain su iOS, EncryptedSharedPreferences
/// su Android.
class KeychainStore implements SecureKeyValueStore {
  const KeychainStore();

  /// `first_unlock_this_device`: il refresh in background dopo un riavvio
  /// deve poter leggere il token senza che l'utente sblocchi (quindi non
  /// `unlocked`), ma la sessione non deve migrare su un altro device via
  /// backup iCloud (quindi `..._this_device`).
  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
    aOptions: AndroidOptions(),
  );

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class SecureSessionStorage extends LocalStorage {
  SecureSessionStorage({
    required this.persistSessionKey,
    SecureKeyValueStore store = const KeychainStore(),
  }) : _store = store;

  /// Stessa chiave che userebbe `SharedPreferencesLocalStorage`
  /// (`SupabaseEnv.persistSessionKey`), così la migrazione trova il valore
  /// legacy dov'era.
  final String persistSessionKey;
  final SecureKeyValueStore _store;

  @override
  Future<void> initialize() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? legacy = prefs.getString(persistSessionKey);
    if (legacy == null) return;
    // Il Keychain sopravvive alla disinstallazione su iOS: se contiene già
    // qualcosa è più fresco del residuo in SharedPreferences e non va
    // sovrascritto — ma il residuo si rimuove comunque.
    if (await _store.read(persistSessionKey) == null) {
      await _store.write(persistSessionKey, legacy);
    }
    await prefs.remove(persistSessionKey);
  }

  @override
  Future<bool> hasAccessToken() async => (await _store.read(persistSessionKey)) != null;

  @override
  Future<String?> accessToken() => _store.read(persistSessionKey);

  @override
  Future<void> removePersistedSession() => _store.delete(persistSessionKey);

  @override
  Future<void> persistSession(String persistSessionString) =>
      _store.write(persistSessionKey, persistSessionString);
}
