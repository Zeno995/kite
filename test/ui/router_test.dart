import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/ui/shell/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Solo `preferencesProvider` è sovrascritto: le rotte esercitate da questi
/// test sono tutte stub che non toccano `kiteDbProvider`/
/// `sessionRepositoryProvider`, quindi non serve un DB per verificare il
/// gate di redirect.
Widget _appWith(KitePreferences prefs) {
  return ProviderScope(
    overrides: [preferencesProvider.overrideWithValue(prefs)],
    child: Consumer(
      builder: (context, ref, _) =>
          MaterialApp.router(routerConfig: ref.watch(routerProvider)),
    ),
  );
}

void main() {
  testWidgets('redirects to onboarding when onboarding_done pref is unset', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(_appWith(KitePreferences(prefs)));
    await tester.pumpAndSettle();

    // Onboarding is real now (ui-spec §3 1.1) — step 1's H1, not the old
    // stub's `MonoLabel('OnboardingFlow')` placeholder.
    expect(find.text('What do you ride?'), findsOneWidget);
    expect(find.text('HOMESCREEN'), findsNothing);
  });

  testWidgets('goes straight to the tab shell when onboarding_done is true', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(_appWith(KitePreferences(prefs)));
    await tester.pumpAndSettle();

    expect(find.text('HOMESCREEN'), findsOneWidget);
    // Tab bar (ui-spec §2): 5 items, mono labels uppercased.
    expect(find.text('HOME'), findsOneWidget);
    expect(find.text('STATS'), findsOneWidget);
    expect(find.text('FEED'), findsOneWidget);
    expect(find.text('COACH'), findsOneWidget);
    expect(find.text('YOU'), findsOneWidget);
  });

  testWidgets('tapping a tab navigates to that branch', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(_appWith(KitePreferences(prefs)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('STATS'));
    await tester.pumpAndSettle();

    expect(find.text('HISTORYSCREEN'), findsOneWidget);
  });
}
