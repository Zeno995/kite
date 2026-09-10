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

/// Fix round 1 — il gap `[^,;()\[\]{}'"]*` prima della quote: la versione
/// originale pretendeva la quote **subito** dopo `label:` e quindi lasciava
/// passare `label: up ? 'in aumento di $value' : 'in calo di $value'`
/// (A47 su `delta_chip.dart`). Il gap accetta l'espressione che precede il
/// letterale (ternario, `??`, cast) ma si ferma su virgole, parentesi e
/// graffe, così non salta a un argomento diverso né dentro una chiamata.
final RegExp _copyNamedArg = RegExp(
  r'''\b(?:label|hintText|title|subtitle|trailingText|semanticLabel|semanticsLabel|text|caption)\s*:\s*[^,;()\[\]{}'"]*(['"])((?:(?!\1).)*[A-Za-zÀ-ÿ]{2,}(?:(?!\1).)*)\1''',
);
final RegExp _fontFamily = RegExp(r"fontFamily:\s*'[A-Za-z]+'");

/// Interpolazioni (`$name`, `${expr}`) ed escape (`\n`): non sono copy, sono
/// il valore già localizzato che il letterale incornicia. Si tolgono prima di
/// decidere se restano parole. `'$spot · $x'` → nessuna parola, passa;
/// `'Wind at $spot'` → resta «Wind at», resta un offender.
final RegExp _interpolation = RegExp(r'\$\{[^}]*\}|\$[A-Za-z_][A-Za-z0-9_]*');
final RegExp _escape = RegExp(r'\\.');
final RegExp _word = RegExp(r'[A-Za-zÀ-ÿ]{2,}');

bool _isCopy(String literal) => _word.hasMatch(
  literal.replaceAll(_interpolation, '').replaceAll(_escape, ''),
);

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
            if (!_isCopy(literal)) continue;
            offenders.add('${file.path}:${i + 1}: $literal');
          }
        }
      }
    }
    expect(offenders, isEmpty, reason: 'Move to lib/l10n/app_*.arb:\n${offenders.join('\n')}');
  });

  // Review E10.6 — una tabella di nomi di mese/giorno in una `const` dentro
  // `lib/data` non ha la forma di una chiamata UI, quindi né `_copyCall` né
  // `_copyNamedArg` la vedrebbero, e la guardia sopra guarda comunque solo
  // `lib/ui`: è così che `_kMonthNamesIt` è arrivato in
  // `spot_stats_repository.dart` (stessa classe di N29 e N272/A47). Questa
  // guardia è specifica e cerca proprio quello, in tutto `lib` fuori da
  // `lib/l10n`: i nomi di mese e giorno li scrive `intl` sul locale
  // (`KiteFormat`), mai una lista scritta a mano.
  test('no hand-written month/weekday name tables outside lib/l10n', () {
    const List<String> names = [
      'gennaio', 'febbraio', 'marzo', 'aprile', 'maggio', 'giugno',
      'luglio', 'agosto', 'settembre', 'ottobre', 'novembre', 'dicembre',
      'january', 'february', 'march', 'april', 'may', 'june',
      'july', 'august', 'september', 'october', 'november', 'december',
      'lunedì', 'martedì', 'mercoledì', 'giovedì', 'venerdì', 'sabato', 'domenica',
      'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday',
    ];
    final RegExp literal = RegExp(r'''(['"])([A-Za-zÀ-ÿ]{3,12})\1''');
    final List<String> offenders = [];
    final Iterable<File> files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart') && !f.path.startsWith('lib/l10n/'));
    for (final File file in files) {
      final List<String> lines = file.readAsLinesSync();
      for (int i = 0; i < lines.length; i++) {
        final String line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        for (final RegExpMatch m in literal.allMatches(line)) {
          if (names.contains(m.group(2)!.toLowerCase())) {
            offenders.add('${file.path}:${i + 1}: ${m.group(2)}');
          }
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'I nomi di mese/giorno vengono da intl sul locale '
          '(KiteFormat.monthName / monthAbbrev / weekdayAbbrev):\n${offenders.join('\n')}',
    );
  });

  // Fix round 1 — la guardia stessa sotto test: la versione precedente
  // pretendeva la quote subito dopo `label:` e lasciava passare il ternario
  // di `delta_chip.dart` (copy italiana pronunciata con l'app in inglese).
  test('the guard sees copy behind a ternary and ignores pure interpolation', () {
    String? first(RegExp re, String line) => re.firstMatch(line)?.group(2);

    expect(
      first(_copyNamedArg, "label: up ? 'in aumento di \$value' : 'in calo',"),
      'in aumento di \$value',
    );
    expect(first(_copyNamedArg, "semanticsLabel: 'Wind from SSE',"), 'Wind from SSE');
    expect(first(_copyNamedArg, 'label: l10n.a11yDeltaUp(value),'), isNull);
    // Un letterale fatto solo di interpolazioni e punteggiatura non è copy:
    // le parole le porta il valore già localizzato.
    expect(_isCopy(r'$resolvedHeadline\n'), isFalse);
    expect(_isCopy(r'$spot · $x'), isFalse);
    expect(_isCopy(r'Wind at $spot'), isTrue);
  });
}
