/// 5-tab shell — ui-spec §1.6 ("Tab bar") + §2 ("Tab bar" shared component).
///
/// Wraps go_router's `StatefulNavigationShell` (see `router.dart`'s
/// `StatefulShellRoute.indexedStack`), which is what actually preserves each
/// tab's own navigation stack across switches — this widget only supplies
/// the chrome (the bottom bar itself).
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/app_localizations.dart';
import '../foundation/icons.dart';
import '../foundation/tokens.dart';
import '../foundation/typography.dart';
import '../foundation/widgets/kite_context.dart';

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  /// Injected by the `StatefulShellRoute.indexedStack` builder in
  /// `router.dart` — owns branch switching/back-stack per tab.
  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: _KiteTabBar(
        colors: colors,
        currentIndex: navigationShell.currentIndex,
        onTap: (int index) => navigationShell.goBranch(
          index,
          // Tapping the already-active tab pops it back to its root, same
          // convention as iOS tab bars.
          initialLocation: index == navigationShell.currentIndex,
        ),
      ),
    );
  }
}

class _KiteTabItem {
  const _KiteTabItem(this.label, this.caption, this.icon);

  /// Forma naturale, letta dallo screen reader (N281).
  final String label;

  /// Forma mostrata a schermo, già maiuscola nell'ARB (chiavi `*Caption`,
  /// convenzione E7): nessun `toUpperCase()` su testo localizzato.
  final String caption;

  final Widget Function({Key? key, Color? color, double size}) icon;
}

/// Funzione e non lista const (E7.1): le cinque label vengono dall'ARB, e
/// una const non può leggerle dal `BuildContext`.
List<_KiteTabItem> _tabItems(AppLocalizations l10n) => [
  _KiteTabItem(l10n.tabHome, l10n.tabHomeCaption, KiteIcon.kiteMark),
  _KiteTabItem(l10n.tabStats, l10n.tabStatsCaption, KiteIcon.trends),
  _KiteTabItem(l10n.tabFeed, l10n.tabFeedCaption, KiteIcon.community),
  _KiteTabItem(l10n.tabCoach, l10n.tabCoachCaption, KiteIcon.coach),
  _KiteTabItem(l10n.tabYou, l10n.tabYouCaption, KiteIcon.profile),
];

/// ui-spec §1.6: "5 equal-width columns, icon 21×21, label Plex Mono 500
/// 8px +.08em" · §2: "Active item: icon + label both in signal amber; the
/// rest text.tertiary." — a bespoke bar rather than Flutter's
/// `BottomNavigationBar`/`NavigationBar`, neither of which can express this
/// exact hairline-top/no-elevation/mono-label look without fighting their
/// default Material styling.
class _KiteTabBar extends StatelessWidget {
  const _KiteTabBar({
    required this.colors,
    required this.currentIndex,
    required this.onTap,
  });

  final KiteColors colors;
  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final List<_KiteTabItem> items = _tabItems(AppLocalizations.of(context));
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgInk,
        border: Border(top: BorderSide(color: colors.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
          child: Row(
            children: [
              for (int i = 0; i < items.length; i++)
                Expanded(child: _buildItem(items[i], i)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildItem(_KiteTabItem item, int index) {
    final bool active = index == currentIndex;
    final Color color = active ? colors.signal : colors.textTertiary;
    return Semantics(
      button: true,
      selected: active,
      label: item.label,
      onTap: () => onTap(index),
      // N281 — senza escludere il figlio, VoiceOver leggeva "Home HOME"
      // (label del nodo + testo della tab). Escludendolo l'azione del
      // GestureDetector sparirebbe: va ridichiarata qui sopra.
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onTap(index),
        child: ConstrainedBox(
          // ui-spec §1.5: min tap target 48×48.
          constraints: const BoxConstraints(minHeight: 48),
          child: Column(
            // `Scaffold` measures its `bottomNavigationBar` under loose
            // constraints, so a default (`max`) column here would stretch the
            // bar to the full screen height — body squeezed to 0px, taps
            // anywhere landing on a tab.
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              item.icon(color: color, size: 21),
              const SizedBox(height: KiteSpacing.s1),
              Text(
                item.caption,
                style: KiteText.label(
                  color: color,
                ).copyWith(fontSize: 8, letterSpacing: 0.08 * 8),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
