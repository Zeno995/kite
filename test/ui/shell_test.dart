import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/ui/foundation/theme.dart';
import 'package:kite/ui/shell/app_shell.dart';

import '../support/pump_localized.dart';

/// A 5-branch `StatefulShellRoute` carrying trivial screens — the real
/// `routerProvider` would drag in all five feature screens (and their
/// providers/DB), none of which these tests are about: the subject here is
/// purely the shell's own chrome, i.e. how much room the tab bar takes.
GoRouter _shellRouter() {
  StatefulShellBranch branch(String path) => StatefulShellBranch(
    routes: [
      GoRoute(
        path: path,
        builder: (context, state) => ColoredBox(
          color: const Color(0xFF00FF00),
          child: Text(path, textDirection: TextDirection.ltr),
        ),
      ),
    ],
  );
  return GoRouter(
    initialLocation: '/a',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          branch('/a'),
          branch('/b'),
          branch('/c'),
          branch('/d'),
          branch('/e'),
        ],
      ),
    ],
  );
}

void main() {
  testWidgets('the tab bar hugs its content instead of eating the body', (
    tester,
  ) async {
    await tester.pumpWidget(
      localizedRouterApp(routerConfig: _shellRouter(), theme: kiteLightTheme),
    );
    await tester.pumpAndSettle();

    // The regression this guards: `Scaffold` lays its `bottomNavigationBar`
    // out under *loose* constraints, so a tab item whose `Column` is
    // `MainAxisSize.max` (the Flutter default) grows to the whole screen
    // height — icons and labels float mid-screen and the body is squeezed to
    // 0px, i.e. a blank app. Text-finder assertions can't catch this: a
    // zero-height subtree is still fully present in the widget tree, so the
    // existing router tests pass either way.
    final Size screen = tester.getSize(find.byType(Scaffold).first);
    expect(tester.getSize(find.text('/a')).height, greaterThan(0));
    expect(
      tester
          .getRect(
            find.text(
              lookupAppLocalizations(const Locale('en')).tabHome.toUpperCase(),
            ),
          )
          .top,
      greaterThan(screen.height * 0.8),
    );
  });

  testWidgets('tapping mid-screen does not hit the tab bar', (tester) async {
    await tester.pumpWidget(
      localizedRouterApp(routerConfig: _shellRouter(), theme: kiteLightTheme),
    );
    await tester.pumpAndSettle();

    // Same root cause seen from the user's side: an over-tall bar makes its
    // `HitTestBehavior.opaque` items swallow taps across the whole screen,
    // so touching the body switched tabs (that's how the app ended up on
    // FEED without anyone aiming at it).
    final Size screen = tester.getSize(find.byType(Scaffold).first);
    await tester.tapAt(Offset(screen.width / 2, screen.height / 2));
    await tester.pumpAndSettle();

    expect(find.text('/a'), findsOneWidget);
  });
}
