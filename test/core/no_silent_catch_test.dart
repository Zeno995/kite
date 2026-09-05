// N191: nessun `catch (_)` in lib/ — ogni eccezione ingoiata deve almeno
// passare da KiteLog. Grep statico, gira dentro `flutter test` così la CI
// (E0.5) lo fa rispettare senza un lint custom.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('lib/ non contiene catch (_) muti', () {
    final RegExp silent = RegExp(r'catch\s*\(\s*_\s*\)');
    final List<String> offenders = [];
    for (final FileSystemEntity entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart') || entity.path.endsWith('.g.dart')) continue;
      final List<String> lines = entity.readAsLinesSync();
      for (int i = 0; i < lines.length; i++) {
        if (silent.hasMatch(lines[i])) offenders.add('${entity.path}:${i + 1}');
      }
    }
    expect(offenders, isEmpty, reason: 'catch (_) muti: usa catch (e, st) + KiteLog.w(...)');
  });
}
