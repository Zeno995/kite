// Checker del documento dei prerequisiti utente (E13.1). Nessuna rete e
// nessun mock: legge due file del repo con `File(...)` relativo alla root
// (cwd di `flutter test`), come fa gia' test/tool/import_spots_test.dart con
// tool/fixtures/overpass_sample.json.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kPrereqDoc = 'docs/notes/prerequisiti-utente.md';
const String kPlanDoc = 'docs/superpowers/plans/2026-09-04-kite-release-readiness.md';

/// Campi obbligatori di ogni voce `U<n>`.
const List<String> kRequiredFields = <String>[
  'Dove',
  'Serve prima',
  'Tempo',
  'Sblocca',
  'Task del piano',
  'Fatto',
];

class PrereqEntry {
  PrereqEntry(this.id, this.title);

  final int id;
  final String title;
  final Map<String, String> fields = <String, String>{};
}

List<PrereqEntry> parsePrereqs(List<String> lines) {
  final List<PrereqEntry> entries = <PrereqEntry>[];
  final RegExp head = RegExp(r'^### U(\d+) — (.+)$');
  final RegExp field = RegExp(r'^- \*\*([^*:]+):\*\*\s*(.*)$');
  PrereqEntry? current;
  for (final String line in lines) {
    final RegExpMatch? h = head.firstMatch(line);
    if (h != null) {
      current = PrereqEntry(int.parse(h.group(1)!), h.group(2)!.trim());
      entries.add(current);
      continue;
    }
    final RegExpMatch? f = field.firstMatch(line);
    if (f != null && current != null) {
      current.fields[f.group(1)!.trim()] = f.group(2)!.trim();
    }
  }
  return entries;
}

/// Il piano assemblato raccoglie i prerequisiti utente in una sezione unica
/// (`## Prerequisiti [UTENTE]`), una riga per task nella forma
/// `- [ ] **E0.3** (titolo del task): corpo del prerequisito`; il dettaglio per
/// esteso vive nei file per epic. Il titolo puo' contenere parentesi annidate
/// (`E11.4`), quindi la chiusura si trova contando la profondita', non con una
/// regex.
Map<String, String> planPrereqTasks(List<String> lines) {
  final Map<String, String> out = <String, String>{};
  final RegExp head = RegExp(r'^- \[[ x]\] \*\*(E\d+\.\d+[a-z]?)\*\* \(');
  bool inSection = false;
  for (final String line in lines) {
    if (line.startsWith('## ')) {
      inSection = line.trim() == '## Prerequisiti [UTENTE]';
      continue;
    }
    if (!inSection) continue;
    final RegExpMatch? h = head.firstMatch(line);
    if (h == null) continue;
    final String? body = prereqBody(line, h.end - 1);
    if (body == null) continue;
    // Le righe che iniziano con "nessuno" sono dichiarazioni esplicite di
    // assenza e non richiedono una voce nell'elenco.
    if (body.toLowerCase().startsWith('nessuno')) continue;
    out[h.group(1)!] = body;
  }
  return out;
}

/// Corpo del prerequisito: cio' che segue `): ` dopo il titolo del task che
/// apre a `openParen`. `null` se la riga non ha quella forma.
String? prereqBody(String line, int openParen) {
  int depth = 0;
  for (int i = openParen; i < line.length; i++) {
    final String c = line[i];
    if (c == '(') {
      depth++;
    } else if (c == ')') {
      depth--;
      if (depth == 0) {
        final String rest = line.substring(i + 1);
        return rest.startsWith(':') ? rest.substring(1).trim() : null;
      }
    }
  }
  return null;
}

/// Gli id dei task del piano stanno nel ledger di avanzamento, una riga per
/// task: `- [x] E0.1 — titolo (chiude: …) · sha`.
Set<String> planTaskIds(String plan) =>
    RegExp(r'^- \[[ x]\] (E\d+\.\d+)', multiLine: true)
        .allMatches(plan)
        .map((RegExpMatch m) => m.group(1)!)
        .toSet();

/// `E0` non deve combaciare dentro `E0.3`: da qui il lookahead su `[\w.]`.
bool mentions(String references, String ref) =>
    RegExp('(?<![\\w.])${RegExp.escape(ref)}(?![\\w.])').hasMatch(references);

void main() {
  final File doc = File(kPrereqDoc);
  final File plan = File(kPlanDoc);

  test('il documento dei prerequisiti esiste', () {
    expect(doc.existsSync(), isTrue, reason: 'manca $kPrereqDoc (E13.1)');
  });

  test('almeno 20 voci, numerate U1..Un senza buchi ne duplicati', () {
    final List<PrereqEntry> entries = parsePrereqs(doc.readAsLinesSync());
    expect(entries.length, greaterThanOrEqualTo(20));
    expect(
      entries.map((PrereqEntry e) => e.id).toList(),
      List<int>.generate(entries.length, (int i) => i + 1),
    );
    for (final PrereqEntry e in entries) {
      expect(e.title, isNotEmpty, reason: 'U${e.id} senza titolo');
    }
  });

  test('ogni voce ha Dove / Serve prima / Tempo / Sblocca / Task del piano / Fatto', () {
    final List<PrereqEntry> entries = parsePrereqs(doc.readAsLinesSync());
    for (final PrereqEntry e in entries) {
      for (final String field in kRequiredFields) {
        expect(
          e.fields.containsKey(field),
          isTrue,
          reason: 'U${e.id} "${e.title}": manca il campo **$field:**',
        );
      }
      for (final String field in <String>['Dove', 'Serve prima', 'Tempo', 'Sblocca', 'Task del piano']) {
        expect(
          e.fields[field],
          isNotEmpty,
          reason: 'U${e.id} "${e.title}": campo **$field:** vuoto',
        );
      }
      expect(
        e.fields['Fatto'],
        anyOf(<String>['[ ]', '[x]']),
        reason: 'U${e.id}: **Fatto:** deve essere "[ ]" o "[x]"',
      );
    }
  });

  test('nessun placeholder nel documento', () {
    final String body = doc.readAsStringSync();
    for (final String bad in <String>['TBD', 'TODO', 'XXX', 'da definire']) {
      expect(body.contains(bad), isFalse, reason: 'placeholder "$bad" in $kPrereqDoc');
    }
  });

  test('ogni Prerequisito [UTENTE] del piano e coperto da almeno una voce', () {
    expect(plan.existsSync(), isTrue, reason: 'manca $kPlanDoc (piano assemblato)');
    final List<PrereqEntry> entries = parsePrereqs(doc.readAsLinesSync());
    final Map<String, String> planTasks = planPrereqTasks(plan.readAsLinesSync());
    expect(planTasks, isNotEmpty, reason: 'nessun prerequisito trovato nel piano: parser da rivedere');

    for (final MapEntry<String, String> task in planTasks.entries) {
      final String epic = task.key.split('.').first;
      final bool covered = entries.any((PrereqEntry e) {
        final String refs = e.fields['Task del piano'] ?? '';
        return mentions(refs, task.key) || mentions(refs, epic);
      });
      expect(
        covered,
        isTrue,
        reason: 'il prerequisito di ${task.key} non ha voce in $kPrereqDoc: ${task.value}',
      );
    }
  });

  test('i task citati nelle voci esistono davvero nel piano', () {
    final List<PrereqEntry> entries = parsePrereqs(doc.readAsLinesSync());
    final Set<String> taskIds = planTaskIds(plan.readAsStringSync());
    expect(taskIds, isNotEmpty);

    for (final PrereqEntry e in entries) {
      final String refs = e.fields['Task del piano'] ?? '';
      for (final RegExpMatch m in RegExp(r'E\d+\.\d+').allMatches(refs)) {
        expect(
          taskIds.contains(m.group(0)),
          isTrue,
          reason: 'U${e.id} cita ${m.group(0)}, che non esiste nel piano',
        );
      }
    }
  });

  test('i due product id StoreKit sono dichiarati una volta sola e coerenti', () {
    final String body = doc.readAsStringSync();
    expect('com.enzocorsiero.kite.pro.monthly'.allMatches(body).length, 1);
    expect('com.enzocorsiero.kite.pro.yearly'.allMatches(body).length, 1);
    expect(body.contains('4,99 €'), isTrue);
    expect(body.contains('34,99 €'), isTrue);
  });
}
