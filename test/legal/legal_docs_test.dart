import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/config/legal_urls.dart';

/// I quattro documenti pubblicati, nell'ordine in cui `index.html` li linka.
const List<String> _pages = ['index.html', 'privacy.html', 'terms.html', 'support.html'];

String _read(String path) {
  final File file = File(path);
  expect(file.existsSync(), isTrue, reason: '$path manca');
  return file.readAsStringSync();
}

void main() {
  group('docs/legal — pagine pubblicabili', () {
    test('ogni pagina esiste, dichiara il charset e ha entrambe le lingue', () {
      for (final String page in _pages) {
        final String html = _read('docs/legal/$page');
        expect(html, contains('<meta charset="utf-8">'), reason: '$page senza charset');
        expect(html, contains('<section id="it" lang="it">'), reason: '$page senza sezione IT');
        expect(html, contains('<section id="en" lang="en">'), reason: '$page senza sezione EN');
        expect(html, contains('href="style.css"'), reason: '$page senza foglio di stile');
        // Aggiornata di pari passo con LegalUrls.lastUpdated: una policy con
        // due date diverse è una policy che nessuno mantiene.
        expect(html, contains(LegalUrls.lastUpdated), reason: '$page con data diversa');
      }
      expect(File('docs/legal/style.css').existsSync(), isTrue);
    });

    test('la privacy policy copre ogni trattamento che il codice fa davvero', () {
      final String html = _read('docs/legal/privacy.html');
      // Elenco derivato dal codice, non dal desiderio: GPS (SessionRecorder),
      // HealthKit (WorkoutController), Sign in with Apple (auth_repository),
      // Supabase (Postgres + Storage), Open-Meteo (Edge Function weather),
      // DeepSeek (coach, opt-in), Sentry (E0.8), cancellazione (E9.3/E9.4).
      for (final String topic in [
        'posizione', 'HealthKit', 'Sign in with Apple', 'Supabase', 'Open-Meteo',
        'DeepSeek', 'Sentry', 'cancellazione', 'minori', 'Garante',
      ]) {
        expect(html, contains(topic), reason: 'privacy.html non parla di "$topic"');
      }
      for (final String topic in [
        'location', 'HealthKit', 'Sign in with Apple', 'Supabase', 'Open-Meteo',
        'DeepSeek', 'Sentry', 'deletion', 'children',
      ]) {
        expect(html, contains(topic), reason: 'privacy.html EN non parla di "$topic"');
      }
    });

    test('i termini dichiarano i prezzi decisi dal founder e il disclaimer sportivo', () {
      final String html = _read('docs/legal/terms.html');
      expect(html, contains('34,99'));
      expect(html, contains('4,99'));
      expect(html, contains('rinnovo automatico'));
      // Nessuna promessa di sicurezza: le metriche sono indicative.
      expect(html, contains('indicativ'));
      expect(html, contains('±'));
    });

    test('LegalUrls punta esattamente ai file pubblicati', () {
      expect(LegalUrls.privacy.toString(), '${LegalUrls.baseUrl}/privacy.html');
      expect(LegalUrls.terms.toString(), '${LegalUrls.baseUrl}/terms.html');
      expect(LegalUrls.support.toString(), '${LegalUrls.baseUrl}/support.html');
      expect(LegalUrls.privacy.isScheme('https'), isTrue);
      expect(LegalUrls.baseUrl.endsWith('/'), isFalse, reason: 'baseUrl senza slash finale');
    });

    test('l’indirizzo di contatto in app è lo stesso pubblicato nelle pagine', () {
      expect(LegalUrls.supportEmail, contains('@'));
      for (final String page in ['privacy.html', 'terms.html', 'support.html']) {
        expect(
          _read('docs/legal/$page'),
          contains(LegalUrls.supportEmail),
          reason: '$page non riporta ${LegalUrls.supportEmail}',
        );
      }
    });

    test('DEPLOY.md riporta gli URL legali da incollare in App Store Connect', () {
      final String deploy = _read('DEPLOY.md');
      expect(deploy, contains(LegalUrls.privacy.toString()));
      expect(deploy, contains(LegalUrls.support.toString()));
    });

    test('GitHub Pages pubblica solo docs/legal, mai le note interne', () {
      // Con Pages su branch + /docs la cartella è la radice del sito: senza
      // exclude finirebbero online il project ref Supabase, l'inventario dei
      // segreti (docs/notes/) e i piani interni (docs/superpowers/).
      expect(
        File('docs/.nojekyll').existsSync(),
        isFalse,
        reason: '.nojekyll disattiva Jekyll e con lui l’exclude: pubblicherebbe tutta docs/',
      );
      final List<String> lines = _read('docs/_config.yml').split('\n');
      final int start = lines.indexWhere((String l) => l.trimRight() == 'exclude:');
      expect(start, greaterThanOrEqualTo(0), reason: 'docs/_config.yml senza blocco exclude');
      final Set<String> excluded = <String>{};
      for (final String line in lines.skip(start + 1)) {
        final RegExpMatch? item = RegExp(r'^\s+-\s*(.+?)\s*$').firstMatch(line);
        if (item == null) break; // fine del blocco exclude
        excluded.add(item.group(1)!.replaceAll('/', ''));
      }
      for (final FileSystemEntity entry in Directory('docs').listSync()) {
        final String name = entry.uri.pathSegments
            .lastWhere((String segment) => segment.isNotEmpty);
        if (name == 'legal' || name == '_config.yml') continue;
        expect(
          excluded,
          contains(name),
          reason: 'docs/$name verrebbe pubblicata: aggiungila a exclude in docs/_config.yml',
        );
      }
    });

    test('la retention dichiarata nella privacy è quella dei backup veri', () {
      // Una promessa GDPR non può essere più corta della retention reale
      // dell'artifact prodotto dal workflow di backup.
      final RegExpMatch? retention = RegExp(r'retention-days:\s*(\d+)')
          .firstMatch(_read('.github/workflows/db-backup.yml'));
      expect(retention, isNotNull, reason: 'db-backup.yml senza retention-days');
      final String days = retention!.group(1)!;
      // A capo e indentazione dell'HTML non devono rompere il confronto.
      final String html = _read('docs/legal/privacy.html')
          .replaceAll(RegExp(r'\s+'), ' ');
      expect(html, contains('spariscono dai backup entro $days giorni'));
      expect(html, contains('disappears from backups within $days days'));
    });

    test('consenso ed età sono dichiarati anche come dato sul server', () {
      // E9.2 aggiunge profiles.consent_at/age_confirmed_at ed E9.6 li scrive:
      // la policy non può dire che restano solo sul dispositivo.
      final String html = _read('docs/legal/privacy.html')
          .replaceAll(RegExp(r'\s+'), ' ');
      expect(html, contains('sono registrati anche sul tuo profilo sui nostri server'));
      expect(html, contains('are also stored on your profile on our servers'));
    });
  });
}
