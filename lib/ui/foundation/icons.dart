/// Inline-SVG icon set for the "Technical Precision" visual language.
///
/// Source of truth: `docs/design/ui-spec.md` §5 (iconography language, kite
/// logo paths) and the design-system mockup's "04 · Iconography" grid
/// (`docs/design/mockups/kite-design-system.dc.html`).
///
/// Every icon is 24×24 viewBox, 1.6px stroke, square caps, geometric (no
/// rounded/cute styling) — the one documented exception is [KiteIcon.kiteLogo]
/// itself (28×28, and its internal cross is 1px not 1.6px), which the spec
/// calls out as a distinct brand mark rather than part of the icon language.
///
/// Multi-tone icons (the logo's bridle cross, `gpsLock`'s outer ring,
/// `jump`'s baseline, `speed`'s tick marks, `community`'s second head)
/// derive their secondary tone as a reduced-opacity variant of the single
/// [color] passed in — this matches the mockups, where every one of those
/// secondary tones actually *is* an alpha variant of the icon's primary
/// colour (e.g. `gpsLock`'s ring is `rgba(70,217,138,.45)`, literally the
/// gpsLock green at 45%), never an unrelated hue. This keeps the icon fully
/// tintable with one parameter while staying faithful to the mockups'
/// actual colour relationships.
///
/// One documented exception: `pumpRate`'s baseline is a fixed *neutral*
/// `rgba(232,238,241,.4)` in the mockup (`text.primary` at 40%) regardless
/// of the bars' own colour — the bars are hardcoded cyan there, unrelated to
/// whatever [color] a caller passes, so deriving the baseline from [color]
/// would be unfaithful. `_pumpRate` reproduces that literally instead.
library;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'tokens.dart';

/// Converts [color] to an SVG `rgba()` string, optionally overriding its
/// alpha (used to derive an icon's secondary/decorative tone from its single
/// primary colour — see the library doc comment).
String _rgba(Color color, [double? alpha]) {
  int channel(double v) => (v * 255).round().clamp(0, 255);
  final double a = alpha ?? color.a;
  return 'rgba(${channel(color.r)},${channel(color.g)},${channel(color.b)},'
      '${a.toStringAsFixed(3)})';
}

/// One icon from the Kite icon language (ui-spec §5). Construct via the
/// named factories below (e.g. `KiteIcon.jump()`), never directly.
///
/// [color] defaults to the ambient [IconTheme] colour, matching how a plain
/// [Icon] behaves, so e.g. `KiteIcon.wing()` inside an [IconTheme] or
/// [IconButton] picks up the surrounding colour for free.
class KiteIcon extends StatelessWidget {
  const KiteIcon._(this._svg, {super.key, this.color, this.size = 24});

  final String Function(Color color) _svg;
  final Color? color;
  final double size;

  static final Color _fallback = KiteColors.dark.textPrimary;

  @override
  Widget build(BuildContext context) {
    final Color resolved = color ?? IconTheme.of(context).color ?? _fallback;
    return SvgPicture.string(_svg(resolved), width: size, height: size);
  }

  // ── Brand mark ──────────────────────────────────────────────────────────

  /// The two-path kite mark (ui-spec §5, top-left lockup): diamond canopy +
  /// internal bridle cross. 28×28 viewBox — the documented exception to the
  /// 24×24/1.6px rule (the cross itself is stroke-width 1, not 1.6).
  factory KiteIcon.kiteLogo({Key? key, Color? color, double size = 28}) =>
      KiteIcon._(_kiteLogo, key: key, color: color, size: size);

  /// Tab-bar HOME icon — path 1 (diamond) only, no internal cross (ui-spec
  /// §5: "the tab icon is a simplified single-stroke version of the full
  /// logo mark, not a literal reuse of the SVG").
  factory KiteIcon.kiteMark({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_kiteMark, key: key, color: color, size: size);

  // ── Sport / activity (design-system §04 grid) ──────────────────────────

  factory KiteIcon.wing({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_wing, key: key, color: color, size: size);

  factory KiteIcon.foil({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_foil, key: key, color: color, size: size);

  factory KiteIcon.jump({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_jump, key: key, color: color, size: size);

  factory KiteIcon.wind({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_wind, key: key, color: color, size: size);

  factory KiteIcon.speed({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_speed, key: key, color: color, size: size);

  factory KiteIcon.spot({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_spot, key: key, color: color, size: size);

  factory KiteIcon.trends({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_trends, key: key, color: color, size: size);

  factory KiteIcon.leaderboard({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_leaderboard, key: key, color: color, size: size);

  factory KiteIcon.community({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_community, key: key, color: color, size: size);

  /// Rendered in violet (`KiteColors.coach`) wherever it appears in the
  /// mockups — callers should pass `color: colors.coach` (this factory does
  /// not hardcode it, per the "colour parameterized" contract).
  factory KiteIcon.coach({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_coach, key: key, color: color, size: size);

  factory KiteIcon.quiver({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_quiver, key: key, color: color, size: size);

  factory KiteIcon.gpsLock({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_gpsLock, key: key, color: color, size: size);

  factory KiteIcon.waterLock({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_waterLock, key: key, color: color, size: size);

  factory KiteIcon.airtime({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_airtime, key: key, color: color, size: size);

  factory KiteIcon.pumpRate({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_pumpRate, key: key, color: color, size: size);

  // ── Chrome / navigation (ui-spec §5: "unlimited extension of the same
  // 1.6px-stroke language") ───────────────────────────────────────────────

  factory KiteIcon.chevronBack({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_chevronBack, key: key, color: color, size: size);

  factory KiteIcon.chevronRight({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_chevronRight, key: key, color: color, size: size);

  factory KiteIcon.close({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_close, key: key, color: color, size: size);

  factory KiteIcon.search({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_search, key: key, color: color, size: size);

  factory KiteIcon.filter({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_filter, key: key, color: color, size: size);

  /// Settings / gear.
  factory KiteIcon.gear({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_gear, key: key, color: color, size: size);

  factory KiteIcon.share({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_share, key: key, color: color, size: size);

  factory KiteIcon.send({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_send, key: key, color: color, size: size);

  factory KiteIcon.plus({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_plus, key: key, color: color, size: size);

  /// Overflow menu ("···").
  factory KiteIcon.more({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_more, key: key, color: color, size: size);

  /// Tab-bar YOU icon — head + shoulders. Not in either mockup file (the
  /// design-system's tab-bar spec (ui-spec §2) calls for a "profile icon"
  /// but no such icon appears in the "04 · Iconography" grid or anywhere
  /// else); original geometry in the same 1.6px-stroke language, per §5's
  /// explicit "unlimited extension" license.
  factory KiteIcon.profile({Key? key, Color? color, double size = 24}) =>
      KiteIcon._(_profile, key: key, color: color, size: size);
}

// ── SVG builders ────────────────────────────────────────────────────────
//
// Kept as free functions (not methods) so each one is a simple, testable
// `Color -> String` mapping. Paths are transcribed verbatim wherever a
// source SVG exists: the design-system mockup's "04 · Iconography" grid
// (kite-design-system.dc.html) for the 15 sport/activity icons, and
// concrete per-screen instances in kite-iphone-screens.dc.html for
// `search` (History filter row, ~line 120: circle r=7 + `M16 16 L21 21`),
// `filter` (History, ~line 403: `M3 6 H21 M6 12 H18 M10 18 H14`), and
// `gear` (Profile settings icon, ~line 869). Some other chrome affordances
// in that same file (back "‹", close "✕", share "⤴") are rendered there as
// plain text glyphs, not SVG icons. Those, plus `chevronRight`, `send`,
// `plus`, and `more` (no source at all, mockup or otherwise), are original
// geometry in the same 24×24 / 1.6px-stroke / square-cap language, per
// ui-spec §5's explicit license to extend the set — a real icon draws more
// consistently across platforms than relying on a font glyph.

String _kiteLogo(Color color) {
  final String stroke = _rgba(color);
  final String crossStroke = _rgba(color, 0.4);
  return '<svg viewBox="0 0 28 28" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M14 2 L25 14 L14 26 L3 14 Z" fill="none" stroke="$stroke" stroke-width="1.6" stroke-linecap="square"/>'
      '<path d="M14 2 L14 26 M3 14 L25 14" stroke="$crossStroke" stroke-width="1"/>'
      '</svg>';
}

String _kiteMark(Color color) {
  final String stroke = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M12 2 L21 12 L12 22 L3 12 Z" fill="none" stroke="$stroke" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _wing(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M4 20 L20 4 L20 16 Z" fill="none" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '<path d="M4 20 L20 16" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _foil(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M12 3 V15" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '<path d="M4 15 H20" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '<path d="M7 21 H17" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '<path d="M12 15 V21" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _jump(Color color) {
  final String c = _rgba(color);
  final String baseline = _rgba(color, 0.5);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M3 20 Q12 -1 21 20" fill="none" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '<path d="M2 21 H22" stroke="$baseline" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _wind(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M3 8 H15 A3 3 0 1 0 12 5" fill="none" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '<path d="M3 14 H19 A3 3 0 1 1 16 17" fill="none" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '<path d="M3 20 H11" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _speed(Color color) {
  final String c = _rgba(color);
  final String ticks = _rgba(color, 0.5);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<circle cx="12" cy="12" r="9" fill="none" stroke="$c" stroke-width="1.6"/>'
      '<path d="M12 12 L17 8" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '<path d="M12 3 V6 M21 12 H18 M12 21 V18 M3 12 H6" stroke="$ticks" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _spot(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M12 21 C12 21 4 14 4 9 A8 8 0 0 1 20 9 C20 14 12 21 12 21 Z" fill="none" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '<circle cx="12" cy="9" r="2.5" fill="none" stroke="$c" stroke-width="1.6"/>'
      '</svg>';
}

String _trends(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M3 20 V13 M9 20 V8 M15 20 V15 M21 20 V4" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _leaderboard(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M7 4 H17 V10 A5 5 0 0 1 7 10 Z" fill="none" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '<path d="M12 15 V20 M8 20 H16" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _community(Color color) {
  final String c = _rgba(color);
  final String dim = _rgba(color, 0.6);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<circle cx="9" cy="8" r="3.4" fill="none" stroke="$c" stroke-width="1.6"/>'
      '<circle cx="17" cy="9" r="2.6" fill="none" stroke="$dim" stroke-width="1.6"/>'
      '<path d="M3 20 C3 16 5.5 14 9 14 C12.5 14 15 16 15 20" fill="none" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '<path d="M17 14 C19.5 14 21 16 21 19" fill="none" stroke="$dim" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _coach(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M12 3 L14 9 L20 11 L14 13 L12 19 L10 13 L4 11 L10 9 Z" fill="none" stroke="$c" stroke-width="1.6"/>'
      '</svg>';
}

String _quiver(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<rect x="3" y="7" width="18" height="12" fill="none" stroke="$c" stroke-width="1.6"/>'
      '<path d="M3 11 H21 M8 7 V4 M16 7 V4" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _gpsLock(Color color) {
  final String c = _rgba(color);
  final String ring = _rgba(color, 0.45);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<circle cx="12" cy="12" r="4" fill="none" stroke="$c" stroke-width="1.6"/>'
      '<circle cx="12" cy="12" r="9" fill="none" stroke="$ring" stroke-width="1.6"/>'
      '<circle cx="12" cy="12" r="1.4" fill="$c"/>'
      '</svg>';
}

String _waterLock(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M6 11 V7 A6 6 0 0 1 18 7 V11" fill="none" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '<rect x="4" y="11" width="16" height="10" fill="none" stroke="$c" stroke-width="1.6"/>'
      '<path d="M9 16 H15" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _airtime(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<circle cx="12" cy="12" r="9" fill="none" stroke="$c" stroke-width="1.6"/>'
      '<path d="M12 7 V12 L16 14" fill="none" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _pumpRate(Color color) {
  final String c = _rgba(color);
  // Fixed neutral baseline (`text.primary` at 40%), not derived from
  // [color] — see the library doc comment's "documented exception" note.
  final String baseline = _rgba(KiteIcon._fallback, 0.4);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M4 18 V10 M9 18 V6 M14 18 V12 M19 18 V8" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '<path d="M2 21 H22" stroke="$baseline" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _chevronBack(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M15 4 L7 12 L15 20" fill="none" stroke="$c" stroke-width="1.6" stroke-linecap="square" stroke-linejoin="miter"/>'
      '</svg>';
}

String _chevronRight(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M9 4 L17 12 L9 20" fill="none" stroke="$c" stroke-width="1.6" stroke-linecap="square" stroke-linejoin="miter"/>'
      '</svg>';
}

String _close(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M5 5 L19 19 M19 5 L5 19" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

/// Transcribed from kite-iphone-screens.dc.html's History filter row
/// (~line 120): `circle cx="10.5" cy="10.5" r="7"` + `M16 16 L21 21`.
String _search(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<circle cx="10.5" cy="10.5" r="7" fill="none" stroke="$c" stroke-width="1.6"/>'
      '<path d="M16 16 L21 21" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

/// Transcribed from kite-iphone-screens.dc.html's History filter button
/// (~line 403): three horizontal bars of decreasing length, not a funnel —
/// `M3 6 H21 M6 12 H18 M10 18 H14`.
String _filter(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M3 6 H21 M6 12 H18 M10 18 H14" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

/// Transcribed from kite-iphone-screens.dc.html's Profile settings icon
/// (~line 869): `circle r="3"` + 8-point compass ticks.
String _gear(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<circle cx="12" cy="12" r="3" fill="none" stroke="$c" stroke-width="1.6"/>'
      '<path d="M12 3 V6 M12 18 V21 M3 12 H6 M18 12 H21 '
      'M5.5 5.5 L7.6 7.6 M16.4 16.4 L18.5 18.5 M18.5 5.5 L16.4 7.6 M7.6 16.4 L5.5 18.5" '
      'stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _share(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<circle cx="6" cy="12" r="2.3" fill="none" stroke="$c" stroke-width="1.6"/>'
      '<circle cx="18" cy="6" r="2.3" fill="none" stroke="$c" stroke-width="1.6"/>'
      '<circle cx="18" cy="18" r="2.3" fill="none" stroke="$c" stroke-width="1.6"/>'
      '<path d="M8.1 10.8 L15.9 7.2 M8.1 13.2 L15.9 16.8" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _send(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M21 3 L3 10.5 L10.5 13.5 L13.5 21 Z" fill="none" stroke="$c" stroke-width="1.6" stroke-linecap="square" stroke-linejoin="miter"/>'
      '<path d="M10.5 13.5 L21 3" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _plus(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M12 4 V20 M4 12 H20" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}

String _more(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<circle cx="5" cy="12" r="1.6" fill="$c"/>'
      '<circle cx="12" cy="12" r="1.6" fill="$c"/>'
      '<circle cx="19" cy="12" r="1.6" fill="$c"/>'
      '</svg>';
}

String _profile(Color color) {
  final String c = _rgba(color);
  return '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<circle cx="12" cy="8" r="4" fill="none" stroke="$c" stroke-width="1.6"/>'
      '<path d="M4 21 C4 16 7.5 13 12 13 C16.5 13 20 16 20 21" fill="none" stroke="$c" stroke-width="1.6" stroke-linecap="square"/>'
      '</svg>';
}
