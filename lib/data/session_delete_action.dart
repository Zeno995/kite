import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'db.dart';
import 'providers.dart';
import 'remote/supabase_providers.dart';
import 'session_providers.dart';
import 'sync/sync_service.dart';

/// Cancella una sessione locale. Se era stata pubblicata (o è in coda),
/// prima accoda la delete remota tramite `SyncService.unpublishSession`
/// così la copia server non sopravvive a quella locale. Senza backend
/// configurato una sessione non può mai essere stata pubblicata.
Future<void> deleteSessionAction(WidgetRef ref, String sessionId) async {
  final KiteDb db = ref.read(kiteDbProvider);
  final SessionRow? row = await db.sessionDao.sessionById(sessionId);
  if (row == null) return;
  final SyncService? sync = ref.read(syncServiceProvider);
  if (sync != null && (row.publishedAt != null || row.syncStatus != 'local')) {
    await sync.unpublishSession(sessionId);
  }
  await db.sessionDao.deleteSession(sessionId);
  ref.invalidate(sessionDetailProvider(sessionId));
}
