import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('nessun fontSize < 9 in lib/ui (ui-spec §1.4) — eccetto la tab bar (8px, §1.6)', () {
    final RegExp below9 = RegExp(r'fontSize:\s*[0-8](\.\d+)?\b');
    final List<String> offenders = [];
    for (final FileSystemEntity entity in Directory('lib/ui').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('shell/app_shell.dart')) continue;
      final List<String> lines = entity.readAsLinesSync();
      for (int i = 0; i < lines.length; i++) {
        if (below9.hasMatch(lines[i])) {
          offenders.add('${entity.path}:${i + 1}: ${lines[i].trim()}');
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });
}
