import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../platform/host_platform.dart';
import '../db.dart';
import '../providers.dart';
import '../sync/supabase_sync_api.dart';
import '../sync/sync_api.dart';
import '../sync/sync_service.dart';
import 'apple_auth_config.dart';
import 'auth_repository.dart';
import 'google_auth_config.dart';
import 'supabase_env.dart';

/// Credenziali del backend. Di default quelle compilate nel binario; un
/// test le sovrascrive per pilotare il ramo "configurato" senza `--dart-
/// define` (N18).
final supabaseEnvProvider = Provider<SupabaseEnv>((ref) => SupabaseEnv.fromDefines);

/// Unico punto d'accesso al client Supabase per tutto il codice remoto.
/// `null` quando [SupabaseEnv.configured] è `false` (nessun define, o
/// `Supabase.initialize` non ancora avvenuto in `main()`) — in quel caso
/// ogni feature remota deve trattarlo come modalità offline-only, mai
/// chiamare `Supabase.instance` direttamente.
final supabaseClientProvider = Provider<SupabaseClient?>((ref) {
  final SupabaseEnv env = ref.watch(supabaseEnvProvider);
  return env.configured ? Supabase.instance.client : null;
});

/// `null` quando [supabaseClientProvider] è `null` — stesso contratto
/// offline-first: nessuna feature auth deve costruire un [AuthRepository] a
/// mano, sempre attraverso questo provider.
final authRepositoryProvider = Provider<AuthRepository?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  if (client == null) return null;
  final KitePreferences prefs = ref.watch(preferencesProvider);
  return AuthRepository(
    client,
    getAppleCredential: appleCredentialGetterFor(
      host: ref.watch(hostPlatformProvider),
      config: ref.watch(appleAuthConfigProvider),
    ),
    getGoogleCredential: googleCredentialGetterFor(
      host: ref.watch(hostPlatformProvider),
      config: ref.watch(googleAuthConfigProvider),
    ),
    onProviderFullName: (String fullName) =>
        storeProviderDisplayName(prefs, fullName),
  );
});

/// Configurazione del flusso web di Sign in with Apple, derivata
/// dall'ambiente (A92).
final appleAuthConfigProvider = Provider<AppleAuthConfig>(
  (ref) => AppleAuthConfig.fromEnv(ref.watch(supabaseEnvProvider)),
);

/// `true` quando ha senso mostrare il bottone Apple: sempre su iOS, su
/// Android solo se il Services ID è configurato, mai altrove. La UI legge
/// questo, non la piattaforma: un bottone che non può funzionare è peggio
/// di un bottone assente.
final appleSignInAvailableProvider = Provider<bool>((ref) {
  final KiteHostPlatform host = ref.watch(hostPlatformProvider);
  return switch (host) {
    KiteHostPlatform.ios => true,
    KiteHostPlatform.android => ref.watch(appleAuthConfigProvider).configured,
    KiteHostPlatform.other => false,
  };
});

/// Client id OAuth di Google, compilati nel binario via `--dart-define`
/// (N46). Senza define resta vuota, e [googleSignInAvailableProvider] è
/// `false` ovunque.
final googleAuthConfigProvider = Provider<GoogleAuthConfig>(
  (ref) => GoogleAuthConfig.fromDefines,
);

/// `true` solo dove il flusso può davvero completarsi. Stessa regola del
/// gemello Apple: nessun bottone che non può funzionare.
final googleSignInAvailableProvider = Provider<bool>((ref) {
  final KiteHostPlatform host = ref.watch(hostPlatformProvider);
  return ref.watch(googleAuthConfigProvider).configuredFor(host);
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

/// `null` quando [supabaseClientProvider] è `null` — stesso contratto
/// offline-first delle altre superfici remote. Nessuna feature di sync deve
/// costruire un [SupabaseSyncApi] a mano.
final syncApiProvider = Provider<SyncApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseSyncApi(client);
});

/// `null` finché il backend non è configurato (stesso contratto offline-
/// first) — altrimenti un [SyncService] singleton legato a [kiteDbProvider]
/// (T2's `KiteDb`) e a [syncApiProvider]. `currentUserId` legge
/// [authUserProvider] live a ogni drain (`ref.read`, non `watch`: il
/// provider stesso non deve ricostruirsi a ogni cambio di stato auth, solo
/// leggerlo quando il worker gira) così la stessa istanza sopravvive a
/// sign-in/sign-out senza perdere lo stato interno del worker (outbox in
/// corso, pausa 401).
final syncServiceProvider = Provider<SyncService?>((ref) {
  final SyncApi? api = ref.watch(syncApiProvider);
  if (api == null) return null;
  final KiteDb db = ref.watch(kiteDbProvider);
  return SyncService(
    db: db,
    api: api,
    currentUserId: () => ref.read(authUserProvider).valueOrNull?.id,
  );
});

/// Eventi auth che portano (o riportano) una sessione valida. `signedIn` è
/// il login dalla sheet; `initialSession` è la sessione ripristinata
/// all'avvio; `tokenRefreshed` è il rinnovo automatico di supabase_flutter,
/// l'evento che riattiva un worker fermato da un 401 senza che l'utente
/// tocchi nulla (A12).
const Set<AuthChangeEvent> _kResumeEvents = {
  AuthChangeEvent.initialSession,
  AuthChangeEvent.signedIn,
  AuthChangeEvent.tokenRefreshed,
};

/// Riattiva il worker su OGNI evento che porta una sessione valida — anche
/// un `tokenRefreshed` con lo stesso user id, che [authUserProvider]
/// (`.distinct` per id) filtrerebbe (A12): un [SyncService] messo in pausa
/// da un 401 restava in pausa per sempre finché non arrivava un login di un
/// utente *diverso*. Istanziato una volta sola da `main.dart` (`ref.read`
/// nel post-frame callback) così la sottoscrizione vive quanto il container.
final syncResumeProvider = Provider<void>((ref) {
  final AuthRepository? repo = ref.watch(authRepositoryProvider);
  if (repo == null) return;
  final StreamSubscription<AuthState> sub = repo.authEvents.listen((AuthState state) {
    if (state.session == null || !_kResumeEvents.contains(state.event)) return;
    final SyncService? sync = ref.read(syncServiceProvider);
    if (sync == null) return;
    sync.resumeAfterAuth();
    // Fire-and-forget, same "kick the drain, don't block the caller" spirit
    // as every other drain trigger (`SyncService._kick`, `main.dart`'s own
    // `_kickSync`) — the outbox drains in the background.
    unawaited(sync.drainOnce());
    // N141: il primo evento auth dopo l'avvio è anche quello del ripristino
    // di sessione, quindi questa è l'unica sede necessaria — a DB pieno il
    // pull inserisce 0 righe e costa una RPC.
    unawaited(sync.pullOwnSessions());
  });
  ref.onDispose(sub.cancel);
});
