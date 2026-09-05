/// Logger strutturato dell'app (N191). Nessuna dipendenza: `dart:developer`
/// per la console (visibile in `flutter run`/DevTools, muto in release) più
/// una lista di sink — E0.8 registra quello Sentry. Un sink che lancia viene
/// isolato: il logging non deve mai essere la causa di un crash.
///
/// Regola di casa: mai un catch che ignora l'errore (parametro `_`). Sempre
/// `catch (e, st) { KiteLog.w('<tag>', '<cosa stavo facendo>', error: e, stackTrace: st); … }`
/// e poi il comportamento onesto verso l'utente (null/empty state/SnackBar).
library;

import 'dart:developer' as developer;

enum KiteLogLevel { debug, info, warning, error }

class KiteLogRecord {
  const KiteLogRecord({
    required this.level,
    required this.tag,
    required this.message,
    required this.time,
    this.error,
    this.stackTrace,
    this.forward = true,
  });

  final KiteLogLevel level;
  final String tag;
  final String message;
  final DateTime time;
  final Object? error;
  final StackTrace? stackTrace;

  /// `false` solo per gli handler globali (`CrashReporting.installGlobalHandlers`):
  /// Sentry li osserva già con le proprie integrazioni, un sink che li
  /// inoltrasse produrrebbe doppioni.
  final bool forward;
}

typedef KiteLogSink = void Function(KiteLogRecord record);

abstract final class KiteLog {
  static final List<KiteLogSink> _sinks = <KiteLogSink>[];

  static void addSink(KiteLogSink sink) => _sinks.add(sink);

  static void removeSink(KiteLogSink sink) => _sinks.remove(sink);

  static void d(String tag, String message, {Object? error, StackTrace? stackTrace, bool forward = true}) =>
      _emit(KiteLogLevel.debug, tag, message, error, stackTrace, forward);

  static void i(String tag, String message, {Object? error, StackTrace? stackTrace, bool forward = true}) =>
      _emit(KiteLogLevel.info, tag, message, error, stackTrace, forward);

  static void w(String tag, String message, {Object? error, StackTrace? stackTrace, bool forward = true}) =>
      _emit(KiteLogLevel.warning, tag, message, error, stackTrace, forward);

  static void e(String tag, String message, {Object? error, StackTrace? stackTrace, bool forward = true}) =>
      _emit(KiteLogLevel.error, tag, message, error, stackTrace, forward);

  // Livelli numerici di package:logging (FINE 500, INFO 800, WARNING 900,
  // SEVERE 1000) così DevTools li colora come si aspetta.
  static const List<int> _developerLevels = <int>[500, 800, 900, 1000];

  static void _emit(
    KiteLogLevel level,
    String tag,
    String message,
    Object? error,
    StackTrace? stackTrace,
    bool forward,
  ) {
    final KiteLogRecord record = KiteLogRecord(
      level: level,
      tag: tag,
      message: message,
      time: DateTime.now(),
      error: error,
      stackTrace: stackTrace,
      forward: forward,
    );
    developer.log(
      message,
      name: 'kite.$tag',
      level: _developerLevels[level.index],
      time: record.time,
      error: error,
      stackTrace: stackTrace,
    );
    for (final KiteLogSink sink in List<KiteLogSink>.of(_sinks)) {
      try {
        sink(record);
      } catch (sinkError, sinkStack) {
        developer.log('sink KiteLog fallito', name: 'kite.log', level: 1000, error: sinkError, stackTrace: sinkStack);
      }
    }
  }
}
