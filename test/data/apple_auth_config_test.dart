import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/remote/apple_auth_config.dart';
import 'package:kite/data/remote/supabase_env.dart';

void main() {
  group('supabaseAppleCallbackUri', () {
    test('deriva il callback dal solo SUPABASE_URL', () {
      expect(
        supabaseAppleCallbackUri('https://xwjmljzunlhhexthtsuf.supabase.co'),
        Uri.parse('https://xwjmljzunlhhexthtsuf.supabase.co/auth/v1/callback'),
      );
      expect(
        supabaseAppleCallbackUri('https://xwjmljzunlhhexthtsuf.supabase.co/'),
        Uri.parse('https://xwjmljzunlhhexthtsuf.supabase.co/auth/v1/callback'),
      );
    });

    test('url vuoto o non https → null (Apple rifiuta un redirect non https)', () {
      expect(supabaseAppleCallbackUri(''), isNull);
      expect(supabaseAppleCallbackUri('non-un-url'), isNull);
      expect(supabaseAppleCallbackUri('http://localhost:54321'), isNull);
    });
  });

  group('AppleAuthConfig', () {
    const SupabaseEnv env = SupabaseEnv(
      url: 'https://xwjmljzunlhhexthtsuf.supabase.co',
      anonKey: 'anon',
    );

    test('configured solo con service id E callback', () {
      final AppleAuthConfig ok = AppleAuthConfig(
        serviceId: 'com.enzocorsiero.kite.web',
        callbackUri: supabaseAppleCallbackUri(env.url),
      );
      expect(ok.configured, isTrue);
      expect(ok.webOptions?.clientId, 'com.enzocorsiero.kite.web');
      expect(ok.webOptions?.redirectUri.path, '/auth/v1/callback');

      const AppleAuthConfig noServiceId = AppleAuthConfig(serviceId: '', callbackUri: null);
      expect(noServiceId.configured, isFalse);
      expect(noServiceId.webOptions, isNull);

      final AppleAuthConfig noCallback = AppleAuthConfig(
        serviceId: 'com.enzocorsiero.kite.web',
        callbackUri: null,
      );
      expect(noCallback.configured, isFalse);
    });

    test('fromEnv senza define APPLE_SERVICE_ID non è configurata', () {
      // I test girano senza --dart-define: è esattamente lo scenario
      // "build Android non configurata" che il gating deve reggere.
      expect(AppleAuthConfig.fromEnv(env).configured, isFalse);
    });
  });
}
