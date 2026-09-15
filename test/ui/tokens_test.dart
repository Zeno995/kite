import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/ui/foundation/tokens.dart';
import 'package:kite/ui/foundation/typography.dart';

void main() {
  group('KiteColors', () {
    test('dark bgInk matches ui-spec §1.1', () {
      expect(KiteColors.dark.bgInk, const Color(0xFF0B0F12));
    });

    test('dark signal (amber) matches ui-spec §1.1', () {
      expect(KiteColors.dark.signal, const Color(0xFFFFC24B));
    });

    test(
      'light signal (amber, darkened for contrast) matches ui-spec §1.2',
      () {
        expect(KiteColors.light.signal, const Color(0xFF8A5800));
      },
    );

    test('dark and light expose the same semantic surface', () {
      expect(KiteColors.dark.bgSurface, const Color(0xFF121A1F));
      expect(KiteColors.light.bgSurface, const Color(0xFFFFFFFF));
    });

    test('no text.faint token exists — fine print uses textTertiary', () {
      // Compile-time guarantee: KiteColors has no `textFaint` field. This
      // test documents the contrast fix from ui-spec §1.1 (promoting fine
      // print away from the undocumented, sub-4.5:1 "faint" tier).
      expect(KiteColors.dark.textTertiary, const Color(0xFF7A8D94));
      expect(KiteColors.light.textTertiary, const Color(0xFF556369));
    });

    test(
      'bgImmersive is reserved for full-bleed replay, darker than bgInk',
      () {
        expect(KiteColors.dark.bgImmersive, const Color(0xFF07090B));
      },
    );
  });

  group('KiteSpacing / KiteRadii', () {
    test('4pt spacing scale matches ui-spec §1.5', () {
      expect(KiteSpacing.s1, 4);
      expect(KiteSpacing.s2, 8);
      expect(KiteSpacing.s3, 12);
      expect(KiteSpacing.s4, 16);
      expect(KiteSpacing.s5, 20);
      expect(KiteSpacing.s6, 24);
      expect(KiteSpacing.s8, 32);
      expect(KiteSpacing.s10, 40);
    });

    test('radii match ui-spec §1.5', () {
      expect(KiteRadii.r1, 3);
      expect(KiteRadii.r2, 5);
      expect(KiteRadii.r3, 8);
      expect(KiteRadii.rFull, 999);
    });
  });

  group('Motion', () {
    test('kiteCurve is the standard cubic-bezier(.2,.8,.2,1)', () {
      expect(kiteCurve.a, 0.2);
      expect(kiteCurve.b, 0.8);
      expect(kiteCurve.c, 0.2);
      expect(kiteCurve.d, 1.0);
    });

    test('standard durations match ui-spec §1.7', () {
      expect(KiteDurations.crossfade, const Duration(milliseconds: 180));
      expect(KiteDurations.tick, const Duration(milliseconds: 240));
      expect(KiteDurations.gpsRing, const Duration(milliseconds: 400));
      expect(KiteDurations.dim, const Duration(milliseconds: 600));
      expect(KiteDurations.arc, const Duration(milliseconds: 780));
    });
  });

  group('KiteText', () {
    test('metricMd uses tabular figures (no reflow on digit change)', () {
      final style = KiteText.metricMd(color: KiteColors.dark.textPrimary);
      expect(style.fontFeatures, contains(const FontFeature.tabularFigures()));
      expect(style.fontFamily, 'IBMPlexMono');
      expect(style.fontSize, 22);
    });

    test('metricHero and metricLg also use tabular figures', () {
      expect(
        KiteText.metricHero(color: KiteColors.dark.signal).fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
      expect(
        KiteText.metricLg(color: KiteColors.dark.signal).fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    });

    test('label letterSpacing is 9 × 0.16em ≈ 1.44', () {
      final style = KiteText.label(color: KiteColors.dark.textTertiary);
      expect(style.letterSpacing, closeTo(1.44, 0.001));
    });

    test('label uppercase helper transforms text', () {
      expect(KiteText.uppercase('foil time · 71%'), 'FOIL TIME · 71%');
    });

    test('titleLg is Archivo 700', () {
      final style = KiteText.titleLg(color: KiteColors.dark.textPrimary);
      expect(style.fontFamily, 'Archivo');
      expect(style.fontWeight, FontWeight.w700);
      expect(style.fontSize, 25);
    });
  });

  group('WCAG — ui-spec §1.5: ≥4.5:1 testo, ≥3:1 confini dei controlli', () {
    for (final (String name, KiteColors c) in [
      ('dark', KiteColors.dark),
      ('light', KiteColors.light),
    ]) {
      test('$name: textTertiary ≥4.5 su bgInk e bgSurface', () {
        expect(contrastRatio(c.textTertiary, c.bgInk), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(c.textTertiary, c.bgSurface), greaterThanOrEqualTo(4.5));
      });

      test('$name: textMuted ≥4.5 su bgRaised (testo dei bottom sheet)', () {
        expect(contrastRatio(c.textMuted, c.bgRaised), greaterThanOrEqualTo(4.5));
      });

      test('$name: signal ≥4.5 su bgInk/bgSurface, onSignal ≥4.5 su signal', () {
        expect(contrastRatio(c.signal, c.bgInk), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(c.signal, c.bgSurface), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(c.onSignal, c.signal), greaterThanOrEqualTo(4.5));
      });

      test('$name: hairlineStrong composto su bgInk ≥3:1 (WCAG 1.4.11)', () {
        final Color composed = Color.alphaBlend(c.hairlineStrong, c.bgInk);
        expect(contrastRatio(composed, c.bgInk), greaterThanOrEqualTo(3.0));
      });

      // Fix round 1 (N274/N292 review, grade_badge finding): il badge C
      // (`grade_badge.dart`) è un fondo `alert` PIENO (non un tint), quindi
      // il vero confine di contrasto è testo/fondo diretto — indipendente
      // dalla superficie sottostante (`bgRaised` nel sheet "all jumps",
      // `bgImmersive` nel replay). Il vecchio test misurava un tint al 10%
      // sopra `bgSurface`, superficie su cui il badge non è mai disegnato:
      // passava (light 4.5x) mentre il render reale su `bgRaised` era sotto
      // soglia (light 3.53:1) — falsa garanzia.
      test('$name: badge C — onSignal su alert (fondo pieno) ≥4.5', () {
        expect(contrastRatio(c.onSignal, c.alert), greaterThanOrEqualTo(4.5));
      });
    }
  });

  // Fix round 2 (rilievo 1): fino a qui la regola N274 «testo tertiary su
  // bgRaised → textMuted» viveva solo nella prosa del brief e nei commenti.
  // Questi due test la rendono eseguibile: il primo dice *perché* esiste,
  // il secondo impedisce che rientri dalla finestra in una sheet nuova.
  group('Regola N274 — testo dentro una sheet bgRaised', () {
    test('textTertiary non basta su bgRaised (dark), textMuted sì', () {
      // È il tema dark il caso che fallisce: 4.25:1, sotto la soglia 4.5.
      // In light il re-tune di E6.2 porta textTertiary a 4.69:1 — di un
      // soffio sopra — ma la regola resta unica per entrambi i temi, così
      // il tier del testo di una sheet non dipende dal tema attivo.
      expect(
        contrastRatio(KiteColors.dark.textTertiary, KiteColors.dark.bgRaised),
        lessThan(4.5),
      );
      for (final KiteColors c in [KiteColors.dark, KiteColors.light]) {
        expect(
          contrastRatio(c.textMuted, c.bgRaised),
          greaterThanOrEqualTo(4.5),
        );
      }
    });

    test('nessuna sheet su bgRaised usa colors.textTertiary', () {
      final List<String> offenders = <String>[];
      final List<File> sheets = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((File f) => f.path.endsWith('_sheet.dart'))
          .toList();
      // Guardia contro un glob che smette di trovare i file (rename di
      // cartelle, cwd diversa): se la lista si svuota il test non deve
      // passare in silenzio.
      expect(sheets.length, greaterThanOrEqualTo(8));
      for (final File f in sheets) {
        final List<String> lines = f.readAsLinesSync();
        if (!lines.any((String l) => l.contains('bgRaised'))) continue;
        for (int i = 0; i < lines.length; i++) {
          final String line = lines[i];
          if (line.trimLeft().startsWith('//')) continue; // commenti storici
          if (line.contains('textTertiary')) {
            offenders.add('${f.path}:${i + 1}');
          }
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            'ui-spec §1.3: dentro una sheet bgRaised il tier è textMuted, '
            'non textTertiary (N274). Call site fuori regola: $offenders',
      );
    });
  });
}

double _luminance(Color c) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

/// Rapporto di contrasto WCAG 2.1 fra due colori opachi.
double contrastRatio(Color a, Color b) {
  final double la = _luminance(a);
  final double lb = _luminance(b);
  final double hi = math.max(la, lb);
  final double lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}
