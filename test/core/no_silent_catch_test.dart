// N191: nessun catch/catchError muto in lib/ — ogni eccezione ingoiata deve
// almeno passare da KiteLog. Grep statico su sorgente "ripulito" (commenti e
// letterali stringa azzerati, così il pattern non scatta perché *descritto*
// in un commento o in un messaggio) così la CI (E0.5) lo fa rispettare senza
// un lint custom.
//
// Cosa becca, oltre a `catch (_)`:
// - `catch (_, __)` / `catch (_,_)` — stack trace scartato oltre all'errore;
// - un header `catch (` spezzato su più righe (\s in RegExp copre anche \n);
// - `.catchError((_) {})` / `.catchError((e, st) {})` con corpo vuoto —
//   fire-and-forget che ingoia l'errore senza nemmeno un log.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Sostituisce commenti (`//...`, `/*...*/`) e letterali stringa
/// (`'...'`, `"..."`, triple-quoted, raw) con spazi — preservando ogni `\n`
/// così i numeri di riga calcolati sul risultato restano corretti — per
/// evitare che il grep scatti dentro codice che *cita* il pattern invece di
/// contenerlo davvero (es. un commento che spiega la regola).
String _stripCommentsAndStrings(String src) {
  final StringBuffer out = StringBuffer();
  int i = 0;
  final int n = src.length;
  while (i < n) {
    final String c = src[i];
    final String two = i + 1 < n ? src.substring(i, i + 2) : '';
    if (two == '//') {
      while (i < n && src[i] != '\n') {
        i++;
      }
      continue;
    }
    if (two == '/*') {
      i += 2;
      while (i < n && (i + 1 >= n || src.substring(i, i + 2) != '*/')) {
        out.write(src[i] == '\n' ? '\n' : ' ');
        i++;
      }
      i += 2;
      continue;
    }
    if (c == "'" || c == '"') {
      final bool triple = i + 2 < n && src[i + 1] == c && src[i + 2] == c;
      final String quote = triple ? c * 3 : c;
      i += quote.length;
      while (i < n && !src.startsWith(quote, i)) {
        if (src[i] == r'\' && i + 1 < n) {
          out.write(' ');
          i++;
        }
        out.write(src[i] == '\n' ? '\n' : ' ');
        i++;
      }
      i += quote.length;
      continue;
    }
    out.write(c);
    i++;
  }
  return out.toString();
}

int _lineAt(String text, int offset) => '\n'.allMatches(text.substring(0, offset)).length + 1;

void main() {
  test('lib/ non contiene catch/catchError muti', () {
    // `catch (_)` o `catch (_, __)`: il parametro errore (ed eventualmente
    // lo stack trace) è scartato con `_` invece di essere loggato.
    final RegExp silentCatch = RegExp(r'catch\s*\(\s*_+\s*(,\s*_+\s*)?\)');
    // `.catchError((...) {})`: handler con corpo vuoto, nessun log.
    final RegExp silentCatchError = RegExp(r'\.catchError\s*\(\s*\([^{}()]*\)\s*(async\s*)?\{\s*\}\s*\)');
    final List<String> offenders = [];
    for (final FileSystemEntity entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart') || entity.path.endsWith('.g.dart')) continue;
      final String raw = entity.readAsStringSync();
      final String cleaned = _stripCommentsAndStrings(raw);
      for (final RegExpMatch m in silentCatch.allMatches(cleaned)) {
        offenders.add('${entity.path}:${_lineAt(cleaned, m.start)} (catch)');
      }
      for (final RegExpMatch m in silentCatchError.allMatches(cleaned)) {
        offenders.add('${entity.path}:${_lineAt(cleaned, m.start)} (catchError)');
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'catch/catchError muti: usa catch (e, st) + KiteLog.w(...), o .catchError((e, st) { KiteLog.w(...); })',
    );
  });

  test('_stripCommentsAndStrings: non scatta su un commento/stringa che cita il pattern', () {
    const String src = '''
// mai `catch (_)` qui
void f() {
  const String msg = "non fare catch (_)";
  try {} catch (e, st) {}
}
''';
    final RegExp silentCatch = RegExp(r'catch\s*\(\s*_+\s*(,\s*_+\s*)?\)');
    expect(silentCatch.hasMatch(_stripCommentsAndStrings(src)), isFalse);
  });

  test('_stripCommentsAndStrings: intercetta catch (_) reale, anche su più righe', () {
    const String src = '''
try {
  x();
} catch (
  _
) {}
''';
    final RegExp silentCatch = RegExp(r'catch\s*\(\s*_+\s*(,\s*_+\s*)?\)');
    expect(silentCatch.hasMatch(_stripCommentsAndStrings(src)), isTrue);
  });

  test('_stripCommentsAndStrings: intercetta catchError((_) {}) con corpo vuoto', () {
    const String src = '''
unawaited(f().catchError((_) {}));
''';
    final RegExp silentCatchError = RegExp(r'\.catchError\s*\(\s*\([^{}()]*\)\s*(async\s*)?\{\s*\}\s*\)');
    expect(silentCatchError.hasMatch(_stripCommentsAndStrings(src)), isTrue);
  });
}
