import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/remote/google_auth_config.dart';
import 'package:kite/platform/host_platform.dart';

void main() {
  test('Android: basta il server client id (il web client è l\'audience)', () {
    const GoogleAuthConfig config = GoogleAuthConfig(iosClientId: '', serverClientId: 'web-id');
    expect(config.configuredFor(KiteHostPlatform.android), isTrue);
    expect(config.configuredFor(KiteHostPlatform.ios), isFalse);
  });

  test('iOS: servono entrambi (client id iOS per il flusso, server client id per l\'audience)', () {
    const GoogleAuthConfig config = GoogleAuthConfig(iosClientId: 'ios-id', serverClientId: 'web-id');
    expect(config.configuredFor(KiteHostPlatform.ios), isTrue);
    expect(config.configuredFor(KiteHostPlatform.android), isTrue);
  });

  test('senza server client id non è mai configurata', () {
    const GoogleAuthConfig config = GoogleAuthConfig(iosClientId: 'ios-id', serverClientId: '');
    expect(config.configuredFor(KiteHostPlatform.ios), isFalse);
    expect(config.configuredFor(KiteHostPlatform.android), isFalse);
    expect(config.configuredFor(KiteHostPlatform.other), isFalse);
  });

  test('fromDefines senza --dart-define non è configurata', () {
    expect(GoogleAuthConfig.fromDefines.configuredFor(KiteHostPlatform.android), isFalse);
  });
}
