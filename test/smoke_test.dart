import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/data/session_repository.dart';
import 'package:kite/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    "app parte e mostra l'onboarding quando la preferenza è assente",
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final db = KiteDb(NativeDatabase.memory());
      addTearDown(db.close);
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            kiteDbProvider.overrideWithValue(db),
            sessionRepositoryProvider.overrideWithValue(SessionRepository(db)),
            preferencesProvider.overrideWithValue(KitePreferences(prefs)),
          ],
          child: const KiteApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Router redirect gate: nessuna sessione onboarding salvata → step 1
      // dell'onboarding reale (ui-spec §3 1.1).
      expect(find.text('STEP 1 OF 4'), findsOneWidget);
      expect(find.text('What do you ride?'), findsOneWidget);
    },
  );
}
