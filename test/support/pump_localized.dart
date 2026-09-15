/// Harness l10n condiviso da ogni widget test da E7 in poi: una `MaterialApp`
/// con i delegate veri di [AppLocalizations], così `AppLocalizations.of(
/// context)` risolve e `DateFormat`/`NumberFormat` hanno i dati di locale
/// caricati (il delegate Material inizializza i simboli di data di intl per
/// la [Locale] richiesta).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/providers.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/ui/foundation/theme.dart';

Widget localizedApp({
  required Widget home,
  Locale locale = const Locale('en'),
  List<Override> overrides = const [],
  ThemeData? theme,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: theme ?? kiteDarkTheme,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
}

Future<void> pumpLocalized(
  WidgetTester tester, {
  required Widget home,
  Locale locale = const Locale('en'),
  List<Override> overrides = const [],
  ThemeData? theme,
}) async {
  await tester.pumpWidget(
    localizedApp(home: home, locale: locale, overrides: overrides, theme: theme),
  );
  await tester.pumpAndSettle();
}

/// Solo la `MaterialApp` localizzata: per i test che costruiscono da sé il
/// `ProviderScope` (overrides calcolati nel corpo del test, `MediaQuery`
/// interposta, …). Stessi delegate e stesso tema di [localizedApp].
Widget localizedHome({
  required Widget home,
  Locale locale = const Locale('en'),
  ThemeData? theme,
}) {
  return MaterialApp(
    theme: theme ?? kiteDarkTheme,
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  );
}

/// Come [localizedHome] ma per un `GoRouter`.
Widget localizedRouterHome({
  required RouterConfig<Object> routerConfig,
  Locale locale = const Locale('en'),
  ThemeData? theme,
}) {
  return MaterialApp.router(
    theme: theme ?? kiteDarkTheme,
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    routerConfig: routerConfig,
  );
}

/// Variante per i test che montano un `GoRouter` invece di una `home`
/// (shell a tab, dettaglio sessione, profilo): stessi delegate, locale
/// fissa.
Widget localizedRouterApp({
  required RouterConfig<Object> routerConfig,
  Locale locale = const Locale('en'),
  List<Override> overrides = const [],
  ThemeData? theme,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(
      theme: theme ?? kiteDarkTheme,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: routerConfig,
    ),
  );
}

/// Variante che segue [localeProvider] esattamente come fa `KiteApp`, per i
/// test che cambiano lingua a runtime montando una `home` invece di un
/// router. Richiede che [overrides] contenga `preferencesProvider`, da cui il
/// notifier legge l'override persistito.
Widget localizedAppFollowingProvider({
  required Widget home,
  List<Override> overrides = const [],
  ThemeData? theme,
}) {
  return ProviderScope(
    overrides: overrides,
    child: Consumer(
      builder: (BuildContext context, WidgetRef ref, _) => MaterialApp(
        theme: theme ?? kiteDarkTheme,
        locale: ref.watch(localeProvider),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    ),
  );
}

/// Come [localizedAppFollowingProvider] ma per i test che montano un
/// `GoRouter` invece di una `home` (shell a tab, profilo dentro la shell).
Widget localizedRouterAppFollowingProvider({
  required RouterConfig<Object> routerConfig,
  List<Override> overrides = const [],
  ThemeData? theme,
}) {
  return ProviderScope(
    overrides: overrides,
    child: Consumer(
      builder: (BuildContext context, WidgetRef ref, _) => MaterialApp.router(
        theme: theme ?? kiteDarkTheme,
        locale: ref.watch(localeProvider),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: routerConfig,
      ),
    ),
  );
}
