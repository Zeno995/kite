/// Credenziali Supabase. In produzione arrivano dai `--dart-define`
/// (`--dart-define-from-file=.env.app`, vedi `tool/gen_env_app.sh`) tramite
/// [SupabaseEnv.fromDefines]; nei test si costruisce un'istanza esplicita e
/// si overrida `supabaseEnvProvider` (N18) — prima erano costanti statiche,
/// quindi il bootstrap non era pilotabile da nessun test.
///
/// Mai la service_role key qui: solo URL e anon key, che sono pubbliche by
/// design e finiscono comunque nel binario dell'app.
class SupabaseEnv {
  const SupabaseEnv({required this.url, required this.anonKey});

  /// I valori compilati nel binario. Unica istanza che `main()` usa.
  static const SupabaseEnv fromDefines = SupabaseEnv(
    url: String.fromEnvironment('SUPABASE_URL'),
    anonKey: String.fromEnvironment('SUPABASE_ANON_KEY'),
  );

  final String url;
  final String anonKey;

  /// `false` quando l'app è compilata senza define (uso locale/CI di
  /// default): in quel caso il backend resta spento e l'app funziona
  /// offline-only, senza crash (spec §8 — tracking senza login).
  bool get configured => url.isNotEmpty && anonKey.isNotEmpty;

  /// Chiave con cui supabase_flutter persiste la sessione
  /// (`sb-<primo label dell'host>-auth-token`). Replicata qui perché
  /// `SecureSessionStorage` la deve conoscere per migrare il valore legacy
  /// lasciato in SharedPreferences da `SharedPreferencesLocalStorage`.
  String get persistSessionKey => 'sb-${Uri.parse(url).host.split('.').first}-auth-token';
}
