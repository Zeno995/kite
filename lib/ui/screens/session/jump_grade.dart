/// Landing-grade helpers shared by every screen under `lib/ui/screens/
/// session/` (Session detail 3.1 + Jump replay 3.2) — extracted out of
/// `session_detail_screen.dart` (where S3 first introduced them) so S4 can
/// reuse the exact same A/B/C thresholds and text colour without either
/// duplicating the logic or reaching into that screen's private API.
///
/// ui-spec §2/§3: "Landing is graded A/B/C from impact-g + rotation; C is
/// amber-free and red-tinted — never mix the PB-amber signal with a failure
/// state." The B/C boundary reuses [kHardLandingG] (4.0g,
/// `metrics/thresholds.dart`) — the same constant `error_detector.dart`
/// already uses to flag a "hard landing". The A/B split at 2.5g is
/// **UI-only**: no such boundary exists in the metrics engine (rotation
/// isn't even modelled there), so this grading is presentational, not a
/// re-derivation of a backend signal.
library;

import 'package:flutter/material.dart';

import '../../../metrics/thresholds.dart';
import '../../foundation/tokens.dart';
import '../../foundation/widgets/grade_badge.dart';

JumpGrade gradeForLandingG(double landingPeakG) {
  if (landingPeakG < 2.5) return JumpGrade.a;
  if (landingPeakG < kHardLandingG) return JumpGrade.b;
  return JumpGrade.c;
}

/// Text/value colour for a grade — never `colors.signal` for grade C (must
/// never read as the PB/jump amber signal, ui-spec §2's explicit rule; same
/// mapping [GradeBadge] itself uses).
Color gradeTextColor(JumpGrade grade, KiteColors colors) => switch (grade) {
  JumpGrade.a => colors.ok,
  JumpGrade.b => colors.textSecondary,
  JumpGrade.c => colors.alert,
};
