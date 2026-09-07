import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'db.dart';
import 'providers.dart';
import 'remote/supabase_providers.dart';
import 'session_dao.dart';
import 'session_providers.dart';
import 'sync/sync_service.dart';

/// Cancella una sessione locale. Se era stata pubblicata (o è in coda),
/// prima accoda la delete remota tramite `SyncService.unpublishSession`
/// così la copia server non sopravvive a quella locale. Senza backend
/// configurato una sessione non può mai essere stata pubblicata.
Future<void> deleteSessionAction(WidgetRef ref, String sessionId) async {
  final KiteDb db = ref.read(kiteDbProvider);
  // `metaById` e non la riga intera: qui servono due colonne, e un `SELECT *`
  // materializzerebbe traccia e payload grezzo della sessione da cancellare.
  final SessionMeta? row = await db.sessionDao.metaById(sessionId);
  if (row == null) return;
  final SyncService? sync = ref.read(syncServiceProvider);
  if (sync != null && (row.publishedAt != null || row.syncStatus != 'local')) {
    await sync.unpublishSession(sessionId);
  }
  await db.sessionDao.deleteSession(sessionId);
  ref.invalidate(sessionDetailProvider(sessionId));
}
