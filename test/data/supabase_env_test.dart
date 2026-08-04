import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/remote/supabase_env.dart';

void main() {
  test('configured è false senza --dart-define (default suite di test)', () {
    // Nessun define passato in questa run: url/anonKey restano stringhe
    // vuote e l'app deve considerarsi offline-only.
    expect(SupabaseEnv.url, isEmpty);
    expect(SupabaseEnv.anonKey, isEmpty);
    expect(SupabaseEnv.configured, isFalse);
  });
}
