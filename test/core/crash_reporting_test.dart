import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/core/crash_reporting.dart';
import 'package:kite/core/kite_log.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('senza --dart-define SENTRY_DSN il reporting è spento', () {
    expect(CrashReporting.dsn, isEmpty);
    expect(CrashReporting.enabled, isFalse);
  });

  test('installGlobalHandlers: FlutterError → KiteLog(uncaught, forward=false) e handler precedente in catena', () {
    final FlutterExceptionHandler? original = FlutterError.onError;
    final List<FlutterErrorDetails> chained = [];
    FlutterError.onError = chained.add;
    final List<KiteLogRecord> got = [];
    void sink(KiteLogRecord r) => got.add(r);
    KiteLog.addSink(sink);
    addTearDown(() {
      FlutterError.onError = original;
      KiteLog.removeSink(sink);
    });

    CrashReporting.installGlobalHandlers();
    final FlutterErrorDetails details = FlutterErrorDetails(
      exception: StateError('boom'),
      stack: StackTrace.current,
      library: 'test',
    );
    FlutterError.onError!(details);

    expect(got, hasLength(1));
    expect(got.single.tag, 'uncaught');
    expect(got.single.level, KiteLogLevel.error);
    expect(got.single.error, isA<StateError>());
    expect(got.single.forward, isFalse);
    expect(chained.single, same(details));
  });

  test('installGlobalHandlers: PlatformDispatcher.onError → KiteLog e handled=true', () {
    final ErrorCallback? original = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = null;
    final List<KiteLogRecord> got = [];
    void sink(KiteLogRecord r) => got.add(r);
    KiteLog.addSink(sink);
    addTearDown(() {
      PlatformDispatcher.instance.onError = original;
      KiteLog.removeSink(sink);
    });

    CrashReporting.installGlobalHandlers();
    final bool handled = PlatformDispatcher.instance.onError!(const FormatException('async'), StackTrace.current);

    expect(handled, isTrue);
    expect(got.single.tag, 'uncaught');
    expect(got.single.error, isA<FormatException>());
    expect(got.single.forward, isFalse);
  });

  test('sentrySink ignora forward=false e livelli sotto warning senza lanciare', () {
    final DateTime now = DateTime.now();
    expect(
      () => CrashReporting.sentrySink(KiteLogRecord(level: KiteLogLevel.error, tag: 'uncaught', message: 'x', time: now, forward: false)),
      returnsNormally,
    );
    expect(
      () => CrashReporting.sentrySink(KiteLogRecord(level: KiteLogLevel.info, tag: 'sync', message: 'ok', time: now)),
      returnsNormally,
    );
    // Sentry non inizializzato → NoOpHub: nessun invio, nessuna eccezione.
    expect(
      () => CrashReporting.sentrySink(KiteLogRecord(level: KiteLogLevel.warning, tag: 'weather', message: 'fail', time: now, error: const FormatException('x'))),
      returnsNormally,
    );
  });

  test('run senza DSN esegue appRunner una volta e installa gli handler', () async {
    final FlutterExceptionHandler? original = FlutterError.onError;
    addTearDown(() => FlutterError.onError = original);
    int calls = 0;
    await CrashReporting.run(() async => calls++);
    expect(calls, 1);
    expect(FlutterError.onError, isNot(same(original)));
  });
}
