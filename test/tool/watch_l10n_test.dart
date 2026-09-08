// Static check that every SwiftUI `Text("...")` / `label: "..."` literal in
// the watch views is a key of Localizable.xcstrings with both it and en
// translations. No xcodebuild here (Step 4).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final RegExp _textLiteral = RegExp(r'(?:Text\(|label:\s*)"([^"\\]+)"');

void main() {
  final Map<String, dynamic> catalog =
      jsonDecode(File('ios/KiteWatch/Localizable.xcstrings').readAsStringSync()) as Map<String, dynamic>;
  final Map<String, dynamic> strings = catalog['strings'] as Map<String, dynamic>;

  test('catalog is it+en with sourceLanguage en', () {
    expect(catalog['sourceLanguage'], 'en');
    for (final MapEntry<String, dynamic> e in strings.entries) {
      final Map<String, dynamic> localizations =
          (e.value as Map<String, dynamic>)['localizations'] as Map<String, dynamic>;
      expect(localizations.keys.toSet(), {'en', 'it'}, reason: e.key);
      for (final String lang in ['en', 'it']) {
        final String value =
            ((localizations[lang] as Map)['stringUnit'] as Map)['value'] as String;
        expect(value.trim(), isNotEmpty, reason: '${e.key}.$lang');
      }
    }
  });

  test('every Text/label literal in Views/ is a catalog key', () {
    final List<String> missing = [];
    for (final File f in Directory('ios/KiteWatch/Views').listSync().whereType<File>()) {
      for (final RegExpMatch m in _textLiteral.allMatches(f.readAsStringSync())) {
        final String key = m.group(1)!;
        if (!strings.containsKey(key)) missing.add('${f.path}: "$key"');
      }
    }
    expect(missing, isEmpty, reason: missing.join('\n'));
  });

  test('no untranslated Italian/English words remain as literals', () {
    for (final File f in Directory('ios/KiteWatch/Views').listSync().whereType<File>()) {
      final String src = f.readAsStringSync();
      for (final String word in ['"nodi"', '"durata"', '"Stop"', '"Start"', '"Sessione conclusa"', '"Fine"', '"Salti"']) {
        expect(src, isNot(contains(word)), reason: '${f.path} still has $word');
      }
    }
  });
}
