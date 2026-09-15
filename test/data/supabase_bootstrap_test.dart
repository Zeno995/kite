/// N18: il bootstrap Supabase (`main()` + `supabaseClientProvider`) non era
/// mai stato eseguito da un test perché l'env era un `abstract final class`
/// di costanti `String.fromEnvironment`, non sovrascrivibile. Con
/// [supabaseEnvProvider] il grafo è pilotabile: qui si verifica sia il ramo
/// "configurato" (client reale, contro un `MockClient`) sia il ramo
/// offline-first (tutto `null`, zero crash).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/remote/supabase_env.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MemoryAsyncStorage extends GotrueAsyncStorage {
  final Map<String, String> _m = {};

  @override
  Future<String?> getItem({required String key}) async => _m[key];

  @override
  Future<void> setItem({required String key, required String value}) async => _m[key] = value;

  @override
  Future<void> removeItem({required String key}) async => _m.remove(key);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('env configurato + Supabase.initialize → supabaseClientProvider non null (N18)', () async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://localhost:54321',
      // `publishableKey` è il parametro non deprecato (accetta la anon key).
      publishableKey: 'test-anon',
      httpClient: MockClient((_) async => http.Response('[]', 200)),
      authOptions: FlutterAuthClientOptions(
        localStorage: const EmptyLocalStorage(),
        pkceAsyncStorage: _MemoryAsyncStorage(),
        detectSessionInUri: false,
      ),
    );
    addTearDown(() => Supabase.instance.dispose());

    final ProviderContainer container = ProviderContainer(
      overrides: [
        supabaseEnvProvider.overrideWithValue(
          const SupabaseEnv(url: 'http://localhost:54321', anonKey: 'test-anon'),
        ),
        // authRepositoryProvider ora cabla il sink del nome Apple (A91) e
        // per farlo legge preferencesProvider, che di default lancia
        // apposta se non sovrascritto (N18) — qui serve un'istanza vera.
        preferencesProvider.overrideWithValue(
          KitePreferences(await SharedPreferences.getInstance()),
        ),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(supabaseClientProvider), isNotNull);
    expect(container.read(authRepositoryProvider), isNotNull);
  });

  test('env vuoto → tutto null (offline-first)', () {
    final ProviderContainer container = ProviderContainer(
      overrides: [
        supabaseEnvProvider.overrideWithValue(const SupabaseEnv(url: '', anonKey: '')),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(supabaseClientProvider), isNull);
    expect(container.read(isSignedInProvider), isFalse);
  });
}
