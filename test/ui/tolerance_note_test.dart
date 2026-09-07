import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/measurement_profile.dart';
import 'package:kite/ui/foundation/widgets/tolerance_note.dart';

/// Guardia permanente contro il ritorno del copy di mockup: `100 Hz` (il
/// watch campiona a 50), `±0.2 m` (tolleranza mai misurata) e il confronto
/// con WOO (validazione mai eseguita). Erano trascritti verbatim da
/// `docs/design/ui-spec.md`, che è un mockup, e mostrati in Profile e in
/// ogni dettaglio sessione come se fossero dati (N221).
void main() {
  test('nessun claim di misura non verificato in lib/ (N221)', () {
    final RegExp banned = RegExp(r'±\s?0\.2|100\s?Hz|\bWOO\b');
    final List<String> hits = <String>[];
    for (final FileSystemEntity e in Directory('lib').listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      final List<String> lines = e.readAsLinesSync();
      for (int i = 0; i < lines.length; i++) {
        if (banned.hasMatch(lines[i])) {
          hits.add('${e.path}:${i + 1}: ${lines[i].trim()}');
        }
      }
    }
    expect(hits, isEmpty,
        reason: 'claim di tolleranza o validazione mai misurati:\n'
            '${hits.join('\n')}');
  });

  test('il copy cita le frequenze reali di campionamento', () {
    expect(kToleranceNoteBody, contains('$kImuSampleHz Hz'));
    expect(kToleranceNoteBody, contains('$kGpsNominalHz Hz'));
    expect(kToleranceNoteInline, contains('$kImuSampleHz Hz'));
  });

  test('finché la tolleranza non è misurata, il copy lo dice e non dà numeri', () {
    expect(kJumpHeightToleranceM, isNull,
        reason: 'nessun ± può comparire prima del field test (E13)');
    expect(kToleranceNoteBody.toLowerCase(), contains('not published yet'));
    expect(kJumpArcNote.toLowerCase(), contains('not yet measured'));
  });

  test('il valore di kImuSampleHz è quello imposto dal watch', () {
    // ios/KiteWatch/Sensors/MotionProvider.swift, `interval(for:)`: la cadenza
    // dipende dalla modalità di campionamento (N152). Il copy parla di 50 Hz e
    // resta vero dove conta: `eco` (0.1 s = 10 Hz) scatta solo dopo un minuto
    // continuo sotto `idleSpeedMs`, cioè da fermo, dove nessun salto e nessuna
    // metrica sono misurabili — e si torna a `full` al primo fix in movimento.
    final File provider = File('ios/KiteWatch/Sensors/MotionProvider.swift');
    expect(provider.existsSync(), isTrue);
    expect(provider.readAsStringSync(),
        contains('mode == .full ? 0.02 : 0.1'));
    expect(kImuSampleHz, 50);
  });
}
