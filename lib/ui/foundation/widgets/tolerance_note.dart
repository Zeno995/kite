/// Tolerance / measurement footnote — ui-spec §2, recurring pattern,
/// **always a dashed-border box or inline mono text, never a tooltip**.
///
/// Canonical (boxed) copy and the shorter inline variant are both quoted
/// verbatim in ui-spec §2/§4 — used here as the default `text`, so screens
/// that just need "the standard note" can drop this in with zero copy to
/// hand-type (and zero risk of transcribing it slightly wrong).
library;

import 'package:flutter/material.dart';

import '../tokens.dart';
import '../typography.dart';

/// Canonical boxed copy (ui-spec §2/§4), split at the colon: [ToleranceNote]
/// renders the headline in `text.muted` and the rest in `text.tertiary`,
/// matching the mockup's two-tone note (`#8FA1A9` then `#5C6E75` — the
/// latter promoted to `textTertiary` per tokens.dart's contrast fix).
const String kToleranceNoteHeadline =
    'MEASUREMENT NOTE — always on screen, never hidden:';
const String kToleranceNoteBody =
    'Watch GPS + IMU, 100 Hz. Height ±0.2 m · airtime ±0.05 s · speed ±0.3 kt. '
    'Validated against WOO 3.0 over 240 jumps.';

/// Shorter inline variant (ui-spec §2: "no box, just note-style mono text").
const String kToleranceNoteInline =
    'Watch GPS + IMU at 100 Hz. Height ±0.2 m · airtime ±0.05 s · speed ±0.3 kt.';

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
