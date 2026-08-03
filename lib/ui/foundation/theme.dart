/// Material 3 `ThemeData` built from the Kite design tokens.
///
/// ui-spec §1.1/§1.2 (colour), §1.5 (elevation — "no drop shadows on cards
/// in dark mode, hairlines only; light mode uses `0 1px 2px rgba(0,0,0,.08)`").
library;

import 'package:flutter/material.dart';

import 'tokens.dart';

ThemeData _kiteTheme(KiteColors colors, Brightness brightness) {
  final ColorScheme scheme =
      ColorScheme.fromSeed(
        seedColor: colors.signal,
        brightness: brightness,
      ).copyWith(
        primary: colors.signal,
        onPrimary: colors.bgInk,
        secondary: colors.measure,
        onSecondary: colors.bgInk,
        tertiary: colors.coach,
        onTertiary: colors.textPrimary,
        error: colors.alert,
        onError: colors.bgInk,
        surface: colors.bgSurface,
        onSurface: colors.textPrimary,
        surfaceContainerHighest: colors.bgRaised,
        surfaceContainerHigh: colors.bgRaised,
        surfaceContainer: colors.bgSurface,
        surfaceContainerLow: colors.bgInk,
        surfaceContainerLowest: colors.bgInk,
        outline: colors.hairline,
        outlineVariant: colors.hairlineSubtle,
      );

  final bool isDark = brightness == Brightness.dark;

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: colors.bgInk,
    fontFamily: 'Archivo',
    // Dark mode never tints surfaces on elevation — hairline borders carry
    // all the depth cues (ui-spec §1.5).
    applyElevationOverlayColor: false,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    dividerTheme: DividerThemeData(
      color: colors.hairline,
      thickness: 1,
      space: 1,
    ),
    dividerColor: colors.hairline,
    cardTheme: CardThemeData(
      color: colors.bgSurface,
      // Dark: hairline only, no shadow (elevation 0 — Flutter never paints a
      // shadow at elevation 0 regardless of shadowColor). Light: a real,
      // subtle shadow per ui-spec §1.5 (`0 1px 2px rgba(0,0,0,.08)`), so it
      // needs a non-zero elevation to actually render.
      elevation: isDark ? 0 : 1,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KiteRadii.r3),
        side: BorderSide(color: colors.hairline),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.bgInk,
      foregroundColor: colors.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    iconTheme: IconThemeData(color: colors.textPrimary),
    textTheme: TextTheme(
      titleLarge: TextStyle(
        fontFamily: 'Archivo',
        fontWeight: FontWeight.w700,
        fontSize: 25,
        height: 26 / 25,
        letterSpacing: -0.025 * 25,
        color: colors.textPrimary,
      ),
      titleMedium: TextStyle(
        fontFamily: 'Archivo',
        fontWeight: FontWeight.w600,
        fontSize: 16,
        height: 20 / 16,
        letterSpacing: -0.015 * 16,
        color: colors.textPrimary,
      ),
      bodyMedium: TextStyle(
        fontFamily: 'Archivo',
        fontWeight: FontWeight.w400,
        fontSize: 13.5,
        height: 21 / 13.5,
        color: colors.textPrimary,
      ),
      labelSmall: TextStyle(
        fontFamily: 'IBMPlexMono',
        fontWeight: FontWeight.w500,
        fontSize: 9,
        height: 1,
        letterSpacing: 0.16 * 9,
        color: colors.textTertiary,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        backgroundColor: colors.signal,
        foregroundColor: colors.bgInk,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KiteRadii.r1),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        foregroundColor: colors.textPrimary,
        side: BorderSide(color: colors.hairlineStrong),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KiteRadii.r1),
        ),
      ),
    ),
    // Light mode gets a real (subtle) shadow; dark mode stays flat —
    // hairlines only (ui-spec §1.5).
    shadowColor: isDark
        ? Colors.transparent
        : const Color.fromRGBO(0, 0, 0, 0.08),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}

/// Dark theme — the app's default. ui-spec §1.1.
final ThemeData kiteDarkTheme = _kiteTheme(KiteColors.dark, Brightness.dark);

/// Light / sunlight theme. ui-spec §1.2.
final ThemeData kiteLightTheme = _kiteTheme(KiteColors.light, Brightness.light);
