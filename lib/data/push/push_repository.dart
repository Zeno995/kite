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
    await _client.from('device_tokens').upsert({
      'token': token,
      'user_id': userId,
      'platform': platform,
      'environment': environment,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'token');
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

/// `null` = offline, piattaforma senza push o utente sloggato. Chi chiama
/// deve aver già garantito il login (`ensureSignedIn`).
Future<PushRegistration?> enablePushAction(WidgetRef ref) async {
  final PushRepository? repo = ref.read(pushRepositoryProvider);
  final String? userId = ref.read(authUserProvider).valueOrNull?.id;
  if (repo == null || userId == null) return null;
  try {
    return await repo.enableForCurrentUser(userId);
  } catch (e, st) {
    KiteLog.w('push', 'registrazione device token fallita', error: e, stackTrace: st);
    return null;
  }
}
