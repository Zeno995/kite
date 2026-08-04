import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_repository.dart';
import 'supabase_env.dart';

/// Unico punto d'accesso al client Supabase per tutto il codice remoto.
/// `null` quando [SupabaseEnv.configured] è `false` (nessun define, o
/// `Supabase.initialize` non ancora avvenuto in `main()`) — in quel caso
/// ogni feature remota deve trattarlo come modalità offline-only, mai
/// chiamare `Supabase.instance` direttamente.
final supabaseClientProvider = Provider<SupabaseClient?>(
  (ref) => SupabaseEnv.configured ? Supabase.instance.client : null,
);

/// `null` quando [supabaseClientProvider] è `null` — stesso contratto
/// offline-first: nessuna feature auth deve costruire un [AuthRepository] a
/// mano, sempre attraverso questo provider.
final authRepositoryProvider = Provider<AuthRepository?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : AuthRepository(client);
});

/// Utente autenticato corrente, `null` se sloggato **o** se il backend non è
/// configurato (spec §8 — tracking senza login, mai un errore qui). Un
/// singolo `Stream<User?>.value(null)` costante quando
/// [authRepositoryProvider] è `null` così ogni screen può fare
/// `ref.watch(authUserProvider).valueOrNull` senza controllare prima se il
/// backend esiste.
final authUserProvider = StreamProvider<User?>((ref) {
  final AuthRepository? repo = ref.watch(authRepositoryProvider);
  return repo?.userChanges ?? Stream<User?>.value(null);
});

/// Derivato da [authUserProvider] — `false` mentre lo stream non ha ancora
/// emesso (stato iniziale `AsyncLoading`) o quando l'utente è `null`.
final isSignedInProvider = Provider<bool>((ref) {
  return ref.watch(authUserProvider).valueOrNull != null;
});
