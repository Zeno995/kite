import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/platform/push_notifications.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel('kite/push');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  void mock(Object? Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async => handler(call));
  }

  test('requestAuthorization: permesso concesso con token e ambiente', () async {
    final List<String> calls = [];
    mock((MethodCall call) {
      calls.add(call.method);
      return {'permission': 'granted', 'token': 'abc123', 'environment': 'sandbox'};
    });

    final PushRegistration reg = await MethodChannelPushNotifications().requestAuthorization();

    expect(calls, ['requestAuthorization']);
    expect(reg.permission, PushPermission.granted);
    expect(reg.token, 'abc123');
    expect(reg.environment, 'sandbox');
  });

  test('permesso negato: nessun token, mai una stringa vuota spacciata per token', () async {
    mock((_) => {'permission': 'denied', 'token': null, 'environment': 'sandbox'});

    final PushRegistration reg = await MethodChannelPushNotifications().requestAuthorization();

    expect(reg.permission, PushPermission.denied);
    expect(reg.token, isNull);
  });

  test('canale non implementato (piattaforma senza push): unsupported, nessuna eccezione', () async {
    mock((_) => throw MissingPluginException('no impl'));

    final PushRegistration reg = await MethodChannelPushNotifications().currentRegistration();

    expect(reg.permission, PushPermission.unsupported);
    expect(reg.token, isNull);
  });
}
