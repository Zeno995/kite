// Static checks on the iOS localization files — no xcodebuild here (that's
// Step 4). Parses `.strings` with a regex good enough for our flat
// `"KEY" = "value";` files.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final RegExp _entry = RegExp(r'^\s*"([^"]+)"\s*=\s*"(.*)";\s*$', multiLine: true);

Map<String, String> _strings(String path) {
  final File f = File(path);
  expect(f.existsSync(), isTrue, reason: '$path missing');
  return {for (final m in _entry.allMatches(f.readAsStringSync())) m.group(1)!: m.group(2)!};
}

const List<String> _runnerKeys = [
  'NSHealthShareUsageDescription',
  'NSHealthUpdateUsageDescription',
  'NSLocationWhenInUseUsageDescription',
  'NSPhotoLibraryUsageDescription',
];
const List<String> _watchKeys = [
  'NSHealthShareUsageDescription',
  'NSHealthUpdateUsageDescription',
  'NSLocationWhenInUseUsageDescription',
  'NSMotionUsageDescription',
];

void main() {
  for (final (String target, List<String> keys) in [('Runner', _runnerKeys), ('KiteWatch', _watchKeys)]) {
    group('$target InfoPlist.strings', () {
      test('en and it exist with the same keys, all usage descriptions present', () {
        final Map<String, String> en = _strings('ios/$target/en.lproj/InfoPlist.strings');
        final Map<String, String> it = _strings('ios/$target/it.lproj/InfoPlist.strings');
        expect(en.keys.toSet(), it.keys.toSet());
        expect(en.keys.toSet(), containsAll(keys));
        for (final String k in keys) {
          expect(en[k]!.trim(), isNotEmpty);
          expect(it[k]!.trim(), isNotEmpty);
          expect(it[k], isNot(en[k]), reason: '$k not translated');
        }
      });
    });
  }

  test('Runner Info.plist declares CFBundleLocalizations en+it', () {
    final String plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(plist, contains('<key>CFBundleLocalizations</key>'));
    expect(plist, contains('<string>en</string>'));
    expect(plist, contains('<string>it</string>'));
  });

  test('pbxproj knows the it region and ships the .strings in both targets', () {
    final String pbx = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    expect(pbx, contains(RegExp(r'knownRegions = \(\s*en,\s*it,\s*Base,\s*\);')));
    expect(RegExp(r'/\* InfoPlist\.strings in Resources \*/').allMatches(pbx).length, greaterThanOrEqualTo(2));
    expect(pbx, contains('it.lproj/InfoPlist.strings'));
  });
}
