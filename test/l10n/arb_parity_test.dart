import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `{name}` placeholders inside a message value (ICU `{n, plural, ...}`
/// counts as the placeholder `n`). L'identificatore deve essere seguito
/// subito da `}` o `,`: senza questo vincolo il testo di un ramo ICU che
/// inizia con una lettera (`other{ALL {n} JUMPS}`) veniva letto come un
/// placeholder inesistente di nome `ALL`.
final RegExp _placeholderRe = RegExp(r'\{([A-Za-z_][A-Za-z0-9_]*)\s*[},]');

Map<String, dynamic> _readArb(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

Set<String> _messageKeys(Map<String, dynamic> arb) =>
    arb.keys.where((k) => !k.startsWith('@')).toSet();

Set<String> _placeholders(String value) =>
    _placeholderRe.allMatches(value).map((m) => m.group(1)!).toSet();

void main() {
  final Map<String, dynamic> en = _readArb('lib/l10n/app_en.arb');
  final Map<String, dynamic> it = _readArb('lib/l10n/app_it.arb');

  test('app_it.arb has exactly the same message keys as app_en.arb', () {
    final Set<String> enKeys = _messageKeys(en);
    final Set<String> itKeys = _messageKeys(it);
    expect(itKeys.difference(enKeys), isEmpty, reason: 'keys only in it');
    expect(enKeys.difference(itKeys), isEmpty, reason: 'keys missing in it');
  });

  test('every message uses the same placeholders in both languages', () {
    for (final String key in _messageKeys(en)) {
      final String enValue = en[key] as String;
      final String? itValue = it[key] as String?;
      if (itValue == null) continue; // reported by the key-parity test.
      expect(_placeholders(itValue), _placeholders(enValue), reason: key);
    }
  });

  test('every placeholder is declared in the @metadata of the template', () {
    for (final String key in _messageKeys(en)) {
      final Set<String> used = _placeholders(en[key] as String);
      if (used.isEmpty) continue;
      final Map<String, dynamic>? meta = en['@$key'] as Map<String, dynamic>?;
      final Map<String, dynamic> declared =
          (meta?['placeholders'] as Map<String, dynamic>?) ?? const {};
      expect(declared.keys.toSet(), used, reason: '@$key.placeholders');
    }
  });

  // Round di fix 1, rilievo 1: un ARB con la stessa chiave due volte è JSON
  // valido — `jsonDecode` e `gen-l10n` tengono l'ultima occorrenza — quindi
  // una chiave riusata per una nuova stringa riscrive in silenzio il copy di
  // un call site che nessuno stava guardando. Il controllo va fatto sul
  // testo, non sulla mappa già deduplicata.
  test('no ARB declares the same top-level key twice', () {
    final RegExp topLevelKey = RegExp(r'^  "([^"]+)"\s*:', multiLine: true);
    for (final String path in ['lib/l10n/app_en.arb', 'lib/l10n/app_it.arb']) {
      final Map<String, int> seen = <String, int>{};
      for (final Match m in topLevelKey.allMatches(
        File(path).readAsStringSync(),
      )) {
        seen.update(m.group(1)!, (int n) => n + 1, ifAbsent: () => 1);
      }
      final List<String> dupes = [
        for (final MapEntry<String, int> e in seen.entries)
          if (e.value > 1) e.key,
      ];
      expect(dupes, isEmpty, reason: '$path declares these keys twice');
    }
  });

  test('no message is empty in either language', () {
    for (final String key in _messageKeys(en)) {
      expect((en[key] as String).trim(), isNotEmpty, reason: 'en.$key');
      expect(((it[key] as String?) ?? '').trim(), isNotEmpty, reason: 'it.$key');
    }
  });
}
