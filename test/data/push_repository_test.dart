import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/push/push_repository.dart';
import 'package:kite/platform/push_notifications.dart';

class _FakeDeviceTokenApi implements DeviceTokenApi {
  _FakeDeviceTokenApi({this.upsertError});

  /// Quando non è null, `upsert` lancia: è il 42501 di RLS o una rete che
  /// cade, visti dal repository.
  final Object? upsertError;
  final List<Map<String, String>> upserts = [];
  final List<String> deletes = [];

  @override
  Future<void> upsert({
    required String userId,
    required String token,
    required String platform,
    required String environment,
  }) async {
    if (upsertError != null) throw upsertError!;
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

  group('runEnablePush: la UI distingue errore da non-applicabile', () {
    PushRepository repoWith(
      _FakeDeviceTokenApi api, {
      required PushPermission permission,
      String? token,
    }) {
      return PushRepository(
        api,
        FakePushNotifications(
          registration: PushRegistration(
            permission: permission,
            token: token,
            environment: 'sandbox',
          ),
        ),
      );
    }

    test('registrazione riuscita', () async {
      final _FakeDeviceTokenApi api = _FakeDeviceTokenApi();
      final PushEnableResult res = await runEnablePush(
        repoWith(api, permission: PushPermission.granted, token: 'abc123'),
        'user-1',
      );

      expect(res.outcome, PushEnableOutcome.registered);
      expect(res.registration?.token, 'abc123');
      expect(res.error, isNull);
    });

    test('permesso negato: denied, non un errore', () async {
      final _FakeDeviceTokenApi api = _FakeDeviceTokenApi();
      final PushEnableResult res = await runEnablePush(
        repoWith(api, permission: PushPermission.denied),
        'user-1',
      );

      expect(res.outcome, PushEnableOutcome.denied);
      expect(res.error, isNull);
    });

    test('piattaforma senza push: unavailable', () async {
      final _FakeDeviceTokenApi api = _FakeDeviceTokenApi();
      final PushEnableResult res = await runEnablePush(
        repoWith(api, permission: PushPermission.unsupported),
        'user-1',
      );

      expect(res.outcome, PushEnableOutcome.unavailable);
    });

    test('utente sloggato o repository assente: unavailable', () async {
      expect(
        (await runEnablePush(null, 'user-1')).outcome,
        PushEnableOutcome.unavailable,
      );
      final _FakeDeviceTokenApi api = _FakeDeviceTokenApi();
      expect(
        (await runEnablePush(repoWith(api, permission: PushPermission.granted, token: 'abc'), null))
            .outcome,
        PushEnableOutcome.unavailable,
      );
    });

    test('scrittura server rifiutata (42501): failed con l\'errore, non null', () async {
      final _FakeDeviceTokenApi api =
          _FakeDeviceTokenApi(upsertError: StateError('42501 row-level security'));
      final PushEnableResult res = await runEnablePush(
        repoWith(api, permission: PushPermission.granted, token: 'abc123'),
        'user-1',
      );

      expect(res.outcome, PushEnableOutcome.failed);
      expect(res.error, isA<StateError>());
    });
  });
}
