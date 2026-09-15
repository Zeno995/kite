/// Copre l'harness stesso: `localizedAppFollowingProvider` è un'interfaccia
/// dichiarata da E7.1 e usata dai task E7.2–E7.5, quindi ha un test suo invece
/// di essere garantita solo dai file che la montano.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pump_localized.dart';

class _Probe extends StatelessWidget {
  const _Probe();

  @override
  Widget build(BuildContext context) =>
      Text(AppLocalizations.of(context).loginTitle);
}

Future<KitePreferences> _prefs(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  return KitePreferences(await SharedPreferences.getInstance());
}

void main() {
  testWidgets('localizedApp resolves AppLocalizations for the given locale', (
    tester,
  ) async {
    await pumpLocalized(
      tester,
      home: const _Probe(),
      locale: const Locale('it'),
    );
    expect(
      find.text(lookupAppLocalizations(const Locale('it')).loginTitle),
      findsOneWidget,
    );
  });

  testWidgets('localizedAppFollowingProvider starts on the persisted override', (
    tester,
  ) async {
    final KitePreferences prefs = await _prefs({'pref_locale': 'it'});
    await tester.pumpWidget(
      localizedAppFollowingProvider(
        home: const _Probe(),
        overrides: [preferencesProvider.overrideWithValue(prefs)],
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(lookupAppLocalizations(const Locale('it')).loginTitle),
      findsOneWidget,
    );
  });

  testWidgets('localizedAppFollowingProvider re-resolves when localeProvider changes', (
    tester,
  ) async {
    final KitePreferences prefs = await _prefs({});
    late WidgetRef capturedRef;
    await tester.pumpWidget(
      localizedAppFollowingProvider(
        home: Consumer(
          builder: (BuildContext context, WidgetRef ref, _) {
            capturedRef = ref;
            return const _Probe();
          },
        ),
        overrides: [preferencesProvider.overrideWithValue(prefs)],
      ),
    );
    await tester.pumpAndSettle();

    final AppLocalizations en = lookupAppLocalizations(const Locale('en'));
    final AppLocalizations it = lookupAppLocalizations(const Locale('it'));
    expect(find.text(en.loginTitle), findsOneWidget);

    await capturedRef.read(localeProvider.notifier).set(const Locale('it'));
    await tester.pumpAndSettle();

    expect(find.text(it.loginTitle), findsOneWidget);
    expect(prefs.locale, 'it');
  });
}
