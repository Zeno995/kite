/// Credenziali Supabase iniettate a compile-time via
/// `--dart-define-from-file=.env.app` (vedi `tool/gen_env_app.sh`). Mai
/// hardcoded, mai la service_role key qui — solo URL e anon key, che sono
/// pubbliche by design e finiscono comunque nel binario dell'app.
abstract final class SupabaseEnv {
  static const String url = String.fromEnvironment('SUPABASE_URL');
  static const String anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// `false` quando l'app è compilata senza define (uso locale/CI di
  /// default): in quel caso il backend resta spento e l'app funziona
  /// offline-only, senza crash (spec §8 — tracking senza login).
  static bool get configured => url.isNotEmpty && anonKey.isNotEmpty;
}
