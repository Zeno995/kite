/// Riarma un `Timer` sul prossimo `nextRetryAt` dell'outbox dopo ogni drain
/// (N144): finché l'app è in foreground i retry partono da soli, senza
/// aspettare un resume. Vive fuori da `SyncService` (che resta puro/testabile
/// senza timer). `main.dart` lo cancella su pause/dispose.
library;

import 'dart:async';

import 'sync_service.dart';

typedef TimerFactory = Timer Function(Duration delay, void Function() callback);

class SyncScheduler {
  SyncScheduler(this._sync, {TimerFactory? createTimer, DateTime Function()? now})
    : _createTimer = createTimer ?? ((Duration d, void Function() cb) => Timer(d, cb)),
      _now = now ?? DateTime.now {
    _sync.onDrainFinished = () => _arming = _armNext();
  }

  final SyncService _sync;
  final TimerFactory _createTimer;
  final DateTime Function() _now;
  Timer? _timer;

  /// Il riarmo in corso, avviato da `onDrainFinished`. Serve a [kick] per
  /// tornare al chiamante solo a timer già armato: la callback parte dentro
  /// il `finally` di `drainOnce`, ma legge l'outbox e quindi finisce dopo.
  Future<void>? _arming;

  /// Drena subito e riarma. Idempotente: un kick mentre un timer è armato
  /// lo sostituisce.
  Future<void> kick() async {
    _timer?.cancel();
    _timer = null;
    await _sync.drainOnce(); // → onDrainFinished → _armNext
    await _arming;
  }

  Future<void> _armNext() async {
    _timer?.cancel();
    _timer = null;
    if (_sync.authPaused) return;
    final DateTime? next = await _sync.nextDueAt();
    if (next == null) return;
    final Duration delay = next.difference(_now());
    _timer = _createTimer(delay.isNegative ? Duration.zero : delay, () => unawaited(kick()));
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }
}
