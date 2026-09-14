// Configurazioni di release che vivono fuori dal codice Dart: pbxproj,
// Info.plist, gradle, config.toml, ExportOptions, script del target watch.
// Nessun test di widget le tocca; se qualcuno le rimette com'erano, il
// difetto si manifesta in review settimane dopo. Qui si rompe subito.
//
// Ogni gruppo cita l'uid del difetto che protegge.
import 'dart:convert';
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

  group('Launch screen (N135)', () {
    final String storyboard =
        File('ios/Runner/Base.lproj/LaunchScreen.storyboard').readAsStringSync();

    test('lo storyboard non ha più il fondo bianco del template', () {
      expect(storyboard.contains('red="1" green="1" blue="1"'), isFalse,
          reason: 'in dark mode era un flash bianco prima della UI ink');
    });

    test('lo storyboard usa il named color adattivo LaunchBackground', () {
      expect(storyboard, contains('name="LaunchBackground"'));
      expect(storyboard, contains('<namedColor name="LaunchBackground">'));
    });

    test('il colorset esiste con una variante scura pari a bg.ink', () {
      final Map<String, dynamic> colorset = jsonDecode(
        File('ios/Runner/Assets.xcassets/LaunchBackground.colorset/Contents.json')
            .readAsStringSync(),
      ) as Map<String, dynamic>;
      final List<dynamic> colors = colorset['colors'] as List<dynamic>;
      expect(colors, hasLength(2), reason: 'any + dark');

      final Map<String, dynamic> dark = colors.firstWhere((dynamic c) =>
          ((c as Map<String, dynamic>)['appearances'] as List<dynamic>?) != null)
          as Map<String, dynamic>;
      final Map<String, dynamic> components =
          ((dark['color'] as Map<String, dynamic>)['components'])
              as Map<String, dynamic>;
      expect(components['red'], '0x0B');
      expect(components['green'], '0x0F');
      expect(components['blue'], '0x12');
    });

    test('il README del template non è più nell\'imageset', () {
      expect(
        File('ios/Runner/Assets.xcassets/LaunchImage.imageset/README.md')
            .existsSync(),
        isFalse,
      );
    });

    test('Android: lo splash non è più bianco fisso', () {
      for (final String path in <String>[
        'android/app/src/main/res/drawable/launch_background.xml',
        'android/app/src/main/res/drawable-v21/launch_background.xml',
      ]) {
        final String xml = File(path).readAsStringSync();
        expect(xml.contains('@android:color/white'), isFalse, reason: path);
        expect(xml, contains('@color/splash_background'), reason: path);
      }
    });

    test('Android 12+: splash di sistema con il marchio, non il logo Flutter', () {
      for (final String path in <String>[
        'android/app/src/main/res/values-v31/styles.xml',
        'android/app/src/main/res/values-night-v31/styles.xml',
      ]) {
        final String xml = File(path).readAsStringSync();
        expect(xml, contains('android:windowSplashScreenBackground'), reason: path);
        expect(xml, contains('@drawable/ic_launcher_foreground'), reason: path);
      }
    });

    test('splash_background è definito per chiaro e scuro', () {
      expect(File('android/app/src/main/res/values/colors.xml').readAsStringSync(),
          contains('name="splash_background"'));
      final String night = File('android/app/src/main/res/values-night/colors.xml')
          .readAsStringSync();
      expect(night, contains('name="splash_background"'));
      expect(night, contains('#0B0F12'));
    });
  });
}
