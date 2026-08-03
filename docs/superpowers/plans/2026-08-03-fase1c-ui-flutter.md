# Fase 1c — UI Flutter dal design "Technical Precision" Implementation Plan

> **For agentic workers:** contract-style plan. La fonte di verità visiva è `docs/design/ui-spec.md` (+ i mockup HTML in `docs/design/mockups/`). Ogni task cita le sezioni della spec: leggerle è parte del task.

**Goal:** Le 11 flow iPhone del design (17 schermate) in Flutter, tema dark+light, dati reali dove esistono (sessioni/metriche/gear dal DB locale) e mock provider realistici per le feature di fase 2/3 (feed, coach, meteo, leaderboard, paywall).

**Architecture:** `lib/ui/foundation/` (tokens, theme, icone, widget condivisi) → `lib/ui/shell/` (go_router + tab bar) → `lib/ui/screens/` (una dir per flow, file disgiunti per il fan-out parallelo). Provider in `lib/data/providers.dart` (reali) + `lib/data/mock/` (mock marcati). Le schermate consumano SOLO provider — mai DB diretto.

**Tech Stack:** flutter_riverpod (già presente), go_router, shared_preferences, flutter_svg, fl_chart NON usato (chart custom con CustomPainter per fedeltà al design: 3 gridlines max, kx-draw). Font bundled: Archivo 400-700, IBM Plex Mono 400-600.

## Global Constraints (vincolanti, da ui-spec §1.3/§4)

- Un solo amber per schermata (salti/PB/azione primaria). Cyan = dati wing/foil. Violet = solo Coach/premium.
- Tap target ≥48. Tolleranza (±) sempre visibile inline, mai tooltip. Dark: niente ombre, solo hairline; light: `0 1px 2px rgba(0,0,0,.08)`.
- Contrasto: promuovere `text.faint #5C6E75` a `text.tertiary #6E8188` per il fine print (fix raccomandato dalla spec, ratio 3.6:1 sotto regola).
- Motion: curva `cubic-bezier(.2,.8,.2,1)`, mai spring. Numerali tabular, crossfade 180ms, mai rolling.
- l10n IT+EN con ARB (stringhe IT +35%); copy dei mock riprodotto fedele.
- Schermate MOCK (feed, coach, forecast, leaderboard, paywall, spot): dati da `lib/data/mock/` con i valori campione della spec; nessuna chiamata di rete.
- `flutter test` verde e `flutter analyze` 0 issues a fine di ogni task. Commit con trailer `Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>`.

## Task sequenziali (fondamenta)

### T1 — Tokens, font, tema
Font in `assets/fonts/` (scaricati da Google Fonts, TTF statici per i pesi elencati). `lib/ui/foundation/tokens.dart`: KiteColors (dark+light da ui-spec §1.1-1.2, nomi semantici), scala spacing 4pt, radii r1/r2/r3, curva motion, durate. `lib/ui/foundation/typography.dart`: gli 8 text style di §1.4 (+ varianti annotate). `lib/ui/foundation/theme.dart`: ThemeData dark+light completi (colorScheme custom, fontFamily). main.dart usa i temi. Test: unit su token chiave + smoke widget aggiornato.

### T2 — Icone e widget condivisi
`lib/ui/foundation/icons.dart`: set stroke 1.6px (kite logo, wing, foil, jump, wind, speed, spot, trends, leaderboard, community, coach, quiver, gps, lock, chevron, close, search, filter, gear, share, send) via flutter_svg con stringhe SVG inline coerenti col linguaggio del design. `lib/ui/foundation/widgets/`: MonoLabel, MetricTile (3 varianti §2), HeroNumeral, KiteCard, KitePrimaryButton/OutlineButton/CoachButton, KiteChip/SegmentedControl, ToleranceNote (box dashed + variante inline), StepIndicator, KiteToggle, SparkArc (CustomPainter arco salto con kx-draw), WindRose, ForecastBars, GradeBadge (A/B/C), DeltaChip. Widget test per MetricTile/ToleranceNote/SegmentedControl/GradeBadge.

### T3 — Shell, rotte, provider
`lib/ui/shell/app_shell.dart`: Scaffold con tab bar 5 voci (§2 tab bar). go_router: rotte per tutte le schermate + sotto-rotte (session/:id, session/:id/replay/:jumpIndex, spot/:id, post/:id, paywall modale, onboarding gate iniziale via shared_preferences `onboarding_done`). `lib/ui/screens/<flow>/<name>_screen.dart` STUB per ognuna delle 11 flow (classe definitiva, corpo placeholder). Provider reali in providers.dart: `sessionsStreamProvider` (watchSessions), `sessionDetailProvider(id)` (row+metrics decodificate), `gearRollupProvider`, `profileStatsProvider` (PB aggregati), `preferencesProvider`. Mock in `lib/data/mock/mock_data.dart` + provider (windNow/forecast, feed, leaderboard, coachInsights/chat, spot, subscription) con i valori campione esatti della spec §3. Se il DB è vuoto: seed dev con 4 sessioni sintetiche realistiche (riusa i generatori: porta `SynthSession`→ingest al primo avvio in debug). Test: rotte navigabili, provider mock restituiscono i campioni.

## Schermate S1-S11 (ADATTATO in esecuzione: sequenziale nel checkout principale — disco al 100%, 1.3GB liberi, worktree paralleli non sicuri; review a batch di 2-3 schermate + review finale whole-branch)

Regole per ogni screen-agent: riscrive SOLO i file del proprio flow in `lib/ui/screens/<flow>/` (stessa classe dello stub) + il proprio test `test/ui/<flow>_test.dart`. VIETATO toccare foundation/shell/provider/mock condivisi — se manca qualcosa, lo segnala nel report strutturato. Fedeltà: layout/valori/copy come da ui-spec §3 e mockup HTML; dark theme nativo, light via token (nessun colore hardcoded fuori dai token).

- S1 Onboarding (1.1-1.4 + flow, salva preferenze, gate → shell)
- S2 Home (2.1: hero vento mock, last session reale, 30 giorni reale)
- S3 Session detail (3.1: mappa traccia CustomPainter da trackJson, hero jump, griglia tile, condizioni, tolleranza)
- S4 Jump replay (3.2: full-bleed, timeline 1400ms §1.7, scrub, arco con banda tolleranza)
- S5 History (4.1: chart max height, delta tile, lista raggruppata per mese, dimmed no-jumps)
- S6 Feed + Post detail (5.1-5.2 mock)
- S7 Leaderboard (6.1 mock, "You" card promossa)
- S8 Spot (7.1 mock, forecast bars + best window)
- S9 Coach cards + conversazione (8.1-8.2 mock, violet)
- S10 Gear quiver (9.1 reale con rollup, footnote violet mock)
- S11 Profile + Paywall (10.1 reale/misto, 11.1 mock soft)

## Integrazione e chiusura

Merge dei branch worktree (file disgiunti → merge puliti), full suite + analyze, wave di review per schermata (confronto col mockup + spec), fix wave unica, review finale whole-branch (modello top). Push su develop (richiesta utente).

## Fuori scope
Golden test pixel-perfect (dopo il primo giro visivo con l'utente); animazione PB completa §1.7 (implementare sweep+strikethrough, rimandare share affordance); light twin verificato solo su Session Detail come nel design.
