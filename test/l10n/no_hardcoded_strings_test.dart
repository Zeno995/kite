import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Copy-shaped string literals in the UI layer: a `Text(`/`MonoLabel(`/
/// `label:`/`hintText:`/`title:`/`subtitle:`/`trailingText:`/`content: Text(`
/// argument that starts with a quote and contains at least two consecutive
/// letters. Interpolations of already-localized values (`'$spot · $x'`) are
/// caught too when they carry literal words — that's intended: the whole
/// caption must be an ARB key with placeholders.
final RegExp _copyCall = RegExp(
  r'''(?:Text|MonoLabel|SnackBar\(content: Text)\(\s*(['"])((?:(?!\1).)*[A-Za-zÀ-ÿ]{2,}(?:(?!\1).)*)\1''',
);
final RegExp _copyNamedArg = RegExp(
  r'''\b(?:label|hintText|title|subtitle|trailingText|semanticLabel|text|caption)\s*:\s*(['"])((?:(?!\1).)*[A-Za-zÀ-ÿ]{2,}(?:(?!\1).)*)\1''',
);
final RegExp _fontFamily = RegExp(r"fontFamily:\s*'[A-Za-z]+'");

Set<String> _allowlist() => File('test/l10n/hardcoded_allowlist.txt')
    .readAsLinesSync()
    .map((l) => l.trim())
    .where((l) => l.isNotEmpty && !l.startsWith('#'))
    .toSet();

void main() {
  test('lib/ui contains no copy-shaped string literals outside the allowlist', () {
    final Set<String> allowed = _allowlist();
    final List<String> offenders = [];
    final Iterable<File> files = Directory('lib/ui')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final File file in files) {
      final List<String> lines = file.readAsLinesSync();
      for (int i = 0; i < lines.length; i++) {
        final String line = lines[i].replaceAll(_fontFamily, '');
        if (line.trimLeft().startsWith('//')) continue;
        for (final RegExp re in [_copyCall, _copyNamedArg]) {
          for (final RegExpMatch m in re.allMatches(line)) {
            final String literal = m.group(2)!;
            if (allowed.contains(literal)) continue;
            offenders.add('${file.path}:${i + 1}: $literal');
          }
        }
      }
    }
    expect(offenders, isEmpty, reason: 'Move to lib/l10n/app_*.arb:\n${offenders.join('\n')}');
  });
}
