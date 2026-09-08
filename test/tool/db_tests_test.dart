// N1: la suite pgTAP esiste solo se qualcuno la esegue. Questo test tiene
// insieme i tre pezzi (file di test, comando tool/db.sh test, job CI) senza
// toccare un database.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final Directory testsDir = Directory('supabase/tests/database');

  test('la suite pgTAP esiste', () {
    expect(testsDir.existsSync(), isTrue, reason: 'manca supabase/tests/database');
    final List<File> files = testsDir
        .listSync()
        .whereType<File>()
        .where((File f) => f.path.endsWith('.sql'))
        .toList();
    expect(files.length, greaterThanOrEqualTo(3));
  });

  test('ogni file pgTAP apre una transazione, pianifica e fa rollback', () {
    for (final File f in testsDir.listSync().whereType<File>().where((File f) => f.path.endsWith('.sql'))) {
      final String sql = f.readAsStringSync();
      expect(sql, contains('create extension if not exists pgtap'), reason: f.path);
      expect(sql, contains(RegExp(r'select plan\(\d+\)')), reason: f.path);
      expect(sql, contains('select * from finish()'), reason: f.path);
      expect(sql.trimRight(), endsWith('rollback;'), reason: f.path);
      // Nessun test deve poter committare sul progetto reale.
      expect(sql, isNot(contains(RegExp(r'^\s*commit;', multiLine: true))), reason: f.path);
    }
  });

  test('tool/db.sh espone il comando test', () {
    final String sh = File('tool/db.sh').readAsStringSync();
    expect(sh, contains('supabase/tests/database'));
    expect(sh, contains('push | psql | test | dump | restore'));
  });

  test('la CI riapplica le migration da zero ed esegue la suite', () {
    final String ci = File('.github/workflows/ci.yml').readAsStringSync();
    expect(ci, contains('supabase db reset'));
    expect(ci, contains('supabase test db'));
  });
}
