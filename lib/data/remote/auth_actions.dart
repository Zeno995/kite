/// Azioni auth a livello app (non di repository): il logout deve
/// invalidare ogni cache che dipende dall'utente corrente, altrimenti
/// feed/leaderboard/profilo restano quelli dell'account precedente finché
/// l'app non viene riavviata. `authUserProvider` emette già `null` da solo
/// via `AuthRepository.userChanges`.
///
/// Outbox: le entry `publish_session`/`update_session_meta` non vengono
/// toccate. Al prossimo drain `SyncService` trova `currentUserId == null`,
/// lancia `SyncAuthException` e si mette in pausa; `syncResumeProvider` lo
/// riattiva al prossimo accesso. Le sessioni in coda restano quindi sul
/// telefono e partono con l'account che farà login — la sheet lo dice
/// all'utente prima del tap su "Esci".
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../community/feed_providers.dart';
import '../community/leaderboard_providers.dart';
import '../community/profile_repository.dart';
import '../community/spot_repository.dart';
import 'auth_repository.dart';
import 'supabase_providers.dart';

Future<void> signOutAction(WidgetRef ref) async {
  final AuthRepository? repo = ref.read(authRepositoryProvider);
  if (repo == null) return;
  await repo.signOut();
  ref.invalidate(myProfileProvider);
  ref.invalidate(profileCountsProvider);
  ref.invalidate(miniProfileProvider);
  ref.invalidate(blockedUserIdsProvider);
  ref.invalidate(feedPostsProvider);
  ref.invalidate(leaderboardProvider);
  ref.invalidate(spotGroupProvider);
}
