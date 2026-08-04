import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'data/db.dart';
import 'data/providers.dart';
import 'data/remote/supabase_env.dart';
import 'data/session_repository.dart';
import 'dev/dev_seed.dart';
import 'platform/watch_sync.dart';
import 'ui/foundation/theme.dart';
import 'ui/shell/router.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Backend condizionale: senza --dart-define-from-file=.env.app l'app
  // parte offline-only, zero crash (spec §8 — tracking senza login).
  if (SupabaseEnv.configured) {
    await Supabase.initialize(
      url: SupabaseEnv.url,
      // `publishableKey` è il parametro non deprecato di supabase_flutter
      // 2.16; accetta comunque la classica anon key JWT (SUPABASE_ANON_KEY).
      publishableKey: SupabaseEnv.anonKey,
    );
  }
  final db = KiteDb(driftDatabase(name: 'kite'));
  final repository = SessionRepository(db);
  MethodChannelWatchSync(onPayload: repository.ingestWatchPayload);
  final prefs = await SharedPreferences.getInstance();
  await seedDevDataIfEmpty(db);
  runApp(
    ProviderScope(
      overrides: [
        kiteDbProvider.overrideWithValue(db),
        sessionRepositoryProvider.overrideWithValue(repository),
        preferencesProvider.overrideWithValue(KitePreferences(prefs)),
      ],
      child: const KiteApp(),
    ),
  );
}

class KiteApp extends ConsumerWidget {
  const KiteApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GoRouter router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'Kite',
      theme: kiteLightTheme,
      darkTheme: kiteDarkTheme,
      themeMode: ThemeMode.system,
      routerConfig: router,
    );
  }
}
