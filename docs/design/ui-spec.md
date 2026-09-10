# Kite — UI Implementation Spec

Source mockups (read side by side with this doc — this file does not repeat every inline style, it points you at values and gives you the ones that recur):
- `docs/design/mockups/kite-design-system.dc.html` — DIR-01 "Technical Precision" design system
- `docs/design/mockups/kite-iphone-screens.dc.html` — 17 dark-mode iPhone screens + 1 sunlight/light-mode twin

Target stack: **Flutter + Material 3, custom theme**, iPhone 16 Pro reference frame (402×874 @3x). Watch companion is SwiftUI and out of scope for these two mockup files (they contain iPhone only, despite the design system mentioning Watch Ultra in passing).

REAL vs MOCK calls in §3 are **not** stated in the mockups — they are inferred by cross‑referencing this repo's actual Flutter code (`lib/data/db.dart`, `lib/domain/*`, `lib/metrics/*`) against `docs/notes/fase1b-vincoli-da-review.md` and `docs/design/claude-design-prompt.md`. Today the DB (Drift/SQLite) has `Sessions`, `GearItems`, `SessionGear` tables and Dart domain classes for `Jump`, `SessionMetrics`, `SessionSummary`, `Maneuver` — i.e. session/jump/metrics/gear tracking is real, on-device, phase-1 functionality. There is no code anywhere for community, AI Coach, leaderboards, spot forecast, or billing/paywall — those are fase 2/3 per the product brief (`claude-design-prompt.md` lists them as "Key experiences the design must showcase" without them existing in `lib/`).

---

## 1. Design tokens

### 1.1 Colour — dark (default)

| Token | Hex | Usage |
|---|---|---|
| `bg.ink` | `#0B0F12` | App background |
| `bg.surface` | `#121A1F` | Cards, sheets |
| `bg.raised` | `#1D2A31` | Chips, track/progress fill, avatar placeholders |
| `bg.map` | `#0E1519` | Map plate, chart plate |
| `text.primary` | `#E8EEF1` | Body/headline text — 15.2:1 on `bg.ink` |
| `text.secondary` | `#A6B6BC` | Secondary body/value text — 8.4:1 |
| `text.tertiary` | `#7A8D94` | Mono labels/captions only, ≥9px — 5.1:1 on `bg.surface` (E6.2 re-tune — `#6E8188` measured under 4.5:1, same contrast fix as the light table below; ratio wasn't documented in the original mockup file, see §4 ambiguity) |
| `signal` (amber) | `#FFC24B` | Jumps, PB, single primary action per screen |
| `measure` (cyan) | `#4CD6E3` | Wing/foil sport data, tracks, secondary chart lines |
| `ok` (green) | `#46D98A` | GPS lock, clean landing, positive deltas |
| `alert` (red) | `#FF5C5C` | Hard landing (grade C), offline, negative states |
| `coach` (violet) | `#B57BFF` | AI Coach / premium surfaces only |
| link hover | `#ffd27a` | `a:hover` |

Two additional greys recur constantly across screens but are **not** in the design system's official swatch list — I derive names for them:
- `text.muted` `#8FA1A9` — subtitle/description copy on dark cards (onboarding body copy, wind gust/dir strings, tile sub-values). Sits between `text.secondary` and `text.tertiary`.
- `text.faint` `#5C6E75` — the dimmest tier: chart axis labels, "note"/tolerance footnote text, timestamps under buttons. **Flag:** measured contrast of `#5C6E75` on `#0B0F12` ≈ 3.6:1, under the header's own "CONTRAST ≥4.5:1 BODY" rule. Neither `text.tertiary` nor this `text.faint` tier has a documented ratio (only `text.primary` 15.2:1 and `text.secondary` 8.4:1 are). Verified in E6.2: it does fail, so fine print is promoted to `text.tertiary` — re-tuned to `#7A8D94` (§1.1), not the mockup's `#6E8188`, which measured under 4.5:1 itself. On `bg.raised` (bottom sheets) even `#7A8D94` stays at 4.25:1: there the tier is `text.muted` (`#8FA1A9` dark, `#516269` light — 5.5:1 and 4.8:1 on `bg.raised`; see the contrast rule in §1.3).

Other dark-mode-only hexes seen only in the iPhone screens file (not in the design-system swatches):
- `#07090B` — screen background used **only** on the Jump Replay screen (3.2) for a full-bleed "immersive" black, darker than `bg.ink`. Not a documented token; treat as `bg.immersive` reserved for full-bleed media/replay screens.
- `#1a1c1e` — physical phone-frame chassis colour (dark), not app UI.
- `#2B3A42` — one avatar-stack placeholder fill (3rd avatar in a stacked group), otherwise avatars use `bg.raised` `#1D2A31`.
- `#0E7C88` — appears in dark mode as one avatar-stack fill; it's actually the **light-mode** `measure` token bleeding into a dark composition (avatar placeholder colours are decorative, not semantic).

**Note:** the task's example token `#2B2008` (a PB/highlight background fill) does **not** appear anywhere in either file — grep-verified. PB/highlight state is communicated only via a `rgba(255,194,75,.4)` amber **border** + amber text, never a distinct tinted background fill. Treat "PB highlight bg" as AMBIGUOUS/non-existent; don't invent one.

### 1.2 Colour — light / sunlight mode

| Token | Hex | Usage |
|---|---|---|
| `bg.ink` | `#F2F5F4` | App background |
| `bg.surface` | `#FFFFFF` | Cards, sheets |
| `bg.raised` | `#D9E1E3` | Chips, track fill |
| `bg.map` | `#E7EDEE` | Map/chart plate |
| `text.primary` | `#0B0F12` | 16.1:1 |
| `text.secondary` | `#40525A` | 7.6:1 |
| `text.tertiary` | `#556369` | 5.7:1 on `bg.ink` (E6.2 re-tune — `#6B7A80` measured 4.06:1, below the header's ≥4.5:1 rule) |
| `signal` (amber) | `#8A5800` | Darkened for ≥4.5:1 on `bg.ink` and white; white text on it (`on-signal`) — `#B87500` measured 3.4–3.8:1 |
| `measure` (cyan) | `#0E7C88` | |
| `ok` (green) | `#0F7A46` | |
| `alert` (red) | `#C4362F` | |
| `coach` (violet) | `#6B3BC9` | |
| frame chassis | `#d8d5cf` | Physical phone-frame colour, decorative only |

Elevation in light mode: `box-shadow: 0 1px 2px rgba(0,0,0,.08)` on cards (dark mode uses hairline borders only, no shadow). Hairlines switch from `rgba(255,255,255,.08–.14)` to `rgba(0,0,0,.10–.12)` for decorative dividers (`hairline`/`hairline.subtle`); a third, much stronger tier — `hairlineStrong`, `rgba(255,255,255,.42)` dark / `rgba(0,0,0,.45)` light — is a WCAG 1.4.11 re-tune (E6.2, N292) reserved for interactive-control boundaries (outline buttons, fields, chips, toggles) and is not part of the mockup's original `.1–.24` decorative range.

### 1.3 Colour rules (binding)

- **One signal**: amber (`signal`) is reserved for jumps, personal bests, and the single primary action on a screen. If two elements are amber on one screen, one of them is wrong.
- **Sport colour**: cyan (`measure`) = wing/foil telemetry. Amber = airborne/jump data. Kite and wing sessions share the same screen layouts; only which metrics populate changes.
- **Premium**: violet (`coach`) marks Coach/premium surfaces exclusively. Never used to lock a core (free) metric.
- **Contrast tiers by surface** (E6.2, A94/N273/N274): body and caption text is ≥4.5:1 on the surface it actually sits on. `text.tertiary` clears that bar on `bg.ink` and `bg.surface` only — on `bg.raised` (bottom sheets, `AlertDialog`, snackbars) it measures 4.25:1 in dark — under the bar — and only 4.69:1 in light, so **every text and glyph inside a `bg.raised` sheet uses `text.muted` or brighter**, never `text.tertiary`. Enforced by `test/ui/tokens_test.dart` ("regola N274"), which fails if a `*_sheet.dart` re-introduces `textTertiary`.
- **Control boundaries** (N292): the visible boundary of an interactive control (outline button, text field, chip, toggle, segmented control) uses `hairline.strong` — ≥3:1 composed on `bg.ink`, WCAG 1.4.11. Decorative borders (cards, list rows, read-only badges, chart rings, segment dividers) stay on `hairline`/`hairline.subtle`.

### 1.4 Typography

Font families: **Archivo** (400/500/600/700) for all language/UI text, **IBM Plex Mono** (400/500/600) for anything measured (numerals, labels, mono captions). Both loaded via Google Fonts `@import` in the mockups — bundle actual font files in the Flutter app rather than fetching at runtime.

| Style token | Spec | Sample text in mock | Where used |
|---|---|---|---|
| `metric.hero` | Plex Mono 600, 58/50, -0.05em, tabular-nums | `8.42` | The one number that matters on a screen — max one per view (e.g. jump replay height numeral at 90px is an even larger ad-hoc hero variant, see 3.2) |
| `metric.lg` | Plex Mono 600, 34/32, -0.04em | `27.4` | Section-leading metrics, watch tiles |
| `metric.md` | Plex Mono 600, 22/22, tabular-nums | `42:10` | Metric tiles, table cells, leaderboard values |
| `title.lg` | Archivo 700, 25/26, -0.025em | `Lo Stagnone` | Screen titles; truncates to 2 lines in IT |
| `title.sm` | Archivo 600, 16/20, -0.015em | `Progressione ultimi 30 giorni` | Card headings, list rows, sheet titles |
| `body` | Archivo 400, 13.5/21 | `Il tuo tempo sul foil è cresciuto del 18%…` | Coach copy, comments, descriptions |
| `label` | Plex Mono 500, 9/9, +0.16em, UPPERCASE | `FOIL TIME · 71%` | Every metric caption. Never below 9px, never below 4.5:1 |
| `note` | Plex Mono 400, 9.5/15 | `Height tolerance ±0.2 m · airtime ±0.05 s` | Tolerance/provenance notes — always visible, never a tooltip |

Additional sizes observed in the iPhone screens not in the design-system's canonical table (treat as valid variants of the same tokens at different screen contexts, not new tokens): onboarding H1 `Archivo 700 30/1.08 -.03em`, jump-replay giant numeral `Plex Mono 600 90px/.82 -.055em`, jump-card hero `Plex Mono 600 44–62px` depending on card size, tab bar label `Plex Mono 500 8px +.08em`.

**Numerali, date e orari (decisione E7.2).** I valori misurati (`8.42`, `24.8 KT`, `4.11 S`) usano sempre il punto decimale e cifre tabulari, in ogni lingua: sono "strumento", non prosa. Gli orari sono sempre `HH:mm` a 24 ore (`15:00–18:00`), indipendentemente dall'impostazione 12/24h del dispositivo. Le date (`VENERDÌ 4 SETTEMBRE`, `SEP 4`, `SETTEMBRE 2026`) seguono il locale via `KiteFormat`/`DateFormat`. I prezzi arrivano localizzati da StoreKit (`ProductDetails.price`); finché il paywall è ANTEPRIMA, `KiteFormat.euro` (`4,99 €` / `€4.99`).

### 1.5 Space / grid / radius / elevation

**4pt spacing scale**: `s-1`=4, `s-2`=8, `s-3`=12, `s-4`=16, `s-5`=20 (screen gutter), `s-6`=24, `s-8`=32 (section break), `s-10`=40.

**Radius**: `r-1`=3 (chips, badges, buttons), `r-2`=5 (metric tiles, list rows), `r-3`=8 (cards, sheets, map plate), `r-full`=999 (avatars + watch buttons only).

**Elevation**: `e-0` hairline border only; `e-1` overlay-on-map = `rgba(11,15,18,.82)` background + `rgba(255,255,255,.14)` border (used for map badges/legends); `e-2` sheet = `#1D2A31` bg + `box-shadow:0 -8px 26px rgba(0,0,0,.5)`. **No drop shadows on cards in dark mode — hairlines only.** Light mode cards use `0 1px 2px rgba(0,0,0,.08)`.

**Global constraints** (from the design-system header): 4pt spacing grid · min tap target 48×48 (Watch 56×56) · contrast ≥4.5:1 body / ≥7:1 metrics · EN/IT with IT budgeted +35% string length.

### 1.6 Phone frame metrics (for building your own preview harness, not app UI)

- Outer chassis: `426px` wide, `12px` padding, `border-radius:56px`, background `#1a1c1e` (dark) / `#d8d5cf` (light), shadow `0 18px 44px rgba(0,0,0,.35), inset 0 0 0 1px rgba(255,255,255,.08)` (dark) / `0 18px 44px rgba(0,0,0,.28), inset 0 0 0 1px rgba(0,0,0,.08)` (light).
- Screen: `402×874px`, `border-radius:44px`, `overflow:hidden`, background per-screen (`#0B0F12` normal / `#07090B` immersive replay / `#F2F5F4` light).
- Dynamic Island: absolute, top `11px`, centered, `104×31px`, `border-radius:20px`, `background:#000` (dark) / `#111` (light), `z-index:5`.
- Status bar: `height:54px`, content bottom-aligned, `padding:0 26px 6px`, time in `Plex Mono 500 13px`; battery pill `22×10px` rounded 3px border with inset fill rect; signal glyph `15×9px` rounded 2px border block (simplified, not discrete bars).
- Tab bar (where present): `padding:10px 4px 8px` (or `10px 4px 26px` accounting for home indicator), `border-top:1px solid` hairline, 5 equal-width columns, icon `21×21`, label `Plex Mono 500 8px +.08em`.

### 1.7 Motion

Standard easing curve: **`cubic-bezier(.2,.8,.2,1)`** everywhere. No spring/overshoot anywhere — "instruments don't bounce."

**Jump replay — 1400ms total** (also literally the entrance animation timeline, and matches the scrub range in screen 3.2):
- `0–120ms`: take-off tick snaps in, water line draws left→right
- `120–900ms`: altitude arc traces at the jump's real time-scale; height numeral counts up in tabular figures — **no rolling odometer effect**
- `900–1100ms`: apex dot holds; ±tolerance band fades in behind the arc at **24% opacity**
- `1100–1400ms`: landing grade letter fades in; impact spike drawn in alert red if grade C
- Scrub: drag the arc to step frame-by-frame. Replay is silent by default; haptic tick at apex.
- Arc drawing technique: SVG `stroke-dasharray` set to path length (560 in design system, 600 in screens file) with `stroke-dashoffset` animating to 0 via the `kx-draw` keyframe.

**Live metric transitions:**
- Cadence: Watch redraws at 1 Hz, iPhone live-view at 2 Hz — never faster (flicker reads as unreliable)
- Numerals: 180ms opacity crossfade per digit, tabular width so nothing reflows — digits never slide or roll
- Trend tick: the 1px delta marker slides to its new position over 240ms; the value itself does not move
- GPS lock: concentric ring contracts once on acquire (400ms) then stops — no idle pulsing (battery + attention)
- Water lock: screen dims to 40% over 600ms, metrics stay legible; crown-turn restores instantly, no animation

**New Personal Best** — no confetti, no full-screen takeover:
- `0–200ms`: a single amber hairline sweeps left→right across the metric block
- `200–500ms`: previous best value fades down under the new one, struck through
- `500–800ms`: "NEW PB +0.6 M" label types in, mono, one line
- Haptic: Watch = two short taps, iPhone = one. Never repeats on subsequent viewings of the same session
- Share affordance appears only after 800ms — celebration first, growth loop second

---

## 2. Shared components

**Metric tile** (`docs/design/mockups/kite-design-system.dc.html` §05, "METRIC TILE · 3 SIZES"). 3 variants, all `r-2` radius, `1px` hairline border, `12px` padding, min-height 64:
1. Plain — value (`metric.md`) over `label`. e.g. `42:10` / `FOIL TIME · 71%`.
2. Value + delta — value with inline unit suffix (11px, `text.tertiary`) left-aligned, delta chip (▲/▼ + number, `ok`/`alert` colour) right-aligned bottom. e.g. `27.4 KT` / `▲ 1.2`.
3. Value + progress — value with fraction (`86% · 12/14`), 3px progress bar in `bg.raised` track with `measure` fill below, label under. e.g. `GYBES LANDED`.
Rule: **value → delta → label**, label always mono 8.5–9px.

**Hero numeral / jump card** — hero + row pattern. Hero card: `1px solid rgba(255,194,75,.4)` border, `r-3` radius, `bg.surface`; contains giant tabular numeral (`FFC24B`) + label (`HEIGHT M ±0.2`) + small dashed-arc SVG sparkline with a dot at apex; secondary row shows airtime + landing grade; full-width `▶ REPLAY` amber CTA footer. Row variant (for jumps 2..n in a list): rank `#2`, tiny arc sparkline (34×20), value, airtime, landing-grade badge (18×18 rounded chip, red-tinted `rgba(255,92,92,.16)` bg + `alert` text for grade C, green text for A). **Landing is graded A/B/C from impact-g + rotation; C is amber-free and red-tinted** — never mix the PB-amber signal with a failure state.

**Charts** — get a `bg.map` (`#0E1519`) plate, **max 3 gridlines**, **no legends** — label the line directly with inline text. Line charts: single-colour path (amber for height/PB progressions, cyan for speed/track), draws in via `kx-draw` keyframe, endpoint dot marks latest value. Bar/histogram variant ("speed profile", "sessions by wind", "foil time per 15 min"): flex row of bars, inactive bars `bg.raised`, active/highlighted range in `measure` or `signal`.

**Map overlays** — `bg.map` plate with a faint grid background-image (`24px` or `28px` cell), route path in `measure` cyan, jump markers as amber dots along the path, start point as a white/`text.primary` dot. Overlay chrome: distance/jump-count pill bottom-left (`e-1` elevation), scale bar top-right, compass "N" button bottom-right (26×26, `e-1`).

**Feed card** — `bg.surface`, `r-3`, hairline border, overflow hidden. Header row: avatar (30px circle) + name (Archivo 600 12px) + `SPOT · Nh AGO` mono caption + sport badge chip (outline, sport colour). Optional track sparkline strip (84–88px tall, `bg.map`). Metric row: 3–4 stacked value/label pairs (`metric.md`-ish 20–21px). Optional caption text (Archivo, IT sample copy shown). Footer: 3-way action bar (send-it/hype count, comment count, share), hairline-divided.

**Buttons** — min height 48 (rule), `r-1` radius:
- Primary: `background:#FFC24B`, text `#0B0F12`, `Plex Mono 600 11–12px +.14em` uppercase. One per screen.
- Secondary/outline: `1px solid` `hairline.strong` border, `text.primary` text, transparent bg. The mockup draws `rgba(255,255,255,.24)`; E6.2 (N292) re-tuned that boundary to `rgba(255,255,255,.42)` dark / `rgba(0,0,0,.45)` light so it clears WCAG 1.4.11 (≥3:1) — the code is the source of truth, `.24` is the pre-fix visual value.
- Coach/premium: `1px solid rgba(181,123,255,.55)` border + `rgba(181,123,255,.1)` fill, violet text, often prefixed `✦`.
- Disabled: `background:#1D2A31`, text `#5C6E75`.
- Sport toggle pair (KITE/WING): two equal-width segments, inactive = outline, active = filled `text.primary`/`bg.ink` (light-on-dark chip, not amber — sport selection isn't a "signal" moment).

**Chips & filters** — `r-1`, `8px 11px` padding, `Plex Mono 600/500 9.5px +.1em` uppercase. Active = filled `text.primary` bg / `bg.ink` text. Inactive = `1px solid rgba(255,255,255,.18)` outline, `text.secondary` text.

**Segmented control** — 48px tall, `1px solid` `hairline.strong` outer border (the mockup's `rgba(255,255,255,.16)` is the pre-E6.2 value; the outer edge is the control's only boundary, so it follows the §1.3 control-boundary rule), `r-1`, equal-width segments divided by hairlines, active segment filled `bg.raised` + 600 weight, inactive 500 weight `text.secondary`. Used for WEEK/MONTH/SEASON, MONTH/SEASON/ALL TIME, TODAY/TUE/WED.

**Tab bar** — 5 items fixed: HOME (kite icon), STATS (bar-chart icon), FEED (community icon), COACH (spark icon), YOU (profile icon). Active item: icon + label both in `signal` amber; the rest `text.tertiary`. Icon 21×21, label `Plex Mono 500 8px +.08em`.

**Wind gauge / rose** — circular compass: two concentric rings (`rgba(255,255,255,.12)` and `.08)`), a cyan needle line from centre with arrowhead, "N" mono label at top. Paired with 2–3 stat pairs (value `metric.lg`-ish + mono label) e.g. `22 KT AVG`, `27 GUST` (amber), `SSE DIR`.

**Forecast bar** — bar-chart of hourly wind, inactive hours `bg.raised`, "best window" hours in `signal` amber, hour labels below in `text.faint`. Below the chart, a `1px solid rgba(255,194,75,.4)` bordered pill states the window verbally, e.g. `BEST 15:00–18:00 · 20–26 KT`.

**Coach insight card** — `1px solid rgba(181,123,255,.4–.45)` border, `bg.surface`, `r-3`. Header: coach spark icon + `DETECTED PATTERN` mono violet label (optionally `· N SESSIONS`). Archivo 600 headline sentence. Archivo 400 body explanation. Optional comparison bars (two labelled progress bars, e.g. HEELSIDE vs TOESIDE, green vs red fill). Footer: two actions — violet-outline primary ("SEE THE 6 CLIPS") + plain-text "DISMISS".

**Gear row** — icon swatch (34–40px, outline sport icon in cyan or `text.secondary`), name (Archivo 600) + usage stats caption (mono, `SESSIONS · HOURS · WIND RANGE`), trailing value (best metric or usage %, mono, `text.secondary` unless it's a PB then `signal`). Retired items get `opacity:.5`.

**Tolerance / measurement footnote** — recurring pattern, **always a dashed-border box, never a tooltip**: `1px dashed rgba(255,255,255,.16–.18)` border, `r-2`, info-circle icon + mono note text. Canonical copy: *"MEASUREMENT NOTE — always on screen, never hidden: Watch GPS + IMU, 100 Hz. Height ±0.2 m · airtime ±0.05 s · speed ±0.3 kt. Validated against WOO 3.0 over 240 jumps."* Shorter inline variant (no box, just `note`-style mono text) also used directly under stat blocks: *"Watch GPS + IMU at 100 Hz. Height ±0.2 m · airtime ±0.05 s · speed ±0.3 kt."* The **±** tolerance suffix appears next to essentially every jump/session measurement in the app (height, airtime, speed) — treat as a mandatory inline UI element, not decoration.

**List rows w/ sparkline** (History) — date block (day number + month, mono) + mini arc/line sparkline (54×30) + title/subtitle + trailing value/unit. Sessions with no jumps get `opacity:.55` and show `—` / `NO JUMPS`.

**Leaderboard row** — rank number (mono, top-3 in `signal` amber, else `text.secondary`), avatar circle, name (Archivo 600) + sport+count caption, trailing value (mono). The current user's row is visually promoted into its own card above the list (amber border, `bg.surface`, rank + "▲ N THIS WEEK · X FROM #Y" delta line) even when their rank (14) is far outside the visible top-3..13 range.

**Toggle switch** (permissions) — pill `42×26px`, `r-full`; on = `ok` green fill with `bg.ink`-coloured knob; off = `bg.raised` fill, `1px` border, `text.tertiary` knob.

**Onboarding step indicator** — top of screen, N equal-width `2px` tall bars with `s-2` (6px) gaps; completed/current = `signal` amber, upcoming = `bg.raised`.

---

## 3. Per-screen spec

Data classification legend: **REAL** = backed by existing local DB/domain code today · **MIXED** = partly local, partly needs a backend/API not yet built · **MOCK** = entirely fase-2/3 (community, coach, forecast, leaderboard, billing), no backing code exists.

### 1.1 Sport (`STEP 1 OF 4`)
- **Purpose**: first onboarding choice — which sport(s) to track, determines which metric set is recorded.
- **Layout** top→bottom: status bar → 4-segment step indicator (1 of 4 filled amber) → `STEP 1 OF 4` label → H1 "What do you ride?" (`title` 30px) → 2-line body copy → 3 selectable option cards (Wingfoil / Kitesurf / Both), each icon + title (Archivo 600 17px) + metric-set caption + checkbox (selected = filled cyan `#4CD6E3` square+✓ for the selected option, others plain outline) → sticky footer gradient with amber `CONTINUE` button + 2-line reassurance caption ("Works with Apple Watch alone. No extra sensor to buy.").
- **Data/sample values**: Wingfoil metrics caption `FOIL TIME · PUMP RATE · TACKS · VMG`; Kitesurf caption `JUMP HEIGHT · AIRTIME · SPEED`; Both caption `PICK PER SESSION ON THE WATCH`.
- **Interaction**: single-select, first selected item shown is Wingfoil (cyan-highlighted card, not amber — sport selection is neutral, not a "signal" moment).
- **Data class**: REAL — `lib/domain/sport.dart` exists; this is a local user preference, zero backend.

### 1.2 Level ("self-declared, no quiz")
- **Purpose**: calibrate future Coach tone / hide discouraging leaderboards. Explicitly **not** a skill gate.
- **Layout**: step indicator (2/4) → back chevron + `SKIP` (top-right) → H1 "Where are you now?" → body copy → 3 option rows (Learning / Intermediate / Advanced), selected row gets amber border + `bg.surface` fill + filled amber checkbox → dashed info box: *"We never gate a metric behind level. This only shapes what Coach says to you."* → amber `CONTINUE`.
- **Sample values**: Intermediate pre-selected, described as "Riding both ways, jumping or foiling, chasing numbers."
- **Data class**: REAL — local preference, no backend dependency (though its *stated purpose*, calibrating Coach, is a MOCK feature; the setting itself is real).

### 1.3 Home spot ("nearby first, typing last resort")
- **Purpose**: pick a default spot to pin on the dashboard.
- **Layout**: step indicator (3/4) → back/SKIP → H1 "Your home spot" → body copy → disabled-looking search field ("Search 12,400 spots") → `NEAR YOU` label → 3 nearby spot rows (icon, name, city/distance/rider-count caption, live KT value trailing) → amber `SET AS HOME SPOT` CTA.
- **Sample values**: Lo Stagnone · Marsala, IT · 4.2 KM · 840 RIDERS · 22 KT NOW (top, amber-highlighted as the pre-selected default); Punta San Teodoro 6.8 KM/310 riders/19 KT; Torre Sibiliana 11 KM/96 riders/8 KT (muted, low wind).
- **Data class**: MIXED — choosing/storing a home spot is local, but the spot directory (12,400 spots), distances, rider counts and *live* KT values require a spots DB + live wind feed that doesn't exist yet.

### 1.4 Permissions ("say what actually happens, not what we wish we asked")
- **Purpose**: tell the rider which system permissions will be requested — and by which device — instead of the iPhone app performing a permission request it doesn't make. Also the last onboarding step, so it carries the optional display-name field.
- **Layout**: step indicator full (4/4) → H1 "Two permissions, asked on the Watch" → optional display-name text field → 2 info cards, icon + title + explanatory body copy, no toggle/switch on either — Location ("The Watch asks for it at your first session start...") and Apple Health ("Required: every session runs as a Health workout, which is what keeps GPS alive in the background...") — no Notifications card (no push infrastructure exists yet) → green-tinted reliability note: *"Sessions record on-device and sync later. Airplane mode, dead phone, no signal — you don't lose a session."* → amber `START RIDING` CTA.
- **Data class**: REAL — informational: the two system prompts (CoreLocation when-in-use, HealthKit workout) are raised by the Watch app at the first session start; the iPhone app requests nothing itself and there are no notifications until wind alerts exist.

### 2.1 Home ("wind / last session / progression")
- **Purpose**: daily landing screen — live conditions at home spot, last-session recap, 30-day snapshot, tab-bar hub.
- **Layout**: status bar → greeting header ("MONDAY 3 AUGUST" mono + "Wind's up, Luca" title, avatar circle top-right) → home-spot hero card (amber border): `HOME SPOT · LIVE` label, spot name, huge wind numeral (`44px`) + KT + gust/dir caption, wind-rose SVG, then an hourly forecast bar strip with "BEST WINDOW" callout and "FULL FORECAST ›" link → 2 secondary-spot mini tiles + an "add spot" dashed tile → `LAST SESSION` section header with "ALL 214 ›" → session summary card (map sparkline w/ jump dots + sport/time badge overlay, hero height value + PB tag, session meta caption, foil-time/speed mini stats) → `30 DAYS` section header with "TRENDS ›" → 3-up stat tile row (sessions count, hours on water, foil-time delta) → 5-tab bottom nav (HOME active).
- **Sample values**: `22 KT` now, `GUST 27 · SSE`; last session `8.42 M · PB`, `LO STAGNONE · 2H21 · 3 JUMPS`, `42:10` foil, `27.4` KT; 30-day tiles `14 SESSIONS`, `31 H ON WATER`, `+18% FOIL TIME`.
- **Data class**: MIXED — last-session recap and 30-day tiles are REAL (local DB rollups); the live wind numeral/gust/dir/forecast bar and the two secondary spot tiles' live KT are MOCK (need a forecast API + no such data captured today).

### 3.1 Session detail
- **Purpose**: full breakdown of one recorded session.
- **Layout**: back chevron + `SESSION 214` label → title (spot name) + date/time-range/duration caption → sport badge (WING, cyan outline) + device caption (`WATCH ULTRA`) → full-bleed map w/ track path, jump markers, distance/jump-count badge, scale, SPEED/FOIL toggle chips → `BEST JUMP · #3 · 17:04` row with inline `NEW PB +0.60 M` tag → hero jump card (height, arc sparkline, airtime, landing grade, ▶ REPLAY / ALL 3 JUMPS split footer) → 2×2 metric tile grid (foil time+%, top speed+delta, pump/min, gybes landed+progress) → conditions row (wind/gust/dir/air-temp mono quad + gear text) → tolerance note footer.
- **Sample values**: `2 AUG · 15:10–17:31 · 2H21`; hero jump `8.42` M `±0.2`, `2.94` airtime, grade `A`; tiles `42:10 FOIL TIME · 71%`, `27.4 TOP SPEED KT ▲1.2`, `38 PUMP/MIN`, `86% 12/14 GYBES LANDED`; conditions `22 KT WIND · 27 KT GUST · SSE DIR · 28° AIR`; gear `6.0 DUOTONE / 1120 ARMSTRONG`.
- **Data class**: REAL — matches `Sessions`, `Jump`, `SessionMetrics`, `SessionGear`/`GearItems` in the current schema. AMBIGUOUS: wind/gust/dir/air-temp values shown as session metadata — the Watch has no wind sensor, so this is presumably a forecast-API snapshot captured at record time, not a Watch measurement. Recommend clarifying provenance in-app (a second, separate tolerance/provenance note distinguishing "measured by Watch" vs "logged from forecast at start time") since the existing tolerance footnote only covers height/airtime/speed.
- Has a **light-mode twin** (see the dedicated section at the end) — identical layout, tokens swapped per §1.2; PB tag colour becomes `signal` light `#8A5800` (the mockup's `#B87500` measured 3.4–3.8:1 — see §1.2), replay button flips to filled `#8A5800` with white `on-signal` text, cards get `#FFFFFF` bg + light elevation shadow.

### 3.2 Jump replay ("scrubbable, full-bleed")
- **Purpose**: the hero moment — immersive single-jump playback.
- **Layout**: uses the `#07090B` immersive background (darker than standard `bg.ink`). Close (✕) + `JUMP 3 OF 3` + share (⤴) → giant centred numeral (90px!) + `METRES ±0.2` label + previous-best strikethrough with `+0.60` delta chip → full-width altitude-arc chart (230px tall) with gridlines, shaded tolerance band under the curve, POP/LAND markers (cyan/green tick marks + mono labels) and `APEX 1.47 S` callout → scrub track (3px, amber fill to 52% progress, amber puck handle) with elapsed/apex/total time labels → transport row: step-back / big amber play-rate button (`▶ 0.25× SLOW`) / step-forward → 3-up mini stat row (airtime, pop speed, impact-G+grade, grade-A cell gets a green border) → footnote: "Altitude reconstructed from GPS + accelerometer fusion. Shaded band = ±0.2 m tolerance."
- **Sample values**: `8.42` M, `7.82 PREVIOUS BEST`, `+0.60`; scrub `0.00 S / 1.47 S / 2.94 S`; stats `2.94` airtime, `23.1` pop speed KT, `1.8G` impact grade `A`.
- **Interaction annotation**: this screen *is* the "Jump replay — 1400ms" motion sequence from §1.7; scrubbing lets the user drag the arc to step frame-by-frame; default playback rate shown is 0.25×.
- **Data class**: REAL — same jump telemetry as 3.1, rendered full-screen.

### 4.1 History ("list + sparkline per session" — this doubles as the "trends" screen)
- **Purpose**: full session log + rolling stats. **AMBIGUOUS**: the product brief (`claude-design-prompt.md`) lists "History + stat trends (charts)" as one item (#4); the mockup file's section header groups 4.1 with 6.1 Leaderboards under "04 · 06", and there is **no separate 4.x trends screen** — trends live inside this History screen (chart + delta tiles) and, separately, inside Coach's "Progression" card (8.1) and Home's 30-day tiles (2.1). Recommended resolution: don't build a standalone Trends screen; History already is trends+log combined, matching what's drawn.
- **Layout**: title "History" + `214 SESSIONS · 486 H ON WATER` caption → filter icon button → 3-way segmented (MONTH/SEASON/ALL TIME) → `MAX HEIGHT · LAST 8` chart card with `+18% · PB 8.42` badge → 2-up delta tiles (avg foil time, avg pump/min) → month-grouped session list, each row = date block + mini sparkline + spot/sport-duration-wind caption + trailing PB/height value; a no-jump session is dimmed to 55% opacity with `—`/`NO JUMPS`.
- **Sample values**: rows for 02 AUG (Lo Stagnone, WING, 2H21, 22KT, `8.42 M · PB`, amber-highlighted), 31 JUL (Punta S. Teodoro, KITE, 1H48, 18KT, `6.10 M`), 28 JUL (Lo Stagnone, WING, 3H02, 25KT, `7.82 M`), 26 JUL (dimmed, `0H42`, `NO JUMPS`).
- **Data class**: REAL — pure local session rollups/log.

### 5.1 Community feed
- **Purpose**: social stream of other riders' sessions, filterable by spot/following.
- **Layout**: title "Feed" + ALL/SPOT/FOLLOWING filter chip pair → "N riders on the water now" live-presence strip (stacked avatars + text, cyan-tinted border) → stacked feed cards (component described in §2) → tab bar (FEED active).
- **Sample values**: "11 riders on the water at Lo Stagnone now"; card 1 — Marco Fadda, WING, 2H AGO, map sparkline, `7.90 M MAX / 31:02 FOIL / 24.8 KT TOP / 44 PUMP/MIN`, IT caption "Finalmente il gybe in toeside senza cadere...", `△42 / ◻7 / ⤴`; card 2 — Sofia Marino, KITE, 5H AGO, `13.2 M · SPOT RECORD` hero jump card, `▲168 / ◻34 / ⤴`.
- **Data class**: MOCK — full community backend (feed, presence, reactions), nothing exists in `lib/`.

### 5.2 Post detail ("reactions + comments")
- **Purpose**: single feed post expanded — full jump replay teaser, stats, comment thread.
- **Layout**: back + author header (avatar, name, spot/time) + overflow menu → amber-bordered `SPOT RECORD · HEIGHT` card (giant numeral 62px, arc chart, `▶ REPLAY THIS JUMP` outline button) → 3-up session stat tiles (jumps, KT top, riding time) → 3-way reaction bar (`▲ SEND IT · 168` amber-filled primary, count-only outline buttons for the other two) → `34 COMMENTS` header → comment list (avatar + name (+ `AUTHOR` badge for the post owner) + timestamp + IT-language body text) → sticky comment composer input + send button.
- **Sample values**: `13.2` M `±0.2`, `4.11 S AIRTIME`; stats `31 JUMPS`, `34.2 KT TOP`, `2H04 RIDING`; reactions `▲ SEND IT · 168`, `◻ 34`; sample comments in Italian ("Mostruoso. Che kite avevi su?", "9 m North Reach, con 24 nodi era al limite 🙂", "That landing grade though. Textbook.").
- **Data class**: MOCK — same community backend gap as 5.1.

### 6.1 Leaderboard ("spot / metric / period")
- **Purpose**: ranked comparison across riders at a spot, filterable by metric and period.
- **Layout**: title "Leaderboards" → spot selector row ("Lo Stagnone" + "CHANGE ›") → metric chip row (HEIGHT/AIRTIME/SPEED/PUMP/FOIL TIME) → 3-way period segmented (WEEK/MONTH/SEASON) → promoted "You" card (amber border, rank `14`, `▲3 THIS WEEK · 0.4 M FROM #13` delta caption, value `8.42 M`) → ranked list (top 3 amber rank numerals, then a truncated jump to ranks 12–13 near the user, grey rank numerals) → dashed footnote: "Watch-measured only. Sensor-assisted entries are listed separately — we don't mix tolerances." → tab bar (FEED shown active — likely a mockup inconsistency, see §4).
- **Sample values**: #1 Andrea Bianco KITE 12 jumps `14.80`; #2 Sofia Marino KITE 31 jumps `13.20`; #3 Kim Larsen KITE 8 jumps `12.95`; …#12 Giulia Rossi WING 6 jumps `9.10`; #13 Marco Fadda WING 9 jumps `8.85`; You #14 `8.42`.
- **Data class**: MOCK — no leaderboard backend exists.

### 7.1 Spot page ("forecast, best windows, group")
- **Purpose**: single-spot detail — live + hourly forecast, wind alert threshold, local rider group, today's sessions there, spot intelligence.
- **Layout**: back + `HOME SPOT` label → title + `COUNTRY · FLAT · SSE BEST` caption → amber "NOW" hero card (numeral + gust/dir caption + wind rose) → hourly forecast card (TODAY/TUE/WED day tabs, hourly wind bars with the best window in amber) → wind-alert row ("Avvisami quando c'è vento", trailing `DA N KT` or `ATTIVA`) → local group row (spot name, member count, `JOIN`/`LEAVE` button) → `OGGI A QUESTO SPOT` list (mini session rows from public sessions) → Intelligence section (premium: busiest hour window and month, spot records; suppressed under 5 public riders) → OpenStreetMap attribution footnote.
- **Sample values**: `22 KT`, `GUST 27 · SSE 152°`; group "Lo Stagnone · 12 MEMBRI"; Intelligence `15:00–18:00`, `LUGLIO`, record `9.50` m / `31.2` kt.
- **Data class**: REAL — forecast from the `weather` Edge Function (Open-Meteo), group from `spot_groups`/`group_members`, today's sessions and aggregates from `spot_sessions_today`/`spot_stats`. Deliberately absent, see `docs/notes/2026-09-05-gruppi-spot-scope.md`: member avatars, an "on water" live counter, a per-group feed and admin tools. `★ SAVED` has no backend and isn't drawn.

### 8.1 Coach — insight cards
- **Purpose**: AI-generated coaching feed: pattern detection, progression analysis, milestone tracking.
- **Layout**: coach icon + title "Coach" + `N NEW INSIGHTS FROM N SESSIONS` caption, `PRO` badge top-right → primary violet-bordered "Detected Pattern" card (headline sentence, explanation body, HEELSIDE-vs-TOESIDE comparison bars, `SEE THE 6 CLIPS` / `DISMISS` actions) → "Progression · 30 days" card (green-labelled, headline, line chart with an annotated peak point, explanatory body) → "Next Milestone" card (amber-labelled, headline, progress bar, current/target value pair) → sticky `✦ ASK THE COACH` violet CTA.
- **Sample values**: "You land 40% harder coming out of toeside gybes"; HEELSIDE `A · 1.7G` (88% bar, green) vs TOESIDE `C · 2.9G` (38% bar, red); progression "Foil time up 18%, but only in 18–22 kt", chart annotated `20 KT PEAK`; milestone "9 m is two sessions away", `8.42 M NOW → 9.00 M TARGET` (78% bar).
- **Data class**: MOCK — AI Coach doesn't exist; would consume real session data (so the *inputs* are real once built) but the analysis/insight generation itself is fase 2/3.

### 8.2 Coach — conversation
- **Purpose**: chat-style Q&A grounded in the user's own session data.
- **Layout**: back + coach header ("Coach" + `READING YOUR LAST 14 SESSIONS`) → chat thread: right-aligned user bubble (dark grey, IT text) → left-aligned Coach bubble (violet-bordered) containing prose + an embedded bar chart ("FOIL TIME PER 15 MIN", declining bars turning red toward the end) + more prose → suggested-reply chip row → dashed privacy footnote → sticky input field + violet send button.
- **Sample values** (IT): user asks "Perché ieri il foil time è calato nel finale?"; Coach explains wind dropped 24→17 kt and pump rate fell 44→29/min, recommends a bigger wing or lower mast setting; suggested replies "Which wing should I buy?", "Show my toeside clips", "Plan next week"; privacy note: "Coach only reads your own session data and gear. It never sees other riders' private sessions."
- **Data class**: MOCK — no LLM/coach backend; UI shell only.

### 9.1 Gear quiver
- **Purpose**: equipment inventory with per-item usage stats and a lightweight recommendation.
- **Layout**: title "Quiver" + `N ITEMS · N H TRACKED` caption + add (+) button → category chip row (ALL/WINGS/KITES/BOARDS/FOILS) → featured item card (cyan-bordered, icon, name, "MOST USED WING" tag, PB chip, 3-up stats grid (sessions/hours/kt-range), "sessions by wind" histogram) → plain item rows below (icon, name, usage caption, trailing best-metric or usage%; retired items dimmed) → violet-bordered coach-style recommendation footnote.
- **Sample values**: featured "Duotone Slick 6.0", `PB 8.42`, `42 SESSIONS · 118H · 18–26 KT RANGE`; rows "Duotone Slick 4.5" `6.8M`, "Armstrong HA 1120" (foil) `71%`, "Appletree Appleslice 65L" (board) `—`, "North Reach 9.0" retired `11.4M`; recommendation: "Your best heights all come on the 6.0 in 20–24 kt. The 4.5 is under-used — 11 sessions in 3 seasons."
- **Data class**: REAL — matches `GearItems`/`SessionGear` schema exactly; usage stats are joinable from real session data today. The violet recommendation footnote text is styled like a Coach insight (MOCK-adjacent) even though the underlying gear-usage numbers are real — implement the stat rollups now, defer the "insight" copy generation to the Coach feature.

### 10.1 Profile & settings
- **Purpose**: identity, top-line PBs, and app settings.
- **Layout**: avatar + name + `SPORT + LEVEL · HOME SPOT` caption + gear/settings icon → 2×2 PB stat grid (best height amber-highlighted, best airtime, top speed, hours on water) → `SETTINGS` list: Units, Lingua/Language, Appearance, Session privacy, Watch app (with a live green-dot status), Measurement & tolerance, Export my data (`GPX · JSON`: le metriche sono annidate, un CSV le appiattirebbe con perdita) — each a row with label + trailing value/chevron → violet-bordered subscription status card ("Kite Pro · ACTIVE · RENEWS 12 SEP · 39€/YR") → version/storage footnote.
- **Sample values**: "Luca Ferrari", `WING + KITE · INTERMEDIATE · LO STAGNONE`; PBs `8.42 BEST HEIGHT M`, `4.11 BEST AIRTIME S`, `31.6 TOP SPEED KT`, `486H ON WATER`; settings values `METRES · KNOTS`, `ITALIANO`, `AUTO · SUN BOOST`, `FOLLOWERS`, `ULTRA 2` (green dot = paired/synced); footnote "v2.4.0 (418) · Sessions stored on device and in your iCloud. Delete your account any time, no email required."
- **Data class**: MIXED — profile identity, PB stats, units/language/appearance settings, Watch pairing status, data export are all REAL (local). The "Kite Pro ACTIVE" subscription card is MOCK — depends on the not-yet-built paywall/billing system.

### 11.1 Paywall ("soft, value-based, free core stated first")
- **Purpose**: convert to Pro subscription without gating core tracking.
- **Layout**: close (✕) → green-tinted "Tracking stays free. Forever." reassurance banner listing what's free (jumps, height, airtime, foil time, speed, full history, GPX export — no trial/limits/card) → headline "Pro is for riders who want the why, not just the what." → 2×2 benefit grid (AI Coach / Deep trends / 10-day forecast / Replay export), each icon+title+one-line body → sticky footer: monthly (`4,99€`) vs yearly (`39€ · −35%`, violet-highlighted as the recommended plan) price cards, amber `TRY PRO FREE FOR 14 DAYS` CTA, "Cancel in two taps, in this app." reassurance line.
- **Data class**: MOCK — no billing/subscription system exists; this is pure UI shell for fase 2/3 monetization. Note the copy explicitly reinforces "no aggressive paywall patterns" from the product brief's UX constraints.

### Sunlight / light-mode twin
- **What exists**: **only one** screen is rendered in light mode — a full re-skin of **3.1 Session Detail** (labeled "SUNLIGHT MODE — SAME LAYOUT, MAPPED TOKENS"). This is a deliberate proof-of-concept, not full coverage: the task brief's framing of "light twins" (plural, "at the end") slightly overstates what's actually drawn — there is exactly one twin, not one per screen.
- **Differences from dark 3.1**: background `#F2F5F4`, cards `#FFFFFF` with `0 1px 2px rgba(0,0,0,.06–.08)` shadow (vs hairline-only in dark), map plate `#E7EDEE`, PB/amber tokens become `signal` light `#8A5800` (mockup `#B87500`, re-tuned in E6.2 for ≥4.5:1), cyan becomes `#0E7C88`, green becomes `#0F7A46`, all `text.*` tokens per §1.2, hairlines flip to `rgba(0,0,0,…)`, status-bar glyphs flip to `#0B0F12`, Dynamic Island pill becomes `#111` (not pure black). Data content, layout, and copy are pixel-identical to the dark version otherwise.
- **Recommended resolution for coverage gap**: apply the same token-substitution pattern (documented in full in §1.2) to every screen — the design system explicitly states "each [component] has a light-mode twin using the mapped tokens" (§05 intro), so light mode is a mechanical palette swap, not a redesign, and this one worked example is sufficient to generalize from.

---

## 4. Design-notes inventory (binding rules, condensed verbatim)

**Global (design-system header)**
- 4 pt spacing grid.
- Minimum tap target 48×48; Watch 56×56.
- Contrast ≥4.5:1 body text · ≥7:1 metric numerals.
- EN/IT localization; Italian strings budgeted +35% length — longest IT string kept in place wherever it changes layout (iPhone-screens header repeats this: "Copy shown EN; the longest IT string is set in place wherever it changes the layout").

**Global (iPhone-screens header)**
- Tap targets ≥48. One primary action per screen. Tolerance always on screen (never hidden in a tooltip/sheet).

**Colour**
- RULE · ONE SIGNAL — "Amber is only ever jumps, personal bests and the single primary action on screen. If two things are amber, one is wrong."
- RULE · SPORT COLOUR — "Cyan = wing/foil data. Amber = airborne data. Kite and wing sessions share layout; only the metric set changes."
- RULE · PREMIUM — "Violet marks Coach/premium surfaces. Never used to lock a core metric — tracking is free forever."

**Elevation**
- "No drop shadows on cards in dark mode — hairlines only. Light mode uses `0 1px 2px rgba(0,0,0,.08)`."

**Components**
- Metric tile: "Value → delta → label. Label always mono 8.5–9. Tile min-height 64."
- Jump card: "Landing graded A/B/C from impact g + rotation. C is amber-free and red-tinted."
- Charts: "Charts get a `#0E1519` plate, 3 gridlines max, no legends — label the line directly."
- Measurement note (recurring dashed box): "MEASUREMENT NOTE — always on screen, never hidden: Watch GPS + IMU, 100 Hz. Height ±0.2 m · airtime ±0.05 s · speed ±0.3 kt. Validated against WOO 3.0 over 240 jumps."

**Motion**
- "Instruments don't bounce. Standard curve: `cubic-bezier(.2,.8,.2,1)`. No spring overshoot anywhere."
- Jump replay 1400ms timeline, live-metric-transition cadence rules, and new-PB sequence — all reproduced in full in §1.7.

**Per-screen annotations**
- Onboarding: "4 steps · zero typing except spot search · every step skippable except sport."
- 1.2 Level: "SELF-DECLARED, NO QUIZ" + in-screen: "We never gate a metric behind level. This only shapes what Coach says to you."
- 1.3 Home spot: "NEARBY FIRST, TYPING LAST RESORT."
- 1.4 Permissions: "REASON BEFORE ASK" + "Sessions record on-device and sync later. Airplane mode, dead phone, no signal — you don't lose a session."
- 3.2 Jump replay: "SCRUBBABLE, FULL-BLEED."
- 6.1 Leaderboard: "Watch-measured only. Sensor-assisted entries are listed separately — we don't mix tolerances."
- 8.2 Coach: "Coach only reads your own session data and gear. It never sees other riders' private sessions."
- 11.1 Paywall: "SOFT, VALUE-BASED, FREE CORE STATED FIRST" + "Tracking stays free. Forever." + "Cancel in two taps, in this app."
- Sunlight mode section: "SAME LAYOUT, MAPPED TOKENS."

---

## 5. Assets & fonts

**Fonts to bundle** (both files load these via Google Fonts `@import`, weights actually referenced in inline styles):
- **Archivo**: 400, 500, 600, 700
- **IBM Plex Mono**: 400, 500, 600

Bundle as local assets in Flutter (`pubspec.yaml` fonts) rather than fetching from `fonts.googleapis.com` at runtime, for offline-first reliability (matches the app's "never lose a session" reliability ethos).

**Iconography**: 24×24 viewBox, **1.6px stroke**, square caps, geometric (no rounded/cute styling); Watch renders at 20px optical size. Icons observed (§04 of design system, 16 total in a 2×8 grid): `kite`, `wing`, `foil`, `jump`, `wind`, `speed`, `spot`, `trends`, `leaderboard`, `community`, `coach` (rendered in violet `#B57BFF`, all others in `text.primary`/outline grey), `quiver`, `gps lock` (green, filled dot + two rings), `water lock` (cyan), `airtime` (clock face), `pump rate` (bar chart, cyan). Same stroke system is reused for every other icon appearing inline across the 17 screens (search, back-chevron, close, filter, edit/settings-gear, more/"···", etc.) — treat as an unlimited extension of the same 1.6px-stroke language, not a closed set.

**Kite logo mark** (design-system header, top-left lockup): `viewBox="0 0 28 28"`, two paths:
1. A diamond/rhombus outline — `M14 2 L25 14 L14 26 L3 14 Z`, `fill:none`, `stroke:#FFC24B`, `stroke-width:1.6` (the kite canopy silhouette).
2. An internal cross (vertical + horizontal bridle lines through the diamond's centre) — `M14 2 L14 26 M3 14 L25 14`, `stroke:rgba(255,194,75,.4)` (40% amber), `stroke-width:1`.

The tab-bar "HOME" icon reuses only path 1 (diamond) without the internal cross, at 21×21 — i.e. the tab icon is a simplified single-stroke version of the full logo mark, not a literal reuse of the SVG.

---

DONE — `docs/design/ui-spec.md` — 17 dark-mode screens + 1 light-mode twin (18 renders across 11 flows) · ~35 named colour/type/space/radius/motion tokens documented, dark + light. Ambiguities flagged inline: (1) the task's example PB-background hex `#2B2008` does not exist in either file — grep-verified, no such fill exists (PB state uses only borders); (2) `text.tertiary`/`note` mono greys lack documented contrast ratios and `#5C6E75` measures ~3.6:1 on `#0B0F12`, under the header's own ≥4.5:1 rule; (3) no standalone "4.x Trends" screen exists — History (4.1) already combines log+trends, contradicting the task prompt's implied separate screen; (4) only one light-mode twin is drawn (Session Detail), not one per screen — resolution is a mechanical token swap per §1.2, demonstrated once and generalizable; (5) session-detail wind/gust/temp fields have no stated data provenance (Watch has no wind sensor) — flagged for product clarification.
