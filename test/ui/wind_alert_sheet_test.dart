import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/alerts/wind_alert_repository.dart';
import 'package:kite/data/push/push_repository.dart';
import 'package:kite/data/remote/auth_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/platform/push_notifications.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/screens/spot/wind_alert_sheet.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeWindAlertApi implements WindAlertApi {
  final List<Map<String, dynamic>> upserts = [];

  @override
  Future<List<Map<String, dynamic>>> fetchAll(String userId) async => const [];

  @override
  Future<Map<String, dynamic>> upsert(Map<String, dynamic> row) async {
    upserts.add(row);
    return {...row, 'id': 'a1'};
  }

  @override
  Future<void> delete(String id) async {}
}

class _FakeDeviceTokenApi implements DeviceTokenApi {
  final List<String> tokens = [];

  @override
  Future<void> upsert({
    required String userId,
    required String token,
    required String platform,
    required String environment,
  }) async => tokens.add(token);

  @override
  Future<void> delete(String token) async => tokens.remove(token);
}

class _FakeAuthClient implements AuthClient {
  @override
  User? get currentUser => User(
    id: 'u1',
    appMetadata: const {},
    userMetadata: const {},
    aud: 'authenticated',
    createdAt: '2026-09-01T00:00:00.000Z',
  );

  @override
  Stream<AuthState> get onAuthStateChange => Stream.value(
    AuthState(
      AuthChangeEvent.signedIn,
      Session(accessToken: 't', tokenType: 'bearer', user: currentUser!),
    ),
  );

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? accessToken,
    String? nonce,
  }) => throw UnimplementedError();

  @override
  Future<void> signOut() async {}
}

/// Il ramo "già loggato" di `ensureSignedIn` legge `isSignedInProvider`, che
/// è derivato da `authUserProvider`: uno `StreamProvider` è in
/// `AsyncLoading` finché nessuno lo ascolta abbastanza a lungo da ricevere
/// il primo evento. Il `ref.watch(authUserProvider)` nel builder lo tiene
/// vivo dal primo frame, così al momento del tap lo stato auth è già quello
/// reale (stesso espediente di `test/ui/coach_consent_test.dart`).
Widget _host(List<Override> overrides, {Locale locale = const Locale('en')}) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    theme: kiteDarkTheme,
    // Delegate veri: da questa review lo sheet legge la sua copy dall'ARB.
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Consumer(
      builder: (BuildContext context, WidgetRef ref, Widget? child) {
        ref.watch(authUserProvider);
        return Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showWindAlertSheet(
                context,
                ref,
                spotId: 'spot-1',
                spotName: 'Lo Stagnone',
              ),
              child: const Text('apri'),
            ),
          ),
        );
      },
    ),
  ),
);

void main() {
  testWidgets('salvando un alert si chiede il permesso push e si scrive la soglia', (tester) async {
    final _FakeWindAlertApi api = _FakeWindAlertApi();
    final FakePushNotifications push = FakePushNotifications(
      registration: const PushRegistration(
        permission: PushPermission.granted,
        token: 'abc',
        environment: 'sandbox',
      ),
    );

    await tester.pumpWidget(
      _host([
        authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient())),
        windAlertApiProvider.overrideWithValue(api),
        pushNotificationsProvider.overrideWithValue(push),
        deviceTokenApiProvider.overrideWithValue(_FakeDeviceTokenApi()),
      ]),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();

    expect(find.text('Alert me at Lo Stagnone'), findsOneWidget);
    expect(find.text('18 KT'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('wind-alert-plus')));
    await tester.pumpAndSettle();
    expect(find.text('19 KT'), findsOneWidget);

    // Lo sheet è più alto della superficie di test (16 chip di direzione a
    // 48px): scorre, quindi il bottone va portato in vista come farebbe un
    // dito su un telefono piccolo.
    await tester.ensureVisible(find.text('TURN ON'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('TURN ON'));
    await tester.pumpAndSettle();

    expect(push.requestCount, 1);
    expect(api.upserts.single['min_kn'], 19);
    expect(api.upserts.single['spot_id'], 'spot-1');
  });

  testWidgets('permesso negato: lo dice, e non finge di aver attivato nulla', (tester) async {
    final _FakeWindAlertApi api = _FakeWindAlertApi();
    final FakePushNotifications push = FakePushNotifications(
      registration: const PushRegistration(
        permission: PushPermission.denied,
        token: null,
        environment: 'sandbox',
      ),
    );

    await tester.pumpWidget(
      _host([
        authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient())),
        windAlertApiProvider.overrideWithValue(api),
        pushNotificationsProvider.overrideWithValue(push),
        deviceTokenApiProvider.overrideWithValue(_FakeDeviceTokenApi()),
      ]),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('TURN ON'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('TURN ON'));
    await tester.pumpAndSettle();

    expect(
      find.text('Notifications are turned off for Kite in iOS Settings.'),
      findsOneWidget,
    );
    expect(api.upserts, isEmpty);
  });

  // Review finale, rilievo 3: titolo, soglia, direzioni e i due bottoni
  // stavano in costanti italiane dentro il file e restavano italiani con
  // l'app in inglese. Ora vengono dall'ARB: lo sheet si fa dire entrambe le
  // lingue.
  testWidgets('con l\'app in italiano lo sheet parla italiano', (tester) async {
    await tester.pumpWidget(
      _host(
        [
          authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient())),
          windAlertApiProvider.overrideWithValue(_FakeWindAlertApi()),
          pushNotificationsProvider.overrideWithValue(
            FakePushNotifications(
              registration: const PushRegistration(
                permission: PushPermission.granted,
                token: 'abc',
                environment: 'sandbox',
              ),
            ),
          ),
          deviceTokenApiProvider.overrideWithValue(_FakeDeviceTokenApi()),
        ],
        locale: const Locale('it'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();

    expect(find.text('Avvisami a Lo Stagnone'), findsOneWidget);
    expect(find.text('SOGLIA'), findsOneWidget);
    expect(find.text('DIREZIONI (VUOTO = TUTTE)'), findsOneWidget);
    expect(find.text('ATTIVA'), findsOneWidget);
  });
}
