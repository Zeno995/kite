// La scheda App Store vive nel repo, non in una bozza dentro App Store
// Connect: così i limiti di lunghezza si scoprono qui e non incollando il
// testo il giorno della submission, e gli URL restano legati a LegalUrls.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/config/legal_urls.dart';

/// Limiti dei campi App Store Connect, in caratteri.
const Map<String, int> _limits = <String, int>{
  'name': 30,
  'subtitle': 30,
  'promotional_text': 170,
  'keywords': 100,
};

const int _descriptionLimit = 4000;

/// I campi del blocco ```yaml in testa al file.
Map<String, String> _fields(String path) {
  final String body = File(path).readAsStringSync();
  final RegExpMatch? block =
      RegExp(r'```yaml\n(.*?)```', dotAll: true).firstMatch(body);
  expect(block, isNotNull, reason: '$path senza blocco yaml dei campi');
  final Map<String, String> fields = <String, String>{};
  for (final RegExpMatch line
      in RegExp(r'^([a-z_]+): "(.*)"$', multiLine: true)
          .allMatches(block!.group(1)!)) {
    fields[line.group(1)!] = line.group(2)!;
  }
  return fields;
}

/// Il corpo della sezione che inizia con [heading], fino al `##` successivo.
String _section(String path, String heading) {
  final String body = File(path).readAsStringSync();
  final int start = body.indexOf(heading);
  expect(start, isNot(-1), reason: '$path senza sezione "$heading"');
  final int end = body.indexOf('\n## ', start + heading.length);
  return body.substring(start + heading.length, end == -1 ? body.length : end).trim();
}

void main() {
  const Map<String, String> descriptionHeading = <String, String>{
    'docs/store/listing.it.md': '## Descrizione',
    'docs/store/listing.en.md': '## Description',
  };

  group('Scheda App Store IT/EN (N136)', () {
    for (final String path in descriptionHeading.keys) {
      test('$path — ogni campo entro il limite di App Store Connect', () {
        final Map<String, String> fields = _fields(path);
        for (final MapEntry<String, int> limit in _limits.entries) {
          final String? value = fields[limit.key];
          expect(value, isNotNull, reason: '$path senza campo ${limit.key}');
          expect(value!.trim(), isNotEmpty);
          expect(value.length, lessThanOrEqualTo(limit.value),
              reason: '${limit.key} = ${value.length} caratteri, '
                  'il massimo è ${limit.value}');
        }
      });

      test('$path — categoria, fascia d\'età e lingua dichiarate', () {
        final Map<String, String> fields = _fields(path);
        expect(fields['category_primary'], isNotEmpty);
        expect(fields['age_rating'], '4+');
        expect(fields['primary_language'], isNotEmpty);
      });

      test('$path — gli URL vengono da LegalUrls, non riscritti a mano', () {
        final Map<String, String> fields = _fields(path);
        expect(fields['support_url'], LegalUrls.support.toString());
        expect(fields['privacy_url'], LegalUrls.privacy.toString());
        expect(fields['marketing_url'], LegalUrls.baseUrl);
      });

      test('$path — keywords: ≤100 caratteri, senza spazi e senza duplicati', () {
        final String keywords = _fields(path)['keywords']!;
        expect(keywords.contains(', '), isFalse,
            reason: 'lo spazio dopo la virgola consuma caratteri utili');
        final List<String> words = keywords.split(',');
        expect(words.toSet().length, words.length, reason: 'keyword duplicata');
        expect(words.any((String w) => w.trim().isEmpty), isFalse);
      });

      test('$path — la descrizione dice subito che serve un Apple Watch', () {
        final String description = _section(path, descriptionHeading[path]!);
        expect(description.length, lessThanOrEqualTo(_descriptionLimit));
        expect(description.substring(0, 500), contains('Apple Watch'),
            reason: 'il tracking esiste solo via watch: dirlo dopo 3000 '
                'caratteri significa recensioni a una stella e rifiuti 2.1');
      });

      test('$path — se nomina Pro, dichiara i prezzi esatti', () {
        final String description = _section(path, descriptionHeading[path]!);
        // Confronto case-insensitive: le schede scrivono "KITE PRO"
        // in maiuscolo come intestazione di paragrafo.
        if (description.toUpperCase().contains('KITE PRO')) {
          expect(description, contains('34,99'));
          expect(description, contains('4,99'));
          expect(description.toLowerCase(), contains('automatic'),
              reason: 'rinnovo automatico va dichiarato nella descrizione');
        }
      });
    }

    test('nome e categoria coincidono fra le due lingue', () {
      final Map<String, String> it = _fields('docs/store/listing.it.md');
      final Map<String, String> en = _fields('docs/store/listing.en.md');
      expect(it['name'], en['name']);
      expect(it['category_primary'], en['category_primary']);
      expect(it['age_rating'], en['age_rating']);
    });
  });

  group('Review notes (N136)', () {
    final String notes = File('docs/store/review-notes.md').readAsStringSync();

    test('spiegano il vincolo Apple Watch e come aggirarlo per la review', () {
      expect(notes, contains('Apple Watch'));
      expect(notes.toLowerCase(), contains('demo account'));
      expect(notes.toLowerCase(), contains('video'));
    });

    test('coprono i punti che la review controlla sempre', () {
      // Confronto case-insensitive: le note usano intestazioni maiuscole
      // (SUBSCRIPTION) e forme flesse (deletion).
      final String lower = notes.toLowerCase();
      for (final String topic in <String>[
        'Sign in with Apple', 'delet', 'HealthKit', 'location', 'subscription',
      ]) {
        expect(lower, contains(topic.toLowerCase()),
            reason: 'review notes senza "$topic"');
      }
      expect(notes, contains(LegalUrls.supportEmail));
    });

    test('nessuna credenziale nel repo pubblico', () {
      // Dart non supporta i flag inline `(?i)`: il case-insensitive è un
      // parametro del costruttore.
      expect(
          RegExp(r'password\s*[:=]\s*\S', caseSensitive: false)
              .hasMatch(notes),
          isFalse,
          reason: 'le credenziali dell\'account demo si incollano in App '
              'Store Connect, non si committano');
    });
  });

  group('Screenshot e checklist (N136)', () {
    test('il piano screenshot elenca scatti, cartelle e regola dei dati veri', () {
      final String plan = File('docs/store/screenshots.md').readAsStringSync();
      expect(plan, contains('xcrun simctl'));
      expect(plan, contains('docs/store/screenshots/'));
      expect(RegExp(r'^\| ?0[1-9]', multiLine: true).allMatches(plan).length,
          greaterThanOrEqualTo(8),
          reason: 'lista numerata degli scatti, iPhone + watch');
      expect(plan, contains('ANTEPRIMA'),
          reason: 'nessuno screenshot di una feature ancora mock');
    });

    test('la checklist è verificabile: ogni voce ha un comando o un dove', () {
      final String checklist =
          File('docs/store/pre-submit-checklist.md').readAsStringSync();
      final List<String> items = checklist
          .split('\n')
          .where((String l) => l.trimLeft().startsWith('- [ ]'))
          .toList();
      expect(items.length, greaterThanOrEqualTo(12));
      for (final String item in items) {
        expect(item.contains('`') || item.contains('App Store Connect'), isTrue,
            reason: 'voce senza comando né posto dove guardare: $item');
      }
      for (final String must in <String>[
        'scripts/check_apple_provider.sh',
        'scripts/deploy_testflight.sh',
        'flutter test',
        '5.1.1',
      ]) {
        expect(checklist, contains(must));
      }
    });
  });
}
