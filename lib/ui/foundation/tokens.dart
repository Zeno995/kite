/// Design tokens for the "Technical Precision" visual language.
///
/// Source of truth: `docs/design/ui-spec.md` §1.1 (colour — dark), §1.2
/// (colour — light), §1.5 (space/grid/radius/elevation), §1.7 (motion).
///
/// Colour naming mirrors the spec's dotted tokens (`bg.ink`, `text.primary`,
/// ...) but in lowerCamelCase since Dart identifiers can't contain dots.
library;

import 'package:flutter/material.dart';

/// One semantic colour palette (dark or light). Both instances below carry
/// the hex values documented in ui-spec §1.1/§1.2 — with the WCAG re-tunes
/// from E6.2 called out inline on the affected fields below ([textTertiary],
/// [signal], [hairlineStrong]) and mirrored in the spec's own §1.1/§1.2
/// tables, not the mockup's original literals.
///
/// Contrast fix applied per the spec's own recommendation (§1.1 note): there
/// is intentionally **no** `text.faint` token here. The spec measured
/// `#5C6E75` on `#0B0F12` at ~3.6:1, under the header's own "contrast ≥4.5:1
/// body" rule, and explicitly recommends promoting fine print to
/// `text.tertiary` (`#7A8D94`, dark / `#556369`, light — both ≥4.5:1 on
/// `bg.ink`/`bg.surface`, re-tuned in E6.2) instead. Any UI that would have
/// reached for "faint" text (chart axis labels, tolerance footnotes,
/// timestamps) should use [textTertiary].
@immutable
class KiteColors {
  const KiteColors({
    required this.bgInk,
    required this.bgSurface,
    required this.bgRaised,
    required this.bgMap,
    required this.bgImmersive,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.textMuted,
    required this.signal,
    required this.onSignal,
    required this.measure,
    required this.ok,
    required this.alert,
    required this.coach,
    required this.hairline,
    required this.hairlineStrong,
    required this.hairlineSubtle,
  });

  /// App background. §1.1/§1.2.
  final Color bgInk;

  /// Cards, sheets. §1.1/§1.2.
  final Color bgSurface;

  /// Chips, track/progress fill, avatar placeholders. §1.1/§1.2.
  final Color bgRaised;

  /// Map plate, chart plate. §1.1/§1.2.
  final Color bgMap;

  /// Full-bleed immersive background reserved for the Jump Replay screen
  /// (3.2) — darker than [bgInk]. The spec only documents a dark-mode value
  /// (`#07090B`) and draws no light-mode twin for that screen; immersive
  /// replay intentionally stays a dark "stage" regardless of app theme (the
  /// same convention video players use), so the light instance below reuses
  /// the same near-black tone rather than inventing an undocumented light
  /// value.
  final Color bgImmersive;

  /// Body/headline text. 15.2:1 on [bgInk] (dark) / 16.1:1 (light). §1.1/§1.2.
  final Color textPrimary;

  /// Secondary body/value text. 8.4:1 (dark) / 7.6:1 (light). §1.1/§1.2.
  final Color textSecondary;

  /// Mono labels/captions only, ≥9px. ≥4.5:1 su [bgInk] e [bgSurface] in
  /// entrambi i temi (E6.2: dark `#7A8D94` 5.1:1 su bgSurface, light
  /// `#556369` 5.7:1 su bgInk). Su [bgRaised] (bottom sheet) NON basta:
  /// lì si usa [textMuted] (≥4.8:1).
  final Color textTertiary;

  /// Subtitle/description copy on dark cards — sits between [textSecondary]
  /// and [textTertiary]. Not in the design system's official swatch list;
  /// the spec derives it from recurring inline styles (§1.1). The light
  /// value is not documented anywhere in the source files either — derived
  /// here by matching dark mode's relative position between secondary and
  /// tertiary (~39% of the way from secondary to tertiary) rather than
  /// inventing an unrelated hex.
  final Color textMuted;

  /// Amber. Jumps, personal bests, the single primary action per screen.
  /// One signal rule — see ui-spec §1.3. Light `#8A5800`: ≥4.5:1 su bgInk
  /// (5.5), bianco (6.0) e bgRaised (4.55) — il `#B87500` della spec
  /// misurava 3.4–3.8:1 (N273).
  final Color signal;

  /// Testo/icona SOPRA un riempimento [signal] (bottone primario, REPLAY,
  /// play del replay). Dark: [bgInk] (12:1 su `#FFC24B`); light: bianco
  /// (6.0:1 su `#8A5800` — l'inchiostro scuro scenderebbe a 3.2:1).
  final Color onSignal;

  /// Cyan. Wing/foil telemetry, tracks, secondary chart lines. §1.1/§1.2.
  final Color measure;

  /// Green. GPS lock, clean landing, positive deltas. §1.1/§1.2.
  final Color ok;

  /// Red. Hard landing (grade C), offline, negative states. §1.1/§1.2.
  final Color alert;

  /// Violet. AI Coach / premium surfaces only — never gates a core metric.
  /// §1.1/§1.2/§1.3.
  final Color coach;

  /// Default hairline border (cards, list rows, read-only badges). Dark
  /// `rgba(255,255,255,.14)` / light `rgba(0,0,0,.12)` — the top of the
  /// decorative range documented in §1.2 after E6.2 (dark `.08–.14`, light
  /// `.10–.12`).
  ///
  /// Alpha-tier flattening convention: the mockups use several *different*
  /// hairline alphas that don't line up 1:1 with these tokens (e.g. chips'
  /// `.18`, the wind-rose outer ring's `.12`, some card borders at `.1` or
  /// `.16`). By design, any border in the `~.10–.18` range not already
  /// covered by a more specific rule maps to this [hairline] token rather
  /// than growing a 4th alpha tier per component — round to the nearer of
  /// the 2 decorative-divider tiers ([hairlineSubtle] `.08`, [hairline]
  /// `.14`) and stop there. [hairlineStrong] is **not** part of this
  /// flattening group any more (E6.2, N292): it was re-tuned from a visual
  /// `.24` match to a WCAG-driven `.42`/`.45` and is reserved for
  /// interactive-control boundaries, not decorative dividers — see its own
  /// doc comment below.
  final Color hairline;

  /// Stronger hairline — confine di controlli interattivi (outline button,
  /// campi, chip): ≥3:1 composto su bgInk (WCAG 1.4.11): dark `.42` → 4.1:1,
  /// light `.45` → 3.2:1 (N292). [hairline] resta per i divisori decorativi.
  final Color hairlineStrong;

  /// Subtlest hairline (wind-rose rings, faint dividers, low end of the
  /// documented `.08`–`.1` range).
  final Color hairlineSubtle;

  /// Dark palette — ui-spec §1.1.
  static const KiteColors dark = KiteColors(
    bgInk: Color(0xFF0B0F12),
    bgSurface: Color(0xFF121A1F),
    bgRaised: Color(0xFF1D2A31),
    bgMap: Color(0xFF0E1519),
    bgImmersive: Color(0xFF07090B),
    textPrimary: Color(0xFFE8EEF1),
    textSecondary: Color(0xFFA6B6BC),
    textTertiary: Color(0xFF7A8D94),
    textMuted: Color(0xFF8FA1A9),
    signal: Color(0xFFFFC24B),
    onSignal: Color(0xFF0B0F12),
    measure: Color(0xFF4CD6E3),
    ok: Color(0xFF46D98A),
    alert: Color(0xFFFF5C5C),
    coach: Color(0xFFB57BFF),
    hairline: Color.fromRGBO(255, 255, 255, 0.14),
    hairlineStrong: Color.fromRGBO(255, 255, 255, 0.42),
    hairlineSubtle: Color.fromRGBO(255, 255, 255, 0.08),
  );

  /// Light / sunlight palette — ui-spec §1.2 (hex aggiornati in E6.2).
  static const KiteColors light = KiteColors(
    bgInk: Color(0xFFF2F5F4),
    bgSurface: Color(0xFFFFFFFF),
    bgRaised: Color(0xFFD9E1E3),
    bgMap: Color(0xFFE7EDEE),
    bgImmersive: Color(0xFF07090B),
    textPrimary: Color(0xFF0B0F12),
    textSecondary: Color(0xFF40525A),
    textTertiary: Color(0xFF556369),
    textMuted: Color(0xFF516269),
    signal: Color(0xFF8A5800),
    onSignal: Color(0xFFFFFFFF),
    measure: Color(0xFF0E7C88),
    ok: Color(0xFF0F7A46),
    alert: Color(0xFFC4362F),
    coach: Color(0xFF6B3BC9),
    hairline: Color.fromRGBO(0, 0, 0, 0.12),
    hairlineStrong: Color.fromRGBO(0, 0, 0, 0.45),
    hairlineSubtle: Color.fromRGBO(0, 0, 0, 0.10),
  );
}

/// 4pt spacing scale — ui-spec §1.5. Named exactly as documented: the scale
/// intentionally skips `s7`/`s9`, there is no such step in the spec.
abstract final class KiteSpacing {
  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;

  /// Screen gutter.
  static const double s5 = 20;
  static const double s6 = 24;

  /// Section break.
  static const double s8 = 32;
  static const double s10 = 40;
}

/// Corner radii — ui-spec §1.5.
abstract final class KiteRadii {
  /// Chips, badges, buttons.
  static const double r1 = 3;

  /// Metric tiles, list rows.
  static const double r2 = 5;

  /// Cards, sheets, map plate.
  static const double r3 = 8;

  /// Avatars + watch buttons only.
  static const double rFull = 999;
}

/// Standard motion easing curve — ui-spec §1.7: "instruments don't bounce."
/// Used everywhere in place of springs/overshoot.
const Cubic kiteCurve = Cubic(0.2, 0.8, 0.2, 1);

/// Standard motion durations — ui-spec §1.7.
abstract final class KiteDurations {
  /// Numeral opacity crossfade per digit (never a rolling odometer).
  static const Duration crossfade = Duration(milliseconds: 180);

  /// Trend tick 1px delta marker slide to its new position.
  static const Duration tick = Duration(milliseconds: 240);

  /// GPS lock concentric ring contraction on acquire (no idle pulsing after).
  static const Duration gpsRing = Duration(milliseconds: 400);

  /// Water-lock dim to 40% opacity.
  static const Duration dim = Duration(milliseconds: 600);

  /// Jump replay altitude arc trace — tratto d'arco 120→900ms della
  /// timeline replay (1400ms totali), quindi 780ms di durata.
  static const Duration arc = Duration(milliseconds: 780);
}
