/// Registrazione del dispositivo per le notifiche (E10.7): dal permesso di
/// sistema alla riga in `device_tokens`. Un token senza permesso non esiste,
/// e senza token non si scrive niente sul server.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/kite_log.dart';
import '../../platform/push_notifications.dart';
import '../remote/supabase_providers.dart';

abstract interface class DeviceTokenApi {
  Future<void> upsert({
    required String userId,
    required String token,
    required String platform,
    required String environment,
  });

  Future<void> delete(String token);
}

class SupabaseDeviceTokenApi implements DeviceTokenApi {
  SupabaseDeviceTokenApi(this._client);

  final SupabaseClient _client;

  @override
  Future<void> upsert({
    required String userId,
    required String token,
    required String platform,
    required String environment,
  }) async {
    // Non un upsert diretto sulla tabella: la primary key e' il token, e uno
    // stesso telefono cambia account (logout di A, login di B). L'upsert
    // diventerebbe `on conflict do update` su una riga di A mentre
    // `auth.uid()` e' B, che la policy own-only respinge con 42501 — B non
    // riceverebbe mai un alert e la riga di A resterebbe viva, consegnando le
    // notifiche di A su un telefono che ora e' di B. La RPC security definer
    // riassegna il token in una sola istruzione, e rifiuta comunque ogni
    // `p_user` diverso da `auth.uid()`.
    await _client.rpc<void>('device_tokens_register', params: <String, dynamic>{
      'p_user': userId,
      'p_token': token,
      'p_platform': platform,
      'p_environment': environment,
    });
  }

  @override
  Future<void> delete(String token) async {
    await _client.from('device_tokens').delete().eq('token', token);
  }
}

class PushRepository {
  PushRepository(this._api, this._push);

  final DeviceTokenApi _api;
  final PushNotifications _push;

  /// Chiede il permesso (prompt di sistema la prima volta) e, se concesso,
  /// registra il token. Ritorna sempre lo stato reale: la UI deve poter dire
  /// "hai negato le notifiche" invece di far finta che sia tutto a posto.
  Future<PushRegistration> enableForCurrentUser(String userId) async {
    final PushRegistration reg = await _push.requestAuthorization();
    final String? token = reg.token;
    if (reg.permission != PushPermission.granted || token == null) return reg;
    await _api.upsert(
      userId: userId,
      token: token,
      platform: 'ios',
      environment: reg.environment,
    );
    return reg;
  }

  /// Toglie questo dispositivo dai destinatari (l'utente disattiva tutti gli
  /// alert). Il permesso di sistema resta com'è: quello lo governa iOS.
  Future<void> disable() async {
    final PushRegistration reg = await _push.currentRegistration();
    final String? token = reg.token;
    if (token == null) return;
    await _api.delete(token);
  }
}

final deviceTokenApiProvider = Provider<DeviceTokenApi?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  return client == null ? null : SupabaseDeviceTokenApi(client);
});

final pushRepositoryProvider = Provider<PushRepository?>((ref) {
  final DeviceTokenApi? api = ref.watch(deviceTokenApiProvider);
  final PushNotifications? push = ref.watch(pushNotificationsProvider);
  if (api == null || push == null) return null;
  return PushRepository(api, push);
});

/// Esito di [enablePushAction]. Quattro casi separati, non un `null` solo:
/// "non applicabile" e "tentativo fallito" chiedono alla UI due cose diverse
/// — il primo nasconde la riga, il secondo mostra lo stato di errore con
/// riprova.
enum PushEnableOutcome {
  /// Permesso concesso e token registrato sul server.
  registered,

  /// L'utente ha negato il permesso di sistema (o iOS non ha dato un token):
  /// niente da riprovare finché non cambia idea nelle impostazioni.
  denied,

  /// Piattaforma senza push, client Supabase assente o utente sloggato: non
  /// c'è nulla da fare e nulla è andato storto.
  unavailable,

  /// Il tentativo è fallito (rete, RLS, server). La UI deve dirlo e offrire
  /// una riprova.
  failed,
}

/// Risultato di [enablePushAction]: l'esito più, quando c'è, la
/// registrazione reale e l'errore che l'ha impedita.
class PushEnableResult {
  const PushEnableResult({required this.outcome, this.registration, this.error});

  final PushEnableOutcome outcome;

  /// Presente solo con [PushEnableOutcome.registered] e
  /// [PushEnableOutcome.denied]: è lo stato che il sistema ha davvero
  /// restituito.
  final PushRegistration? registration;

  /// Presente solo con [PushEnableOutcome.failed].
  final Object? error;
}

/// Attiva le notifiche per l'utente loggato. Non lancia mai: traduce ogni
/// esito in un [PushEnableResult] che la UI può mostrare per intero.
/// Chi chiama deve aver già garantito il login (`ensureSignedIn`).
Future<PushEnableResult> enablePushAction(WidgetRef ref) {
  return runEnablePush(
    ref.read(pushRepositoryProvider),
    ref.read(authUserProvider).valueOrNull?.id,
  );
}

/// Il corpo di [enablePushAction] senza `WidgetRef`, così il comportamento è
/// testabile senza montare un widget.
Future<PushEnableResult> runEnablePush(PushRepository? repo, String? userId) async {
  if (repo == null || userId == null) {
    return const PushEnableResult(outcome: PushEnableOutcome.unavailable);
  }
  try {
    final PushRegistration reg = await repo.enableForCurrentUser(userId);
    switch (reg.permission) {
      case PushPermission.granted:
        // Permesso concesso ma nessun token: iOS non ha completato la
        // registrazione APNs. Non è un "sì" da mostrare come tale.
        return reg.token == null
            ? const PushEnableResult(outcome: PushEnableOutcome.denied)
            : PushEnableResult(outcome: PushEnableOutcome.registered, registration: reg);
      case PushPermission.denied:
        return PushEnableResult(outcome: PushEnableOutcome.denied, registration: reg);
      case PushPermission.unsupported:
        return const PushEnableResult(outcome: PushEnableOutcome.unavailable);
    }
  } catch (e, st) {
    KiteLog.e('push', 'registrazione device token fallita', error: e, stackTrace: st);
    return PushEnableResult(outcome: PushEnableOutcome.failed, error: e);
  }
}
