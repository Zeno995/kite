import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/db.dart';
import 'data/providers.dart';
import 'data/session_repository.dart';
import 'platform/watch_sync.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final db = KiteDb(driftDatabase(name: 'kite'));
  final repository = SessionRepository(db);
  MethodChannelWatchSync(onPayload: repository.ingestWatchPayload);
  runApp(ProviderScope(overrides: [
    sessionRepositoryProvider.overrideWithValue(repository),
  ], child: const KiteApp()));
}

class KiteApp extends StatelessWidget {
  const KiteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kite',
      theme: ThemeData(colorSchemeSeed: Colors.teal, brightness: Brightness.light),
      darkTheme: ThemeData(colorSchemeSeed: Colors.teal, brightness: Brightness.dark),
      home: const Scaffold(body: Center(child: Text('Kite'))),
    );
  }
}
