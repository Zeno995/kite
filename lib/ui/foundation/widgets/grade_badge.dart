/// Landing grade badge — ui-spec §2 "Jump card": "Landing is graded A/B/C
/// from impact-g + rotation; **C is amber-free and red-tinted** — never mix
/// the PB-amber signal with a failure state." 18×18 rounded chip per the
/// mockup's row-variant swatch.
library;

import 'package:flutter/material.dart';

import '../tokens.dart';

enum JumpGrade { a, b, c }

class GradeBadge extends StatelessWidget {
  const GradeBadge({super.key, required this.colors, required this.grade});

  final KiteColors colors;
  final JumpGrade grade;

  @override
  Widget build(BuildContext context) {
    final (Color background, Color foreground) = switch (grade) {
      JumpGrade.a => (Colors.transparent, colors.ok),
      JumpGrade.b => (Colors.transparent, colors.textSecondary),
      // Never `colors.signal` — grade C must never read as the PB/jump
      // amber signal (ui-spec §2's explicit rule).
      JumpGrade.c => (colors.alert.withValues(alpha: 0.10), colors.alert),
    };
    return Container(
      width: 18,
      height: 18,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(KiteRadii.r1),
      ),
      child: Text(
        grade.name.toUpperCase(),
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontWeight: FontWeight.w600,
          fontSize: 9,
          color: foreground,
        ),
      ),
    );
  }
}
