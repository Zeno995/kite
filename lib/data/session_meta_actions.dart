/// Scrittura dei metadati utente di una sessione (il diario: note, feeling,
/// visibilità, gear collegato) dal lato UI — l'unico punto che decide fra
/// percorso con sync e percorso solo-locale.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';
import 'remote/supabase_providers.dart';
import 'session_providers.dart';
import 'sync/sync_service.dart';

/// Salva i metadati di una sessione. Con backend configurato passa da
/// [SyncService.updateMeta] (che accoda la sync se la sessione è
/// pubblicata); senza backend (build offline-only, test) scrive solo in
/// locale — il diario è una funzione base e non dipende da Supabase.
///
/// `feeling: null` è "non toccare"; `clearFeeling: true` è "togli la
/// sensazione". Servono due parole distinte perché la UI deve poter
/// deselezionare il chip e vedere la riga davvero azzerata (review E4.5
/// round 1, rilievo 2).
Future<void> saveSessionMeta(
  WidgetRef ref,
  String sessionId, {
  String? notes,
  int? feeling,
  bool clearFeeling = false,
  String? visibility,
  List<String>? gearIds,
}) async {
  final SyncService? sync = ref.read(syncServiceProvider);
  if (sync != null) {
    await sync.updateMeta(
      sessionId,
      notes: notes,
      feeling: feeling,
      clearFeeling: clearFeeling,
      visibility: visibility,
      gearIds: gearIds,
    );
  } else {
    await ref.read(kiteDbProvider).sessionDao.updateMeta(
      sessionId,
      notes: notes,
      feeling: feeling,
      clearFeeling: clearFeeling,
      visibility: visibility,
      gearIds: gearIds,
      now: DateTime.now(),
    );
  }
  // `sessionDetailProvider` è one-shot: senza invalidazione note e gear
  // resterebbero quelli letti all'apertura della schermata.
  ref.invalidate(sessionDetailProvider(sessionId));
}
