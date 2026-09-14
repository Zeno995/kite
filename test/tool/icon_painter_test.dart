// Rasterizzatore del marchio: geometria e canali, verificati pixel per
// pixel. Nessun file su disco viene toccato qui (quello è
// test/tool/app_icons_test.dart): questi test descrivono la funzione pura.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../../tool/src/icon_painter.dart';

void main() {
  group('paintKiteMark — geometria', () {
    const int size = 256;
    final img.Image icon =
        paintKiteMark(size: size, fg: kSignalDark, bg: kInkDark);

    // Coordinate derivate dagli stessi parametri del painter, così il test
    // resta valido se markFraction cambia.
    final double c = (size - 1) / 2;
    final double r = 0.62 * size / 2;

    test('immagine quadrata della taglia richiesta', () {
      expect(icon.width, size);
      expect(icon.height, size);
    });

    test('con sfondo opaco non ha canale alpha (App Store rifiuta l\'alpha)', () {
      expect(icon.numChannels, 3);
    });

    test('gli angoli sono bg.ink', () {
      final img.Pixel p = icon.getPixel(0, 0);
      expect(p.r.round(), 0x0B);
      expect(p.g.round(), 0x0F);
      expect(p.b.round(), 0x12);
    });

    test('il vertice destro del rombo è amber pieno', () {
      final img.Pixel p = icon.getPixel((c + r).round(), c.round());
      expect(p.r.round(), greaterThan(0xE0));
      expect(p.g.round(), greaterThan(0x90));
      expect(p.b.round(), lessThan(0x90));
    });

    test('il centro è sull\'incrocio delle briglie: amber al 40% su ink', () {
      final img.Pixel p = icon.getPixel(c.round(), c.round());
      // 0x0B + (0xFF - 0x0B) * 0.4 ≈ 0x6C
      expect(p.r.round(), inInclusiveRange(0x58, 0x80));
      expect(p.r.round(), lessThan(0xE0), reason: 'non è tratto pieno');
      expect(p.r.round(), greaterThan(0x30), reason: 'non è sfondo nudo');
    });

    test('un punto interno lontano da rombo e briglie resta sfondo', () {
      final img.Pixel p =
          icon.getPixel((c + r * 0.5).round(), (c + r * 0.2).round());
      expect(p.r.round(), 0x0B);
      expect(p.g.round(), 0x0F);
      expect(p.b.round(), 0x12);
    });

    test('un punto esterno al rombo resta sfondo', () {
      final img.Pixel p =
          icon.getPixel((c + r * 0.9).round(), (c + r * 0.9).round());
      expect(p.r.round(), 0x0B);
    });
  });

  group('paintKiteMark — varianti', () {
    test('senza sfondo il canale alpha esiste e gli angoli sono trasparenti', () {
      final img.Image icon = paintKiteMark(size: 128, fg: kSignalDark);
      expect(icon.numChannels, 4);
      expect(icon.getPixel(0, 0).a.round(), 0);
      final double c = (128 - 1) / 2;
      final double r = 0.62 * 128 / 2;
      expect(icon.getPixel((c + r).round(), c.round()).a.round(),
          greaterThan(0xE0));
    });

    test('sfondo circolare: angoli trasparenti, centro opaco', () {
      final img.Image icon = paintKiteMark(
          size: 192, fg: kSignalDark, bg: kInkDark, circleBackground: true);
      expect(icon.numChannels, 4);
      expect(icon.getPixel(2, 2).a.round(), 0);
      expect(icon.getPixel(96, 20).a.round(), greaterThan(0xE0));
    });

    test('marchio chiaro: amber scuro su ink chiaro, per il tema light', () {
      final img.Image icon =
          paintKiteMark(size: 64, fg: kSignalLight, bg: kInkLight);
      expect(icon.getPixel(0, 0).r.round(), 0xF2);
      final double c = (64 - 1) / 2;
      final double r = 0.62 * 64 / 2;
      // Banda stretta intorno al canale rosso del token `signal` light
      // (0x8A5800, tokens.dart:176): tolleranza solo per l'antialias.
      expect(icon.getPixel((c + r).round(), c.round()).r.round(),
          inInclusiveRange(0x80, 0x94));
    });

    test('taglie piccole restano leggibili: il tratto è almeno 1 px', () {
      final img.Image icon =
          paintKiteMark(size: 29, fg: kSignalDark, bg: kInkDark);
      final double c = (29 - 1) / 2;
      final double r = 0.62 * 29 / 2;
      expect(icon.getPixel((c + r).round(), c.round()).r.round(),
          greaterThan(0x60));
    });

    test('è deterministico: due chiamate danno gli stessi byte', () {
      final List<int> a = kiteMarkPngBytes(size: 64, fg: kSignalDark, bg: kInkDark);
      final List<int> b = kiteMarkPngBytes(size: 64, fg: kSignalDark, bg: kInkDark);
      expect(a, b);
    });
  });

  group('tracciabilità con il vettore sorgente', () {
    test('kite_mark.svg documenta gli stessi due path e lo stesso amber', () {
      final String svg =
          File('docs/design/brand/kite_mark.svg').readAsStringSync();
      expect(svg, contains('M14 2 L25 14 L14 26 L3 14 Z'));
      expect(svg, contains('M14 2 L14 26 M3 14 L25 14'));
      expect(svg, contains('#FFC24B'));
      expect(kSignalDark, 0xFFC24B);
      // I colori vengono solo dai token (ui-spec §4): nessuna variante
      // inventata per le icone.
      expect(kSignalLight, 0x8A5800, reason: 'tokens.dart:176 signal light');
      expect(kInkDark, 0x0B0F12, reason: 'tokens.dart:145 bgInk dark');
      expect(kInkLight, 0xF2F5F4, reason: 'tokens.dart:167 bgInk light');
    });
  });
}
