// Configurazioni di release che vivono fuori dal codice Dart: pbxproj,
// Info.plist, gradle, config.toml, ExportOptions, script del target watch.
// Nessun test di widget le tocca; se qualcuno le rimette com'erano, il
// difetto si manifesta in review settimane dopo. Qui si rompe subito.
//
// Ogni gruppo cita l'uid del difetto che protegge.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('iPhone-only (N131)', () {
    final String pbxproj =
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    final String infoPlist = File('ios/Runner/Info.plist').readAsStringSync();

    test('nessuna configurazione dichiara la famiglia iPad', () {
      expect(
        pbxproj.contains('TARGETED_DEVICE_FAMILY = "1,2"'),
        isFalse,
        reason: 'Su iPad WCSession.isSupported() è false (AppDelegate.swift:56): '
            'nessuna sessione può arrivare. Dichiararsi nativi iPad obbliga a '
            'screenshot 13" e a un layout che la ui-spec non ha.',
      );
    });

    test('le tre config di progetto iOS dichiarano la famiglia iPhone', () {
      final int iphone =
          RegExp(r'TARGETED_DEVICE_FAMILY = 1;').allMatches(pbxproj).length;
      expect(iphone, 3, reason: 'Debug, Release e Profile a livello di progetto');
    });

    test('i target watch restano sulla famiglia 4', () {
      final int watch =
          RegExp(r'TARGETED_DEVICE_FAMILY = 4;').allMatches(pbxproj).length;
      expect(
        watch,
        6,
        reason: 'KiteWatch e KiteWatchTests, ciascuno in Debug, Release e '
            'Profile (3 + 3): entrambi i target watchOS restano su family 4, '
            'non toccati dal restringimento a iPhone del target Runner.',
      );
    });

    test('Info.plist non dichiara più le orientazioni iPad', () {
      expect(infoPlist.contains('UISupportedInterfaceOrientations~ipad'), isFalse);
      expect(infoPlist.contains('UISupportedInterfaceOrientations'), isTrue,
          reason: 'le orientazioni iPhone restano');
    });

    test('Info.plist non dichiara UIRequiresFullScreen (chiave solo iPad)', () {
      expect(infoPlist.contains('UIRequiresFullScreen'), isFalse);
    });
  });
}
