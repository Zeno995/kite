/// Canale di piattaforma per le notifiche push (E10.7). Lato Swift:
/// `ios/Runner/AppDelegate.swift`, canale `kite/push`, metodi
/// `requestAuthorization` e `currentRegistration`, entrambi con reply
/// `{permission: 'granted'|'denied', token: String?, environment:
/// 'sandbox'|'production'}`.
///
/// Nessun SDK: APNs si parla direttamente dalla Edge Function `push`. Su
/// piattaforme senza implementazione nativa (Android oggi, i test) il canale
/// non risponde e il risultato è [PushPermission.unsupported] — mai
/// un'eccezione che risalga alla UI.
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/kite_log.dart';

enum PushPermission { granted, denied, unsupported }

class PushRegistration {
  const PushRegistration({
    required this.permission,
    required this.token,
    required this.environment,
  });

  final PushPermission permission;

  /// Token APNs esadecimale — `null` ogni volta che il permesso non è
  /// `granted`, e mai una stringa vuota al suo posto.
  final String? token;

  /// `'sandbox'` o `'production'`: decide a quale host APNs il server deve
  /// parlare, quindi lo dichiara il dispositivo, non il server.
  final String environment;
}

abstract interface class PushNotifications {
  /// Mostra il prompt di sistema (la prima volta) e registra il dispositivo.
  Future<PushRegistration> requestAuthorization();

  /// Stato attuale senza mostrare alcun prompt.
  Future<PushRegistration> currentRegistration();
}

class MethodChannelPushNotifications implements PushNotifications {
  const MethodChannelPushNotifications();

  static const MethodChannel _channel = MethodChannel('kite/push');

  @override
  Future<PushRegistration> requestAuthorization() => _invoke('requestAuthorization');

  @override
  Future<PushRegistration> currentRegistration() => _invoke('currentRegistration');

  Future<PushRegistration> _invoke(String method) async {
    try {
      final Map<Object?, Object?>? reply =
          await _channel.invokeMapMethod<Object?, Object?>(method);
      if (reply == null) return _unsupported;
      final String? token = reply['token'] as String?;
      final PushPermission permission = reply['permission'] == 'granted'
          ? PushPermission.granted
          : PushPermission.denied;
      return PushRegistration(
        permission: permission,
        token: (token != null && token.isNotEmpty) ? token : null,
        environment: (reply['environment'] as String?) ?? 'production',
      );
    } on MissingPluginException {
      return _unsupported;
    } on PlatformException catch (e, st) {
      KiteLog.w('push', 'canale kite/push in errore su $method', error: e, stackTrace: st);
      return _unsupported;
    }
  }

  static const PushRegistration _unsupported = PushRegistration(
    permission: PushPermission.unsupported,
    token: null,
    environment: 'production',
  );
}

class FakePushNotifications implements PushNotifications {
  FakePushNotifications({required this.registration});

  final PushRegistration registration;
  int requestCount = 0;

  @override
  Future<PushRegistration> requestAuthorization() async {
    requestCount++;
    return registration;
  }

  @override
  Future<PushRegistration> currentRegistration() async => registration;
}

/// `null` fuori da iOS: nessun'altra piattaforma ha oggi l'implementazione
/// nativa (Android arriva con E12).
final pushNotificationsProvider = Provider<PushNotifications?>((ref) {
  if (kIsWeb) return null;
  return Platform.isIOS ? const MethodChannelPushNotifications() : null;
});
