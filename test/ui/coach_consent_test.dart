import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/coach/coach_repository.dart';
import 'package:kite/data/remote/supabase_providers.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/screens/coach/coach_consent_sheet.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeCoachApi implements CoachApi {
  Map<String, dynamic>? consentRow;
  final List<bool> writes = <bool>[];

  @override
  Future<Map<String, dynamic>> invokeCoach(Map<String, dynamic> body) async =>
      throw UnimplementedError();

  @override
  Future<Map<String, dynamic>?> fetchConsent(String userId) async => consentRow;

  @override
  Future<void> writeConsent({required String userId, required bool granted}) async {
    writes.add(granted);
    consentRow = <String, dynamic>{
      'opted_in_at': '2026-09-05T10:00:00.000Z',
      'revoked_at': granted ? null : '2026-09-05T11:00:00.000Z',
    };
  }
}

/// Il consenso è per-utente (`coach_consent.user_id`): senza un utente
/// autenticato non c'è nulla da scrivere, quindi la sheet va esercitata da
/// loggati — stesso override usato da `profile_paywall_test.dart`.
final User _signedInUser = User(
  id: 'u1',
  appMetadata: const <String, dynamic>{},
  userMetadata: const <String, dynamic>{},
  aud: 'authenticated',
  createdAt: '2026-08-04T00:00:00.000Z',
);

Widget _app(_FakeCoachApi api, void Function(bool) onResult) {
  return ProviderScope(
    overrides: [
      coachApiProvider.overrideWithValue(api),
      authUserProvider.overrideWith((ref) => Stream<User?>.value(_signedInUser)),
    ],
    child: MaterialApp(
      theme: kiteDarkTheme,
      home: Consumer(
        builder: (BuildContext context, WidgetRef ref, Widget? _) {
          // Come nelle schermate reali, che mostrano il Coach solo da
          // loggati: lo stato auth è già osservato quando si apre la sheet.
          ref.watch(authUserProvider);
          return Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  onResult(await showCoachConsentSheet(context, ref));
                },
                child: const Text('apri'),
              ),
            ),
          );
        },
      ),
    ),
  );
}

void main() {
  testWidgets('la sheet dichiara DeepSeek, la Cina e cosa non esce mai dal telefono', (tester) async {
    final _FakeCoachApi api = _FakeCoachApi();
    late bool granted;

    await tester.pumpWidget(_app(api, (bool v) => granted = v));
    await tester.pumpAndSettle();

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();

    expect(find.text(kCoachDisclosureTitle), findsOneWidget);
    expect(find.textContaining('DeepSeek'), findsWidgets);
    expect(find.textContaining('Cina'), findsWidgets);
    expect(find.textContaining('mai nome, email'), findsWidgets);
    expect(find.text('ATTIVA IL COACH'), findsOneWidget);
    expect(find.text('NON ORA'), findsOneWidget);

    await tester.tap(find.text('ATTIVA IL COACH'));
    await tester.pumpAndSettle();

    expect(api.writes, [true]);
    expect(granted, isTrue);
  });

  testWidgets('NON ORA non scrive alcun consenso', (tester) async {
    final _FakeCoachApi api = _FakeCoachApi();
    late bool granted;

    await tester.pumpWidget(_app(api, (bool v) => granted = v));
    await tester.pumpAndSettle();

    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('NON ORA'));
    await tester.pumpAndSettle();

    expect(api.writes, isEmpty);
    expect(granted, isFalse);
  });
}
