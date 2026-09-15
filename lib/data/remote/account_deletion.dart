/// Cancellazione dell'account dall'app (App Store Review 5.1.1(v), art. 17
/// GDPR). Il lavoro vero lo fa la Edge Function `delete-account` (E9.3): qui
/// c'è solo il client, la traduzione degli errori in qualcosa di mostrabile e
/// la pulizia dello stato locale *dopo* che il server ha confermato.
///
/// Regola non negoziabile: nessuna riga locale viene toccata prima di un
/// `200 {"deleted": true}`. Un errore di rete a metà non deve lasciare il
/// telefono "ripulito" con l'account ancora vivo sul server.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';
import '../db.dart';
import '../providers.dart';
import '../sync/outbox_dao.dart';
import 'auth_actions.dart';
import 'auth_repository.dart';
import 'supabase_providers.dart';

enum AccountDeletionFailure {
  /// Backend non configurato, nessuna connessione, o nessun utente collegato.
  offline,

  /// 401: il JWT non è più valido (sessione scaduta o già revocata).
  unauthorized,

  /// La function ha risposto ma non ha cancellato (5xx, o `deleted != true`).
  server,

  /// La richiesta non è mai arrivata a destinazione.
  network,
}

class AccountDeletionException implements Exception {
  const AccountDeletionException(this.failure, {this.status});

  final AccountDeletionFailure failure;

  /// Status HTTP quando esiste (`0` per un errore di trasporto), `null` se
  /// la richiesta non è nemmeno partita.
  final int? status;

  @override
  String toString() => 'AccountDeletionException($failure, status: $status)';
}

/// Esito riportato dalla function. [appleRevoked] `false` non è un errore:
/// la cancellazione è comunque avvenuta, ma la UI deve dirlo all'utente
/// invece di far finta che Apple sia stata avvisata (data honesty).
class AccountDeletionResult {
  const AccountDeletionResult({
    required this.appleRevoked,
    required this.storageRemoved,
  });

  final bool appleRevoked;

  /// `{'tracks': n, 'avatars': m}`. Vuota se la function non l'ha riportato:
  /// nessun conteggio inventato.
  final Map<String, int> storageRemoved;

  factory AccountDeletionResult.fromJson(Map<String, dynamic> json) {
    if (json['deleted'] != true) {
      throw const AccountDeletionException(AccountDeletionFailure.server);
    }
    final Map<String, int> removed = <String, int>{};
    final Object? raw = json['storageRemoved'];
    if (raw is Map) {
      raw.forEach((Object? key, Object? value) {
        if (key is String && value is int) removed[key] = value;
      });
    }
    return AccountDeletionResult(
      appleRevoked: json['appleRevoked'] == true,
      storageRemoved: Map<String, int>.unmodifiable(removed),
    );
  }
}

/// `functions.invoke` lancia [FunctionsHttpException] su non-2xx e
/// [FunctionsFetchException] (status 0) se la richiesta non parte: una sola
/// mappatura, testata, invece di `if (e.toString().contains(...))` sparsi.
AccountDeletionException mapFunctionException(FunctionException error) {
  if (error is FunctionsFetchException) {
    return AccountDeletionException(AccountDeletionFailure.network, status: error.status);
  }
  if (error.status == 401 || error.status == 403) {
    return AccountDeletionException(AccountDeletionFailure.unauthorized, status: error.status);
  }
  return AccountDeletionException(AccountDeletionFailure.server, status: error.status);
}

/// Contratto agnostico rispetto alla rete (stessa divisione di
/// `WeatherApi`/`SupabaseWeatherApi`): i widget test iniettano una fake, senza
/// mai toccare `supabase_flutter`.
abstract interface class DeleteAccountApi {
  Future<AccountDeletionResult> deleteAccount({required String? appleAuthorizationCode});
}

class SupabaseDeleteAccountApi implements DeleteAccountApi {
  SupabaseDeleteAccountApi(this._client);

  final SupabaseClient _client;

  @override
  Future<AccountDeletionResult> deleteAccount({required String? appleAuthorizationCode}) async {
    final FunctionResponse response;
    try {
      response = await _client.functions.invoke(
        'delete-account',
        body: <String, dynamic>{'appleAuthorizationCode': appleAuthorizationCode},
      );
    } on FunctionException catch (e, st) {
      KiteLog.w('account', 'delete-account ha risposto con errore', error: e, stackTrace: st);
      throw mapFunctionException(e);
    }
    final Object? data = response.data;
    if (data is! Map<String, dynamic>) {
      KiteLog.e('account', 'delete-account: corpo inatteso (${data.runtimeType})');
      throw const AccountDeletionException(AccountDeletionFailure.server, status: 200);
    }
    return AccountDeletionResult.fromJson(data);
  }
}

/// `null` quando [supabaseClientProvider] è `null` — stesso contratto
/// offline-first di ogni altra superficie remota.
final deleteAccountApiProvider = Provider<DeleteAccountApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseDeleteAccountApi(client);
});

/// Ordine: codice Apple fresco (best effort) → function → pulizia locale →
/// signOut. Lancia [AccountDeletionException] finché l'account esiste ancora;
/// una volta che la function ha risposto `deleted: true` non lancia più:
/// ogni fallimento successivo è locale, viene loggato e non può trasformarsi
/// in un "non è stato cancellato" falso.
Future<AccountDeletionResult> deleteAccountAction(WidgetRef ref) async {
  // Ogni dipendenza — anche quelle che servono solo *dopo* la risposta della
  // function — viene risolta adesso, mentre il widget è ancora vivo:
  // `ref.read` su uno State disposto lancia `StateError` (non un assert), e
  // capiterebbe nel momento peggiore, con l'account già cancellato sul
  // server e il telefono ancora convinto di essere collegato.
  final DeleteAccountApi? api = ref.read(deleteAccountApiProvider);
  final AuthRepository? auth = ref.read(authRepositoryProvider);
  final KiteDb db = ref.read(kiteDbProvider);
  final KitePreferences prefs = ref.read(preferencesProvider);
  if (api == null || auth == null || auth.currentUser == null) {
    throw const AccountDeletionException(AccountDeletionFailure.offline);
  }

  // Apple accetta solo un authorization code fresco (quello del login è già
  // stato consumato da Supabase). Se l'utente annulla la sheet Apple, o il
  // dispositivo non la offre, si procede comunque: la function risponderà
  // `appleRevoked: false` e la UI lo dirà.
  String? appleAuthorizationCode;
  try {
    appleAuthorizationCode = await auth.requestAppleAuthorizationCode();
  } catch (e, st) {
    KiteLog.w('account', 'authorization code Apple non ottenuto: la revoca sarà saltata', error: e, stackTrace: st);
  }

  final AccountDeletionResult result =
      await api.deleteAccount(appleAuthorizationCode: appleAuthorizationCode);

  // Da qui in poi l'account remoto non esiste più: niente `ref`, solo gli
  // oggetti già in mano, così la pulizia va a termine anche se la sheet è
  // stata chiusa mentre la richiesta era in volo.
  try {
    await db.sessionDao.forgetRemoteState();
    await OutboxDao(db).clearAll();
    await prefs.clearOnboardingOwner();
  } catch (e, st) {
    KiteLog.e('account', 'pulizia locale dopo la cancellazione non riuscita', error: e, stackTrace: st);
  }
  try {
    await auth.signOut();
  } catch (e, st) {
    // GoTrue può rispondere 403 al signOut di un utente appena cancellato:
    // la sessione locale è comunque inutilizzabile, non è un errore da
    // mostrare all'utente.
    KiteLog.w('account', 'signOut dopo la cancellazione non riuscito', error: e, stackTrace: st);
  }
  try {
    invalidateUserScopedCaches(ref);
  } catch (e, st) {
    // Unico punto che tocca ancora `ref`, ed è l'unico che può permetterselo:
    // se il widget è già smontato le cache per-utente si svuotano comunque al
    // prossimo `authUserProvider == null` emesso da `userChanges`.
    KiteLog.w('account', 'invalidazione cache dopo la cancellazione saltata', error: e, stackTrace: st);
  }
  return result;
}
