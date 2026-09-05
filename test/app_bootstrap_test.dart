import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/app_bootstrap.dart';
import 'package:kite/ui/screens/misconfigured_build_screen.dart';

void main() {
  group('resolveBackendMode (A46)', () {
    test('define presenti → configured, in debug e in release', () {
      expect(resolveBackendMode(configured: true, releaseMode: false), BackendMode.configured);
      expect(resolveBackendMode(configured: true, releaseMode: true), BackendMode.configured);
    });

    test('nessun define in debug → devOffline (tracking senza login, spec §8)', () {
      expect(resolveBackendMode(configured: false, releaseMode: false), BackendMode.devOffline);
    });

    test('nessun define in release → releaseMisconfigured (build da non distribuire)', () {
      expect(resolveBackendMode(configured: false, releaseMode: true), BackendMode.releaseMisconfigured);
    });

    test('suite di test: nessun define e non release → devOffline', () {
      expect(currentBackendMode, BackendMode.devOffline);
    });
  });

  testWidgets('MisconfiguredBuildApp: titolo, causa e comando di rebuild, nessuna tab bar', (tester) async {
    await tester.pumpWidget(const MisconfiguredBuildApp());
    await tester.pumpAndSettle();
    expect(find.text(MisconfiguredBuildApp.title), findsOneWidget);
    expect(find.textContaining('SUPABASE_URL'), findsOneWidget);
    expect(find.textContaining('dart-define-from-file=.env.app'), findsOneWidget);
    expect(find.byType(BottomNavigationBar), findsNothing);
  });
}
