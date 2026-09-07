import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/platform/watch_status.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel channel = MethodChannel('kite/watch_status');
  final TestDefaultBinaryMessenger messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('current() decodifica la risposta nativa di watchStatus', () async {
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      expect(call.method, 'watchStatus');
      return <String, Object?>{
        'supported': true,
        'isPaired': true,
        'isWatchAppInstalled': false,
        'activationState': 'activated',
      };
    });

    final WatchStatus? status = await MethodChannelWatchStatusSource().current();

    expect(status, isNotNull);
    expect(status!.pairing, WatchPairing.appNotInstalled);
  });

  test('current() → null senza bridge nativo, nessun crash', () async {
    // Host di test: il canale non è implementato (MissingPluginException).
    expect(await MethodChannelWatchStatusSource().current(), isNull);
  });

  test('changes() emette i push watchStatusChanged', () async {
    final MethodChannelWatchStatusSource source = MethodChannelWatchStatusSource();
    final Future<WatchStatus> next = source.changes().first;

    await messenger.handlePlatformMessage(
      'kite/watch_status',
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('watchStatusChanged', <String, Object?>{
          'supported': true,
          'isPaired': true,
          'isWatchAppInstalled': true,
          'activationState': 'activated',
        }),
      ),
      (_) {},
    );

    expect((await next).pairing, WatchPairing.ready);
  });

  test('pairing copre ogni combinazione, senza inventare uno stato', () {
    WatchStatus make({bool supported = true, bool paired = true, bool installed = true}) =>
        WatchStatus(
          supported: supported,
          isPaired: paired,
          isWatchAppInstalled: installed,
          activationState: 'activated',
        );
    expect(make(supported: false).pairing, WatchPairing.unsupported);
    expect(make(paired: false).pairing, WatchPairing.notPaired);
    expect(make(installed: false).pairing, WatchPairing.appNotInstalled);
    expect(make().pairing, WatchPairing.ready);
  });
}
