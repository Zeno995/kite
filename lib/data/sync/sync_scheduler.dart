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
    _attach();
  }

  final SyncService _sync;
  final TimerFactory _createTimer;
  final DateTime Function() _now;
  Timer? _timer;

  /// Il riarmo in corso, avviato da `onDrainFinished`. Serve a [kick] per
  /// tornare al chiamante solo a timer già armato: la callback parte dentro
  /// il `finally` di `drainOnce`, ma legge l'outbox e quindi finisce dopo.
  Future<void>? _arming;

  /// Registrata su [SyncService.onDrainFinished]. È un metodo, non una
  /// closure, così [cancel] può riconoscerla e staccare solo la propria:
  /// due tear-off dello stesso metodo sullo stesso oggetto sono `==`.
  void _onDrainFinished() {
    _arming = _armNext();
  }

  void _attach() => _sync.onDrainFinished = _onDrainFinished;

  /// Drena subito e riarma. Idempotente: un kick mentre un timer è armato
  /// lo sostituisce. Riattacca la callback, così uno scheduler ripreso dopo
  /// un [cancel] (foreground dopo un pause, `main.dart`) torna a riarmarsi.
  Future<void> kick() async {
    _timer?.cancel();
    _timer = null;
    _attach();
    await _sync.drainOnce(); // → onDrainFinished → _armNext
    await _arming;
  }

  Future<void> _armNext() async {
    _timer?.cancel();
    _timer = null;
    if (_sync.authPaused) return;
    // Un drain è ancora in corso: questa callback arriva dall'early-return
    // di un `drainOnce()` esterno (kick di foreground, `tokenRefreshed`)
    // caduto durante l'upload. L'entry in volo è ancora in outbox ed è già
    // esigibile, quindi riarmare qui darebbe un timer a delay zero il cui
    // tick ricadrebbe nello stesso early-return: uno spin loop per tutta la
    // durata dell'upload (fix round 1, rilievo 2). Non serve: il drain in
    // volo richiamerà questa stessa callback dal suo `finally`.
    if (_sync.draining) return;
    final DateTime? next = await _sync.nextDueAt();
    if (next == null) return;
    final Duration delay = next.difference(_now());
    _timer = _createTimer(delay.isNegative ? Duration.zero : delay, () => unawaited(kick()));
  }

  /// Ferma il timer *e* stacca la callback dal servizio: senza il secondo
  /// passo il prossimo drain qualunque (autoDrain di `publishSession`/
  /// `updateMeta`, `syncResumeProvider` su un `tokenRefreshed` arrivato in
  /// background) riarmerebbe un timer su uno scheduler già cancellato, e
  /// l'invariante di `main.dart` (nessun timer appeso dopo pause/detach)
  /// sarebbe falsa (fix round 1, rilievo 1).
  void cancel() {
    _timer?.cancel();
    _timer = null;
    if (_sync.onDrainFinished == _onDrainFinished) {
      _sync.onDrainFinished = null;
    }
  }
}
