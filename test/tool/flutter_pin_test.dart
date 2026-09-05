// N202: la versione Flutter deve essere pinnata in tre posti coerenti fra
// loro — .fvmrc (fonte), pubspec environment.flutter (vincolo pub), e il
// preflight di scripts/deploy_adhoc.sh (check a runtime). Questo test tiene
// insieme i tre file senza rete e senza eseguire flutter.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('.fvmrc esiste e pinna una versione stable x.y.z', () {
    final File fvmrc = File('.fvmrc');
    expect(fvmrc.existsSync(), isTrue, reason: 'manca .fvmrc');
    final Map<String, dynamic> json = jsonDecode(fvmrc.readAsStringSync()) as Map<String, dynamic>;
    expect(json['flutter'], matches(RegExp(r'^\d+\.\d+\.\d+$')));
  });

  test('pubspec environment.flutter è [pin, minor successivo)', () {
    final String pin = (jsonDecode(File('.fvmrc').readAsStringSync()) as Map<String, dynamic>)['flutter'] as String;
    final List<String> parts = pin.split('.');
    final String nextMinor = '${parts[0]}.${int.parse(parts[1]) + 1}.0';
    final String pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('flutter: ">=$pin <$nextMinor"'));
  });

  test('deploy preflight legge la versione da .fvmrc', () {
    final String script = File('scripts/deploy_adhoc.sh').readAsStringSync();
    expect(script, contains('.fvmrc'));
    expect(script, contains('flutter --version'));
  });

  test('CI pinna la stessa versione di .fvmrc', () {
    final String pin = (jsonDecode(File('.fvmrc').readAsStringSync()) as Map<String, dynamic>)['flutter'] as String;
    final String ci = File('.github/workflows/ci.yml').readAsStringSync();
    expect(ci, contains('flutter-version: $pin'));
  });
}
