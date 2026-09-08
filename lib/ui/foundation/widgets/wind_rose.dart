/// Wind gauge / rose — ui-spec §2: circular compass, two concentric rings,
/// a cyan needle line from centre with an arrowhead, "N" mono label at top.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../tokens.dart';
import 'kite_semantics.dart';

class WindRose extends StatelessWidget {
  const WindRose({
    super.key,
    required this.colors,
    required this.directionDegrees,
    this.size = 44,
    this.needleColor,
    this.semanticsLabel,
  });

  final KiteColors colors;

  /// Compass bearing the wind is blowing *from*, 0 = N (top), clockwise —
  /// matches the wind-direction convention used everywhere else in the app
  /// (`SSE`, `152°`, ...).
  final double directionDegrees;
  final double size;

  /// Defaults to `colors.measure` (cyan) — ui-spec §1.3: cyan = wing/foil
  /// telemetry, and wind is measured sport data.
  final Color? needleColor;

  /// N272 — di norma `windRoseSummary(dirLabel: …, dirDeg: …)`. `null` =
  /// nessun dato vento a schermo: la rosa è decorativa e resta esclusa.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final Widget gauge = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _WindRosePainter(
          // Mockup's real per-screen instances (Home 2.1, Spot 7.1) use
          // rgba(255,255,255,.12) for the outer ring — `hairline` (.14) is
          // the closest decorative token. Not `hairlineStrong`, which since
          // E6.2/N292 is a WCAG 1.4.11 value (`.42`/`.45`) reserved for
          // interactive-control boundaries — this ring is decorative.
          outerRing: colors.hairline,
          innerRing: colors.hairlineSubtle,
          needle: needleColor ?? colors.measure,
          nLabelColor: colors.textTertiary,
          directionDegrees: directionDegrees,
        ),
      ),
    );
    final String? label = semanticsLabel;
    return label == null
        ? ExcludeSemantics(child: gauge)
        : SpokenAs(label: label, child: gauge);
  }
}

class _WindRosePainter extends CustomPainter {
  const _WindRosePainter({
    required this.outerRing,
    required this.innerRing,
    required this.needle,
    required this.nLabelColor,
    required this.directionDegrees,
  });

  final Color outerRing;
  final Color innerRing;
  final Color needle;
  final Color nLabelColor;
  final double directionDegrees;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = size.center(Offset.zero);
    final double r = size.shortestSide / 2;

    canvas.drawCircle(
      center,
      r * 0.86,
      Paint()
        ..color = outerRing
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    canvas.drawCircle(
      center,
      r * 0.45,
      Paint()
        ..color = innerRing
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    // 0deg (N) points straight up; standard math angle for "up" is -90deg.
    final double angle = (directionDegrees - 90) * math.pi / 180;
    final Offset direction = Offset(math.cos(angle), math.sin(angle));
    final Offset tip = center + direction * (r * 0.72);

    canvas.drawLine(
      center,
      tip,
      Paint()
        ..color = needle
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );

    const double headSpread = 0.5; // radians
    final Offset left =
        tip + Offset.fromDirection(angle + math.pi - headSpread, r * 0.18);
    final Offset right =
        tip + Offset.fromDirection(angle + math.pi + headSpread, r * 0.18);
    final Path head = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(left.dx, left.dy)
      ..lineTo(right.dx, right.dy)
      ..close();
    canvas.drawPath(head, Paint()..color = needle);

    final TextPainter labelPainter = TextPainter(
      text: TextSpan(
        text: 'N',
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontSize: size.shortestSide * 0.14,
          color: nLabelColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    labelPainter.paint(
      canvas,
      Offset(center.dx - labelPainter.width / 2, size.height * 0.08),
    );
  }

  @override
  bool shouldRepaint(covariant _WindRosePainter oldDelegate) =>
      outerRing != oldDelegate.outerRing ||
      innerRing != oldDelegate.innerRing ||
      needle != oldDelegate.needle ||
      nLabelColor != oldDelegate.nLabelColor ||
      directionDegrees != oldDelegate.directionDegrees;
}
