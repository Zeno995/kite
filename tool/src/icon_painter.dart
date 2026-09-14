// Rasterizzatore del marchio Kite (docs/design/brand/kite_mark.svg,
// ui-spec §04): rombo amber a tratto pieno + croce di briglie al 40%.
//
// Analitico invece che via SVG: il marchio è fatto di sole rette, quindi la
// copertura di ogni pixel si calcola dalla distanza al bordo e il risultato
// è identico byte per byte a ogni esecuzione — condizione per poterlo
// verificare in un test e rigenerarlo senza diff spurii.
//
// Nessun import da lib/: i colori sono ricopiati dai token
// (lib/ui/foundation/tokens.dart) e il test di tracciabilità in
// test/tool/icon_painter_test.dart li tiene allineati.
import 'dart:math' as math;

import 'package:image/image.dart' as img;

/// `signal` dark — ui-spec §1.1, tokens.dart:154. È l'amber di tutte le
/// icone di app: il marchio vive sempre su fondo scuro.
const int kSignalDark = 0xFFC24B;

/// Amber del marchio su fondo chiaro. Non usato dalle icone di app; il
/// token `signal` light è oggi più scuro (`0xFF8A5800`, tokens.dart:176,
/// ritarato per il contrasto sul testo), qui il marchio resta leggibile
/// senza scendere fin lì.
const int kSignalLight = 0xB87500;

/// `bg.ink` dark — tokens.dart:145.
const int kInkDark = 0x0B0F12;

/// `bg.ink` light — tokens.dart:167.
const int kInkLight = 0xF2F5F4;

/// Rapporto fra la diagonale del rombo e il lato dell'icona.
const double kDefaultMarkFraction = 0.62;

/// Tratto del canopy rispetto alla semi-diagonale: 1.6/11 nel viewBox 28
/// del vettore sorgente.
const double _strokeOverRadius = 1.6 / 11;

/// Le briglie sono a tratto 1 dove il canopy è 1.6.
const double _bridleOverStroke = 1.0 / 1.6;

int _r(int rgb) => (rgb >> 16) & 0xFF;
int _g(int rgb) => (rgb >> 8) & 0xFF;
int _b(int rgb) => rgb & 0xFF;

/// Copertura antialiasata di un tratto di semi-spessore [halfWidth] a
/// distanza [d] dal suo asse: rampa lineare di 1 px, come farebbe un
/// rasterizzatore vettoriale.
double _coverage(double d, double halfWidth) {
  final double v = halfWidth + 0.5 - d;
  if (v <= 0) return 0;
  if (v >= 1) return 1;
  return v;
}

/// Disegna il marchio centrato su un quadrato di lato [size].
///
/// [fg] e [bg] sono `0xRRGGBB`. Con [bg] `null` lo sfondo è trasparente e
/// l'immagine ha 4 canali; con [bg] opaco l'immagine ne ha 3 — l'icona
/// marketing 1024 di App Store non può contenere alpha (ITMS-90717).
/// Con [circleBackground] lo sfondo è un disco (icone legacy Android, che
/// il launcher non maschera).
img.Image paintKiteMark({
  required int size,
  required int fg,
  int? bg,
  bool circleBackground = false,
  double markFraction = kDefaultMarkFraction,
  double bridleAlpha = 0.4,
}) {
  final bool needsAlpha = bg == null || circleBackground;
  final img.Image out =
      img.Image(width: size, height: size, numChannels: needsAlpha ? 4 : 3);

  final double c = (size - 1) / 2;
  final double radius = markFraction * size / 2;
  final double strokeHalf = radius * _strokeOverRadius / 2;
  final double bridleHalf = strokeHalf * _bridleOverStroke;
  final double discRadius = size / 2 - 0.5;

  final int fr = _r(fg), fgG = _g(fg), fb = _b(fg);
  final int br = bg == null ? 0 : _r(bg);
  final int bgG = bg == null ? 0 : _g(bg);
  final int bb = bg == null ? 0 : _b(bg);

  for (int y = 0; y < size; y++) {
    for (int x = 0; x < size; x++) {
      final double dx = (x - c).abs();
      final double dy = (y - c).abs();

      // Rombo |dx| + |dy| = radius: per un rombo a 45° la distanza
      // euclidea dal bordo è la differenza L1 divisa per √2.
      final double dDiamond = ((dx + dy) - radius).abs() / math.sqrt2;
      final double aCanopy = _coverage(dDiamond, strokeHalf);

      // Briglie: segmento verticale e orizzontale, troncati al rombo.
      final double oy = dy - radius;
      final double dVert = oy <= 0 ? dx : math.sqrt(dx * dx + oy * oy);
      final double ox = dx - radius;
      final double dHorz = ox <= 0 ? dy : math.sqrt(dy * dy + ox * ox);
      final double aBridle =
          _coverage(math.min(dVert, dHorz), bridleHalf) * bridleAlpha;

      // Stesso colore per canopy e briglie: basta comporre le due coperture.
      final double a = aCanopy + aBridle * (1 - aCanopy);

      if (bg == null) {
        out.setPixelRgba(x, y, fr, fgG, fb, (a * 255).round());
        continue;
      }

      final int mr = (fr * a + br * (1 - a)).round();
      final int mg = (fgG * a + bgG * (1 - a)).round();
      final int mb = (fb * a + bb * (1 - a)).round();

      if (!circleBackground) {
        out.setPixelRgb(x, y, mr, mg, mb);
        continue;
      }

      final double dCenter =
          math.sqrt((x - c) * (x - c) + (y - c) * (y - c));
      final double disc = _coverage(dCenter - discRadius + 0.5, 0.5);
      out.setPixelRgba(x, y, mr, mg, mb, (disc * 255).round());
    }
  }
  return out;
}

/// Il PNG codificato, per scriverlo su disco o confrontarlo in un test.
List<int> kiteMarkPngBytes({
  required int size,
  required int fg,
  int? bg,
  bool circleBackground = false,
  double markFraction = kDefaultMarkFraction,
}) =>
    img.encodePng(paintKiteMark(
      size: size,
      fg: fg,
      bg: bg,
      circleBackground: circleBackground,
      markFraction: markFraction,
    ));
