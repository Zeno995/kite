/// Boxed back-chevron button — promoted from 6 duplicated private
/// `_BackChevron` widgets of the same anatomy (Semantics `a11yBack` + a 48×48
/// tap target centering a bordered square around `KiteIcon.chevronBack`),
/// one per pushed-route screen that carries its own back control instead of
/// relying on a system back gesture: `screens/gear/gear_screen.dart`,
/// `screens/coach/coach_chat_screen.dart`,
/// `screens/leaderboard/leaderboard_screen.dart`,
/// `screens/feed/post_detail_screen.dart`, `screens/spot/spot_screen.dart`,
/// `screens/session/session_detail_screen.dart`.
///
/// Each call site still owns its own `_goBack`/fallback-route logic (that
/// part genuinely differs per screen — which route to fall back to when
/// there's nothing to pop — so it stays local, only this presentational
/// widget promotes).
library;

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../icons.dart';
import '../tokens.dart';

class BackChevron extends StatelessWidget {
  const BackChevron({
    super.key,
    required this.colors,
    required this.onTap,
    this.size = 30,
  });

  final KiteColors colors;
  final VoidCallback onTap;

  /// Side length of the bordered square (not the 48×48 tap target, which is
  /// always fixed). Every call site uses the default 30 except Session
  /// Detail's header, which used a slightly smaller 26 already — preserved
  /// verbatim via this parameter rather than silently normalized.
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: AppLocalizations.of(context).a11yBack,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: colors.hairlineStrong),
                borderRadius: BorderRadius.circular(4),
              ),
              child: KiteIcon.chevronBack(color: colors.textSecondary, size: 14),
            ),
          ),
        ),
      ),
    );
  }
}
