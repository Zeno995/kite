/// Ergonomic ambient-token lookup for screens.
///
/// Every widget in `lib/ui/foundation/widgets/` takes an explicit
/// [KiteColors] parameter rather than reading it off [BuildContext] itself —
/// this mirrors tokens.dart/typography.dart's own style (colour is always an
/// explicit argument) and keeps every widget trivially testable with
/// `KiteColors.dark`/`.light` and no [MaterialApp] ancestor required.
///
/// This extension is the one bit of ambient sugar on top of that: real
/// screens sit inside a themed [MaterialApp] already, so resolving "which
/// palette" from `Theme.of(context).brightness` at the call site (instead of
/// re-deriving it by hand on every screen) is pure convenience, not a
/// different data-flow model.
library;

import 'package:flutter/material.dart';

import '../tokens.dart';

extension KiteColorsContext on BuildContext {
  /// The [KiteColors] palette matching this context's ambient
  /// [ThemeData.brightness] (dark by default — ui-spec §1.1's "dark
  /// (default)").
  KiteColors get kiteColors => Theme.of(this).brightness == Brightness.dark
      ? KiteColors.dark
      : KiteColors.light;
}
