/// The 8 canonical text styles from ui-spec §1.4.
///
/// Two font families are bundled (see `pubspec.yaml` / `assets/fonts/`):
/// **Archivo** (400/500/600/700) for language/UI text, **IBM Plex Mono**
/// (400/500/600) for anything measured (numerals, labels, mono captions).
///
/// Every style here is parameterized by colour rather than tied to one
/// [KiteColors] instance — callers pick the semantic colour for the context
/// (e.g. `KiteText.metricMd(color: colors.signal)` for a PB value vs
/// `KiteText.metricMd(color: colors.textPrimary)` for a plain metric tile),
/// which lets the same style serve dark/light themes and signal/measure/ok/
/// alert colour swaps without duplicating styles.
///
/// `letterSpacing` values are computed from the em figures documented in the
/// spec (`em × fontSize`), matching the mockups' CSS `letter-spacing: -0.05em`
/// etc. `FontFeature.tabularFigures()` is applied to all three metric styles
/// so digits never reflow (ui-spec §1.7: "no rolling odometer effect").
library;

import 'package:flutter/material.dart';

abstract final class KiteText {
  static const String _archivo = 'Archivo';
  static const String _mono = 'IBMPlexMono';

  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  /// `metric.hero` — Plex Mono 600, 58/50, -0.05em, tabular-nums.
  /// The one number that matters on a screen — max one per view.
  static TextStyle metricHero({required Color color}) => TextStyle(
    fontFamily: _mono,
    fontWeight: FontWeight.w600,
    fontSize: 58,
    height: 50 / 58,
    letterSpacing: -0.05 * 58,
    color: color,
    fontFeatures: _tabular,
  );

  /// `metric.lg` — Plex Mono 600, 34/32, -0.04em. Section-leading metrics,
  /// watch tiles.
  static TextStyle metricLg({required Color color}) => TextStyle(
    fontFamily: _mono,
    fontWeight: FontWeight.w600,
    fontSize: 34,
    height: 32 / 34,
    letterSpacing: -0.04 * 34,
    color: color,
    fontFeatures: _tabular,
  );

  /// `metric.md` — Plex Mono 600, 22/22, tabular-nums. Metric tiles, table
  /// cells, leaderboard values.
  static TextStyle metricMd({required Color color}) => TextStyle(
    fontFamily: _mono,
    fontWeight: FontWeight.w600,
    fontSize: 22,
    height: 22 / 22,
    color: color,
    fontFeatures: _tabular,
  );

  /// `title.lg` — Archivo 700, 25/26, -0.025em. Screen titles; truncates to
  /// 2 lines in IT.
  static TextStyle titleLg({required Color color}) => TextStyle(
    fontFamily: _archivo,
    fontWeight: FontWeight.w700,
    fontSize: 25,
    height: 26 / 25,
    letterSpacing: -0.025 * 25,
    color: color,
  );

  /// `title.sm` — Archivo 600, 16/20, -0.015em. Card headings, list rows,
  /// sheet titles.
  static TextStyle titleSm({required Color color}) => TextStyle(
    fontFamily: _archivo,
    fontWeight: FontWeight.w600,
    fontSize: 16,
    height: 20 / 16,
    letterSpacing: -0.015 * 16,
    color: color,
  );

  /// `body` — Archivo 400, 13.5/21. Coach copy, comments, descriptions.
  static TextStyle body({required Color color}) => TextStyle(
    fontFamily: _archivo,
    fontWeight: FontWeight.w400,
    fontSize: 13.5,
    height: 21 / 13.5,
    color: color,
  );

  /// `label` — Plex Mono 500, 9/9, +0.16em, UPPERCASE. Every metric caption.
  /// Never below 9px, never below 4.5:1.
  ///
  /// This style does **not** transform the string itself (Dart `TextStyle`
  /// has no text-transform) — use [uppercase] on the string you pass in, or
  /// call it through a widget helper that does so consistently.
  static TextStyle label({required Color color}) => TextStyle(
    fontFamily: _mono,
    fontWeight: FontWeight.w500,
    fontSize: 9,
    height: 9 / 9,
    letterSpacing: 0.16 * 9,
    color: color,
  );

  /// Uppercasing helper for [label] text built from measured values or
  /// already-localized fragments (`foil time · 71%`). Safe for it/en (no
  /// dotless-i locales are supported); copy itself must already be
  /// uppercase in the ARB — never call this to "translate" (N29).
  static String uppercase(String text) => text.toUpperCase();

  /// `note` — Plex Mono 400, 9.5/15. Tolerance/provenance notes — always
  /// visible, never a tooltip.
  static TextStyle note({required Color color}) => TextStyle(
    fontFamily: _mono,
    fontWeight: FontWeight.w400,
    fontSize: 9.5,
    height: 15 / 9.5,
    color: color,
  );
}
