import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/push/push_repository.dart';
import 'package:kite/platform/push_notifications.dart';

class _FakeDeviceTokenApi implements DeviceTokenApi {
  final List<Map<String, String>> upserts = [];
  final List<String> deletes = [];

  @override
  Future<void> upsert({
    required String userId,
    required String token,
    required String platform,
    required String environment,
  }) async {
    upserts.add({'userId': userId, 'token': token, 'platform': platform, 'environment': environment});
  }

  @override
  Future<void> delete(String token) async => deletes.add(token);
}

void main() {
  test('enableForCurrentUser: permesso concesso -> token registrato lato server', () async {
    final _FakeDeviceTokenApi api = _FakeDeviceTokenApi();
    final PushRepository repo = PushRepository(
      api,
      FakePushNotifications(
        registration: const PushRegistration(
          permission: PushPermission.granted,
          token: 'abc123',
          environment: 'sandbox',
        ),
      ),
    );

    final PushRegistration reg = await repo.enableForCurrentUser('user-1');

    expect(reg.permission, PushPermission.granted);
    expect(api.upserts.single, {
      'userId': 'user-1',
      'token': 'abc123',
      'platform': 'ios',
      'environment': 'sandbox',
    });
  });

  test('permesso negato: nessuna scrittura sul server', () async {
    final _FakeDeviceTokenApi api = _FakeDeviceTokenApi();
    final PushRepository repo = PushRepository(
      api,
      FakePushNotifications(
        registration: const PushRegistration(
          permission: PushPermission.denied,
          token: null,
          environment: 'sandbox',
        ),
      ),
    );

    await repo.enableForCurrentUser('user-1');

    expect(api.upserts, isEmpty);
  });

  test('disable: cancella il token corrente dal server', () async {
    final _FakeDeviceTokenApi api = _FakeDeviceTokenApi();
    final PushRepository repo = PushRepository(
      api,
      FakePushNotifications(
        registration: const PushRegistration(
          permission: PushPermission.granted,
          token: 'abc123',
          environment: 'sandbox',
        ),
      ),
    );

    await repo.disable();

    expect(api.deletes, ['abc123']);
  });
}
