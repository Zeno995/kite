import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/remote/supabase_env.dart';

void main() {
  test('fromDefines: configured è false senza --dart-define (default suite di test)', () {
    // Nessun define passato in questa run: url/anonKey restano stringhe
    // vuote e l'app deve considerarsi offline-only.
    expect(SupabaseEnv.fromDefines.url, isEmpty);
    expect(SupabaseEnv.fromDefines.anonKey, isEmpty);
    expect(SupabaseEnv.fromDefines.configured, isFalse);
  });

  test('configured è true solo con entrambi i valori', () {
    expect(const SupabaseEnv(url: 'https://x.supabase.co', anonKey: '').configured, isFalse);
    expect(const SupabaseEnv(url: '', anonKey: 'k').configured, isFalse);
    expect(const SupabaseEnv(url: 'https://x.supabase.co', anonKey: 'k').configured, isTrue);
  });

  test('persistSessionKey replica la chiave scelta da supabase_flutter', () {
    expect(
      const SupabaseEnv(url: 'https://x.supabase.co', anonKey: 'k').persistSessionKey,
      'sb-x-auth-token',
    );
  });
}
