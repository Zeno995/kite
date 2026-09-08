/// Required self-identification banner — promoted from 7 duplicated private
/// `_PreviewBanner` widgets of the same anatomy (bordered mono chip), one
/// per screen backed by mock/no-op data, each with its own literal
/// `ANTEPRIMA · ... IN ARRIVO` text: `screens/leaderboard/leaderboard_screen.
/// dart`, `screens/coach/coach_chat_screen.dart`,
/// `screens/coach/coach_screen.dart`, `screens/feed/post_detail_screen.dart`,
/// `screens/feed/feed_screen.dart`, `screens/paywall/paywall_screen.dart`,
/// `screens/spot/spot_screen.dart`.
///
/// Each call site keeps its own text constant (the copy differs) and its own
/// layout wrapper (`Align`/`Flexible`, whichever it already used) — only the
/// bordered-chip widget itself promotes.
library;

import 'package:flutter/material.dart';

import '../tokens.dart';
import 'mono_label.dart';

class PreviewBanner extends StatelessWidget {
  const PreviewBanner({
    super.key,
    required this.colors,
    required this.text,
    this.maxLines,
    this.overflow,
  });

  final KiteColors colors;
  final String text;

  /// Only `paywall_screen.dart` sets these (constrained width next to its
  /// close button) — `null` everywhere else, matching each site's original
  /// unconstrained `MonoLabel`.
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(KiteRadii.r1),
      ),
      child: MonoLabel(
        text,
        // [text] arriva già in forma caption dall'ARB (E7.5).
        uppercase: false,
        color: colors.textTertiary,
        maxLines: maxLines,
        overflow: overflow,
      ),
    );
  }
}
