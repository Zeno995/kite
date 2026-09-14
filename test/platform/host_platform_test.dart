import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/platform/host_platform.dart';

void main() {
  test('hostPlatformFromTarget mappa iOS/Android e collassa il resto su other', () {
    expect(hostPlatformFromTarget(TargetPlatform.iOS), KiteHostPlatform.ios);
    expect(hostPlatformFromTarget(TargetPlatform.android), KiteHostPlatform.android);
    expect(hostPlatformFromTarget(TargetPlatform.macOS), KiteHostPlatform.other);
    expect(hostPlatformFromTarget(TargetPlatform.linux), KiteHostPlatform.other);
  });

  test('solo iOS ha una sorgente di sessioni (N209)', () {
    // L'unico produttore di sessioni è il MethodChannel kite/watch_sync,
    // implementato solo in ios/Runner/AppDelegate.swift. Finché non esiste
    // un secondo produttore questa tabella è la verità dell'app.
    expect(KiteHostPlatform.ios.hasSessionSource, isTrue);
    expect(KiteHostPlatform.android.hasSessionSource, isFalse);
    expect(KiteHostPlatform.other.hasSessionSource, isFalse);
  });

  test('isIos/isAndroid sono mutuamente esclusivi', () {
    expect(KiteHostPlatform.ios.isIos, isTrue);
    expect(KiteHostPlatform.ios.isAndroid, isFalse);
    expect(KiteHostPlatform.android.isAndroid, isTrue);
    expect(KiteHostPlatform.android.isIos, isFalse);
    expect(KiteHostPlatform.other.isIos, isFalse);
    expect(KiteHostPlatform.other.isAndroid, isFalse);
  });
}
