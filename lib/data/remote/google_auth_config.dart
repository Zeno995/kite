/// Client id OAuth di Google, iniettati a compile-time (N46).
///
/// Due valori distinti e non intercambiabili:
/// - `serverClientId` è il client **Web**: è l'`aud` degli id token che
///   Google emette e che Supabase verifica. Serve su **entrambe** le
///   piattaforme, altrimenti `signInWithIdToken` risponde
///   `invalid audience`.
/// - `iosClientId` è il client **iOS**: serve al flusso nativo su iPhone.
///   Su Android l'equivalente (client Android + SHA-1) non si passa al
///   plugin, si registra solo in Google Cloud Console.
///
/// Come URL e anon key di Supabase, sono valori pubblici che finiscono
/// comunque nel binario: stanno in `.env.app`, non nei secret.
library;

import '../../platform/host_platform.dart';

class GoogleAuthConfig {
  const GoogleAuthConfig({
    required this.iosClientId,
    required this.serverClientId,
  });

  static const GoogleAuthConfig fromDefines = GoogleAuthConfig(
    iosClientId: String.fromEnvironment('GOOGLE_IOS_CLIENT_ID'),
    serverClientId: String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID'),
  );

  final String iosClientId;
  final String serverClientId;

  bool configuredFor(KiteHostPlatform host) {
    if (serverClientId.isEmpty) return false;
    return switch (host) {
      KiteHostPlatform.ios => iosClientId.isNotEmpty,
      KiteHostPlatform.android => true,
      KiteHostPlatform.other => false,
    };
  }
}
