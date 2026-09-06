/// Decide cosa fa `main()` prima di `runApp` in base a com'è stata compilata
/// la build (A46). Tre esiti, uno solo dei quali è un errore:
///
/// - [BackendMode.configured]: `--dart-define-from-file=.env.app` presente →
///   Supabase inizializzato, app completa.
/// - [BackendMode.devOffline]: nessun define, build debug/profile o suite di
///   test → app offline-only, zero crash (spec §8, tracking senza login).
/// - [BackendMode.releaseMisconfigured]: nessun define in una build RELEASE →
///   errore di packaging (archive da Xcode senza rigenerare Generated.xcconfig,
///   `flutter build ipa` a mano): l'app mostra solo [MisconfiguredBuildApp],
///   così un tester non può scambiare una build rotta per "feed vuoto".
library;

import 'package:flutter/foundation.dart';

import 'data/remote/supabase_env.dart';

enum BackendMode { configured, devOffline, releaseMisconfigured }

/// Pura: testabile senza toccare `kReleaseMode`.
BackendMode resolveBackendMode({required bool configured, required bool releaseMode}) {
  if (configured) return BackendMode.configured;
  return releaseMode ? BackendMode.releaseMisconfigured : BackendMode.devOffline;
}

BackendMode get currentBackendMode =>
    resolveBackendMode(configured: SupabaseEnv.fromDefines.configured, releaseMode: kReleaseMode);
