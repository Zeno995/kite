import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_env.dart';

/// Unico punto d'accesso al client Supabase per tutto il codice remoto.
/// `null` quando [SupabaseEnv.configured] è `false` (nessun define, o
/// `Supabase.initialize` non ancora avvenuto in `main()`) — in quel caso
/// ogni feature remota deve trattarlo come modalità offline-only, mai
/// chiamare `Supabase.instance` direttamente.
final supabaseClientProvider = Provider<SupabaseClient?>(
  (ref) => SupabaseEnv.configured ? Supabase.instance.client : null,
);
