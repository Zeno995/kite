import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/db.dart';
import 'data/providers.dart';
import 'data/session_repository.dart';
import 'dev/dev_seed.dart';
import 'platform/watch_sync.dart';
import 'ui/foundation/theme.dart';
import 'ui/shell/router.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
