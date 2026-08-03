import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/session_repository.dart';
import 'package:kite/platform/watch_sync.dart';
import '../fixtures/synth.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('MethodChannelWatchSync decodifica il JSON in arrivo dal canale', () async {
    final sync = MethodChannelWatchSync();
    final received = <Map<String, dynamic>>[];
    final sub = sync.incomingPayloads().listen(received.add);

    final payload = buildKiteSession().payload.toJson();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    await messenger.handlePlatformMessage(
      'kite/watch_sync',
      const StandardMethodCodec()
          .encodeMethodCall(MethodCall('sessionPayload', jsonEncode(payload))),
      (_) {},
    );
    await Future<void>.delayed(Duration.zero);

    expect(received, hasLength(1));
    expect(received.single['schemaVersion'], 1);
    await sub.cancel();
  });

  test('FakeWatchSync + repository: payload emesso finisce nel DB', () async {
    final db = KiteDb(NativeDatabase.memory());
    final repo = SessionRepository(db);
    final fake = FakeWatchSync();
    final done = fake
        .incomingPayloads()
        .asyncMap(repo.ingestWatchPayload)
        .first;

    fake.emit(buildKiteSession().payload.toJson());
    expect(await done, 'synth-kite-1');
    expect(await db.sessionDao.allSessions(), hasLength(1));
    await db.close();
  });
}
