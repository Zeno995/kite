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

/// Review finale, rilievo 3 — la copy che si nasconde in una costante.
/// `const String kCoachOfflineText = 'Il Coach ha bisogno di una
/// connessione.'` non ha la forma di una chiamata UI: né [_copyCall] né
/// [_copyNamedArg] la vedono, e così sei schermate scritte dopo E7 (Coach,
/// chat del Coach, sheet del consenso, /alerts, sheet dell'alert vento, riga
/// dell'alert su S8) sono rimaste in italiano *con il test verde*. Questa
/// guardia guarda la dichiarazione, non il punto d'uso.
///
/// Solo primo livello (colonna 0): una `static const` dentro una classe è
/// un'altra forma — rotte (`'/coach/chat'`), famiglie di font — e qui
/// produrrebbe solo rumore.
final RegExp _topLevelConstDecl = RegExp(
  r'^const\s+(?:String|List<String>)\s+\w+\s*=',
);

/// Un letterale Dart fra apici singoli o doppi. Su una stringa con un apice
/// escapato (`'l\'alert'`) si ferma all'escape: basta così, il frammento
/// resta copy-shaped e la dichiarazione viene segnalata comunque.
final RegExp _stringLiteral = RegExp(r'''(['"])((?:(?!\1).)*)\1''');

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

  // Review finale, rilievo 3 — la stessa regola, ma sulla dichiarazione.
  // Senza questa guardia la prossima schermata rifà il giro delle costanti
  // italiane e il test resta verde.
  test('lib/ui declares no copy inside top-level string constants', () {
    final Set<String> allowed = _allowlist();
    final List<String> offenders = [];
    final Iterable<File> files = Directory('lib/ui')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final File file in files) {
      final List<String> lines = file.readAsLinesSync();
      for (int i = 0; i < lines.length; i++) {
        if (!_topLevelConstDecl.hasMatch(lines[i])) continue;
        // La dichiarazione continua fino al `;` che la chiude.
        for (int j = i; j < lines.length; j++) {
          final String line = lines[j];
          if (!line.trimLeft().startsWith('//')) {
            for (final RegExpMatch m in _stringLiteral.allMatches(line)) {
              final String literal = m.group(2)!;
              if (allowed.contains(literal)) continue;
              if (!_isCopy(literal)) continue;
              offenders.add('${file.path}:${j + 1}: $literal');
            }
          }
          if (line.contains(';')) break;
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'Move to lib/l10n/app_*.arb:\n${offenders.join('\n')}',
    );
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

  // Review finale, rilievo 3 — anche la guardia nuova sotto test: deve
  // riconoscere la dichiarazione di primo livello e lasciar stare la
  // `static const` di una classe (rotte, famiglie di font).
  test('the constant guard sees a top-level const and skips a static one', () {
    expect(
      _topLevelConstDecl.hasMatch("const String kOffline = 'Il Coach…';"),
      isTrue,
    );
    expect(
      _topLevelConstDecl.hasMatch('const List<String> kPrompts = ['),
      isTrue,
    );
    expect(
      _topLevelConstDecl.hasMatch("  static const String coach = '/coach';"),
      isFalse,
    );
    expect(
      _stringLiteral.firstMatch("const String k = 'Il Coach è offline';")?.group(2),
      'Il Coach è offline',
    );
  });
}
