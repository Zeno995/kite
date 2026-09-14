// I file di icona effettivamente su disco. Il difetto che questi test
// impediscono di tornare (N33/N212) è esattamente questo: i PNG del
// template Flutter, con il loro md5 noto, che passano ogni build e fanno
// rifiutare la submission per placeholder artwork (App Store 2.3.8/4.0).
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../../tool/src/icon_painter.dart';

/// md5 dei placeholder del template Flutter, misurati sul repo il 2026-09-05.
const String kFlutterIosTemplateMd5 = 'c785f8932297af4acd5f5ccb7630f01c';
const String kFlutterAndroidXxxhdpiTemplateMd5 = '57838d52c318faff743130c3fcfae0c6';

String _md5(String path) => md5.convert(File(path).readAsBytesSync()).toString();

String _md5Bytes(List<int> bytes) => md5.convert(bytes).toString();

img.Image _decode(String path) {
  final img.Image? decoded = img.decodePng(File(path).readAsBytesSync());
  expect(decoded, isNotNull, reason: '$path non è un PNG valido');
  return decoded!;
}

void main() {
  group('AppIcon iOS (N33)', () {
    const String dir = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
    final Map<String, dynamic> contents = jsonDecode(
      File('$dir/Contents.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final List<dynamic> images = contents['images'] as List<dynamic>;

    test('nessun idiom iPad nel catalogo (l\'app è iPhone-only, N131)', () {
      expect(images.map((dynamic e) => (e as Map<String, dynamic>)['idiom']).toSet(),
          {'iphone', 'ios-marketing'});
    });

    test('ogni voce del catalogo ha un file della taglia dichiarata', () {
      for (final dynamic entry in images) {
        final Map<String, dynamic> e = entry as Map<String, dynamic>;
        final String filename = e['filename'] as String;
        final double base = double.parse((e['size'] as String).split('x').first);
        final int scale = int.parse((e['scale'] as String).replaceAll('x', ''));
        final int px = (base * scale).round();
        final img.Image icon = _decode('$dir/$filename');
        expect(icon.width, px, reason: filename);
        expect(icon.height, px, reason: filename);
      }
    });

    test('le taglie iPad non sono più su disco', () {
      for (final String stale in <String>[
        'Icon-App-20x20@1x.png',
        'Icon-App-40x40@1x.png',
        'Icon-App-76x76@1x.png',
        'Icon-App-76x76@2x.png',
        'Icon-App-83.5x83.5@2x.png',
      ]) {
        expect(File('$dir/$stale').existsSync(), isFalse, reason: stale);
      }
    });

    test('l\'icona 1024 non è il placeholder Flutter', () {
      expect(_md5('$dir/Icon-App-1024x1024@1x.png'),
          isNot(kFlutterIosTemplateMd5));
    });

    // Senza questo, un\'icona piatta o rimasta indietro di una modifica al
    // painter passerebbe tutti i controlli di taglia e md5-≠-placeholder.
    test('ogni PNG su disco è byte per byte quello che il generatore produce '
        'oggi (rieseguire dart run tool/gen_app_icons.dart)', () {
      for (final dynamic entry in images) {
        final Map<String, dynamic> e = entry as Map<String, dynamic>;
        final String filename = e['filename'] as String;
        final double base = double.parse((e['size'] as String).split('x').first);
        final int scale = int.parse((e['scale'] as String).replaceAll('x', ''));
        final int px = (base * scale).round();
        expect(
          _md5('$dir/$filename'),
          _md5Bytes(kiteMarkPngBytes(size: px, fg: kSignalDark, bg: kInkDark)),
          reason: filename,
        );
      }
    });

    test('l\'icona 1024 non ha canale alpha (ITMS-90717)', () {
      expect(_decode('$dir/Icon-App-1024x1024@1x.png').numChannels, 3);
    });
  });

  group('AppIcon watchOS (N33)', () {
    const String path =
        'ios/KiteWatch/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png';

    test('è 1024×1024, opaca e non è il placeholder Flutter', () {
      final img.Image icon = _decode(path);
      expect(icon.width, 1024);
      expect(icon.height, 1024);
      expect(icon.numChannels, 3);
      expect(_md5(path), isNot(kFlutterIosTemplateMd5));
    });

    test('è byte per byte quella che il generatore produce oggi', () {
      expect(
        _md5(path),
        _md5Bytes(kiteMarkPngBytes(size: 1024, fg: kSignalDark, bg: kInkDark)),
      );
    });
  });

  group('Icona Android (N212)', () {
    const String res = 'android/app/src/main/res';
    const Map<String, int> densities = <String, int>{
      'mdpi': 48,
      'hdpi': 72,
      'xhdpi': 96,
      'xxhdpi': 144,
      'xxxhdpi': 192,
    };

    test('i mipmap legacy hanno la taglia giusta e non sono il template', () {
      densities.forEach((String density, int px) {
        final String path = '$res/mipmap-$density/ic_launcher.png';
        final img.Image icon = _decode(path);
        expect(icon.width, px, reason: density);
        expect(icon.height, px, reason: density);
      });
      expect(_md5('$res/mipmap-xxxhdpi/ic_launcher.png'),
          isNot(kFlutterAndroidXxxhdpiTemplateMd5));
    });

    test('ogni mipmap è byte per byte quello che il generatore produce oggi',
        () {
      densities.forEach((String density, int px) {
        expect(
          _md5('$res/mipmap-$density/ic_launcher.png'),
          _md5Bytes(kiteMarkPngBytes(
            size: px,
            fg: kSignalDark,
            bg: kInkDark,
            circleBackground: true,
            markFraction: 0.52,
          )),
          reason: density,
        );
      });
    });

    test('esiste l\'adaptive icon con foreground, background e monochrome', () {
      final String xml =
          File('$res/mipmap-anydpi-v26/ic_launcher.xml').readAsStringSync();
      expect(xml, contains('<adaptive-icon'));
      expect(xml, contains('@color/ic_launcher_background'));
      expect(xml, contains('@drawable/ic_launcher_foreground'));
      expect(xml, contains('@drawable/ic_launcher_monochrome'),
          reason: 'icona temata Android 13+');
    });

    test('il foreground vettoriale sta nella safe zone 66/108 dp', () {
      final String xml =
          File('$res/drawable/ic_launcher_foreground.xml').readAsStringSync();
      expect(xml, contains('android:viewportWidth="108"'));
      expect(xml, contains('android:viewportHeight="108"'));
      // Il rombo non deve uscire dai 21 dp di margine per lato.
      final Iterable<RegExpMatch> coords =
          RegExp(r'[ML](\d+(?:\.\d+)?),(\d+(?:\.\d+)?)').allMatches(xml);
      expect(coords, isNotEmpty);
      for (final RegExpMatch m in coords) {
        for (final String v in <String>[m.group(1)!, m.group(2)!]) {
          expect(double.parse(v), inInclusiveRange(21, 87));
        }
      }
    });

    test('il colore di sfondo dell\'adaptive icon è bg.ink', () {
      final String colors =
          File('$res/values/colors.xml').readAsStringSync();
      expect(colors, contains('name="ic_launcher_background"'));
      expect(colors, contains('#0B0F12'));
    });
  });

  group('LaunchImage (N135)', () {
    const String dir = 'ios/Runner/Assets.xcassets/LaunchImage.imageset';
    final Map<String, dynamic> contents =
        jsonDecode(File('$dir/Contents.json').readAsStringSync())
            as Map<String, dynamic>;
    final List<dynamic> images = contents['images'] as List<dynamic>;

    test('sei voci: tre scale × due apparenze', () {
      expect(images, hasLength(6));
      final int dark = images
          .where((dynamic e) =>
              ((e as Map<String, dynamic>)['appearances'] as List<dynamic>?) != null)
          .length;
      expect(dark, 3);
    });

    test('ogni file esiste, ha il canale alpha e la taglia della sua scala', () {
      for (final dynamic entry in images) {
        final Map<String, dynamic> e = entry as Map<String, dynamic>;
        final String filename = e['filename'] as String;
        final int scale = int.parse((e['scale'] as String).replaceAll('x', ''));
        final img.Image image = _decode('$dir/$filename');
        expect(image.width, 96 * scale, reason: filename);
        expect(image.numChannels, 4, reason: '$filename: il marchio è ritagliato');
        expect(image.getPixel(0, 0).a.round(), 0, reason: filename);
      }
    });

    test('non sono più i placeholder 1×1 da 68 byte', () {
      for (final dynamic entry in images) {
        final String filename =
            (entry as Map<String, dynamic>)['filename'] as String;
        expect(File('$dir/$filename').lengthSync(), greaterThan(200),
            reason: filename);
      }
    });
  });
}
