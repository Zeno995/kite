import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

  test('sessione non attivata: unknown, mai "nessun Watch abbinato"', () {
    // `isPaired`/`isWatchAppInstalled` valgono solo dopo
    // `activationDidCompleteWith`; il canale viene installato subito dopo un
    // `activate()` asincrono, quindi questa finestra esiste davvero.
    const WatchStatus notActivated = WatchStatus(
      supported: true,
      isPaired: false,
      isWatchAppInstalled: false,
      activationState: 'notActivated',
    );
    expect(notActivated.pairing, WatchPairing.unknown);

    // Anche i flag "positivi" non contano finché la sessione non è attivata
    // (`inactive` = cambio di Watch in corso).
    const WatchStatus inactive = WatchStatus(
      supported: true,
      isPaired: true,
      isWatchAppInstalled: true,
      activationState: 'inactive',
    );
    expect(inactive.pairing, WatchPairing.unknown);

    // `isSupported()` invece non dipende dall'attivazione: su iPad non c'è
    // proprio una sessione da attivare.
    const WatchStatus unsupported = WatchStatus(
      supported: false,
      isPaired: false,
      isWatchAppInstalled: false,
      activationState: 'notActivated',
    );
    expect(unsupported.pairing, WatchPairing.unsupported);
  });

  test('handshake: ready parte al primo listen, non prima', () async {
    final List<String> calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      calls.add(call.method);
      return null;
    });

    final MethodChannelWatchStatusSource source = MethodChannelWatchStatusSource();
    await Future<void>.delayed(Duration.zero);
    // Nessun ascoltatore ancora: un push consegnato ora sarebbe scartato dal
    // broadcast controller, quindi il nativo non deve ancora pushare.
    expect(calls, isEmpty);

    final StreamSubscription<WatchStatus> sub = source.changes().listen((_) {});
    addTearDown(sub.cancel);
    await Future<void>.delayed(Duration.zero);

    expect(calls, <String>['ready']);
  });

  test('watchStatusProvider non perde un push arrivato durante il pull', () async {
    final Completer<WatchStatus?> pull = Completer<WatchStatus?>();
    final _SlowPullSource source = _SlowPullSource(pull);
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[watchStatusSourceProvider.overrideWithValue(source)],
    );
    addTearDown(container.dispose);

    final List<WatchStatus?> seen = <WatchStatus?>[];
    container.listen<AsyncValue<WatchStatus?>>(watchStatusProvider, (_, AsyncValue<WatchStatus?> next) {
      next.whenData(seen.add);
    }, fireImmediately: true);
    await Future<void>.delayed(Duration.zero);

    // Il push post-attivazione arriva mentre `current()` è ancora in volo:
    // è il primo stato attendibile dell'avvio e non deve sparire.
    const WatchStatus afterActivation = WatchStatus(
      supported: true,
      isPaired: true,
      isWatchAppInstalled: true,
      activationState: 'activated',
    );
    source.push(afterActivation);
    await Future<void>.delayed(Duration.zero);

    pull.complete(null);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(seen.length, 2);
    expect(seen.first, isNull);
    expect(seen.last?.pairing, WatchPairing.ready);

    // E i push successivi continuano ad arrivare (percorso live).
    source.push(const WatchStatus(
      supported: true,
      isPaired: true,
      isWatchAppInstalled: false,
      activationState: 'activated',
    ));
    await Future<void>.delayed(Duration.zero);
    expect(seen.last?.pairing, WatchPairing.appNotInstalled);
  });
}

/// `current()` che non si risolve subito: riproduce il round-trip sul canale
/// durante il quale un push nativo può arrivare.
class _SlowPullSource implements WatchStatusSource {
  _SlowPullSource(this._pull);

  final Completer<WatchStatus?> _pull;
  final StreamController<WatchStatus> _pushes = StreamController<WatchStatus>.broadcast();

  void push(WatchStatus status) => _pushes.add(status);

  @override
  Future<WatchStatus?> current() => _pull.future;

  @override
  Stream<WatchStatus> changes() => _pushes.stream;
}
