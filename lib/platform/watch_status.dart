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

  WatchPairing get pairing {
    if (!supported) return WatchPairing.unsupported;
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
  final StreamController<WatchStatus> _controller = StreamController<WatchStatus>.broadcast();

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
final StreamProvider<WatchStatus?> watchStatusProvider = StreamProvider<WatchStatus?>((ref) async* {
  final WatchStatusSource source = ref.watch(watchStatusSourceProvider);
  yield await source.current();
  yield* source.changes();
});
