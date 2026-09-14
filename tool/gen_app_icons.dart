// Genera tutte le icone dell'app dal marchio di tool/src/icon_painter.dart.
//
// Uso: dart run tool/gen_app_icons.dart   (dalla root del repo)
//
// Idempotente: riscrive gli stessi byte. Va rieseguito solo se cambia il
// marchio; i file prodotti sono committati, così la build non dipende da
// questo script.
import 'dart:convert';
import 'dart:io';

import 'src/icon_painter.dart';

/// Catalogo iPhone-only (E11.1): idiom `iphone` + `ios-marketing`.
const List<(String size, String scale, int px)> _iosIcons =
    <(String, String, int)>[
  ('20x20', '2x', 40),
  ('20x20', '3x', 60),
  ('29x29', '1x', 29),
  ('29x29', '2x', 58),
  ('29x29', '3x', 87),
  ('40x40', '2x', 80),
  ('40x40', '3x', 120),
  ('60x60', '2x', 120),
  ('60x60', '3x', 180),
];

const Map<String, int> _androidDensities = <String, int>{
  'mdpi': 48,
  'hdpi': 72,
  'xhdpi': 96,
  'xxhdpi': 144,
  'xxxhdpi': 192,
};

const List<String> _staleIpadIcons = <String>[
  'Icon-App-20x20@1x.png',
  'Icon-App-40x40@1x.png',
  'Icon-App-76x76@1x.png',
  'Icon-App-76x76@2x.png',
  'Icon-App-83.5x83.5@2x.png',
];

void _write(String path, List<int> bytes) {
  final File f = File(path);
  f.parent.createSync(recursive: true);
  f.writeAsBytesSync(bytes);
  stdout.writeln('  ${f.path} (${bytes.length} B)');
}

void main() {
  if (!Directory('ios/Runner.xcodeproj').existsSync()) {
    stderr.writeln('Eseguire dalla root del repo.');
    exitCode = 1;
    return;
  }

  stdout.writeln('iOS AppIcon');
  const String iosDir = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
  final List<Map<String, String>> entries = <Map<String, String>>[];
  for (final (String size, String scale, int px) icon in _iosIcons) {
    final String filename = 'Icon-App-${icon.$1}@${icon.$2}.png';
    _write('$iosDir/$filename',
        kiteMarkPngBytes(size: icon.$3, fg: kSignalDark, bg: kInkDark));
    entries.add(<String, String>{
      'size': icon.$1,
      'idiom': 'iphone',
      'filename': filename,
      'scale': icon.$2,
    });
  }
  _write('$iosDir/Icon-App-1024x1024@1x.png',
      kiteMarkPngBytes(size: 1024, fg: kSignalDark, bg: kInkDark));
  entries.add(<String, String>{
    'size': '1024x1024',
    'idiom': 'ios-marketing',
    'filename': 'Icon-App-1024x1024@1x.png',
    'scale': '1x',
  });
  for (final String stale in _staleIpadIcons) {
    final File f = File('$iosDir/$stale');
    if (f.existsSync()) {
      f.deleteSync();
      stdout.writeln('  rimosso (taglia iPad): ${f.path}');
    }
  }
  _write(
    '$iosDir/Contents.json',
    utf8.encode('${const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
          'images': entries,
          'info': <String, dynamic>{'version': 1, 'author': 'kite'},
        })}\n'),
  );

  stdout.writeln('watchOS AppIcon');
  _write('ios/KiteWatch/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png',
      kiteMarkPngBytes(size: 1024, fg: kSignalDark, bg: kInkDark));

  stdout.writeln('Android mipmap (legacy, API < 26)');
  _androidDensities.forEach((String density, int px) {
    _write(
      'android/app/src/main/res/mipmap-$density/ic_launcher.png',
      kiteMarkPngBytes(
        size: px,
        fg: kSignalDark,
        bg: kInkDark,
        circleBackground: true,
        // Nel disco il rombo va rimpicciolito per non toccare il bordo.
        markFraction: 0.52,
      ),
    );
  });

  stdout.writeln('iOS LaunchImage (marchio ritagliato, fondo dal colorset)');
  const String launchDir = 'ios/Runner/Assets.xcassets/LaunchImage.imageset';
  final List<Map<String, dynamic>> launchEntries = <Map<String, dynamic>>[];
  for (final int scale in <int>[1, 2, 3]) {
    final String suffix = scale == 1 ? '' : '@${scale}x';
    // Chiaro: amber scuro (signal light) — leggibile su #F2F5F4.
    _write('$launchDir/LaunchImage$suffix.png',
        kiteMarkPngBytes(size: 96 * scale, fg: kSignalLight));
    launchEntries.add(<String, dynamic>{
      'idiom': 'universal',
      'filename': 'LaunchImage$suffix.png',
      'scale': '${scale}x',
    });
    // Scuro: signal amber, lo stesso della UI.
    _write('$launchDir/LaunchImage-Dark$suffix.png',
        kiteMarkPngBytes(size: 96 * scale, fg: kSignalDark));
    launchEntries.add(<String, dynamic>{
      'idiom': 'universal',
      'appearances': <Map<String, String>>[
        <String, String>{'appearance': 'luminosity', 'value': 'dark'},
      ],
      'filename': 'LaunchImage-Dark$suffix.png',
      'scale': '${scale}x',
    });
  }
  _write(
    '$launchDir/Contents.json',
    utf8.encode('${const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
          'images': launchEntries,
          'info': <String, dynamic>{'version': 1, 'author': 'kite'},
        })}\n'),
  );
  final File launchReadme = File('$launchDir/README.md');
  if (launchReadme.existsSync()) {
    launchReadme.deleteSync();
    stdout.writeln('  rimosso (residuo del template): ${launchReadme.path}');
  }

  stdout.writeln('Fatto.');
}
