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
      //
      // Solid fill, not a tint (fix round 1 — N292/A94 review): this badge
      // is only ever drawn on `bgRaised` (session_detail_screen's "all
      // jumps" sheet) or `bgImmersive` (jump_replay_screen, forced dark
      // theme). A translucent `alert` wash blended over either of those
      // surfaces cannot reach 4.5:1 for the 9px "C" label in the light
      // theme — light `alert` (`#C4362F`) measures only ~4.0:1 against
      // light `bgRaised` (`#D9E1E3`) even at 0% tint, so no alpha fixes it.
      // An opaque `alert` fill sidesteps the underlying surface entirely:
      // [colors.onSignal] already carries exactly the ink this needs (dark
      // `bgInk`/light white — the same "readable text on a saturated fill"
      // contract `onSignal` documents for [signal]), giving 6.36:1 (dark)
      // and 5.36:1 (light) against `alert`, regardless of what's behind it.
      JumpGrade.c => (colors.alert, colors.onSignal),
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
