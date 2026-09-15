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
import '../../../l10n/app_localizations.dart';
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
String toleranceNoteHeadline(AppLocalizations l10n) =>
    l10n.toleranceNoteHeadline;

String toleranceNoteBody(AppLocalizations l10n) => l10n.toleranceNoteBody(
  kGpsNominalHz,
  kImuSampleHz,
  kImuWindowMs ~/ 1000,
);

/// Variante inline (ui-spec §2: "no box, just note-style mono text").
String toleranceNoteInline(AppLocalizations l10n) =>
    l10n.toleranceNoteInline(kGpsNominalHz, kImuSampleHz);

/// Nota sotto l'arco di altitudine del jump replay. L'arco è una parabola
/// stilizzata costruita dai valori del salto (altezza e airtime), non una
/// traiettoria ricostruita da sensori: chiamarla "ricostruita da GPS +
/// fusione accelerometro" attribuiva alla figura una provenienza che non ha
/// (N178).
///
/// La seconda frase dipende dal dato, non dal mockup. Il brief di E5.7
/// chiedeva di descrivere la banda ombreggiata come una banda di tolleranza
/// con un valore in metri: quel valore è [kJumpHeightToleranceM], che resta
/// `null` finché il field test (E13) non lo misura (N221). Finché è `null`
/// la banda viene dichiarata per quello che è — decorazione — e nessun
/// numero compare; appena E13 popola la costante, la frase del brief esce
/// da sola con la tolleranza vera, senza altre modifiche a questo file.
///
/// [toleranceM] è un parametro solo per poter esercitare entrambi i rami
/// nei test: in app il valore è sempre quello del profilo di misura.
String jumpArcNote(
  AppLocalizations l10n, {
  double? toleranceM = kJumpHeightToleranceM,
}) {
  if (toleranceM == null) return l10n.jumpArcNoteDecorative;
  return l10n.jumpArcNoteTolerance(_formatMetres(toleranceM));
}

/// Il valore di tolleranza col segno, senza zeri decimali inutili
/// (`0.20` → `0.2`), nella forma usata dal copy.
String _formatMetres(double m) {
  final String fixed = m.toStringAsFixed(2);
  final String trimmed = fixed.contains('.')
      ? fixed.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '')
      : fixed;
  return '\u00b1$trimmed';
}

/// La nota mostrata in app, derivata da [kJumpHeightToleranceM].
String kiteJumpArcNote(AppLocalizations l10n) => jumpArcNote(l10n);

/// Sentinella di "usa la nota standard": distinta da `null`, che i due
/// chiamanti con copy propria usano per *togliere* headline o body.
const String _kStandardNote = '\u0000standard';

class ToleranceNote extends StatelessWidget {
  /// Dashed-border box variant — `1px dashed rgba(255,255,255,.16–.18)`
  /// border, `r-2`, info-circle glyph + mono note text.
  /// [headline]/[body] `null` non significa "vuoto" ma "usa la nota
  /// standard": la copy di default esce dall'ARB e serve un `BuildContext`,
  /// quindi non può essere un valore di default nel costruttore.
  const ToleranceNote({
    super.key,
    required this.colors,
    this.headline = _kStandardNote,
    this.body = _kStandardNote,
  }) : _inline = false,
       _inlineText = null;

  /// Inline variant — no box, just `note`-style mono text, used directly
  /// under stat blocks.
  const ToleranceNote.inline({
    super.key,
    required this.colors,
    String? text,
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
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (_inline) {
      return Text(
        _inlineText ?? toleranceNoteInline(l10n),
        style: KiteText.note(color: colors.textTertiary),
      );
    }
    final String? resolvedHeadline = identical(headline, _kStandardNote)
        ? toleranceNoteHeadline(l10n)
        : headline;
    final String? resolvedBody = identical(body, _kStandardNote)
        ? toleranceNoteBody(l10n)
        : body;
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
                  text: resolvedHeadline != null ? '$resolvedHeadline\n' : '',
                  style: KiteText.note(color: colors.textMuted),
                  children: [
                    TextSpan(
                      text: resolvedBody,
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
