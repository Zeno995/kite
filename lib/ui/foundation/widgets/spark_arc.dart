/// Jump arc sparkline — ui-spec §2 ("hero + row" jump card, small dashed-arc
/// sparkline with a dot at apex) and §1.7 ("Jump replay" motion: altitude
/// arc traces via SVG `stroke-dasharray`/`stroke-dashoffset`, the `kx-draw`
/// keyframe). [progress] is the draw-in animation input (0..1) a screen
/// drives with an [AnimationController] to reproduce `kx-draw` — this widget
/// itself does not animate on its own.
library;

import 'package:flutter/material.dart';

class SparkArc extends StatelessWidget {
  const SparkArc({
    super.key,
    required this.color,
    this.progress = 1.0,
    this.showBaseline = true,
    this.baselineColor,
    this.showApexDot = true,
    this.showToleranceBand = false,
    this.strokeWidth = 1.6,
    this.apexScale = 1.0,
  });

  /// Arc stroke colour — typically `colors.signal` (height/PB arcs) or
  /// `colors.measure` (speed/track arcs), per ui-spec §2 "Charts".
  final Color color;

  /// Draw-in progress, 0..1 — the `kx-draw` animation input (ui-spec §1.7:
  /// "120–900ms: altitude arc traces at the jump's real time-scale").
  final double progress;
  final bool showBaseline;

  /// Defaults to [color] at 16% opacity if unset.
  final Color? baselineColor;
  final bool showApexDot;

  /// ±tolerance band under the curve, ui-spec §1.7: "±tolerance band fades
  /// in behind the arc at 24% opacity".
  final bool showToleranceBand;
  final double strokeWidth;

  /// 0..1 — quanto in alto sale l'apice rispetto al box: 1 = arco pieno
  /// (default storico), 0 = piatto. History lo lega a `altezza / PB` così
  /// due salti diversi non disegnano lo stesso glifo (N180).
  final double apexScale;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _SparkArcPainter(
        color: color,
        progress: progress.clamp(0, 1).toDouble(),
        showBaseline: showBaseline,
        baselineColor: baselineColor ?? color.withValues(alpha: 0.16),
        showApexDot: showApexDot,
        showToleranceBand: showToleranceBand,
        strokeWidth: strokeWidth,
        apexScale: apexScale.clamp(0, 1).toDouble(),
      ),
    );
  }
}

class _SparkArcPainter extends CustomPainter {
  const _SparkArcPainter({
    required this.color,
    required this.progress,
    required this.showBaseline,
    required this.baselineColor,
    required this.showApexDot,
    required this.showToleranceBand,
    required this.strokeWidth,
    required this.apexScale,
  });

  final Color color;
  final double progress;
  final bool showBaseline;
  final Color baselineColor;
  final bool showApexDot;
  final bool showToleranceBand;
  final double strokeWidth;
  final double apexScale;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final double inset = strokeWidth;
    final double baselineY = size.height - inset;
    final Offset start = Offset(inset, baselineY);
    final Offset end = Offset(size.width - inset, baselineY);
    // Apex pulled up towards the top of the box — a stylised quadratic
    // "jump arc", not a physically-accurate trajectory (matches the
    // mockup's own sparklines, e.g. `M3,47 Q39,-4 75,47`).
    // Control point: a scala 1 vale l'originale `-size.height * 0.12`, a
    // scala 0 coincide con la baseline (arco piatto).
    final Offset control = Offset(
      size.width / 2,
      baselineY - apexScale * (baselineY + size.height * 0.12),
    );

    if (showBaseline) {
      canvas.drawLine(
        Offset(0, baselineY),
        Offset(size.width, baselineY),
        Paint()
          ..color = baselineColor
          ..strokeWidth = strokeWidth,
      );
    }

    final Path arcPath = Path()
      ..moveTo(start.dx, start.dy)
      ..quadraticBezierTo(control.dx, control.dy, end.dx, end.dy);

    if (showToleranceBand) {
      final Path bandPath = Path()
        ..moveTo(start.dx, start.dy)
        ..quadraticBezierTo(control.dx, control.dy, end.dx, end.dy)
        ..lineTo(end.dx, baselineY)
        ..lineTo(start.dx, baselineY)
        ..close();
      canvas.drawPath(
        bandPath,
        Paint()
          ..color = color.withValues(alpha: 0.24)
          ..style = PaintingStyle.fill,
      );
    }

    final Paint arcPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    if (progress >= 1) {
      canvas.drawPath(arcPath, arcPaint);
    } else if (progress > 0) {
      for (final metric in arcPath.computeMetrics()) {
        canvas.drawPath(
          metric.extractPath(0, metric.length * progress),
          arcPaint,
        );
      }
    }

    if (showApexDot && progress >= 0.5) {
      final Offset apex = _quadraticPoint(start, control, end, 0.5);
      canvas.drawCircle(apex, strokeWidth * 1.6, Paint()..color = color);
    }
  }

  Offset _quadraticPoint(Offset p0, Offset p1, Offset p2, double t) {
    final double mt = 1 - t;
    final double x = mt * mt * p0.dx + 2 * mt * t * p1.dx + t * t * p2.dx;
    final double y = mt * mt * p0.dy + 2 * mt * t * p1.dy + t * t * p2.dy;
    return Offset(x, y);
  }

  @override
  bool shouldRepaint(covariant _SparkArcPainter oldDelegate) =>
      color != oldDelegate.color ||
      progress != oldDelegate.progress ||
      showBaseline != oldDelegate.showBaseline ||
      baselineColor != oldDelegate.baselineColor ||
      showApexDot != oldDelegate.showApexDot ||
      showToleranceBand != oldDelegate.showToleranceBand ||
      strokeWidth != oldDelegate.strokeWidth ||
      apexScale != oldDelegate.apexScale;
}
