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
///
/// Review finale round 2, rilievo 2 — la prima versione vedeva solo
/// `const String`/`const List<String>`, cioè **metà** delle forme. Ora anche:
///  - la costante senza tipo esplicito (`const kOffline = '…'`);
///  - il campo `final` di primo livello, tipizzato o no.
/// Il tipo resta ancorato a `String`/`List<String>` proprio perché senza tipo
/// il discriminante è il *valore*: si entra solo se l'inizializzatore comincia
/// con una quote, una lista o finisce a capo. Così `final routerProvider =`
/// `Provider<GoRouter>((ref) {` — e con lui ogni provider Riverpod,
/// `Uri.parse` e `final class` — resta fuori.
final RegExp _topLevelDecl = RegExp(
  r"""^(?:const|final)\s+(?:(?:String|List<String>)\??\s+)?[A-Za-z_]\w*\s*=\s*(?:['"\[]|<String>\[|$)""",
);

/// Review finale round 2, rilievo 2 — la terza forma: la funzione di primo
/// livello che *ritorna* copy. `kCoachChatReadingCaption`,
/// `kCoachNotEnoughText` e `kCoachHeaderCaption` erano esattamente questo
/// (tre degli offender del rilievo 3) e nessuna delle guardie le vedeva: non
/// sono una chiamata UI e non sono una dichiarazione di costante.
final RegExp _topLevelCopyFn = RegExp(r'^(?:String|List<String>)\??\s+[A-Za-z_]\w*\s*\(');

/// Letterali che *non* sono copy e restano legittimamente nel codice dentro
/// una di quelle forme: markup SVG — le icone di `icons.dart`,
/// `gear_screen.dart` e `onboarding_common.dart` sono stringhe `<svg …>`
/// costruite in Dart, e un `<path …>` spezzato dal formatter riparte a metà
/// attributo (`stroke="…"`) — e i colori `rgba()`.
final RegExp _technicalLiteral = RegExp(r'^\s*(?:</?[a-z]+[\s/>]|[a-z][a-z-]*="|rgba\()');

bool _isTechnical(String literal) => _technicalLiteral.hasMatch(literal);

/// Una chiamata di log. I messaggi diagnostici non sono copy per l'utente e
/// non vanno in ARB: si salta la chiamata intera, anche quando il formatter
/// la spezza su più righe (si conta il bilancio delle parentesi).
final RegExp _logCall = RegExp(r'\b(?:KiteLog\.\w+|debugPrint)\s*\(');

/// Un letterale Dart fra apici singoli o doppi. Su una stringa con un apice
/// escapato (`'l\'alert'`) si ferma all'escape: basta così, il frammento
/// resta copy-shaped e la dichiarazione viene segnalata comunque.
final RegExp _stringLiteral = RegExp(r'''(['"])((?:(?!\1).)*)\1''');

/// Interpolazioni (`$name`, `${expr}`) ed escape (`\n`): non sono copy, sono
/// il valore già localizzato che il letterale incornicia. Si tolgono prima di
/// decidere se restano parole. `'$spot · $x'` → nessuna parola, passa;
/// `'Wind at $spot'` → resta «Wind at», resta un offender.
final RegExp _interpolation = RegExp(r'\$\{[^}]*\}|\$[A-Za-z_][A-Za-z0-9_]*');
final RegExp _interpolationBraces = RegExp(r'\$\{[^}]*\}');
final RegExp _escape = RegExp(r'\\.');
final RegExp _word = RegExp(r'[A-Za-zÀ-ÿ]{2,}');

bool _isCopy(String literal) => _word.hasMatch(
  literal.replaceAll(_interpolation, '').replaceAll(_escape, ''),
);

int _count(String s, String c) => s.split(c).length - 1;

/// I letterali copy-shaped della dichiarazione di primo livello che comincia
/// alla riga [start], come `riga → letterale`.
///
/// La regione finisce al `;` che chiude la dichiarazione oppure, se ha un
/// corpo a graffe, alla `}` in colonna 0. Dentro si saltano i commenti e le
/// chiamate di log — quelle restano legittimamente nel codice.
List<MapEntry<int, String>> _copyInDecl(
  List<String> lines,
  int start,
  Set<String> allowed,
) {
  final List<MapEntry<int, String>> found = [];
  int braces = 0;
  int logParens = 0;
  for (int j = start; j < lines.length; j++) {
    final String raw = lines[j];
    braces += _count(raw, '{') - _count(raw, '}');
    // `${…}` via *prima* di cercare i letterali: dentro può esserci una
    // quote (`padLeft(2, '0')`) che spezzerebbe l'appaiamento di [_stringLiteral]
    // e farebbe passare per copy un frammento di espressione.
    String line = raw.replaceAll(_interpolationBraces, '').replaceAll(_fontFamily, '');
    if (logParens > 0) {
      logParens += _count(raw, '(') - _count(raw, ')');
      if (logParens < 0) logParens = 0;
      line = '';
    } else {
      final RegExpMatch? log = _logCall.firstMatch(line);
      if (log != null) {
        final String call = line.substring(log.start);
        logParens = _count(call, '(') - _count(call, ')');
        if (logParens < 0) logParens = 0;
        line = line.substring(0, log.start);
      }
    }
    if (!line.trimLeft().startsWith('//')) {
      for (final RegExpMatch m in _stringLiteral.allMatches(line)) {
        final String literal = m.group(2)!;
        if (allowed.contains(literal)) continue;
        if (_isTechnical(literal)) continue;
        if (!_isCopy(literal)) continue;
        found.add(MapEntry(j, literal));
      }
    }
    if (braces <= 0 && (raw.contains(';') || (j > start && raw.startsWith('}')))) break;
  }
  return found;
}

/// [_copyInDecl] su una regione isolata, per i test della guardia stessa.
List<String> _copyInRegion(List<String> region) =>
    [for (final MapEntry<int, String> e in _copyInDecl(region, 0, {})) e.value];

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
  test('lib/ui declares no copy in a top-level const, final or function', () {
    final Set<String> allowed = _allowlist();
    final List<String> offenders = [];
    final Iterable<File> files = Directory('lib/ui')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final File file in files) {
      final List<String> lines = file.readAsLinesSync();
      for (int i = 0; i < lines.length; i++) {
        if (!_topLevelDecl.hasMatch(lines[i]) && !_topLevelCopyFn.hasMatch(lines[i])) {
          continue;
        }
        for (final MapEntry<int, String> e in _copyInDecl(lines, i, allowed)) {
          offenders.add('${file.path}:${e.key + 1}: ${e.value}');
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
      _topLevelDecl.hasMatch("const String kOffline = 'Il Coach…';"),
      isTrue,
    );
    expect(
      _topLevelDecl.hasMatch('const List<String> kPrompts = ['),
      isTrue,
    );
    expect(
      _topLevelDecl.hasMatch("  static const String coach = '/coach';"),
      isFalse,
    );
    expect(
      _stringLiteral.firstMatch("const String k = 'Il Coach è offline';")?.group(2),
      'Il Coach è offline',
    );
  });

  // Review finale round 2, rilievo 2 — la guardia vedeva *metà* delle forme:
  // solo la costante di primo livello **tipizzata**. Le altre tre strade per
  // portare copy italiana in lib/ui col test verde restavano aperte, e una
  // era già stata percorsa: `kCoachChatReadingCaption`, `kCoachNotEnoughText`
  // e `kCoachHeaderCaption` erano funzioni di primo livello che ritornavano
  // copy, tre degli offender corretti al rilievo 3.
  test('the guard sees a top-level copy function, an untyped const and a final', () {
    expect(
      _topLevelCopyFn.hasMatch('String kCoachNotEnoughText(int have) =>'),
      isTrue,
    );
    expect(
      _topLevelCopyFn.hasMatch('List<String> kPrompts() => ['),
      isTrue,
    );
    expect(
      _topLevelCopyFn.hasMatch('String? kMaybeCopy(int n) {'),
      isTrue,
    );
    // Non è una funzione di primo livello: metodo di una classe.
    expect(_topLevelCopyFn.hasMatch('  String label(int n) => ...'), isFalse);
    // Non ritorna copy.
    expect(_topLevelCopyFn.hasMatch('Widget buildRow(int n) {'), isFalse);

    expect(_topLevelDecl.hasMatch("const kOffline = 'Il Coach…';"), isTrue);
    expect(_topLevelDecl.hasMatch("final String kOffline = 'Il Coach…';"), isTrue);
    expect(_topLevelDecl.hasMatch("final kOffline = 'Il Coach…';"), isTrue);
    expect(_topLevelDecl.hasMatch('final kPrompts = <String>['), isTrue);
    // Le forme che NON sono copy e non vanno toccate: un provider Riverpod,
    // una costante numerica, una classe `final`, un `Uri.parse`.
    expect(
      _topLevelDecl.hasMatch('final routerProvider = Provider<GoRouter>((ref) {'),
      isFalse,
    );
    expect(_topLevelDecl.hasMatch('const double kMsToKt = 1.9438444924;'), isFalse);
    expect(_topLevelDecl.hasMatch('final class HomeScreen extends StatelessWidget {'), isFalse);
    expect(
      _topLevelDecl.hasMatch("final Uri _kStore = Uri.parse('https://apps.apple.com/x');"),
      isFalse,
    );
  });

  // Gli unici letterali che restano legittimamente nel codice dentro una di
  // quelle forme: markup SVG (le icone sono stringhe costruite in Dart) e i
  // messaggi di log, che non sono copy per l'utente.
  test('the guard leaves SVG markup and log messages alone', () {
    expect(_isTechnical('<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'), isTrue);
    expect(_isTechnical('</svg>'), isTrue);
    expect(_isTechnical(r'<path d="M14 2 L25 14" stroke="$c" stroke-width="1.6"/>'), isTrue);
    expect(_isTechnical(r'stroke="$c" stroke-linecap="square"/>'), isTrue);
    expect(_isTechnical(r'rgba(${r},${g},${b},'), isTrue);
    expect(_isTechnical('Il Coach ha bisogno di una connessione.'), isFalse);

    expect(
      _copyInRegion([
        "String note(int n) {",
        "  KiteLog.w('ui', 'nota non disponibile', error: n);",
        "  return l10n.note(n);",
        '}',
      ]),
      isEmpty,
    );
    // Anche spezzato su più righe, come lo scrive il formatter.
    expect(
      _copyInRegion([
        'String note(int n) {',
        '  KiteLog.w(',
        "    'ui',",
        "    'nota non disponibile',",
        '  );',
        "  return 'Nessuna nota';",
        '}',
      ]),
      ['Nessuna nota'],
    );
  });
}
