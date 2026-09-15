import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/kite_log.dart';

/// Stato reale dell'abbinamento con l'Apple Watch, letto da `WCSession` lato
/// iOS (C1). Prima di questo bridge l'app non sapeva se un Watch esistesse:
/// un utente senza orologio (o con la watch app non installata) vedeva solo
/// un empty state generico, e il Profilo mostrava "ULTRA 2" con il pallino
/// verde qualunque cosa.
enum WatchPairing {
  /// Nessuna risposta dal bridge: piattaforma senza canale nativo o engine
  /// non pronto. Non è "assente", è "non lo sappiamo" — nessuna diagnosi.
  unknown,

  /// `WCSession.isSupported() == false` (iPad, simulatore senza pairing).
  unsupported,

  /// Nessun Apple Watch abbinato a questo iPhone.
  notPaired,

  /// Watch abbinato, ma la nostra watch app non è installata sul polso
  /// (installazione automatica disattivata nell'app Watch).
  appNotInstalled,

  /// Tutto a posto: le sessioni possono arrivare.
  ready,
}

class WatchStatus {
  const WatchStatus({
    required this.supported,
    required this.isPaired,
    required this.isWatchAppInstalled,
    required this.activationState,
  });

  factory WatchStatus.fromMap(Map<Object?, Object?> map) => WatchStatus(
    supported: map['supported'] as bool? ?? false,
    isPaired: map['isPaired'] as bool? ?? false,
    isWatchAppInstalled: map['isWatchAppInstalled'] as bool? ?? false,
    activationState: map['activationState'] as String? ?? 'notActivated',
  );

  final bool supported;
  final bool isPaired;
  final bool isWatchAppInstalled;

  /// `notActivated` / `inactive` / `activated`, così com'è lato `WCSession`.
  final String activationState;

  /// `isPaired` e `isWatchAppInstalled` sono popolate da WatchConnectivity
  /// solo a sessione attivata (WCSession.h: valgono dopo che
  /// `activationDidCompleteWith` è arrivato). `activate()` è asincrona e il
  /// canale viene installato dentro `didFinishLaunching`, subito dopo:
  /// leggere in quella finestra restituisce `isPaired == false` anche a chi
  /// un Watch ce l'ha.
  bool get isActivated => activationState == 'activated';

  WatchPairing get pairing {
    // `isSupported()` non dipende dall'attivazione: su un device senza
    // capability di pairing (iPad) la sessione non esiste proprio.
    if (!supported) return WatchPairing.unsupported;
    // Sessione non ancora attivata (o `inactive` durante un cambio Watch):
    // i due flag qui sotto non sono attendibili. L'unica risposta onesta è
    // "non lo sappiamo" — mai "non hai un Watch".
    if (!isActivated) return WatchPairing.unknown;
    if (!isPaired) return WatchPairing.notPaired;
    if (!isWatchAppInstalled) return WatchPairing.appNotInstalled;
    return WatchPairing.ready;
  }
}

abstract interface class WatchStatusSource {
  /// `null` quando il bridge nativo non risponde: stato sconosciuto.
  Future<WatchStatus?> current();

  Stream<WatchStatus> changes();
}

class MethodChannelWatchStatusSource implements WatchStatusSource {
  MethodChannelWatchStatusSource() {
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'watchStatusChanged') {
        _controller.add(
          WatchStatus.fromMap((call.arguments as Map).cast<Object?, Object?>()),
        );
      }
      return null;
    });
  }

  static const MethodChannel _channel = MethodChannel('kite/watch_status');

  /// Handshake `ready`, stesso schema di `kite/watch_sync` (N155): lo Swift
  /// non pusha `watchStatusChanged` finché non arriva. Senza, i push emessi
  /// prima che questa classe esista (quello dentro
  /// `installWatchStatusChannel` e quello di `activationDidCompleteWith`,
  /// cioè proprio il primo stato attendibile) finirebbero nel buffer del
  /// canale — capacità 1, quindi overflow — e comunque in un broadcast
  /// controller senza ascoltatori, che li scarta.
  ///
  /// `ready` parte al primo `listen()`, non nel costruttore: prima di allora
  /// un push consegnato all'handler qui sopra non avrebbe dove andare.
  late final StreamController<WatchStatus> _controller = StreamController<WatchStatus>.broadcast(
    onListen: _announceReady,
  );

  bool _readyAnnounced = false;

  void _announceReady() {
    if (_readyAnnounced) return;
    _readyAnnounced = true;
    unawaited(_invokeReady());
  }

  Future<void> _invokeReady() async {
    try {
      await _channel.invokeMethod<void>('ready');
    } catch (e, st) {
      // Nessun bridge (host di test, futuro Android): niente push, ma il
      // pull di `current()` resta la fonte di verità. Mai un catch muto.
      KiteLog.w(
        'watch_status.ready',
        'handshake non consegnato: nessun push di stato Watch da nativo',
        error: e,
        stackTrace: st,
      );
    }
  }

  @override
  Future<WatchStatus?> current() async {
    try {
      final Map<Object?, Object?>? map = await _channel.invokeMethod<Map<Object?, Object?>>(
        'watchStatus',
      );
      return map == null ? null : WatchStatus.fromMap(map);
    } catch (e, st) {
      // Nessun bridge (host di test, futuro Android) o errore nativo: lo
      // stato resta `unknown`, mai un valore inventato.
      KiteLog.w(
        'watch_status.current',
        'nessuna risposta dal bridge nativo: stato Watch sconosciuto',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }

  @override
  Stream<WatchStatus> changes() => _controller.stream;
}

class FakeWatchStatusSource implements WatchStatusSource {
  FakeWatchStatusSource(this.status);

  final WatchStatus? status;
  final StreamController<WatchStatus> controller = StreamController<WatchStatus>.broadcast();

  void emit(WatchStatus next) => controller.add(next);

  @override
  Future<WatchStatus?> current() async => status;

  @override
  Stream<WatchStatus> changes() => controller.stream;
}

final Provider<WatchStatusSource> watchStatusSourceProvider = Provider<WatchStatusSource>(
  (ref) => MethodChannelWatchStatusSource(),
);

/// Prima emissione = lettura puntuale (`watchStatus`), poi i push del
/// delegate `sessionWatchStateDidChange` (l'utente installa la watch app o
/// cambia orologio mentre l'app è aperta).
///
/// L'ascolto di `changes()` parte PRIMA del pull, non dopo: `current()` è un
/// round-trip sul canale, e un push che arrivasse mentre è in volo — tipico
/// all'avvio, dove il push post-attivazione è il primo stato attendibile —
/// cadrebbe in un intervallo senza ascoltatori e andrebbe perso. I push
/// arrivati durante il pull vengono riemessi dopo di esso, in ordine: sono
/// più recenti, quindi vincono.
final StreamProvider<WatchStatus?> watchStatusProvider = StreamProvider<WatchStatus?>((ref) async* {
  final WatchStatusSource source = ref.watch(watchStatusSourceProvider);

  final List<WatchStatus> duringPull = <WatchStatus>[];
  bool pulling = true;
  final StreamController<WatchStatus> live = StreamController<WatchStatus>();
  final StreamSubscription<WatchStatus> sub = source.changes().listen(
    (WatchStatus status) => pulling ? duringPull.add(status) : live.add(status),
    onError: live.addError,
    onDone: live.close,
  );
  ref.onDispose(() {
    unawaited(sub.cancel());
    if (!live.isClosed) unawaited(live.close());
  });

  yield await source.current();
  pulling = false;
  for (final WatchStatus status in duringPull) {
    yield status;
  }
  yield* live.stream;
});
