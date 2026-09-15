/// Sessione GoTrue (access + refresh token) nel Keychain invece che in
/// NSUserDefaults (N147): il default di supabase_flutter è
/// `SharedPreferencesLocalStorage`, cioè un plist in chiaro incluso nei
/// backup del device. Al primo avvio dopo l'update questa implementazione
/// migra il valore già scritto lì e lo rimuove, così una sessione valida
/// non si perde e la copia insicura non resta indietro.
///
/// Ogni metodo è a prova di eccezione. `supabase_flutter` awaita
/// `initialize()`, `hasAccessToken()` e `accessToken()` dentro il proprio
/// `SupabaseAuth.initialize()` **senza** try/catch: una `PlatformException`
/// del Keychain (su iOS `errSecInteractionNotAllowed` prima del primo
/// sblocco del device — possibile proprio perché qui si usa
/// `first_unlock_this_device` — oppure `errSecMissingEntitlement` con un
/// provisioning sbagliato) risalirebbe fuori da `Supabase.initialize`,
/// quindi fuori da `CrashReporting.run`, e `runApp` non verrebbe mai
/// chiamata: app morta al lancio. Il vecchio
/// `SharedPreferencesLocalStorage` non poteva lanciare, quindi senza questi
/// catch il passaggio al Keychain sarebbe una regressione. Degradare a
/// "nessuna sessione" costa al massimo un nuovo login; nulla viene
/// inghiottito in silenzio (sempre `catch (e, st)` + [KiteLog.w]).
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';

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
    try {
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
    } catch (e, st) {
      // Migrazione fallita: il residuo legacy resta dov'è e verrà ritentato
      // al prossimo avvio. L'app parte comunque, al massimo sloggata.
      KiteLog.w('auth', 'migrazione sessione nel Keychain fallita', error: e, stackTrace: st);
    }
  }

  @override
  Future<bool> hasAccessToken() async => (await accessToken()) != null;

  @override
  Future<String?> accessToken() async {
    try {
      return await _store.read(persistSessionKey);
    } catch (e, st) {
      // Keychain illeggibile → nessuna sessione: l'utente vede la UI da
      // sloggato e può rifare login, invece di trovarsi l'app che non parte.
      KiteLog.w('auth', 'lettura sessione dal Keychain fallita', error: e, stackTrace: st);
      return null;
    }
  }

  @override
  Future<void> removePersistedSession() async {
    try {
      await _store.delete(persistSessionKey);
    } catch (e, st) {
      KiteLog.w('auth', 'rimozione sessione dal Keychain fallita', error: e, stackTrace: st);
    }
  }

  @override
  Future<void> persistSession(String persistSessionString) async {
    try {
      await _store.write(persistSessionKey, persistSessionString);
    } catch (e, st) {
      // Sessione viva in memoria ma non persistita: al prossimo avvio
      // l'utente rifà login. Meglio di un crash dentro il refresh token.
      KiteLog.w('auth', 'scrittura sessione nel Keychain fallita', error: e, stackTrace: st);
    }
  }
}
