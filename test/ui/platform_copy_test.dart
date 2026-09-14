/// N214 — nessuna schermata promette Apple Watch, Apple Health o un
/// tracking che su questa piattaforma non esiste. I due step di onboarding
/// sono `StatelessWidget` puri: si pompano direttamente nelle due varianti
/// di `hasWatch`, senza router né database.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/ui/foundation/tokens.dart';
import 'package:kite/ui/screens/onboarding/onboarding_common.dart';
import 'package:kite/ui/screens/onboarding/step1_sport.dart';
import 'package:kite/ui/screens/onboarding/step4_permissions.dart';

import '../support/pump_localized.dart';

const KiteColors _colors = KiteColors.dark;
final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

Widget _sport({required bool hasWatch}) => SportStep(
  colors: _colors,
  hasWatch: hasWatch,
  selectedSport: 'wing',
  onSelect: (_) {},
  onContinue: () {},
);

Widget _permissions({required bool hasWatch}) => PermissionsStep(
  colors: _colors,
  hasWatch: hasWatch,
  displayName: '',
  onDisplayNameChanged: (_) {},
  onFinish: () {},
  onBack: () {},
);

void main() {
  group('Step 1 — sport (N214)', () {
    testWidgets('con il Watch: caption e nota parlano di Apple Watch', (tester) async {
      await pumpLocalized(tester, home: _sport(hasWatch: true));

      expect(find.text(_en.onboardingSportBothCaption), findsOneWidget);
      expect(find.text(_en.onboardingSportFootnote), findsOneWidget);
      expect(find.text(_en.onboardingSportFootnoteNoWatch), findsNothing);
    });

    testWidgets('senza Watch: niente "ON THE WATCH", niente "no extra sensor to buy"',
        (tester) async {
      await pumpLocalized(tester, home: _sport(hasWatch: false));

      expect(find.text(_en.onboardingSportBothCaptionNoWatch), findsOneWidget);
      expect(find.text(_en.onboardingSportFootnoteNoWatch), findsOneWidget);
      expect(find.textContaining('ON THE WATCH'), findsNothing);
      expect(find.textContaining('No extra sensor to buy'), findsNothing);
    });
  });

  group('Step 4 — permessi (N214)', () {
    testWidgets('con il Watch: le due card reali di E4.16', (tester) async {
      await pumpLocalized(tester, home: _permissions(hasWatch: true));

      expect(find.text(_en.onboardingPermissionsTitle), findsOneWidget);
      expect(find.text(_en.onboardingPermissionsHealthTitle), findsOneWidget);
      expect(find.byType(OnboardingReliabilityNote), findsOneWidget);
    });

    testWidgets('senza Watch: nessun consenso ad Apple Health, nessuna promessa di registrazione',
        (tester) async {
      await pumpLocalized(tester, home: _permissions(hasWatch: false));

      expect(find.text(_en.onboardingPermissionsTitleNoWatch), findsOneWidget);
      expect(find.text(_en.onboardingPermissionsNoWatchCardTitle), findsOneWidget);
      expect(find.textContaining('Apple Health'), findsNothing);
      expect(find.textContaining('Location'), findsNothing);
      // "Sessions record on-device and sync later" è falso dove non si
      // registra nulla.
      expect(find.byType(OnboardingReliabilityNote), findsNothing);
      // Il campo nome resta: serve alla community, che su Android funziona.
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('il bottone finale c\'è in entrambe le varianti', (tester) async {
      for (final bool hasWatch in <bool>[true, false]) {
        await pumpLocalized(tester, home: _permissions(hasWatch: hasWatch));
        // KitePrimaryButton uppercase il proprio label (KiteText.uppercase).
        expect(find.text(_en.onboardingPermissionsFinish.toUpperCase()), findsOneWidget,
            reason: 'hasWatch=$hasWatch');
      }
    });
  });

  group('Nessuna sorgente sessione hardcoded (N214, regressione su E5.8)', () {
    test('session_detail_screen non etichetta più ogni sessione "WATCH ULTRA"', () {
      final String source =
          File('lib/ui/screens/session/session_detail_screen.dart').readAsStringSync();
      expect(source.contains("'WATCH ULTRA'"), isFalse,
          reason: 'la sorgente arriva da Sessions.deviceModel (E5.8), non da '
              'un letterale: una sessione registrata da un altro device non '
              'può dichiararsi Watch Ultra');
    });
  });
}
