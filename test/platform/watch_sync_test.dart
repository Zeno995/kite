import 'dart:async';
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

  test(
      'MethodChannelWatchSync: la reply porta l\'id e arriva solo dopo che '
      'onPayload ha completato la persistenza', () async {
    final ingest = Completer<String>();
    var replyCount = 0;
    ByteData? reply;

    MethodChannelWatchSync(onPayload: (_) => ingest.future);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final payload = buildKiteSession().payload.toJson();
    unawaited(messenger.handlePlatformMessage(
      'kite/watch_sync',
      const StandardMethodCodec()
          .encodeMethodCall(MethodCall('sessionPayload', jsonEncode(payload))),
      (data) {
        replyCount++;
        reply = data;
      },
    ));

    // onPayload non ha ancora completato: nessuna reply deve essere partita
    // (ack-after-persist, vincolo 1).
    await pumpEventQueue();
    expect(replyCount, 0);

    ingest.complete('watch-ack-1');
    await pumpEventQueue();

    expect(replyCount, 1);
    expect(const StandardMethodCodec().decodeEnvelope(reply!), 'watch-ack-1');
  });

  test(
      'MethodChannelWatchSync + repository reale: schemaVersion non '
      'supportato → reply unsupported_schema, DB resta vuoto', () async {
    final db = KiteDb(NativeDatabase.memory());
    final repo = SessionRepository(db);
    MethodChannelWatchSync(onPayload: repo.ingestWatchPayload);

    final payload = buildKiteSession().payload.toJson()..['schemaVersion'] = 99;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final reply = await messenger.handlePlatformMessage(
      'kite/watch_sync',
      const StandardMethodCodec()
          .encodeMethodCall(MethodCall('sessionPayload', jsonEncode(payload))),
      (_) {},
    );

    expect(
      () => const StandardMethodCodec().decodeEnvelope(reply!),
      throwsA(isA<PlatformException>()
          .having((e) => e.code, 'code', 'unsupported_schema')),
    );
    expect(await db.sessionDao.allSessions(), isEmpty);
    await db.close();
  });

  test('MethodChannelWatchSync: JSON malformato → reply malformed_payload',
      () async {
    MethodChannelWatchSync();

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final reply = await messenger.handlePlatformMessage(
      'kite/watch_sync',
      const StandardMethodCodec()
          .encodeMethodCall(const MethodCall('sessionPayload', '{non-json')),
      (_) {},
    );

    expect(
      () => const StandardMethodCodec().decodeEnvelope(reply!),
      throwsA(isA<PlatformException>()
          .having((e) => e.code, 'code', 'malformed_payload')),
    );
  });

  test(
      'MethodChannelWatchSync annuncia `ready` al lato nativo appena il '
      'handler è registrato (N155)', () async {
    const MethodChannel channel = MethodChannel('kite/watch_sync');
    final List<String> nativeCalls = <String>[];
    final TestDefaultBinaryMessenger messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      nativeCalls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    MethodChannelWatchSync();
    await pumpEventQueue();

    // Senza questo annuncio il lato Swift drena l'inbox mentre Dart non ha
    // ancora un handler: il buffer del canale (capacità 1) risponde `null`
    // a tutti i file tranne l'ultimo.
    expect(nativeCalls, <String>['ready']);
  });

  test(
      'MethodChannelWatchSync: un FormatException DENTRO onPayload non è un '
      'payload malformato — nessun `malformed_payload`, quindi nessuna '
      'quarantena+ack lato iOS', () async {
    // Un `DateTime.parse` o un cast fallito nel repository è un bug nostro su
    // un payload sano. Classificarlo `malformed_payload` faceva mettere il
    // file in quarantena e mandare l'ack: il watch svuotava l'outbox e la
    // sessione era persa per sempre. Deve restare un errore transitorio, così
    // il file resta in inbox e il prossimo drain ritenta.
    MethodChannelWatchSync(
        onPayload: (_) async => throw const FormatException('bug nel repo'));

    final payload = buildKiteSession().payload.toJson();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final reply = await messenger.handlePlatformMessage(
      'kite/watch_sync',
      const StandardMethodCodec()
          .encodeMethodCall(MethodCall('sessionPayload', jsonEncode(payload))),
      (_) {},
    );

    expect(
      () => const StandardMethodCodec().decodeEnvelope(reply!),
      throwsA(isA<PlatformException>()
          .having((e) => e.code, 'code', isNot('malformed_payload'))),
    );
  });

  test(
      'MethodChannelWatchSync: un TypeError DENTRO onPayload non è un payload '
      'malformato', () async {
    MethodChannelWatchSync(onPayload: (Map<String, dynamic> p) async {
      // Cast sbagliato nel repository su un payload sano.
      return p['schemaVersion'] as String;
    });

    final payload = buildKiteSession().payload.toJson();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final reply = await messenger.handlePlatformMessage(
      'kite/watch_sync',
      const StandardMethodCodec()
          .encodeMethodCall(MethodCall('sessionPayload', jsonEncode(payload))),
      (_) {},
    );

    expect(
      () => const StandardMethodCodec().decodeEnvelope(reply!),
      throwsA(isA<PlatformException>()
          .having((e) => e.code, 'code', isNot('malformed_payload'))),
    );
  });

  test(
      'MethodChannelWatchSync + repository reale: payload JSON valido ma '
      'strutturalmente corrotto → reply malformed_payload, DB vuoto (A32)',
      () async {
    // Caso centrale della quarantena A32: il JSON si decodifica (quindi il
    // ramo `jsonDecode` non scatta), ma la struttura non è un WatchPayload.
    // Nessuna build futura di questo binario saprà leggerlo: deve uscire
    // dall\'inbox invece di essere ritentato a ogni drain per sempre.
    final db = KiteDb(NativeDatabase.memory());
    final repo = SessionRepository(db);
    MethodChannelWatchSync(onPayload: repo.ingestWatchPayload);

    final payload = buildKiteSession().payload.toJson();
    (payload['track'] as List)[0] = <String, dynamic>{'tMs': 'non-un-numero'};
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final reply = await messenger.handlePlatformMessage(
      'kite/watch_sync',
      const StandardMethodCodec()
          .encodeMethodCall(MethodCall('sessionPayload', jsonEncode(payload))),
      (_) {},
    );

    expect(
      () => const StandardMethodCodec().decodeEnvelope(reply!),
      throwsA(isA<PlatformException>()
          .having((e) => e.code, 'code', 'malformed_payload')),
    );
    expect(await db.sessionDao.allSessions(), isEmpty);
    await db.close();
  });

  test(
      'MethodChannelWatchSync + repository reale: payload senza `summary` → '
      'reply malformed_payload (A32)', () async {
    final db = KiteDb(NativeDatabase.memory());
    final repo = SessionRepository(db);
    MethodChannelWatchSync(onPayload: repo.ingestWatchPayload);

    final payload = buildKiteSession().payload.toJson()..remove('summary');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final reply = await messenger.handlePlatformMessage(
      'kite/watch_sync',
      const StandardMethodCodec()
          .encodeMethodCall(MethodCall('sessionPayload', jsonEncode(payload))),
      (_) {},
    );

    expect(
      () => const StandardMethodCodec().decodeEnvelope(reply!),
      throwsA(isA<PlatformException>()
          .having((e) => e.code, 'code', 'malformed_payload')),
    );
    expect(await db.sessionDao.allSessions(), isEmpty);
    await db.close();
  });
}
