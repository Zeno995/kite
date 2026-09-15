/// Crash reporting (spec §4.4: Sentry free tier) + handler globali (N191).
///
/// Tre livelli, dal più basso:
/// 1. [installGlobalHandlers]: `FlutterError.onError` e
///    `PlatformDispatcher.onError` passano da [KiteLog] con tag `uncaught`
///    (e `forward: false`: Sentry li vede già con le proprie integrazioni).
///    Funziona anche senza DSN — in `flutter run` gli errori arrivano in
///    console strutturati, in release almeno non spariscono nel nulla.
/// 2. [sentrySink]: ogni `KiteLog.w/e` con `error` diventa un evento Sentry
///    (un `catch (e, st)` onesto è esattamente ciò che vogliamo vedere in
///    produzione, non solo i crash). Senza init è un no-op (`NoOpHub`).
/// 3. [run]: `SentryFlutter.init` con `appRunner`, solo se `SENTRY_DSN` è
///    nei `--dart-define` (`tool/gen_env_app.sh` lo copia da `.env`).
///
/// Privacy: `sendDefaultPii = false`, niente screenshot né view hierarchy —
/// stessa linea del coach (spec §4.4: mai PII a terzi).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'kite_log.dart';

abstract final class CrashReporting {
  static const String dsn = String.fromEnvironment('SENTRY_DSN');

  static bool get enabled => dsn.isNotEmpty;

  static void installGlobalHandlers() {
    final FlutterExceptionHandler? previousFlutterHandler = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      KiteLog.e(
        'uncaught',
        'FlutterError: ${details.exceptionAsString()}',
        error: details.exception,
        stackTrace: details.stack,
        forward: false,
      );
      previousFlutterHandler?.call(details);
    };

    final ErrorCallback? previousPlatformHandler = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      KiteLog.e('uncaught', 'errore asincrono non gestito', error: error, stackTrace: stack, forward: false);
      return previousPlatformHandler?.call(error, stack) ?? true;
    };
  }

  static void sentrySink(KiteLogRecord record) {
    if (!record.forward || record.level.index < KiteLogLevel.warning.index) return;
    final SentryLevel level = record.level == KiteLogLevel.error ? SentryLevel.error : SentryLevel.warning;
    if (record.error != null) {
      unawaited(
        Sentry.captureException(
          record.error,
          stackTrace: record.stackTrace,
          withScope: (Scope scope) {
            scope.level = level;
            unawaited(scope.setTag('kite.tag', record.tag));
            unawaited(Future.value(scope.setContexts('kite', <String, String>{'message': record.message})));
          },
        ),
      );
    } else {
      unawaited(Sentry.captureMessage('${record.tag}: ${record.message}', level: level));
    }
  }

  /// Sostituisce `runApp` diretto in `main()`. [appRunner] fa tutto il
  /// bootstrap (Supabase, DB, `runApp`), così anche un'eccezione durante
  /// l'inizializzazione finisce nel report.
  static Future<void> run(FutureOr<void> Function() appRunner) async {
    installGlobalHandlers();
    KiteLog.addSink(sentrySink);
    if (!enabled) {
      await appRunner();
      return;
    }
    await SentryFlutter.init(
      (SentryFlutterOptions options) {
        options.dsn = dsn;
        options.environment = kReleaseMode ? 'release' : 'debug';
        options.sendDefaultPii = false;
        options.attachScreenshot = false;
        // ignore: experimental_member_use
        options.attachViewHierarchy = false;
        options.tracesSampleRate = 0;
        options.enableAutoSessionTracking = true;
      },
      appRunner: appRunner,
    );
  }
}
