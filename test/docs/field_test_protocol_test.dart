// Checker strutturale del protocollo di field test (E13.2, esteso da E13.3).
// Non verifica che il field test sia stato eseguito — verifica che il
// documento sia eseguibile: ogni scenario ha precondizioni, passi, esito
// atteso e cosa registrare, e ogni difetto citato esiste davvero nell'audit.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kProtocolDoc = 'docs/notes/field-test-protocol.md';
const String kAuditDoc = 'docs/notes/2026-09-05-release-audit.md';

/// Scenari attesi: F1..F8 con E13.2, F1..F14 con E13.3.
const int kExpectedScenarios = 14;

const List<String> kRequiredFields = <String>['Copre', 'Richiede', 'Durata'];
const List<String> kRequiredSections = <String>[
  'Precondizioni',
  'Passi',
  'Esito atteso',
  'Da registrare',
];

class Scenario {
  Scenario(this.id, this.title);

  final int id;
  final String title;
  final Map<String, String> fields = <String, String>{};
  final List<String> body = <String>[];

  /// Righe della sezione `**<name>**` fino al marcatore successivo.
  List<String> section(String name) {
    final List<String> out = <String>[];
    bool inside = false;
    for (final String line in body) {
      final bool isMarker = RegExp(r'^\*\*[^*]+\*\*$').hasMatch(line.trim());
      if (isMarker) {
        inside = line.trim() == '**$name**';
        continue;
      }
      if (inside && line.trim().isNotEmpty) out.add(line.trim());
    }
    return out;
  }
}

List<Scenario> parseScenarios(List<String> lines) {
  final List<Scenario> scenarios = <Scenario>[];
  final RegExp head = RegExp(r'^### F(\d+) — (.+)$');
  final RegExp field = RegExp(r'^- \*\*([^*:]+):\*\*\s*(.*)$');
  final RegExp otherHead = RegExp(r'^#{2,3} ');
  Scenario? current;
  for (final String line in lines) {
    final RegExpMatch? h = head.firstMatch(line);
    if (h != null) {
      current = Scenario(int.parse(h.group(1)!), h.group(2)!.trim());
      scenarios.add(current);
      continue;
    }
    if (otherHead.hasMatch(line)) {
      current = null;
      continue;
    }
    if (current == null) continue;
    final RegExpMatch? f = field.firstMatch(line);
    if (f != null) {
      current.fields[f.group(1)!.trim()] = f.group(2)!.trim();
    }
    current.body.add(line);
  }
  return scenarios;
}

Set<String> auditUids(String audit) => RegExp(r'^#### (\S+) ·', multiLine: true)
    .allMatches(audit)
    .map((RegExpMatch m) => m.group(1)!)
    .toSet();

void main() {
  final File doc = File(kProtocolDoc);
  final File audit = File(kAuditDoc);

  test('il protocollo esiste', () {
    expect(doc.existsSync(), isTrue, reason: 'manca $kProtocolDoc (E13.2)');
  });

  test('scenari numerati F1..Fn senza buchi', () {
    final List<Scenario> scenarios = parseScenarios(doc.readAsLinesSync());
    expect(scenarios.length, kExpectedScenarios);
    expect(
      scenarios.map((Scenario s) => s.id).toList(),
      List<int>.generate(kExpectedScenarios, (int i) => i + 1),
    );
    for (final Scenario s in scenarios) {
      expect(s.title, isNotEmpty, reason: 'F${s.id} senza titolo');
    }
  });

  test('ogni scenario ha Copre / Richiede / Durata', () {
    for (final Scenario s in parseScenarios(doc.readAsLinesSync())) {
      for (final String field in kRequiredFields) {
        expect(
          s.fields[field],
          isNotNull,
          reason: 'F${s.id} "${s.title}": manca **$field:**',
        );
        expect(s.fields[field], isNotEmpty, reason: 'F${s.id}: **$field:** vuoto');
      }
    }
  });

  test('ogni scenario ha precondizioni, passi, esito atteso e cosa registrare', () {
    for (final Scenario s in parseScenarios(doc.readAsLinesSync())) {
      for (final String name in kRequiredSections) {
        expect(
          s.section(name),
          isNotEmpty,
          reason: 'F${s.id} "${s.title}": sezione **$name** assente o vuota',
        );
      }
      final List<String> steps = s.section('Passi');
      expect(
        steps.where((String l) => RegExp(r'^\d+\. ').hasMatch(l)).length,
        greaterThanOrEqualTo(3),
        reason: 'F${s.id}: i passi devono essere una lista numerata di almeno 3 voci',
      );
      for (final String name in <String>['Esito atteso', 'Da registrare']) {
        expect(
          s.section(name).where((String l) => l.startsWith('- ')).length,
          greaterThanOrEqualTo(2),
          reason: 'F${s.id}: **$name** deve elencare almeno 2 voci',
        );
      }
    }
  });

  test('ogni uid citato in Copre esiste nell audit', () {
    final Set<String> known = auditUids(audit.readAsStringSync());
    expect(known, isNotEmpty, reason: 'nessun uid trovato in $kAuditDoc');
    for (final Scenario s in parseScenarios(doc.readAsLinesSync())) {
      for (final RegExpMatch m
          in RegExp(r'[ANC]\d+').allMatches(s.fields['Copre'] ?? '')) {
        expect(
          known.contains(m.group(0)),
          isTrue,
          reason: 'F${s.id} cita ${m.group(0)}, assente da $kAuditDoc',
        );
      }
    }
  });

  test('il modulo FR ha una riga per ogni scenario', () {
    final List<String> lines = doc.readAsLinesSync();
    final List<Scenario> scenarios = parseScenarios(lines);
    final Set<int> rows = RegExp(r'^\| F(\d+) \|', multiLine: true)
        .allMatches(lines.join('\n'))
        .map((RegExpMatch m) => int.parse(m.group(1)!))
        .toSet();
    expect(
      rows,
      scenarios.map((Scenario s) => s.id).toSet(),
      reason: 'il modulo FR deve elencare esattamente gli scenari documentati',
    );
  });

  test('preparazione comune e modulo di rapporto presenti', () {
    final String body = doc.readAsStringSync();
    expect(body.contains('## Preparazione comune'), isTrue);
    expect(body.contains('## Come registrare gli esiti'), isTrue);
    expect(body.contains('### FR — modulo di rapporto'), isTrue);
    for (final String bad in <String>['TBD', 'TODO', 'da definire']) {
      expect(body.contains(bad), isFalse, reason: 'placeholder "$bad" in $kProtocolDoc');
    }
  });
}
