/// Tolerance / measurement footnote — ui-spec §2, recurring pattern,
/// **always a dashed-border box or inline mono text, never a tooltip**.
///
/// La forma (box tratteggiato o mono text inline) è quella del mockup; il
/// *copy* no — vedi la nota su [kToleranceNoteBody] (N221). Usato qui come
/// default `text`, così le schermate che vogliono "la nota standard" la
/// aggiungono con zero copy da trascrivere a mano.
library;

import 'package:flutter/material.dart';

import '../../../domain/measurement_profile.dart';
import '../tokens.dart';
import '../typography.dart';

/// Copy della nota di misura, derivato dai parametri reali di campionamento
/// (`domain/measurement_profile.dart`) e non dal mockup di `ui-spec.md`.
///
/// Il testo precedente dichiarava una frequenza doppia di quella vera —
/// cento hertz, mentre il watch campiona a cinquanta — una tolleranza su
/// altezza, airtime e velocità mai misurata su un solo salto reale, e un
/// confronto con un dispositivo di riferimento esterno mai eseguito: era
/// copy di mockup trascritto verbatim e mostrato all'utente come dato
/// (N221). Finché il field test non produce i residui, la nota dichiara
/// *come* si misura e ammette che la tolleranza non c'è ancora.
const String kToleranceNoteHeadline =
    'MEASUREMENT NOTE — always on screen, never hidden:';
const String kToleranceNoteBody =
    'Watch GPS at about $kGpsNominalHz Hz + IMU at $kImuSampleHz Hz, '
    'aggregated into ${kImuWindowMs ~/ 1000} s windows. Heights, airtimes '
    'and speeds are estimates from these samples: tolerance is not '
    'published yet — it will be measured against reference sessions before '
    'it appears here.';

/// Variante inline (ui-spec §2: "no box, just note-style mono text").
const String kToleranceNoteInline =
    'Watch GPS ~$kGpsNominalHz Hz + IMU $kImuSampleHz Hz. '
    'Tolerance not yet measured.';

/// Nota sotto l'arco di altitudine del jump replay. L'arco è una parabola
/// stilizzata costruita dai valori del salto (altezza e airtime), non una
/// traiettoria ricostruita da sensori, e l'area ombreggiata è decorazione:
/// chiamarla "ricostruita da GPS + fusione accelerometro" o allegarle una
/// banda di tolleranza in metri attribuiva alla figura una provenienza e
/// una precisione che non ha (N178/N221).
///
/// Il brief di E5.7 chiedeva una seconda frase con un valore di tolleranza
/// in metri sulla banda ombreggiata: quel numero non è mai stato misurato
/// (vedi sopra) e il guard N221 in `test/ui/tolerance_note_test.dart` fa
/// fallire l'intera suite se un numero così compare in `lib/`. La round 1
/// del fix E5.7 aveva omesso la frase; qui viene riformulata per nominare
/// comunque la banda ombreggiata — così l'utente sa che esiste ed è
/// decorativa — senza allegarle un numero inventato (review E5.7 round 1,
/// rilievo 1).
const String kJumpArcNote =
    'Stylised arc from measured height and airtime — not a sensor trace. '
    'Shaded band is decorative, not a measurement band — tolerance not '
    'yet measured.';

class ToleranceNote extends StatelessWidget {
  /// Dashed-border box variant — `1px dashed rgba(255,255,255,.16–.18)`
  /// border, `r-2`, info-circle glyph + mono note text.
  const ToleranceNote({
    super.key,
    required this.colors,
    this.headline = kToleranceNoteHeadline,
    this.body = kToleranceNoteBody,
  }) : _inline = false,
       _inlineText = null;

  /// Inline variant — no box, just `note`-style mono text, used directly
  /// under stat blocks.
  const ToleranceNote.inline({
    super.key,
    required this.colors,
    String text = kToleranceNoteInline,
  }) : _inline = true,
       _inlineText = text,
       headline = null,
       body = null;

  final KiteColors colors;
  final String? headline;
  final String? body;
  final bool _inline;
  final String? _inlineText;

  @override
  Widget build(BuildContext context) {
    if (_inline) {
      return Text(
        _inlineText!,
        style: KiteText.note(color: colors.textTertiary),
      );
    }
    return CustomPaint(
      painter: _DashedBorderPainter(
        color: colors.hairline,
        radius: KiteRadii.r2,
      ),
      child: Padding(
        padding: const EdgeInsets.all(KiteSpacing.s3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CustomPaint(painter: _InfoGlyphPainter(colors.textMuted)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: headline != null ? '$headline\n' : '',
                  style: KiteText.note(color: colors.textMuted),
                  children: [
                    TextSpan(
                      text: body,
                      style: KiteText.note(color: colors.textTertiary),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  static const double _strokeWidth = 1;
  static const double _dashLength = 4;
  static const double _gapLength = 3;

  @override
  void paint(Canvas canvas, Size size) {
    final RRect rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    ).deflate(_strokeWidth / 2);
    final Path path = Path()..addRRect(rrect);
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _strokeWidth;

    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final double next = distance + _dashLength;
        canvas.drawPath(
          metric.extractPath(distance, next.clamp(0, metric.length)),
          paint,
        );
        distance = next + _gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) =>
      color != oldDelegate.color || radius != oldDelegate.radius;
}

/// A tiny info-circle glyph in the same 1.6px-stroke language as
/// `icons.dart` — not part of that file's fixed, explicitly-named icon set,
/// so it's kept local/private to this one component.
class _InfoGlyphPainter extends CustomPainter {
  const _InfoGlyphPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = size.center(Offset.zero);
    final double r = size.shortestSide / 2 - 1;
    final Paint stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.square;
    canvas.drawCircle(center, r, stroke);
    canvas.drawLine(
      Offset(center.dx, center.dy - r * 0.05),
      Offset(center.dx, center.dy + r * 0.55),
      stroke,
    );
    canvas.drawCircle(
      Offset(center.dx, center.dy - r * 0.55),
      0.9,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _InfoGlyphPainter oldDelegate) =>
      color != oldDelegate.color;
}
