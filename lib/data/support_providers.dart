/// Diagnostica allegata alle richieste di supporto (N63). Tre informazioni
/// e basta — versione, sistema, sessioni ancora in coda di pubblicazione:
/// sono quelle che servono quasi sempre e nessuna è un identificativo
/// dell'utente. Sta in `data/` (non in `ui/`) perché non è copy: è un blocco
/// tecnico che viene incollato tale e quale nell'e-mail, in ogni lingua.
library;

import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_info_providers.dart';
import 'db.dart';
import 'providers.dart';
import 'sync/outbox_dao.dart';

final supportDiagnosticsProvider = FutureProvider<String>((ref) async {
  final String version = await ref.watch(appVersionLabelProvider.future);
  final KiteDb db = ref.watch(kiteDbProvider);
  final int queued = await OutboxDao(db).count();
  return 'Kite $version\n'
      '${Platform.operatingSystem} ${Platform.operatingSystemVersion}\n'
      'queued sessions: $queued';
});
