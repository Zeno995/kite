/// Configurazione del flusso **web** di Sign in with Apple (A92).
///
/// Su iOS il flusso è nativo e non serve niente. Su Android il plugin
/// `sign_in_with_apple` apre una Chrome Custom Tab e **pretende**
/// `webAuthenticationOptions`: senza, lancia una `Exception` generica che
/// nessun `catch` a monte sa distinguere da un errore vero, con un RIPROVA
/// che rilancia sempre la stessa cosa.
///
/// Il redirect non è una seconda costante da tenere allineata a mano: è
/// sempre `<SUPABASE_URL>/auth/v1/callback`, quindi si deriva. L'unico
/// valore da configurare è il **Services ID** Apple, via
/// `--dart-define APPLE_SERVICE_ID` (`tool/gen_env_app.sh`).
library;

import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import 'supabase_env.dart';

/// Callback di Supabase per i provider OAuth, o `null` se [supabaseUrl] non
/// è un `https://` valido (build senza define, o refuso in `.env`). Apple
/// rifiuta qualunque Return URL non https, quindi un `http://localhost`
/// vale quanto una stringa vuota.
Uri? supabaseAppleCallbackUri(String supabaseUrl) {
  if (supabaseUrl.isEmpty) return null;
  final Uri? parsed = Uri.tryParse(supabaseUrl);
  if (parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty) {
    return null;
  }
  return parsed.replace(path: '/auth/v1/callback', query: null, fragment: null);
}

class AppleAuthConfig {
  const AppleAuthConfig({required this.serviceId, required this.callbackUri});

  factory AppleAuthConfig.fromEnv(SupabaseEnv env) => AppleAuthConfig(
    serviceId: serviceIdFromDefines,
    callbackUri: supabaseAppleCallbackUri(env.url),
  );

  /// Services ID Apple (Developer Portal → Identifiers → Services IDs),
  /// diverso dal bundle id. Vuoto in ogni build che non passa il define —
  /// incluse tutte le build di test.
  static const String serviceIdFromDefines = String.fromEnvironment(
    'APPLE_SERVICE_ID',
  );

  final String serviceId;
  final Uri? callbackUri;

  bool get configured => serviceId.isNotEmpty && callbackUri != null;

  WebAuthenticationOptions? get webOptions => configured
      ? WebAuthenticationOptions(clientId: serviceId, redirectUri: callbackUri!)
      : null;
}
