import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:kite/domain/measurement_profile.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/ui/foundation/widgets/tolerance_note.dart';

/// Guardia permanente contro il ritorno del copy di mockup: `100 Hz` (il
/// watch campiona a 50), `±0.2 m` (tolleranza mai misurata) e il confronto
/// con WOO (validazione mai eseguita). Erano trascritti verbatim da
/// `docs/design/ui-spec.md`, che è un mockup, e mostrati in Profile e in
/// ogni dettaglio sessione come se fossero dati (N221).
final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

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
    expect(toleranceNoteBody(_en), contains('$kImuSampleHz Hz'));
    expect(toleranceNoteBody(_en), contains('$kGpsNominalHz Hz'));
    expect(toleranceNoteInline(_en), contains('$kImuSampleHz Hz'));
  });

  test('finché la tolleranza non è misurata, il copy lo dice e non dà numeri', () {
    expect(kJumpHeightToleranceM, isNull,
        reason: 'nessun ± può comparire prima del field test (E13)');
    expect(toleranceNoteBody(_en).toLowerCase(), contains('not published yet'));
    expect(kiteJumpArcNote(_en).toLowerCase(), contains('not yet measured'));
  });

  test('la nota del jump replay segue il dato, non il mockup (N178)', () {
    // Ramo di oggi: nessuna tolleranza misurata, nessun numero in copy, e la
    // banda ombreggiata dichiarata per quello che è.
    final String senzaTolleranza = jumpArcNote(_en, toleranceM: null);
    expect(senzaTolleranza, kiteJumpArcNote(_en));
    expect(senzaTolleranza, contains('not a sensor trace'));
    expect(senzaTolleranza, contains('Shaded band is decorative'));
    expect(senzaTolleranza, isNot(contains('\u00b1')));
    expect(RegExp(r'[0-9]').hasMatch(senzaTolleranza), isFalse);

    // Ramo dopo E13: la frase chiesta dal brief di E5.7 esce da sola appena
    // `kJumpHeightToleranceM` porta un valore misurato — nessun altro
    // intervento sul copy. Il numero vive solo qui, nel test, mai in `lib/`.
    expect(
      jumpArcNote(_en, toleranceM: 0.2),
      'Stylised arc from measured height and airtime — not a sensor trace. '
      'Shaded band = \u00b10.2 m tolerance.',
    );
    expect(jumpArcNote(_en, toleranceM: 0.35), endsWith('\u00b10.35 m tolerance.'));
    expect(jumpArcNote(_en, toleranceM: 1), endsWith('\u00b11 m tolerance.'));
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
