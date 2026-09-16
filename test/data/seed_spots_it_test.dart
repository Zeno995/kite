/// La migration del seed è l'unica fonte degli spot curati italiani: questo
/// test la legge come testo e ne verifica gli invarianti che nessun vincolo
/// SQL può esprimere (conteggio, unicità degli slug, coordinate dentro
/// l'Italia). `flutter test` ha come cwd la repo root — stessa assunzione di
/// `test/tool/import_spots_test.dart`.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final File migration = File(
    'supabase/migrations/20260917093000_spots_seed_it.sql',
  );

  late List<RegExpMatch> rows;

  setUpAll(() {
    expect(migration.existsSync(), isTrue, reason: 'manca ${migration.path}');
    // ('<nome>', <lat>, <lon>, 'IT', '<regione>', 'curated', 'seed/it/<slug>', '<attribution>')
    final RegExp row = RegExp(
      r"\('((?:[^']|'')+)',\s*(-?\d+\.\d+),\s*(-?\d+\.\d+),\s*'IT',\s*'([^']+)',\s*'curated',\s*'seed/it/([a-z0-9-]+)'",
    );
    rows = row.allMatches(migration.readAsStringSync()).toList();
  });

  test('il seed ha esattamente 89 righe', () {
    expect(rows.length, 89);
  });

  test('gli slug sono unici', () {
    final List<String> slugs = [for (final m in rows) m.group(5)!];
    expect(slugs.toSet().length, slugs.length);
  });

  test('i nomi sono unici', () {
    final List<String> nomi = [for (final m in rows) m.group(1)!];
    expect(nomi.toSet().length, nomi.length);
  });

  test('le coordinate cadono nel bounding box italiano', () {
    for (final RegExpMatch m in rows) {
      final double lat = double.parse(m.group(2)!);
      final double lon = double.parse(m.group(3)!);
      expect(lat, inInclusiveRange(35.4, 47.2), reason: m.group(1));
      expect(lon, inInclusiveRange(6.5, 18.6), reason: m.group(1));
    }
  });

  test('i grandi assenti dell indagine sono tutti coperti', () {
    final String slugs = [for (final m in rows) m.group(5)!].join(' ');
    for (final String atteso in const [
      'lo-stagnone-marsala',
      'punta-trettu',
      'porto-pollo-palau',
      'talamone',
      'gizzeria-hang-loose-beach',
      'campione-del-garda',
      'sottomarina-chioggia',
      'vada-rosignano',
      'bibione',
      'porto-garibaldi',
      'marina-di-grosseto',
      'capo-mannu',
    ]) {
      expect(slugs, contains(atteso));
    }
  });
}
