## E6 — Bug UI, navigazione, accessibilità

Ogni schermata Flutter naviga correttamente (go/push, guard `mounted`, route parsing sicuro, back di sistema), distingue loading/errore/vuoto, dà feedback su ogni errore, regge testi lunghi e Dynamic Type senza overflow, rispetta contrasto ≥4.5:1, tap target ≥48 e semantica VoiceOver sui controlli custom.

**Ordine e dipendenze:** E6.1 (harness test + `clockProvider`) → E6.2 (token) → E6.3 (text scaling) → E6.4 → E6.5 → … → E6.17 (a11y trasversale, per ultimo perché tocca molti file già modificati). Dipende da E0 (handler globale errori: qui ogni `catch (e, st)` chiama `FlutterError.reportError` che E0 instrada verso Sentry/log), da E1 per `feed_providers.dart`/`weather_providers.dart` (E6.6, E6.13 si applicano sopra le modifiche di E1), da E4 per il task che chiude A20 (E6.10 tocca lo stesso `_PublishSection`), da E5 per `home_screen.dart` (E6.13 dopo la rimozione dei mock di E5). Nessuna stringa nuova in ARB: E7 viene dopo e localizzerà anche quelle introdotte qui.

**Difetti coperti**

- E6.1 — N7 (test a 800×600 senza text scaling), N295 (zero test a11y), N12 (orologio non iniettabile)
- E6.2 — A94 (textTertiary light 4.06:1), N273 (signal light 3.4:1), N274 (textTertiary dark su card/sheet), N292 (hairline <3:1)
- E6.3 — N278 (nessun clamp text scaling, header in overflow), N275 (hero Home overflow), N280 (testo <9px)
- E6.4 — A15 (`context.push` dirotta il branch Feed), A108 (`int.parse` route replay + error screen senza uscita), N16 (route reali senza test), N75 (onboarding senza PopScope), N132 (landscape iPhone), N216 (nessun lock portrait)
- E6.5 — A55 (LoginSheet dismissibile durante la richiesta), A95 (retry senza guard mounted), A96 (duplicato di A95)
- E6.6 — A57 (pagina interamente bloccata → "feed vuoto"), A59 ("Carica altri" senza feedback), A98 (action bar inerte, glifo da isSpotRecord), N256 (Feed non lazy)
- E6.7 — N320 (composer sotto la tastiera), A62 (invio commento senza catch), A63 (commenti loading/errore = "0 comments"), N82 (bottone invio senza stato), N322 (SEND IT non mostra reacted), A97 (chat Coach senza auto-scroll)
- E6.8 — N66 (header/commento overflow), N80 (⋯ sui propri post), N81 (CTA replay morta), N79 (commentatori non tappabili), N277 (⋯ commento 40px), N293 (chip ◻/⤴ inerti)
- E6.9 — A68 (leaderboard loading/errore = vuota), N77 (loggato senza rank: nulla), N78 (righe non tappabili), N314 (valori senza unità)
- E6.10 — A21 (sheet salti non scrolla), A23 (publish preselezionato Privata), N89 (`_publish` senza catch), A77 (hero card overflow), A107 (conditions row overflow), N254 (mappa ridipinta a ogni scroll)
- E6.11 — A104 (entrance ignora scrub/play), A105 (play non mette in pausa), A106 (share con handler vuoto), N70 (stati senza Close), N279 (numerale 90px senza FittedBox), N289 (Reduce Motion ignorato), N283 (slider senza value/azioni), N255 (setState globale per tick)
- E6.12 — A65 (History non lazy), A99 (SEASON sfora il mese), N288 (righe senza salti a 2:1)
- E6.13 — N71 (meteo loading = "non disponibile"), N189 (ore arrotondate a 0 H), N312 (tile "+" morto), N294 (avatar Home etichettato ma inerte), N311 (Gear empty state durante il loading)
- E6.14 — A71 (avatar non si aggiorna nel sheet), A72 (avatar senza limiti, compressione su UI isolate), N301 (identità loading/errore = "Scegli uno username"), N285 (campi senza label)
- E6.15 — A69 (selezione spot sopravvive al cambio ricerca), N113 (SKIP non scarta la selezione), N306 (ricerca in corso senza indicatore)
- E6.16 — N271 (KiteToggle senza Semantics), N276 (KiteChip 28px), N284 (chip/segment/card senza selected), N286 (StepIndicator muto)
- E6.17 — N272 (grafici senza semantica), N281 (label + testo concatenati), N282 (glifi letti letteralmente), N287 (nessun header semantico)

---

### Task E6.1: Harness di test telefono/a11y + `clockProvider`

**Chiude:** N7, N295, N12
**Files:**
- Create: `test/ui/harness/phone.dart`
- Create: `test/ui/harness/phone_test.dart`
- Modify: `lib/data/providers.dart:92-99` (aggiunta `clockProvider` in coda al file)
- Modify: `lib/ui/screens/history/history_screen.dart:84`
- Modify: `lib/ui/screens/home/home_screen.dart:62`
- Modify: `lib/data/session_providers.dart:446`
- Modify: `lib/ui/screens/gear/gear_screen.dart:186-190, 383-392, 453-456, 615-629`
- Test: `test/ui/home_test.dart` (nuovo test orologio fisso)
**Interfaces:**
- Consumes: `KitePreferences`/`preferencesProvider` (`lib/data/providers.dart`), fake e `_settle` già presenti in `test/ui/home_test.dart`
- Produces: `void usePhoneSurface(WidgetTester tester, {Size logical = kPhoneLogicalSize, double dpr = 3.0})`, `void useTextScale(WidgetTester tester, double scale)`, `void expectNoOverflow(WidgetTester tester)`, `Future<void> expectA11yGuidelines(WidgetTester tester, {bool contrast = true})`, `const Size kPhoneLogicalSize = Size(390, 844)`, `const Size kSmallPhoneLogicalSize = Size(375, 667)`; `final clockProvider = Provider<DateTime Function()>((_) => DateTime.now)` — tutti i task successivi li usano.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/harness/phone_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'phone.dart';

void main() {
  testWidgets('usePhoneSurface imposta 390×844 logici', (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox.expand())),
    );
    expect(tester.getSize(find.byType(Scaffold)), const Size(390, 844));
  });

  testWidgets(
    'useTextScale(2.0) raddoppia il testo e takeException rileva un RenderFlex overflow',
    (tester) async {
      usePhoneSurface(tester, logical: kSmallPhoneLogicalSize);
      useTextScale(tester, 2.0);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(children: [Text('X' * 60, maxLines: 1, softWrap: false)]),
          ),
        ),
      );
      final BuildContext ctx = tester.element(find.byType(Row));
      expect(MediaQuery.textScalerOf(ctx).scale(10), 20);
      expect(tester.takeException(), isA<FlutterError>());
    },
  );

  testWidgets('expectA11yGuidelines passa su un bottone 48×48 etichettato', (
    tester,
  ) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 48,
              height: 48,
              child: ElevatedButton(onPressed: () {}, child: const Text('OK')),
            ),
          ),
        ),
      ),
    );
    await expectA11yGuidelines(tester, contrast: false);
  });
}
```

In `test/ui/home_test.dart`, dentro `main()` dopo il gruppo `Home spot hero`:

```dart
  testWidgets('N12: la data dell\'header legge clockProvider (orologio iniettabile)', (
    tester,
  ) async {
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(
      _appWith(
        db,
        prefs,
        extraOverrides: [
          clockProvider.overrideWithValue(() => DateTime(2026, 8, 31, 12)),
        ],
      ),
    );
    await tester.pumpAndSettle();

    // 31 agosto 2026 è un lunedì — `_Header._dateLabel` in home_screen.dart.
    expect(find.text('MONDAY 31 AUGUST'), findsOneWidget);

    await _settle(tester);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/harness/phone_test.dart test/ui/home_test.dart` → errore di compilazione: `Target of URI doesn't exist: 'phone.dart'` e `Undefined name 'clockProvider'`.

- [ ] **Step 3: Implementazione minima**

`test/ui/harness/phone.dart`:

```dart
/// Harness condiviso per i widget test (N7/N295): superficie iPhone reale
/// invece dei 800×600 di default, Dynamic Type iniettabile, assert di
/// overflow e linee guida a11y di flutter_test. Nessun golden: i font veri
/// non sono caricati nei test (Ahem), quindi l'overflow si misura con
/// `takeException`, non con i pixel.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// iPhone 14/15 (390×844 @3x).
const Size kPhoneLogicalSize = Size(390, 844);

/// iPhone SE / 13 mini (375×667 @2x) — la superficie più stretta supportata.
const Size kSmallPhoneLogicalSize = Size(375, 667);

/// Da chiamare PRIMA di `pumpWidget`. Ripristina la view a fine test.
void usePhoneSurface(
  WidgetTester tester, {
  Size logical = kPhoneLogicalSize,
  double dpr = 3.0,
}) {
  tester.view.physicalSize = Size(logical.width * dpr, logical.height * dpr);
  tester.view.devicePixelRatio = dpr;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

/// Imposta il text scale factor di piattaforma (quello che `MediaQueryData.
/// fromView` legge) — vale per tutto l'albero, MaterialApp compresa.
void useTextScale(WidgetTester tester, double scale) {
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// Nessuna eccezione di layout (RenderFlex overflow, assert) durante i pump
/// precedenti.
void expectNoOverflow(WidgetTester tester) {
  final dynamic error = tester.takeException();
  expect(error, isNull, reason: 'eccezione di layout: $error');
}

/// Tap target ≥44pt iOS, tap target etichettati, contrasto testo ≥4.5:1
/// ([contrast] false per widget che dipendono da token corretti solo dopo
/// E6.2).
Future<void> expectA11yGuidelines(
  WidgetTester tester, {
  bool contrast = true,
}) async {
  final SemanticsHandle handle = tester.ensureSemantics();
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  if (contrast) {
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  }
  handle.dispose();
}
```

`lib/data/providers.dart` (in coda):

```dart
/// Orologio iniettabile (N12): ogni schermata/provider che ragiona su "adesso"
/// (History periodi, Home header, thirtyDayStatsProvider, Gear sessions/
/// month) legge `ref.watch(clockProvider)()` invece di `DateTime.now()`,
/// così i test fissano la data (bordi di mese, cambio anno) con un override.
final clockProvider = Provider<DateTime Function()>((_) => DateTime.now);
```

`lib/ui/screens/history/history_screen.dart:84`:

```dart
    final DateTime now = ref.watch(clockProvider)();
```

(aggiungere `import '../../../data/providers.dart';` agli import del file.)

`lib/ui/screens/home/home_screen.dart:62`:

```dart
    final DateTime now = ref.watch(clockProvider)();
```

(aggiungere `import '../../../data/providers.dart';`.)

`lib/data/session_providers.dart:446`:

```dart
  final DateTime now = ref.watch(clockProvider)();
```

`lib/ui/screens/gear/gear_screen.dart` — `_FeaturedCard` e `_SessionsPerMonthChart` ricevono `now`:

```dart
// call site (riga 186)
                              _FeaturedCard(
                                colors: colors,
                                item: featured,
                                allTimeBestHeight: profile.bestHeightM,
                                now: ref.watch(clockProvider)(),
                              ),

// _FeaturedCard (riga 383)
class _FeaturedCard extends StatelessWidget {
  const _FeaturedCard({
    required this.colors,
    required this.item,
    required this.allTimeBestHeight,
    required this.now,
  });

  final KiteColors colors;
  final GearRollupItem item;
  final double? allTimeBestHeight;
  final DateTime now;
  // ... build invariato, tranne:
          _SessionsPerMonthChart(
            colors: colors,
            sessionStartDates: item.sessionStartDates,
            now: now,
          ),

// _SessionsPerMonthChart (riga 615)
class _SessionsPerMonthChart extends StatelessWidget {
  const _SessionsPerMonthChart({
    required this.colors,
    required this.sessionStartDates,
    required this.now,
  });

  final KiteColors colors;
  final List<DateTime> sessionStartDates;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final List<_MonthBucket> buckets = _sessionsPerMonth(sessionStartDates, now);
```

(aggiungere `import '../../../data/providers.dart';` a gear_screen.dart.)

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/harness/phone_test.dart test/ui/home_test.dart test/ui/history_test.dart test/ui/gear_test.dart` → tutti verdi (i test esistenti usano il default `DateTime.now`). `flutter analyze` → 0 issue.

- [ ] **Step 5: Commit**

```
git add test/ui/harness lib/data/providers.dart lib/data/session_providers.dart lib/ui/screens/history/history_screen.dart lib/ui/screens/home/home_screen.dart lib/ui/screens/gear/gear_screen.dart test/ui/home_test.dart
git commit -m "test(ui): harness telefono/a11y + clockProvider iniettabile (N7, N295, N12)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E6.2: Token di contrasto WCAG (light e dark) + `onSignal`

**Chiude:** A94, N273, N274, N292
**Files:**
- Modify: `lib/ui/foundation/tokens.dart:24-42, 85-87, 116-117, 124-163`
- Modify: `lib/ui/foundation/widgets/kite_buttons.dart:47, 59`
- Modify: `lib/ui/foundation/widgets/grade_badge.dart:26`
- Modify: `lib/ui/screens/session/session_detail_screen.dart:1135, 1220, 1279, 1306`
- Modify: `lib/ui/screens/session/jump_replay_screen.dart:1120`
- Modify: `lib/ui/screens/profile/profile_screen.dart:623`
- Modify: `lib/ui/foundation/widgets/mini_profile_sheet.dart:173, 284`
- Modify: `lib/ui/foundation/widgets/report_block_sheet.dart:180`
- Modify: `docs/design/ui-spec.md:52-56` (tabella §1.2: nuovi hex light)
- Test: `test/ui/tokens_test.dart`, `test/ui/widgets_test.dart`
**Interfaces:**
- Consumes: `KiteColors` (`tokens.dart`)
- Produces: `KiteColors.onSignal` (testo sul riempimento ambra: dark `#0B0F12`, light `#FFFFFF`); valori: light `textTertiary #556369`, light `signal #8A5800`, dark `textTertiary #7A8D94`, `hairlineStrong` dark `rgba(255,255,255,.42)` / light `rgba(0,0,0,.45)`. Regola per i task successivi: testo tertiary su `bgRaised` (sheet) usa `textMuted`.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/tokens_test.dart` — aggiungere `import 'dart:math' as math;` e, in coda a `main()`:

```dart
double _luminance(Color c) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

/// Rapporto di contrasto WCAG 2.1 fra due colori opachi.
double contrastRatio(Color a, Color b) {
  final double la = _luminance(a);
  final double lb = _luminance(b);
  final double hi = math.max(la, lb);
  final double lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}
```

e il gruppo:

```dart
  group('WCAG — ui-spec §1.5: ≥4.5:1 testo, ≥3:1 confini dei controlli', () {
    for (final (String name, KiteColors c) in [
      ('dark', KiteColors.dark),
      ('light', KiteColors.light),
    ]) {
      test('$name: textTertiary ≥4.5 su bgInk e bgSurface', () {
        expect(contrastRatio(c.textTertiary, c.bgInk), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(c.textTertiary, c.bgSurface), greaterThanOrEqualTo(4.5));
      });

      test('$name: textMuted ≥4.5 su bgRaised (testo dei bottom sheet)', () {
        expect(contrastRatio(c.textMuted, c.bgRaised), greaterThanOrEqualTo(4.5));
      });

      test('$name: signal ≥4.5 su bgInk/bgSurface, onSignal ≥4.5 su signal', () {
        expect(contrastRatio(c.signal, c.bgInk), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(c.signal, c.bgSurface), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(c.onSignal, c.signal), greaterThanOrEqualTo(4.5));
      });

      test('$name: hairlineStrong composto su bgInk ≥3:1 (WCAG 1.4.11)', () {
        final Color composed = Color.alphaBlend(c.hairlineStrong, c.bgInk);
        expect(contrastRatio(composed, c.bgInk), greaterThanOrEqualTo(3.0));
      });

      test('$name: badge C — alert su alert@10% sopra bgSurface ≥4.5', () {
        final Color bg = Color.alphaBlend(c.alert.withValues(alpha: 0.10), c.bgSurface);
        expect(contrastRatio(c.alert, bg), greaterThanOrEqualTo(4.5));
      });
    }
  });
```

Aggiornare i due test esistenti che asseriscono i vecchi hex:

```dart
    test(
      'light signal (amber, darkened for contrast) matches ui-spec §1.2',
      () {
        expect(KiteColors.light.signal, const Color(0xFF8A5800));
      },
    );
    // ...
    test('no text.faint token exists — fine print uses textTertiary', () {
      expect(KiteColors.dark.textTertiary, const Color(0xFF7A8D94));
      expect(KiteColors.light.textTertiary, const Color(0xFF556369));
    });
```

`test/ui/widgets_test.dart`, in coda a `main()`:

```dart
  testWidgets('KitePrimaryButton light usa onSignal (bianco) sul fondo ambra', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        KitePrimaryButton(
          colors: KiteColors.light,
          label: 'Continue',
          onPressed: () {},
        ),
      ),
    );
    final Text label = tester.widget<Text>(find.text('CONTINUE'));
    expect(label.style?.color, KiteColors.light.onSignal);
    expect(KiteColors.light.onSignal, const Color(0xFFFFFFFF));
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/tokens_test.dart test/ui/widgets_test.dart` → `The getter 'onSignal' isn't defined for the type 'KiteColors'`; dopo lo stub, i test WCAG light falliscono con `Expected: a value greater than or equal to <4.5> Actual: <3.43…>`.

- [ ] **Step 3: Implementazione minima**

`lib/ui/foundation/tokens.dart`:

```dart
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

  // ...

  /// Mono labels/captions only, ≥9px. ≥4.5:1 su [bgInk] e [bgSurface] in
  /// entrambi i temi (E6.2: dark `#7A8D94` 5.1:1 su bgSurface, light
  /// `#556369` 5.7:1 su bgInk). Su [bgRaised] (bottom sheet) NON basta:
  /// lì si usa [textMuted] (≥4.8:1).
  final Color textTertiary;

  // ...

  /// Amber. Jumps, personal bests, the single primary action per screen.
  /// One signal rule — see ui-spec §1.3. Light `#8A5800`: ≥4.5:1 su bgInk
  /// (5.5), bianco (6.0) e bgRaised (4.55) — il `#B87500` della spec
  /// misurava 3.4–3.8:1 (N273).
  final Color signal;

  /// Testo/icona SOPRA un riempimento [signal] (bottone primario, REPLAY,
  /// play del replay). Dark: [bgInk] (12:1 su `#FFC24B`); light: bianco
  /// (6.0:1 su `#8A5800` — l'inchiostro scuro scenderebbe a 3.2:1).
  final Color onSignal;

  // ...

  /// Stronger hairline — confine di controlli interattivi (outline button,
  /// campi, chip): ≥3:1 composto su bgInk (WCAG 1.4.11): dark `.42` → 4.1:1,
  /// light `.45` → 3.2:1 (N292). [hairline] resta per i divisori decorativi.
  final Color hairlineStrong;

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
```

`lib/ui/foundation/widgets/kite_buttons.dart`:

```dart
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.signal,
          foregroundColor: colors.onSignal,
          // ...
        child: Text(
          KiteText.uppercase(label),
          style: _labelStyle(
            onPressed == null ? colors.textTertiary : colors.onSignal,
          ),
        ),
```

`lib/ui/foundation/widgets/grade_badge.dart:26`:

```dart
      JumpGrade.c => (colors.alert.withValues(alpha: 0.10), colors.alert),
```

`session_detail_screen.dart:1135` (`▶ REPLAY`) e `jump_replay_screen.dart:1120` (play): `color: colors.bgInk,` → `color: colors.onSignal,`.

Testo tertiary sulle superfici `bgRaised` → `textMuted`: `session_detail_screen.dart:1220` (`MonoLabel('All … jumps', color: colors.textMuted)`), `:1279` e `:1306` (`_JumpRow` rank e airtime `color: colors.textMuted`), `profile_screen.dart:623` (`MonoLabel(label, color: colors.textMuted)`), `mini_profile_sheet.dart:173` e `:284` (`colors.textMuted`), `report_block_sheet.dart:180` (`MonoLabel('Azioni', color: colors.textMuted)`).

`docs/design/ui-spec.md` §1.2: righe `text.tertiary` → `#556369` (5.7:1), `signal` → `#8A5800` ("darkened for ≥4.5:1 on bg.ink and white; white text on it"), nota su `on-signal` bianco in light.

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/tokens_test.dart test/ui/widgets_test.dart` → verdi. `flutter test` intero → verde (nessun test asserisce i vecchi hex oltre a quelli aggiornati). `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/ui/foundation/tokens.dart lib/ui/foundation/widgets/kite_buttons.dart lib/ui/foundation/widgets/grade_badge.dart lib/ui/screens/session lib/ui/screens/profile/profile_screen.dart lib/ui/foundation/widgets/mini_profile_sheet.dart lib/ui/foundation/widgets/report_block_sheet.dart docs/design/ui-spec.md test/ui/tokens_test.dart test/ui/widgets_test.dart
git commit -m "fix(ui): token light/dark a contrasto WCAG, onSignal, hairlineStrong ≥3:1 (A94, N273, N274, N292)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E6.3: Text scaling — clamp globale, header flessibili, floor 9px

**Chiude:** N278, N275, N280
**Files:**
- Modify: `lib/main.dart:102-112`
- Modify: `lib/ui/screens/history/history_screen.dart:441-467, 645-660, 725-735` (`_Header`, `_MaxHeightPainter`)
- Modify: `lib/ui/screens/leaderboard/leaderboard_screen.dart:119-125, 351`
- Modify: `lib/ui/screens/feed/feed_screen.dart:105-116, 444, 658, 717`
- Modify: `lib/ui/screens/home/home_screen.dart:368-413, 924`
- Modify: `lib/ui/foundation/widgets/forecast_bars.dart:76`
- Modify: `lib/ui/screens/coach/coach_chat_screen.dart:384`, `lib/ui/screens/coach/coach_screen.dart:192, 320, 472-560`
- Modify: `lib/ui/screens/feed/post_detail_screen.dart:811`
- Modify: `lib/ui/screens/gear/gear_screen.dart:482, 678, 792`
- Modify: `lib/ui/screens/history/history_screen.dart:618, 627, 821, 891`
- Modify: `lib/ui/screens/profile/profile_screen.dart:767`
- Modify: `lib/ui/screens/session/jump_replay_screen.dart:407-424, 1005-1025`, `lib/ui/screens/session/session_detail_screen.dart:656-668, 783, 828-850, 950-961, 1429`
- Create: `test/ui/font_floor_test.dart`
- Test: `test/ui/history_test.dart`, `test/ui/leaderboard_test.dart`, `test/ui/feed_test.dart`, `test/ui/home_test.dart`
**Interfaces:**
- Consumes: `usePhoneSurface`, `useTextScale`, `expectNoOverflow` (E6.1)
- Produces: parametro `textScale` (double) sui painter `_MaxHeightPainter`, `_ProgressionChartPainter`, `_AltitudeArcPainter`, `_TrackPainter`; regola: nessun `fontSize` < 9 in `lib/ui` tranne `app_shell.dart` (8px da ui-spec §1.6), verificata da test.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/font_floor_test.dart`:

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('nessun fontSize < 9 in lib/ui (ui-spec §1.4) — eccetto la tab bar (8px, §1.6)', () {
    final RegExp below9 = RegExp(r'fontSize:\s*[0-8](\.\d+)?\b');
    final List<String> offenders = [];
    for (final FileSystemEntity entity in Directory('lib/ui').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('shell/app_shell.dart')) continue;
      final List<String> lines = entity.readAsLinesSync();
      for (int i = 0; i < lines.length; i++) {
        if (below9.hasMatch(lines[i])) {
          offenders.add('${entity.path}:${i + 1}: ${lines[i].trim()}');
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });
}
```

`test/ui/history_test.dart` (import `harness/phone.dart`), in coda a `main()`:

```dart
  testWidgets('N278: 375×667 a 1.6× — header e lista senza overflow', (tester) async {
    usePhoneSurface(tester, logical: kSmallPhoneLogicalSize, dpr: 2.0);
    useTextScale(tester, 1.6);
    await seedFixtures();
    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    expectNoOverflow(tester);
    expect(find.text('History'), findsOneWidget);

    await _settle(tester);
  });
```

`test/ui/leaderboard_test.dart` (import `harness/phone.dart`), nel gruppo `real data`:

```dart
    testWidgets('N278: 375×667 a 1.6× — titolo Leaderboards senza overflow', (tester) async {
      usePhoneSurface(tester, logical: kSmallPhoneLogicalSize, dpr: 2.0);
      useTextScale(tester, 1.6);
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.add(_row(rank: 1, userId: 'u1', displayName: 'Andrea Bianco', value: 14.80));
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
```

`test/ui/feed_test.dart` (import `harness/phone.dart`), nel gruppo `real cards`:

```dart
    testWidgets('N278: 375×667 a 1.6× — header Feed + chip SPOT/FOLLOWING senza overflow', (tester) async {
      usePhoneSurface(tester, logical: kSmallPhoneLogicalSize, dpr: 2.0);
      useTextScale(tester, 1.6);
      final _FakeFeedApi api = _FakeFeedApi()
        ..sessions.add(_row(id: 's1', userId: 'u1', startedAt: fixedNow.subtract(const Duration(hours: 1))));

      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
```

`test/ui/home_test.dart` (import `harness/phone.dart`), nel gruppo `Home spot hero`:

```dart
    testWidgets('N275: hero a 375pt e 2.0× con "Meteo non disponibile" — nessun overflow', (tester) async {
      usePhoneSurface(tester, logical: kSmallPhoneLogicalSize, dpr: 2.0);
      useTextScale(tester, 2.0);
      final KitePreferences prefs = await _freshPrefs(homeSpot: _kHomeSpotUuid);
      await tester.pumpWidget(
        _appWith(
          db,
          prefs,
          extraOverrides: [
            spotRepositoryProvider.overrideWithValue(
              SpotRepository(_FakeSpotApi({'id': _kHomeSpotUuid, 'name': 'Lo Stagnone', 'lat': 37.86, 'lon': 12.46, 'country': 'IT'})),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expectNoOverflow(tester);
      expect(find.text('Meteo non disponibile'), findsOneWidget);

      await _settle(tester);
    });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/font_floor_test.dart` → `Expected: empty Actual: [...]` con 25 righe (elenco sotto). `flutter test test/ui/history_test.dart test/ui/leaderboard_test.dart test/ui/feed_test.dart test/ui/home_test.dart` → i 4 nuovi test falliscono con `A RenderFlex overflowed by … pixels on the right`.

- [ ] **Step 3: Implementazione minima**

`lib/main.dart:105-111`:

```dart
    return MaterialApp.router(
      title: 'Kite',
      theme: kiteLightTheme,
      darkTheme: kiteDarkTheme,
      themeMode: ThemeMode.system,
      routerConfig: router,
      // N278: rete di sicurezza. Sotto 1.6× ogni schermata deve reggere da
      // sola (i widget test girano SENZA questo clamp); oltre, numerali
      // hero e tab bar a 5 colonne non hanno più spazio fisico.
      builder: (BuildContext context, Widget? child) =>
          MediaQuery.withClampedTextScaling(maxScaleFactor: 1.6, child: child!),
    );
```

`history_screen.dart` `_Header.build` (441-467):

```dart
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'History',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: KiteText.titleLg(color: colors.textPrimary),
              ),
              const SizedBox(height: 8),
              Text(
                '$totalSessions SESSIONS · ${totalHours.round()} H ON WATER',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w400,
                  fontSize: 10,
                  color: colors.textTertiary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: KiteSpacing.s2),
        _FilterButton(colors: colors),
      ],
    );
```

`leaderboard_screen.dart:119-125`:

```dart
              Row(
                children: [
                  BackChevron(colors: colors, onTap: () => _goBack(context)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Leaderboards',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: KiteText.titleLg(color: colors.textPrimary),
                    ),
                  ),
                ],
              ),
```

`feed_screen.dart:105-116`:

```dart
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        'Feed',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KiteText.titleLg(color: colors.textPrimary),
                      ),
                    ),
                    const SizedBox(width: KiteSpacing.s2),
                    Flexible(
                      child: KiteFilterRow(
                        colors: colors,
                        labels: const ['SPOT', 'FOLLOWING'],
                        selectedIndex: _filterIndex,
                        onChanged: (int i) => setState(() => _filterIndex = i),
                      ),
                    ),
                  ],
                ),
```

`home_screen.dart:368-413` (Row numerale/KT/caption dentro `_HomeSpotHero`):

```dart
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.bottomLeft,
                              child: Text(
                                wind == null ? '—' : '${wind.speedKt}',
                                style: TextStyle(
                                  fontFamily: 'IBMPlexMono',
                                  fontWeight: FontWeight.w600,
                                  fontSize: 44,
                                  height: 0.86,
                                  letterSpacing: -0.04 * 44,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                          if (wind != null) ...[
                            const SizedBox(width: 5),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Text(
                                'KT',
                                style: TextStyle(
                                  fontFamily: 'IBMPlexMono',
                                  fontWeight: FontWeight.w500,
                                  fontSize: 12,
                                  color: colors.textMuted,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(width: 8),
                          Flexible(
                            flex: 2,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Text(
                                wind == null
                                    ? _kNoWeatherCaption
                                    : 'GUST ${wind.gustKt} · ${wind.dirLabel}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'IBMPlexMono',
                                  fontWeight: FontWeight.w400,
                                  fontSize: 11,
                                  color: colors.textTertiary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
```

Floor 9px (N280) — sostituzioni puntuali, tutte `fontSize: 9` con lo spacing ricalcolato sullo stesso em:

| File:riga | Prima | Dopo |
|---|---|---|
| `forecast_bars.dart:76` | `fontSize: 8` | `fontSize: 9` |
| `coach_chat_screen.dart:384` | `fontSize: 8` | `fontSize: 9` |
| `coach_screen.dart:192`, `:320` | `fontSize: 8.5` | `fontSize: 9` |
| `feed_screen.dart:444` | `fontSize: 8, letterSpacing: 0.1 * 8` | `fontSize: 9, letterSpacing: 0.1 * 9` |
| `feed_screen.dart:658` | `fontSize: 8, letterSpacing: 0.1 * 8` | `fontSize: 9, letterSpacing: 0.1 * 9` |
| `feed_screen.dart:717` | `fontSize: 8, letterSpacing: 0.12 * 8` | `fontSize: 9, letterSpacing: 0.12 * 9` |
| `post_detail_screen.dart:811` | `fontSize: 7.5, letterSpacing: 0.08 * 7.5` | `fontSize: 9, letterSpacing: 0.08 * 9` |
| `gear_screen.dart:482`, `:678`, `:792` | `8.5` / `8` / `8` | `9` |
| `history_screen.dart:618`, `:627`, `:821`, `:891` | `8` | `9` |
| `home_screen.dart:924` | `8.5` | `9` |
| `leaderboard_screen.dart:351` | `8` | `9` |
| `profile_screen.dart:767` | `8.5` | `9` |
| `session_detail_screen.dart:783` | `8.5` | `9` |
| `session_detail_screen.dart:1429` | `8` | `9` |

Painter (le label via `TextPainter` non seguono il textScaler: si passa il fattore dal widget). `jump_replay_screen.dart` `_AltitudeArcPainter`:

```dart
  const _AltitudeArcPainter({
    required this.heightM,
    // ... campi esistenti ...
    required this.chartBg,
    required this.textScale,
  });
  // ...
  final double textScale;

  void _paintLabel(Canvas canvas, String text, Offset at, Color color, {bool center = false}) {
    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontSize: 9 * textScale,
          letterSpacing: 1,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center ? Offset(at.dx - tp.width / 2, at.dy) : at);
  }

  @override
  bool shouldRepaint(covariant _AltitudeArcPainter oldDelegate) =>
      heightM != oldDelegate.heightM ||
      // ... confronti esistenti ...
      isGradeC != oldDelegate.isGradeC ||
      textScale != oldDelegate.textScale;
```

call site (`_buildBody`, riga 407-424): `textScale: MediaQuery.textScalerOf(context).scale(1),`.

Stesso schema per `_TrackPainter` (`session_detail_screen.dart:828-850`, label scala `:950-961` → `fontSize: 9 * textScale`, call site `:656-668` con `textScale: MediaQuery.textScalerOf(context).scale(1)`), `_MaxHeightPainter` (`history_screen.dart:645-660`, label asse `:725-735` → `fontSize: 9 * textScale`) e `_ProgressionChartPainter` (`coach_screen.dart:472` + `TextPainter` a `:549-556` → `fontSize: 9 * textScale`); in tutti e tre `shouldRepaint` confronta anche `textScale`.

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/font_floor_test.dart test/ui/history_test.dart test/ui/leaderboard_test.dart test/ui/feed_test.dart test/ui/home_test.dart` → verdi. `flutter test` → verde. `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/main.dart lib/ui test/ui/font_floor_test.dart test/ui/history_test.dart test/ui/leaderboard_test.dart test/ui/feed_test.dart test/ui/home_test.dart
git commit -m "fix(ui): clamp text scaling 1.6x, header flessibili, floor 9px e painter scalati (N278, N275, N280)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E6.4: Router — parsing sicuro, error screen, `go` dal Feed, PopScope onboarding, lock portrait

**Chiude:** A15, A108, N16, N75, N132, N216
**Files:**
- Create: `lib/ui/shell/route_error_screen.dart`
- Modify: `lib/ui/shell/router.dart:66-76, 132-138`
- Modify: `lib/ui/screens/feed/feed_screen.dart:148`
- Modify: `lib/ui/screens/onboarding/onboarding_flow.dart:94-139`
- Modify: `lib/main.dart:19-30`
- Modify: `ios/Runner/Info.plist:64-69`
- Modify: `android/app/src/main/AndroidManifest.xml:7-15`
- Test: `test/ui/router_test.dart`, `test/ui/feed_test.dart`, `test/ui/onboarding_test.dart`
**Interfaces:**
- Consumes: `routerProvider`, `KiteRoutes` (`router.dart`), `_appWith`/`_settle` di `router_test.dart`, `_FakeFeedApi`/`_signedInOverrides` di `feed_test.dart`
- Produces: `class KiteRouteErrorScreen extends StatelessWidget { const KiteRouteErrorScreen({super.key, required this.onHome}); final VoidCallback onHome; }` con copy `kRouteErrorText = 'Pagina non trovata.'` e CTA `KiteOutlineButton` "Home"; `errorBuilder` sul `GoRouter`.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/router_test.dart` — aggiungere `import 'package:kite/ui/screens/session/jump_replay_screen.dart';` e, in coda a `main()`:

```dart
  Future<GoRouter> pumpApp(WidgetTester tester, KiteDb db) async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(_appWith(KitePreferences(prefs), db));
    await tester.pumpAndSettle();
    return GoRouter.of(tester.element(find.byType(Scaffold).first));
  }

  testWidgets('A108: /session/:id/replay/abc non lancia — mostra "Jump not found."', (
    tester,
  ) async {
    await seedDevDataIfEmpty(db);
    final GoRouter router = await pumpApp(tester, db);

    router.go('/session/dev-seed-wing-pb/replay/abc');
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Jump not found.'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('A108: path sconosciuto → pagina errore con CTA Home che porta a /home', (
    tester,
  ) async {
    final GoRouter router = await pumpApp(tester, db);

    router.go('/nope');
    await tester.pumpAndSettle();

    expect(find.text('Pagina non trovata.'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'HOME'));
    await tester.pumpAndSettle();

    expect(find.text("Wind's up, Rider"), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('N16: /onboarding con onboarding_done=true reindirizza a Home', (
    tester,
  ) async {
    final GoRouter router = await pumpApp(tester, db);

    router.go(KiteRoutes.onboarding);
    await tester.pumpAndSettle();

    expect(find.text("Wind's up, Rider"), findsOneWidget);
    expect(find.text('What do you ride?'), findsNothing);

    await _settle(tester);
  });

  testWidgets('N16: la rotta replay reale monta JumpReplayScreen sul salto 0', (
    tester,
  ) async {
    await seedDevDataIfEmpty(db);
    final GoRouter router = await pumpApp(tester, db);

    router.go(KiteRoutes.jumpReplay('dev-seed-wing-pb', 0));
    await tester.pumpAndSettle();

    expect(find.byType(JumpReplayScreen), findsOneWidget);
    expect(find.textContaining('JUMP 1 OF'), findsOneWidget);

    await _settle(tester);
  });
```

`test/ui/feed_test.dart` — aggiungere gli import `package:drift/native.dart`, `package:kite/data/db.dart`, `package:kite/data/providers.dart`, `package:kite/ui/screens/history/history_screen.dart`, `package:shared_preferences/shared_preferences.dart` e, nel gruppo `offline/empty`:

```dart
    testWidgets(
      'A15: "VAI ALLE SESSIONI" usa go → branch STATS attivo, non una push dentro il branch Feed',
      (tester) async {
        SharedPreferences.setMockInitialValues({'onboarding_done': true});
        final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
        final KiteDb db = KiteDb(NativeDatabase.memory());
        final _FakeFeedApi api = _FakeFeedApi();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              preferencesProvider.overrideWithValue(prefs),
              kiteDbProvider.overrideWithValue(db),
              ...repoOverride(api),
              ..._signedInOverrides('me'),
            ],
            child: Consumer(
              builder: (context, ref, _) =>
                  MaterialApp.router(theme: kiteDarkTheme, routerConfig: ref.watch(routerProvider)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('FEED'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('VAI ALLE SESSIONI'));
        await tester.pumpAndSettle();

        final StatefulNavigationShell shell = tester.widget(find.byType(StatefulNavigationShell));
        expect(shell.currentIndex, 1);
        expect(find.byType(HistoryScreen), findsOneWidget);

        // Teardown esplicito dello stream Drift (vedi router_test.dart `_settle`).
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await db.close();
      },
    );
```

`test/ui/onboarding_test.dart`, dopo il test `back chevron on step 2 returns to step 1`:

```dart
  testWidgets('N75: il back di sistema allo step 2 torna allo step 1, non chiude il flusso', (
    tester,
  ) async {
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(_appWith(prefs, _freshDb()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('CONTINUE'));
    await tester.pumpAndSettle();
    expect(find.text('Where are you now?'), findsOneWidget);

    final bool handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(handled, isTrue);
    expect(find.text('What do you ride?'), findsOneWidget);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/router_test.dart` → `FormatException: Invalid radix-10 number` per `abc`; `/nope` → `find.text('Pagina non trovata.')` trova 0 widget (schermo d'errore di default go_router). `flutter test test/ui/feed_test.dart --name A15` → `Expected: <1> Actual: <2>` (currentIndex resta 2). `flutter test test/ui/onboarding_test.dart --name N75` → `find.text('What do you ride?')` trova 0 (il pop chiude l'unica route).

- [ ] **Step 3: Implementazione minima**

`lib/ui/shell/route_error_screen.dart`:

```dart
/// Pagina d'errore del router (A108). Sostituisce l'error screen di default
/// di go_router, il cui unico bottone naviga su `/` — rotta che in questa
/// app non esiste (`KiteRoutes` parte da `/home`): l'utente restava bloccato.
library;

import 'package:flutter/material.dart';

import '../foundation/tokens.dart';
import '../foundation/typography.dart';
import '../foundation/widgets/kite_buttons.dart';
import '../foundation/widgets/kite_context.dart';

const String kRouteErrorText = 'Pagina non trovata.';

class KiteRouteErrorScreen extends StatelessWidget {
  const KiteRouteErrorScreen({super.key, required this.onHome});

  final VoidCallback onHome;

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(KiteSpacing.s5),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                kRouteErrorText,
                textAlign: TextAlign.center,
                style: KiteText.body(color: colors.textSecondary),
              ),
              const SizedBox(height: KiteSpacing.s5),
              KiteOutlineButton(colors: colors, label: 'Home', onPressed: onHome),
            ],
          ),
        ),
      ),
    );
  }
}
```

`lib/ui/shell/router.dart` (import `route_error_screen.dart`):

```dart
final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: KiteRoutes.home,
    // A108: ogni path non mappato (deep link corrotto, typo) atterra qui
    // con una via d'uscita reale invece dell'error screen di go_router.
    errorBuilder: (BuildContext context, GoRouterState state) =>
        KiteRouteErrorScreen(onHome: () => context.go(KiteRoutes.home)),
    redirect: /* invariato */,
    routes: [
      // ...
      GoRoute(
        path: '/session/:id/replay/:jumpIndex',
        builder: (context, state) => JumpReplayScreen(
          sessionId: state.pathParameters['id']!,
          // `-1` → JumpReplayScreen mostra già "Jump not found." per un
          // indice fuori range (nessun crash su parametro non numerico).
          jumpIndex: int.tryParse(state.pathParameters['jumpIndex'] ?? '') ?? -1,
        ),
      ),
```

`lib/ui/screens/feed/feed_screen.dart:148`:

```dart
                          // go, non push: /history è la root di un altro
                          // branch dello StatefulShellRoute — una push lo
                          // impilerebbe DENTRO il branch Feed (A15).
                          onGoToSessions: () => context.go(KiteRoutes.history),
```

`lib/ui/screens/onboarding/onboarding_flow.dart` `build`:

```dart
  @override
  Widget build(BuildContext context) {
    final colors = context.kiteColors;
    final Widget step = switch (_step) {
      1 => SportStep(
        colors: colors,
        selectedSport: _sport,
        onSelect: (String v) => setState(() => _sport = v),
        onContinue: _next,
      ),
      2 => LevelStep(
        colors: colors,
        selectedLevel: _level,
        onSelect: (String v) => setState(() => _level = v),
        onContinue: _next,
        onSkip: _next,
        onBack: _back,
      ),
      3 => HomeSpotStep(
        colors: colors,
        selectedSpotId: _homeSpotId,
        onSelect: (String v) => setState(() => _homeSpotId = v),
        onContinue: _next,
        onSkip: _next,
        onBack: _back,
      ),
      _ => PermissionsStep(
        colors: colors,
        displayName: _displayName,
        onDisplayNameChanged: (String v) => _displayName = v,
        locationOn: _locationOn,
        notificationsOn: _notificationsOn,
        healthOn: _healthOn,
        onNotificationsChanged: (bool v) => setState(() => _notificationsOn = v),
        onHealthChanged: (bool v) => setState(() => _healthOn = v),
        onFinish: _finish,
        onBack: _back,
      ),
    };
    // N75: il back di sistema (Android, gesto iOS) torna allo step
    // precedente invece di chiudere l'app e perdere lo stato locale.
    return PopScope(
      canPop: _step == 1,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) _back();
      },
      child: step,
    );
  }
```

`lib/main.dart` (import `package:flutter/services.dart`):

```dart
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // N216/N132: UI disegnata solo portrait (ui-spec §1.6: 402×874).
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
```

`ios/Runner/Info.plist:64-69`:

```xml
	<key>UISupportedInterfaceOrientations</key>
	<array>
		<string>UIInterfaceOrientationPortrait</string>
	</array>
```

`android/app/src/main/AndroidManifest.xml:7-10`:

```xml
        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:screenOrientation="portrait"
            android:launchMode="singleTop"
```

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/router_test.dart test/ui/feed_test.dart test/ui/onboarding_test.dart` → verdi. `flutter analyze` → 0. `plutil -lint ios/Runner/Info.plist` → OK.

- [ ] **Step 5: Commit**

```
git add lib/ui/shell lib/ui/screens/feed/feed_screen.dart lib/ui/screens/onboarding/onboarding_flow.dart lib/main.dart ios/Runner/Info.plist android/app/src/main/AndroidManifest.xml test/ui/router_test.dart test/ui/feed_test.dart test/ui/onboarding_test.dart
git commit -m "fix(nav): route parsing sicuro + error screen, go dal Feed, PopScope onboarding, lock portrait (A15, A108, N16, N75, N132, N216)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E6.5: LoginSheet — richiesta in volo non scartabile, riconciliazione auth, guard mounted

**Chiude:** A55, A95, A96
**Files:**
- Modify: `lib/ui/foundation/widgets/login_sheet.dart:30-50, 62-107, 109-166`
- Modify: `pubspec.yaml` (dev_dependencies: `plugin_platform_interface: ^2.1.8`, `sign_in_with_apple_platform_interface: ^2.0.0` — già in `pubspec.lock` come transitive, servono espliciti per `depend_on_referenced_packages`)
- Test: `test/ui/login_sheet_test.dart`
**Interfaces:**
- Consumes: `AuthRepository.withAuthClient`, `AuthClient` (`lib/data/remote/auth_repository.dart`), `authRepositoryProvider`/`isSignedInProvider` (`supabase_providers.dart`), `SignInWithApplePlatform.instance` (seam ufficiale del plugin federato)
- Produces: `ensureSignedIn` ritorna `true` anche quando il foglio è stato chiuso ma `authRepository.currentUser != null`; la SnackBar di errore ha copy `'Accesso non riuscito. Riprova.'` senza `SnackBarAction` (il bottone Apple resta nel foglio).

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/login_sheet_test.dart` — nuovi import e fake in testa al file:

```dart
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sign_in_with_apple_platform_interface/sign_in_with_apple_platform_interface.dart';

/// Seam ufficiale del plugin federato: `SignInWithApple.getAppleIDCredential`
/// delega a `SignInWithApplePlatform.instance`. Il Completer permette di
/// tenere "in volo" la credenziale Apple o di completarla subito.
class _FakeApplePlatform extends SignInWithApplePlatform with MockPlatformInterfaceMixin {
  final Completer<AuthorizationCredentialAppleID> credential = Completer();

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<AuthorizationCredentialAppleID> getAppleIDCredential({
    required List<AppleIDAuthorizationScopes> scopes,
    WebAuthenticationOptions? webAuthenticationOptions,
    String? nonce,
    String? state,
  }) => credential.future;

  @override
  Future<CredentialState> getCredentialState(String userIdentifier) async =>
      CredentialState.authorized;
}

const AuthorizationCredentialAppleID _kCredential = AuthorizationCredentialAppleID(
  userIdentifier: 'apple-user',
  givenName: null,
  familyName: null,
  authorizationCode: 'code',
  email: null,
  identityToken: 'id-token',
  state: null,
);

User _user(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-08-04T00:00:00.000Z',
);

/// `signInWithIdToken` resta in volo finché il test non completa [signIn];
/// `currentUser` diventa non-null solo dopo — come il vero GoTrue, che
/// persiste la sessione al completamento della POST /token.
class _InFlightAuthClient implements AuthClient {
  final Completer<AuthResponse> signIn = Completer();
  User? _user;

  @override
  User? get currentUser => _user;

  void setUser(User? user) => _user = user;

  @override
  Stream<AuthState> get onAuthStateChange => const Stream.empty();

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? nonce,
  }) async {
    final AuthResponse response = await signIn.future;
    _user = response.user;
    return response;
  }

  @override
  Future<void> signOut() async {}
}
```

Nuovo gruppo in coda a `main()`:

```dart
  group('LoginSheet — A55/A95/A96', () {
    late _FakeApplePlatform apple;

    setUp(() {
      apple = _FakeApplePlatform();
      SignInWithApplePlatform.instance = apple;
    });

    testWidgets(
      'A55: con la richiesta in volo il foglio non si chiude (PopScope); al '
      'completamento ensureSignedIn risolve true',
      (tester) async {
        apple.credential.complete(_kCredential);
        final _InFlightAuthClient auth = _InFlightAuthClient();
        bool? result;
        await tester.pumpWidget(
          _harness(
            overrides: [
              authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(auth)),
            ],
            onResult: (bool r) => result = r,
          ),
        );
        await tester.tap(find.text('trigger'));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(SignInWithAppleButton));
        await tester.pump();

        // Tap sulla barriera mentre la POST /token è in volo: ignorato.
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();
        expect(find.byType(LoginSheet), findsOneWidget);
        expect(result, isNull);

        auth.signIn.complete(
          AuthResponse(
            session: Session(accessToken: 't', tokenType: 'bearer', user: _user('me')),
            user: _user('me'),
          ),
        );
        await tester.pumpAndSettle();

        expect(result, isTrue);
        expect(find.byType(LoginSheet), findsNothing);
      },
    );

    testWidgets(
      'A55: foglio chiuso dopo che la sessione è già persistita → ensureSignedIn '
      'riconcilia con currentUser e risolve true',
      (tester) async {
        final _InFlightAuthClient auth = _InFlightAuthClient();
        bool? result;
        await tester.pumpWidget(
          _harness(
            overrides: [
              authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(auth)),
            ],
            onResult: (bool r) => result = r,
          ),
        );
        await tester.tap(find.text('trigger'));
        await tester.pumpAndSettle();

        auth.setUser(_user('me'));
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        expect(result, isTrue);
      },
    );

    testWidgets(
      'A95/A96: sign-in fallito → SnackBar senza RIPROVA, foglio ancora aperto, '
      'nessuna eccezione anche dopo la chiusura',
      (tester) async {
        apple.credential.complete(_kCredential);
        final _InFlightAuthClient auth = _InFlightAuthClient();
        bool? result;
        await tester.pumpWidget(
          _harness(
            overrides: [
              authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(auth)),
            ],
            onResult: (bool r) => result = r,
          ),
        );
        await tester.tap(find.text('trigger'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SignInWithAppleButton));
        await tester.pump();

        auth.signIn.completeError(const AuthException('rejected'));
        await tester.pumpAndSettle();

        expect(find.text('Accesso non riuscito. Riprova.'), findsOneWidget);
        expect(find.text('RIPROVA'), findsNothing);
        expect(find.byType(LoginSheet), findsOneWidget);

        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        expect(result, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter pub get && flutter test test/ui/login_sheet_test.dart` → il primo test fallisce su `expect(find.byType(LoginSheet), findsOneWidget)` (il tap fuori chiude il foglio, `result == false`); il secondo su `expect(result, isTrue)` (`Actual: <false>`); il terzo su `find.text('RIPROVA')` → trova 1 widget.

- [ ] **Step 3: Implementazione minima**

`lib/ui/foundation/widgets/login_sheet.dart`:

```dart
const String _kRetryMessage = 'Accesso non riuscito. Riprova.';

Future<bool> ensureSignedIn(BuildContext context, WidgetRef ref) async {
  if (ref.read(isSignedInProvider)) return true;
  final bool? signedIn = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: context.kiteColors.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => const LoginSheet(),
  );
  // A55: il foglio può essere stato scartato dopo che GoTrue aveva già
  // persistito la sessione (`pop(true)` mai eseguito): la verità è lo stato
  // auth, sincrono, non il risultato della route.
  return signedIn ?? (ref.read(authRepositoryProvider)?.currentUser != null);
}

class _LoginSheetState extends ConsumerState<LoginSheet> {
  bool _submitting = false;

  Future<void> _signInWithApple(AuthRepository repo) async {
    // A95/A96: mai `setState` su uno State smontato (foglio già chiuso).
    if (!mounted) return;
    setState(() => _submitting = true);
    try {
      await repo.signInWithApple();
      if (!mounted) return;
      Navigator.of(context).pop(true);
      return;
    } on SignInWithAppleAuthorizationException catch (error) {
      if (error.code != AuthorizationErrorCode.canceled) _showRetry();
    } catch (e, st) {
      // AuthException (rifiuto Supabase), AuthRepositoryException (token
      // mancante), MissingPluginException: tutti "fallimento reale" per
      // l'utente. Instradato all'handler globale (E0), mai inghiottito.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: e,
          stack: st,
          library: 'kite.ui.login_sheet',
          context: ErrorDescription('sign in with Apple failed'),
        ),
      );
      _showRetry();
    }
    if (mounted) setState(() => _submitting = false);
  }

  /// Nessuna `SnackBarAction`: il bottone Apple resta nel foglio, quindi
  /// "riprova" è un secondo tap lì — un'azione sulla SnackBar (che vive
  /// nello Scaffold sottostante) sopravviverebbe alla chiusura del foglio e
  /// finirebbe in un `setState` su State smontato (A95/A96).
  void _showRetry() {
    if (!mounted) return;
    final KiteColors colors = context.kiteColors;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(_kRetryMessage, style: KiteText.note(color: colors.textPrimary)),
          backgroundColor: colors.bgRaised,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final AuthRepository? repo = ref.watch(authRepositoryProvider);
    final bool offline = repo == null;

    // A55: finché la richiesta è in volo il foglio non è scartabile
    // (barriera, swipe-down, back di sistema).
    return PopScope(
      canPop: !_submitting,
      child: SafeArea(
        child: Padding(
          // ... corpo invariato ...
        ),
      ),
    );
  }
}
```

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/login_sheet_test.dart` → 6 test verdi. `flutter test` → verde (i chiamanti di `ensureSignedIn` non cambiano). `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add pubspec.yaml pubspec.lock lib/ui/foundation/widgets/login_sheet.dart test/ui/login_sheet_test.dart
git commit -m "fix(auth): LoginSheet non scartabile in volo, riconciliazione con currentUser, guard mounted (A55, A95, A96)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E6.6: Feed — pagine bloccate, errore "Carica altri", send-it reale, lista lazy

**Chiude:** A57, A59, A98, N256
**Files:**
- Modify: `lib/domain/community_models.dart:27-86` (`FeedPost.reacted` + `copyWith`)
- Modify: `lib/data/community/feed_repository.dart:304-324, 390-422` (`fetchFeed(currentUserId:)`)
- Modify: `lib/data/community/feed_providers.dart:63-132` (`_fetchVisiblePage`, `applyReaction`)
- Modify: `lib/ui/screens/feed/feed_screen.dart:56-188, 742-816`
- Test: `test/ui/feed_test.dart`, `test/data/feed_repository_test.dart`
**Interfaces:**
- Consumes: `FeedApi.fetchReactedSessionIds`, `toggleReaction` (`feed_providers.dart`), `ensureSignedIn`, `_FakeFeedApi.reactions/blockedByMe` (feed_test)
- Produces: `FeedPost({..., bool reacted = false})`, `FeedPost copyWith({bool? reacted, int? sendItCount})`; `FeedRepository.fetchFeed({FeedCursor? before, int limit, Set<String> blockedUserIds, String? currentUserId})`; `FeedPostsNotifier.applyReaction(String sessionId, {required bool reacted})`; `_FakeFeedApi.throwOnNextPage` (test).

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/feed_test.dart` — in `_FakeFeedApi`:

```dart
  /// A59 — fa fallire la richiesta di una pagina successiva (before != null).
  bool throwOnNextPage = false;

  @override
  Future<List<Map<String, dynamic>>> fetchFeedPage({FeedCursor? before, required int limit}) async {
    if (before != null && throwOnNextPage) throw Exception('network down');
    // ... corpo invariato ...
  }
```

nel gruppo `real cards`:

```dart
    testWidgets(
      'A57: prima pagina interamente bloccata + hasMore → si salta alla pagina '
      'visibile, niente "feed vuoto"',
      (tester) async {
        final _FakeFeedApi api = _FakeFeedApi()..blockedByMe.add('bad');
        for (int i = 0; i < 21; i++) {
          api.sessions.add(
            _row(id: 'bad-$i', userId: 'bad', authorName: 'Bad Rider', startedAt: fixedNow.subtract(Duration(hours: i))),
          );
        }
        api.sessions.add(
          _row(id: 'good-1', userId: 'good', authorName: 'Good Rider', startedAt: fixedNow.subtract(const Duration(days: 2))),
        );

        await tester.pumpWidget(
          _wrap(const FeedScreen(), overrides: [...repoOverride(api), ..._signedInOverrides('me')]),
        );
        await tester.pumpAndSettle();

        expect(find.text('Il feed è vuoto — segui altri rider o pubblica una sessione'), findsNothing);
        expect(find.text('Good Rider'), findsOneWidget);
        expect(find.text('Bad Rider'), findsNothing);
      },
    );

    testWidgets('A59: "Carica altri" fallito → SnackBar, nessuna eccezione, prima pagina intatta', (
      tester,
    ) async {
      final _FakeFeedApi api = _FakeFeedApi()..throwOnNextPage = true;
      for (int i = 0; i < 25; i++) {
        api.sessions.add(_row(id: 'session-$i', userId: 'u$i', authorName: 'Rider $i', startedAt: fixedNow.subtract(Duration(hours: i))));
      }
      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('CARICA ALTRI'), 300, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('CARICA ALTRI'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Impossibile caricare altri post. Riprova.'), findsOneWidget);
      expect(find.text('CARICA ALTRI'), findsOneWidget);
      expect(find.text('Rider 0'), findsOneWidget);
    });

    testWidgets('A98: il glifo send-it deriva da reacted e la cella è tappabile; niente ⤴', (
      tester,
    ) async {
      final _FakeFeedApi api = _FakeFeedApi()
        ..sessions.add(_row(id: 'p1', userId: 'u1', authorName: 'Rider 1', startedAt: fixedNow))
        ..sessions.add(_row(id: 'p2', userId: 'u2', authorName: 'Rider 2', startedAt: fixedNow.subtract(const Duration(hours: 1))))
        ..reactions['p1'] = {'me'};

      await tester.pumpWidget(
        _wrap(const FeedScreen(), overrides: [...repoOverride(api), ..._signedInOverrides('me')]),
      );
      await tester.pumpAndSettle();

      expect(find.text('▲ 1'), findsOneWidget); // p1: già reagito
      expect(find.text('△ 0'), findsOneWidget); // p2: non ancora
      expect(find.text('⤴'), findsNothing);

      await tester.tap(find.text('△ 0'));
      await tester.pumpAndSettle();

      expect(api.reactions['p2'], contains('me'));
      expect(find.text('▲ 1'), findsNWidgets(2));
      // Il tap sulla cella NON ha aperto il post detail.
      expect(find.byType(FeedScreen), findsOneWidget);
    });

    testWidgets('N256: la lista è lazy — con 20 post la card 20 non è costruita finché non si scrolla', (
      tester,
    ) async {
      final _FakeFeedApi api = _FakeFeedApi();
      for (int i = 0; i < 20; i++) {
        api.sessions.add(_row(id: 'session-$i', userId: 'u$i', authorName: 'Rider $i', startedAt: fixedNow.subtract(Duration(hours: i))));
      }
      await tester.pumpWidget(_wrap(const FeedScreen(), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      expect(find.byType(SliverList), findsOneWidget);
      expect(find.text('Rider 0'), findsOneWidget);
      expect(find.text('Rider 19'), findsNothing);
    });
```

`test/data/feed_repository_test.dart`, nuovo test (usa il fake `FeedApi` già presente nel file, campo `reactions`/`fetchReactedSessionIds`):

```dart
  test('A98: fetchFeed(currentUserId:) popola FeedPost.reacted con una sola chiamata batched', () async {
    // fixture: due righe, una con reazione di 'me'
    // ... (stessa `_row`/fake del file)
    final FeedPage page = await repo.fetchFeed(currentUserId: 'me');
    expect(page.posts.firstWhere((p) => p.id == 'p1').reacted, isTrue);
    expect(page.posts.firstWhere((p) => p.id == 'p2').reacted, isFalse);
    expect(api.reactedCalls, 1);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/feed_test.dart test/data/feed_repository_test.dart` → `The named parameter 'currentUserId' isn't defined`; A57 mostra il copy "feed vuoto"; A59 lancia `Exception: network down` non gestita; A98 non trova `'▲ 1'`; N256 `find.byType(SliverList)` 0 widget.

- [ ] **Step 3: Implementazione minima**

`lib/domain/community_models.dart` — `FeedPost`:

```dart
  const FeedPost({
    // ... parametri esistenti ...
    this.captionIt,
    this.reacted = false,
  });

  // ...

  /// A98 — l'utente corrente ha già messo send-it (batched via
  /// `FeedApi.fetchReactedSessionIds` in `FeedRepository.fetchFeed`). `false`
  /// da sloggati.
  final bool reacted;

  FeedPost copyWith({bool? reacted, int? sendItCount}) => FeedPost(
    id: id,
    authorId: authorId,
    authorName: authorName,
    sport: sport,
    spotName: spotName,
    timeAgoLabel: timeAgoLabel,
    isSpotRecord: isSpotRecord,
    sendItCount: sendItCount ?? this.sendItCount,
    commentCount: commentCount,
    heightM: heightM,
    airtimeS: airtimeS,
    foilTimeS: foilTimeS,
    topSpeedKt: topSpeedKt,
    pumpPerMin: pumpPerMin,
    jumpsCount: jumpsCount,
    ridingTimeLabel: ridingTimeLabel,
    captionIt: captionIt,
    reacted: reacted ?? this.reacted,
  );
```

`lib/data/community/feed_repository.dart` — `fetchFeed` e `_parsePost`:

```dart
  Future<FeedPage> fetchFeed({
    FeedCursor? before,
    int limit = pageSize,
    Set<String> blockedUserIds = const {},
    String? currentUserId,
  }) async {
    final List<Map<String, dynamic>> rows = await _api.fetchFeedPage(before: before, limit: limit + 1);
    final bool hasMore = rows.length > limit;
    final List<Map<String, dynamic>> pageRows = hasMore ? rows.sublist(0, limit) : rows;
    final List<Map<String, dynamic>> visibleRows = [
      for (final Map<String, dynamic> row in pageRows)
        if (!blockedUserIds.contains(row['user_id'] as String)) row,
    ];
    // A98: una sola query batched per pagina, mai N+1.
    final Set<String> reactedIds = currentUserId == null || visibleRows.isEmpty
        ? const {}
        : await _api.fetchReactedSessionIds(
            userId: currentUserId,
            sessionIds: [for (final row in visibleRows) row['id'] as String],
          );
    final DateTime now = _now();
    final List<FeedPost> posts = [
      for (final Map<String, dynamic> row in visibleRows)
        _parsePost(row, now, reacted: reactedIds.contains(row['id'] as String)),
    ];
    final FeedCursor? nextCursor = pageRows.isEmpty
        ? before
        : FeedCursor(
            startedAt: DateTime.parse(pageRows.last['started_at'] as String).toUtc(),
            id: pageRows.last['id'] as String,
          );
    return FeedPage(posts: posts, hasMore: hasMore, nextCursor: nextCursor);
  }

  FeedPost _parsePost(Map<String, dynamic> row, DateTime now, {bool reacted = false}) {
    // ... invariato, più:
      captionIt: row['notes'] as String?,
      sendItCount: _extractCount(row['reactions']),
      commentCount: _extractCount(row['comments']),
      reacted: reacted,
    );
  }
```

(`fetchPost` continua a chiamare `_parsePost(row, now, reacted: reacted)` con il valore che già calcola.)

`lib/data/community/feed_providers.dart` — `FeedPostsNotifier`:

```dart
  /// A57: al massimo così tante pagine server consecutive interamente
  /// nascoste dal filtro blocchi vengono saltate in automatico prima di
  /// arrendersi e lasciare "Carica altri" all'utente.
  static const int _kMaxBlockedPagesSkipped = 5;

  Future<FeedPage> _fetchVisiblePage(FeedRepository repo, Set<String> blocked, FeedCursor? before) async {
    final String? userId = ref.read(authUserProvider).valueOrNull?.id;
    FeedCursor? cursor = before;
    FeedPage page = await repo.fetchFeed(
      before: cursor,
      limit: _kFeedPageSize,
      blockedUserIds: blocked,
      currentUserId: userId,
    );
    int skipped = 0;
    while (page.posts.isEmpty && page.hasMore && skipped < _kMaxBlockedPagesSkipped) {
      skipped++;
      cursor = page.nextCursor;
      page = await repo.fetchFeed(
        before: cursor,
        limit: _kFeedPageSize,
        blockedUserIds: blocked,
        currentUserId: userId,
      );
    }
    return page;
  }

  @override
  Future<FeedPostsState> build() async {
    ref.watch(authUserProvider);
    final FeedRepository? repo = ref.watch(feedRepositoryProvider);
    if (repo == null) {
      _cursor = null;
      return FeedPostsState.empty;
    }
    final Set<String> blocked = await ref.watch(blockedUserIdsProvider.future);
    final FeedPage page = await _fetchVisiblePage(repo, blocked, null);
    _cursor = page.nextCursor;
    return FeedPostsState(posts: page.posts, hasMore: page.hasMore);
  }

  Future<void> refresh() async {
    _cursor = null;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final FeedRepository? repo = ref.read(feedRepositoryProvider);
      if (repo == null) return FeedPostsState.empty;
      final Set<String> blocked = await ref.read(blockedUserIdsProvider.future);
      final FeedPage page = await _fetchVisiblePage(repo, blocked, null);
      _cursor = page.nextCursor;
      return FeedPostsState(posts: page.posts, hasMore: page.hasMore);
    });
  }

  /// A59: un fallimento lascia lo stato corrente intatto e RILANCIA — è la
  /// schermata a mostrare il feedback (SnackBar), lo stato non diventa
  /// mai `AsyncError` (perderebbe le pagine già caricate).
  Future<void> loadMore() async {
    final FeedPostsState? current = state.valueOrNull;
    if (_loadingMore || current == null || !current.hasMore) return;
    final FeedRepository? repo = ref.read(feedRepositoryProvider);
    if (repo == null) return;
    _loadingMore = true;
    try {
      final Set<String> blocked = await ref.read(blockedUserIdsProvider.future);
      final FeedPage page = await _fetchVisiblePage(repo, blocked, _cursor);
      _cursor = page.nextCursor ?? _cursor;
      state = AsyncData<FeedPostsState>(
        FeedPostsState(posts: [...current.posts, ...page.posts], hasMore: page.hasMore),
      );
    } finally {
      _loadingMore = false;
    }
  }

  /// A98: aggiornamento locale dopo `toggleReaction` (niente refetch della
  /// prima pagina, che scarterebbe le pagine già caricate).
  void applyReaction(String sessionId, {required bool reacted}) {
    final FeedPostsState? current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData<FeedPostsState>(
      FeedPostsState(
        posts: [
          for (final FeedPost p in current.posts)
            if (p.id == sessionId && p.reacted != reacted)
              p.copyWith(reacted: reacted, sendItCount: p.sendItCount + (reacted ? 1 : -1))
            else
              p,
        ],
        hasMore: current.hasMore,
      ),
    );
  }
```

`lib/ui/screens/feed/feed_screen.dart` — stato e corpo:

```dart
const String _kLoadMoreErrorText = 'Impossibile caricare altri post. Riprova.';
const String _kReactionErrorText = 'Non è stato possibile aggiornare la reazione. Riprova.';

class _FeedScreenState extends ConsumerState<FeedScreen> {
  int _filterIndex = 0;
  bool _loadingMoreTap = false;

  void _toast(String text) {
    if (!mounted) return;
    final KiteColors colors = context.kiteColors;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(text, style: KiteText.note(color: colors.textPrimary)),
          backgroundColor: colors.bgRaised,
        ),
      );
  }

  Future<void> _handleSignIn() async {
    final bool signedIn = await ensureSignedIn(context, ref);
    if (signedIn) await ref.read(feedPostsProvider.notifier).refresh();
  }

  Future<void> _handleLoadMore() async {
    setState(() => _loadingMoreTap = true);
    try {
      await ref.read(feedPostsProvider.notifier).loadMore();
    } catch (e, st) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: e, stack: st, library: 'kite.ui.feed', context: ErrorDescription('loadMore')),
      );
      _toast(_kLoadMoreErrorText);
    } finally {
      if (mounted) setState(() => _loadingMoreTap = false);
    }
  }

  Future<void> _handleSendIt(FeedPost post) async {
    final bool signedIn = await ensureSignedIn(context, ref);
    if (!signedIn || !mounted) return;
    try {
      await toggleReaction(ref, post.id, currentlyReacted: post.reacted);
      ref.read(feedPostsProvider.notifier).applyReaction(post.id, reacted: !post.reacted);
    } catch (e, st) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: e, stack: st, library: 'kite.ui.feed', context: ErrorDescription('toggleReaction')),
      );
      _toast(_kReactionErrorText);
    }
  }

  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    final bool offline = ref.watch(feedRepositoryProvider) == null;
    final bool isSignedIn = ref.watch(isSignedInProvider);
    final AsyncValue<FeedPostsState> feedAsync = ref.watch(feedPostsProvider);

    final Widget header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(/* titolo + KiteFilterRow come in E6.3 */),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerRight,
          child: _LeaderboardLink(colors: colors, onTap: () => context.push(KiteRoutes.leaderboard)),
        ),
        const SizedBox(height: 18),
      ],
    );

    return Scaffold(
      backgroundColor: colors.bgInk,
      body: SafeArea(
        child: RefreshIndicator(
          color: colors.signal,
          onRefresh: () => ref.read(feedPostsProvider.notifier).refresh(),
          // N256: slivers, non SingleChildScrollView+Column — solo le card
          // visibili vengono costruite/laid out, a qualunque numero di pagine.
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, KiteSpacing.s3, KiteSpacing.s5, 0),
                sliver: SliverToBoxAdapter(child: header),
              ),
              if (offline)
                SliverToBoxAdapter(child: _FeedMessage(colors: colors, text: _kOfflineText))
              else
                ...feedAsync.when(
                  loading: () => [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 40),
                        child: Center(child: CircularProgressIndicator(color: colors.signal)),
                      ),
                    ),
                  ],
                  error: (Object error, StackTrace stack) => [
                    SliverToBoxAdapter(child: _FeedMessage(colors: colors, text: _kLoadErrorText)),
                  ],
                  data: (FeedPostsState state) => _postSlivers(colors, state, isSignedIn),
                ),
              const SliverPadding(padding: EdgeInsets.only(bottom: KiteSpacing.s8)),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _postSlivers(KiteColors colors, FeedPostsState state, bool isSignedIn) {
    // A57: "vuoto" solo se anche il server non ha altre pagine.
    if (state.posts.isEmpty && !state.hasMore) {
      return [
        SliverToBoxAdapter(
          child: _EmptyFeed(
            colors: colors,
            isSignedIn: isSignedIn,
            onSignIn: _handleSignIn,
            onGoToSessions: () => context.go(KiteRoutes.history),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: KiteSpacing.s5),
        sliver: SliverList.separated(
          itemCount: state.posts.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (BuildContext context, int i) {
            final FeedPost post = state.posts[i];
            return _FeedCard(
              colors: colors,
              post: post,
              onTap: () => context.push(KiteRoutes.post(post.id)),
              onAvatarTap: () => showMiniProfileSheet(context, ref, userId: post.authorId),
              onSendIt: () => _handleSendIt(post),
            );
          },
        ),
      ),
      if (state.hasMore)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, 14, KiteSpacing.s5, 0),
          sliver: SliverToBoxAdapter(
            child: KiteOutlineButton(
              colors: colors,
              label: _loadingMoreTap ? 'Caricamento…' : 'Carica altri',
              onPressed: _loadingMoreTap ? null : _handleLoadMore,
            ),
          ),
        ),
    ];
  }
}
```

`_FeedCard` riceve `required this.onSendIt` e lo passa a `_ActionBar`; `_ActionBar`/`_ActionCell`:

```dart
class _ActionBar extends StatelessWidget {
  const _ActionBar({required this.colors, required this.post, required this.onSendIt});

  final KiteColors colors;
  final FeedPost post;
  final VoidCallback onSendIt;

  @override
  Widget build(BuildContext context) {
    // A98: pieno = ho già reagito, vuoto = non ancora — mai da isSpotRecord.
    final String sendItGlyph = post.reacted ? '▲' : '△';
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: colors.hairlineSubtle))),
      child: Row(
        children: [
          Expanded(
            child: _ActionCell(
              colors: colors,
              text: '$sendItGlyph ${post.sendItCount}',
              semanticLabel: post.reacted
                  ? 'Send it, ${post.sendItCount}, già inviato'
                  : 'Send it, ${post.sendItCount}',
              onTap: onSendIt,
            ),
          ),
          _ActionDivider(colors: colors),
          Expanded(
            child: _ActionCell(
              colors: colors,
              text: '◻ ${post.commentCount}',
              semanticLabel: '${post.commentCount} commenti',
            ),
          ),
          // Niente `⤴`: la condivisione non esiste ancora (fase 3).
        ],
      ),
    );
  }
}

class _ActionCell extends StatelessWidget {
  const _ActionCell({required this.colors, required this.text, required this.semanticLabel, this.onTap});

  final KiteColors colors;
  final String text;
  final String semanticLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Widget cell = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Center(
        child: Text(
          text,
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontWeight: FontWeight.w500,
            fontSize: 9.5,
            letterSpacing: 0.1 * 9.5,
            color: colors.textSecondary,
          ),
        ),
      ),
    );
    return Semantics(
      button: onTap != null,
      label: semanticLabel,
      excludeSemantics: true,
      child: onTap == null
          ? cell
          // Il GestureDetector figlio vince l'hit test sulla card intera:
          // un tap qui reagisce, non apre il post.
          : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: cell),
    );
  }
}
```

(`_ActionDivider` invariato con `height: 48`. Se E5 ha già rimosso `_MapSparklineStrip` per A58 nulla da fare; altrimenti rimuoverla qui dalla colonna della card.)

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/feed_test.dart test/data/feed_repository_test.dart` → verdi (il test esistente `shows Carica altri…` resta valido: `ensureVisible` trova lo `Scrollable` del `CustomScrollView`). `flutter test` → verde. `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/domain/community_models.dart lib/data/community/feed_repository.dart lib/data/community/feed_providers.dart lib/ui/screens/feed/feed_screen.dart test/ui/feed_test.dart test/data/feed_repository_test.dart
git commit -m "fix(feed): pagine bloccate saltate, errore loadMore con SnackBar, send-it reale dalla card, lista lazy (A57, A59, A98, N256)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E6.7: Post detail — composer sopra la tastiera, errori e stati dei commenti, reacted; auto-scroll chat Coach

**Chiude:** N320, A62, A63, N82, N322, A97
**Files:**
- Modify: `lib/ui/screens/feed/post_detail_screen.dart:68-135, 180-285, 627-703, 820-924`
- Modify: `lib/ui/screens/coach/coach_chat_screen.dart:72-183`
- Test: `test/ui/feed_test.dart`, `test/ui/coach_test.dart`
**Interfaces:**
- Consumes: `postCommentsProvider`, `feedPostProvider`, `addFeedComment`, `toggleReaction` (`feed_providers.dart`); `_FakeFeedApi`/`apiWithSofia()` di feed_test
- Produces: `_Composer({required sending})`, `_ReactionBar({required reacted, ...})`; `_FakeFeedApi.throwOnComments`, `_FakeFeedApi.commentGate` (test); label reagito `'▲ sent it · N'` (outline), non reagito `'△ send it · N'` (primario ambra).

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/feed_test.dart` — in `_FakeFeedApi`:

```dart
  /// A63 — la query dei commenti fallisce.
  bool throwOnComments = false;

  /// N82 — se non nullo, `addComment` resta in volo finché il test non lo completa.
  Completer<void>? commentGate;

  @override
  Future<List<Map<String, dynamic>>> fetchComments(String sessionId) async {
    if (throwOnComments) throw Exception('rls');
    return List.of(commentsBySession[sessionId] ?? const []);
  }

  @override
  Future<void> addComment({required String sessionId, required String userId, required String body}) async {
    if (body.toLowerCase().contains('banned')) {
      throw const FeedModerationException('violates check constraint "comments_clean"');
    }
    if (body.toLowerCase().contains('offline')) throw Exception('network down');
    if (commentGate != null) await commentGate!.future;
    // ... inserimento invariato ...
  }
```

(aggiungere `import 'dart:async';`). Nel gruppo `real post`: aggiornare i due `expect(find.textContaining('SEND IT · 169'), …)` del test `SEND IT toggles a real reaction on then off` in `find.textContaining('SENT IT · 169')`, e aggiungere:

```dart
    testWidgets('N320: con la tastiera aperta (viewInsets 300) il composer resta visibile sopra', (
      tester,
    ) async {
      final _FakeFeedApi api = apiWithSofia();
      await tester.pumpWidget(
        _wrap(
          MediaQuery(
            data: const MediaQueryData(viewInsets: EdgeInsets.only(bottom: 300)),
            child: const PostDetailScreen(postId: 'feed-sofia-1'),
          ),
          overrides: repoOverride(api),
        ),
      );
      await tester.pumpAndSettle();

      final Rect send = tester.getRect(find.byKey(const Key('postDetailSendButton')));
      final double screenHeight = tester.getSize(find.byType(Scaffold)).height;
      expect(send.bottom, lessThanOrEqualTo(screenHeight - 300));
    });

    testWidgets('A62: invio commento fallito per rete → SnackBar, testo conservato, nessuna eccezione', (
      tester,
    ) async {
      final _FakeFeedApi api = apiWithSofia();
      await tester.pumpWidget(
        _wrap(const PostDetailScreen(postId: 'feed-sofia-1'), overrides: [...repoOverride(api), ..._signedInOverrides('me')]),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'sono offline');
      await tester.tap(find.byKey(const Key('postDetailSendButton')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Non è stato possibile inviare il commento. Riprova.'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'sono offline');
    });

    testWidgets('A63: commenti in errore → copy + RIPROVA, contatore dal post (1), mai "0 comments"', (
      tester,
    ) async {
      final _FakeFeedApi api = apiWithSofia()..throwOnComments = true;
      await tester.pumpWidget(_wrap(const PostDetailScreen(postId: 'feed-sofia-1'), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      expect(find.text('0 COMMENTS'), findsNothing);
      expect(find.text('1 COMMENTS'), findsOneWidget);
      expect(find.text('Commenti non disponibili.'), findsOneWidget);

      api.throwOnComments = false;
      await tester.tap(find.text('RIPROVA'));
      await tester.pumpAndSettle();

      expect(find.text('Mostruoso. Che kite avevi su?'), findsOneWidget);
      expect(find.text('2 COMMENTS'), findsOneWidget);
    });

    testWidgets('N82: durante l\'invio il bottone ↑ è disabilitato e mostra lo spinner', (tester) async {
      final _FakeFeedApi api = apiWithSofia()..commentGate = Completer<void>();
      await tester.pumpWidget(
        _wrap(const PostDetailScreen(postId: 'feed-sofia-1'), overrides: [...repoOverride(api), ..._signedInOverrides('me')]),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Grande!');
      await tester.tap(find.byKey(const Key('postDetailSendButton')));
      await tester.pump();

      expect(
        find.descendant(of: find.byKey(const Key('postDetailSendButton')), matching: find.byType(CircularProgressIndicator)),
        findsOneWidget,
      );

      api.commentGate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Grande!'), findsOneWidget);
    });

    testWidgets('N322: post già reagito → "▲ SENT IT · N" in outline, non il primario ambra', (tester) async {
      final _FakeFeedApi api = apiWithSofia()..reactions['feed-sofia-1'] = {'me'};
      await tester.pumpWidget(
        _wrap(const PostDetailScreen(postId: 'feed-sofia-1'), overrides: [...repoOverride(api), ..._signedInOverrides('me')]),
      );
      await tester.pumpAndSettle();

      expect(find.text('▲ SENT IT · 169'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, '▲ SENT IT · 169'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, '▲ SENT IT · 169'), findsNothing);
    });
```

`test/ui/coach_test.dart`, nel gruppo `CoachChatScreen`:

```dart
    testWidgets('A97: dopo l\'invio la vista scorre in fondo (bolla utente visibile)', (tester) async {
      tester.view.physicalSize = const Size(402, 520);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(_wrap(const CoachChatScreen()));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Perché atterro duro?');
      await tester.tap(find.byKey(const Key('coachChatSendButton')));
      await tester.pumpAndSettle();

      final ScrollableState scrollable = tester.state(
        find.descendant(of: find.byType(SingleChildScrollView), matching: find.byType(Scrollable)),
      );
      expect(scrollable.position.pixels, scrollable.position.maxScrollExtent);
      expect(scrollable.position.maxScrollExtent, greaterThan(0));
    });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/feed_test.dart test/ui/coach_test.dart` → N320: `send.bottom` (600) > 300; A62: `Exception: network down` non gestita; A63: trova `'0 COMMENTS'`; N82: nessun `CircularProgressIndicator`; N322: `'▲ SENT IT · 169'` 0 widget; A97: `pixels` 0 ≠ `maxScrollExtent`.

- [ ] **Step 3: Implementazione minima**

`post_detail_screen.dart` — stato e build:

```dart
const String _kCommentErrorText = 'Non è stato possibile inviare il commento. Riprova.';
const String _kCommentsUnavailableText = 'Commenti non disponibili.';

  Future<void> _handleSend() async {
    final String text = _composerController.text.trim();
    if (text.isEmpty || _sending) return;
    final bool signedIn = await ensureSignedIn(context, ref);
    if (!signedIn || !mounted) return;
    setState(() => _sending = true);
    try {
      await addFeedComment(ref, widget.postId, text);
      _composerController.clear();
      if (mounted) FocusScope.of(context).unfocus();
    } on FeedValidationException catch (e) {
      if (mounted) _showToast(context, e.message);
    } catch (e, st) {
      // A62: rete/RLS — il testo resta nel composer per un nuovo tentativo.
      FlutterError.reportError(
        FlutterErrorDetails(exception: e, stack: st, library: 'kite.ui.post_detail', context: ErrorDescription('addComment')),
      );
      if (mounted) _showToast(context, _kCommentErrorText);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

      data: (PostDetail? detail) {
        if (detail == null) return _statusScaffold(colors, _kNotFoundText);

        final AsyncValue<List<Comment>> commentsAsync = ref.watch(postCommentsProvider(widget.postId));
        final FeedPost post = detail.post;
        // A63: finché la lista non è in `data`, il contatore è quello del
        // post (embed `comments(count)`), mai "0".
        final int commentCount = commentsAsync.valueOrNull?.length ?? post.commentCount;

        return Scaffold(
          backgroundColor: colors.bgInk,
          body: SafeArea(
            // N320: il composer vive nel body, sotto lo scroll — il resize
            // del body per `viewInsets` lo porta sopra la tastiera (nel
            // `bottomNavigationBar` lo Scaffold lo lasciava sotto l'inset).
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, 6, KiteSpacing.s5, KiteSpacing.s8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Header(/* invariato */),
                        const SizedBox(height: 18),
                        _RecordCard(colors: colors, post: post, onReplay: () => _showToast(context, _kReplayToastText)),
                        const SizedBox(height: 14),
                        _StatsRow(colors: colors, post: post),
                        const SizedBox(height: 16),
                        _ReactionBar(
                          colors: colors,
                          sendItCount: post.sendItCount,
                          commentCount: commentCount,
                          reacted: detail.reacted,
                          onSendIt: _reacting ? null : () => _handleSendIt(detail.reacted),
                        ),
                        const SizedBox(height: 22),
                        MonoLabel('$commentCount comments', color: colors.textTertiary),
                        const SizedBox(height: 14),
                        commentsAsync.when(
                          loading: () => _CommentsSkeleton(colors: colors),
                          error: (Object error, StackTrace stack) => _CommentsError(
                            colors: colors,
                            onRetry: () => ref.invalidate(postCommentsProvider(widget.postId)),
                          ),
                          data: (List<Comment> comments) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (int i = 0; i < comments.length; i++) ...[
                                if (i > 0) const SizedBox(height: 14),
                                _CommentRow(/* invariato */),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                _Composer(
                  colors: colors,
                  controller: _composerController,
                  sending: _sending,
                  onSend: _handleSend,
                ),
              ],
            ),
          ),
        );
      },
```

Nuovi widget:

```dart
/// A63 — tre righe placeholder mentre `postCommentsProvider` è in loading.
class _CommentsSkeleton extends StatelessWidget {
  const _CommentsSkeleton({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < 3; i++) ...[
          if (i > 0) const SizedBox(height: 14),
          Container(
            height: 30,
            decoration: BoxDecoration(color: colors.bgRaised, borderRadius: BorderRadius.circular(KiteRadii.r2)),
          ),
        ],
      ],
    );
  }
}

class _CommentsError extends StatelessWidget {
  const _CommentsError({required this.colors, required this.onRetry});

  final KiteColors colors;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_kCommentsUnavailableText, style: KiteText.note(color: colors.textTertiary)),
        const SizedBox(height: KiteSpacing.s3),
        KiteOutlineButton(colors: colors, label: 'Riprova', onPressed: onRetry),
      ],
    );
  }
}
```

`_ReactionBar` (N322):

```dart
class _ReactionBar extends StatelessWidget {
  const _ReactionBar({
    required this.colors,
    required this.sendItCount,
    required this.commentCount,
    required this.reacted,
    required this.onSendIt,
  });

  final KiteColors colors;
  final int sendItCount;
  final int commentCount;
  final bool reacted;
  final VoidCallback? onSendIt;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          // Già reagito: outline "sent it" — un secondo tap lo TOGLIE, e il
          // bottone deve dirlo prima del tap.
          child: reacted
              ? KiteOutlineButton(colors: colors, label: '▲ sent it · $sendItCount', onPressed: onSendIt)
              : KitePrimaryButton(colors: colors, label: '△ send it · $sendItCount', onPressed: onSendIt),
        ),
        const SizedBox(width: 8),
        _ReactionCountChip(colors: colors, text: '◻ $commentCount'),
        const SizedBox(width: 8),
        _ReactionCountChip(colors: colors, text: '⤴'),
      ],
    );
  }
}
```

`_Composer` (N82):

```dart
class _Composer extends StatelessWidget {
  const _Composer({required this.colors, required this.controller, required this.sending, required this.onSend});

  final KiteColors colors;
  final TextEditingController controller;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: colors.bgInk, border: Border(top: BorderSide(color: colors.hairline))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(KiteSpacing.s5, 14, KiteSpacing.s5, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                enabled: !sending,
                onSubmitted: (_) => onSend(),
                // ... decoration invariata ...
              ),
            ),
            const SizedBox(width: 10),
            Semantics(
              button: true,
              enabled: !sending,
              label: sending ? 'Invio in corso' : 'Send comment',
              excludeSemantics: true,
              child: GestureDetector(
                key: const Key('postDetailSendButton'),
                behavior: HitTestBehavior.opaque,
                onTap: sending ? null : onSend,
                child: Opacity(
                  opacity: sending ? 0.5 : 1,
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(color: colors.bgRaised, borderRadius: BorderRadius.circular(KiteRadii.r1)),
                    alignment: Alignment.center,
                    child: sending
                        ? SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: colors.textTertiary),
                          )
                        : Text('↑', style: TextStyle(fontFamily: 'IBMPlexMono', fontWeight: FontWeight.w500, fontSize: 14, color: colors.textTertiary)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
```

`coach_chat_screen.dart` (A97 + stessa correzione tastiera di N320):

```dart
class _CoachChatScreenState extends ConsumerState<CoachChatScreen> {
  late List<CoachMessage> _messages;
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _inputController.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _appendExchange(String text) {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) return;
    setState(() {
      _messages = [
        ..._messages,
        CoachMessage(role: CoachMessageRole.user, text: trimmed),
        const CoachMessage(role: CoachMessageRole.coach, text: _kThinkingReply),
      ];
    });
    // A97: dopo il layout del nuovo contenuto, scorri in fondo — la bolla
    // appena inviata deve essere visibile senza scroll manuale.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: KiteDurations.tick,
        curve: kiteCurve,
      );
    });
  }

  // build: `SingleChildScrollView(controller: _scroll, ...)` (riga 132) e il
  // `bottomNavigationBar` (riga 173) diventa l'ultimo figlio della Column del
  // body, come in post_detail_screen.dart:
  //   Column(children: [_Header(...), Expanded(child: SingleChildScrollView(controller: _scroll, ...)), _InputBar(...)])
```

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/feed_test.dart test/ui/coach_test.dart` → verdi. `flutter test` → verde. `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/ui/screens/feed/post_detail_screen.dart lib/ui/screens/coach/coach_chat_screen.dart test/ui/feed_test.dart test/ui/coach_test.dart
git commit -m "fix(post): composer sopra la tastiera, errori commenti con retry/toast, stato invio, reacted esplicito; auto-scroll chat coach (N320, A62, A63, N82, N322, A97)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E6.8: Post detail — header/commenti robusti, affordance oneste, mini profilo dai commenti

**Chiude:** N66, N80, N81, N79, N277, N293
**Files:**
- Modify: `lib/ui/screens/feed/post_detail_screen.dart:42, 161-285, 288-378, 380-478, 627-703, 705-791`
- Test: `test/ui/feed_test.dart`
**Interfaces:**
- Consumes: `authUserProvider` (`supabase_providers.dart`), `showMiniProfileSheet` (`mini_profile_sheet.dart`), `KiteRoutes.sessionDetail`, harness E6.1
- Produces: `_Header({..., VoidCallback? onMore})` (null = ⋯ nascosto), `_CommentRow({..., VoidCallback? onMore, required VoidCallback onAuthorTap})`, `_RecordCard({..., VoidCallback? onOpenSession})`, `_ReactionBar({..., required VoidCallback onComments})`.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/feed_test.dart`, gruppo `real post` (import `harness/phone.dart` e `package:kite/ui/foundation/widgets/mini_profile_sheet.dart`):

```dart
    testWidgets('N66: autore e spot lunghissimi a 375pt — nessun overflow, ellissi', (tester) async {
      usePhoneSurface(tester, logical: kSmallPhoneLogicalSize, dpr: 2.0);
      final _FakeFeedApi api = _FakeFeedApi()
        ..sessions.add(
          _row(
            id: 'long',
            userId: 'u-long',
            authorName: 'Massimiliano Alessandro Della Rovere',
            spotName: "Lido di Camaiore – Foce del Fosso dell'Abate",
            startedAt: fixedNow,
          ),
        );
      api.commentsBySession['long'] = [
        {
          'id': 'c1',
          'user_id': 'u-long',
          'body': 'ok',
          'created_at': fixedNow.toIso8601String(),
          'profiles': {'username': 'x', 'display_name': 'Massimiliano Alessandro Della Rovere'},
          'sessions': {'user_id': 'u-long'},
        },
      ];
      await tester.pumpWidget(_wrap(const PostDetailScreen(postId: 'long'), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      expectNoOverflow(tester);
    });

    testWidgets('N80: sul proprio post e sul proprio commento il menu ⋯ non compare', (tester) async {
      final _FakeFeedApi api = apiWithSofia();
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _wrap(const PostDetailScreen(postId: 'feed-sofia-1'), overrides: [...repoOverride(api), ..._signedInOverrides('sofia-id')]),
      );
      await tester.pumpAndSettle();

      // Header (post di Sofia) + commento c2 (di Sofia): nessun "More";
      // resta solo quello del commento c1 di Luca.
      expect(find.bySemanticsLabel('More'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('N81: "▶ REPLAY THIS JUMP" non esiste più; sul proprio post c\'è "APRI LA SESSIONE"', (tester) async {
      final _FakeFeedApi api = apiWithSofia();
      await tester.pumpWidget(_wrap(const PostDetailScreen(postId: 'feed-sofia-1'), overrides: repoOverride(api)));
      await tester.pumpAndSettle();
      expect(find.text('▶ REPLAY THIS JUMP'), findsNothing);
      expect(find.text('APRI LA SESSIONE'), findsNothing);

      await tester.pumpWidget(
        _wrap(const PostDetailScreen(postId: 'feed-sofia-1'), overrides: [...repoOverride(api), ..._signedInOverrides('sofia-id')]),
      );
      await tester.pumpAndSettle();
      expect(find.text('APRI LA SESSIONE'), findsOneWidget);
    });

    testWidgets('N79: tap sul nome del commentatore apre il mini profilo di quell\'utente', (tester) async {
      final _FakeFeedApi api = apiWithSofia();
      final _FakeProfileApi profiles = _FakeProfileApi()
        ..profiles['luca-id'] = {'id': 'luca-id', 'username': 'lucaf', 'display_name': 'Luca Ferrari', 'avatar_url': null};
      await tester.pumpWidget(
        _wrap(
          const PostDetailScreen(postId: 'feed-sofia-1'),
          overrides: [...repoOverride(api), profileRepositoryProvider.overrideWithValue(ProfileRepository(profiles))],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Luca Ferrari'));
      await tester.pumpAndSettle();

      expect(find.byType(MiniProfileSheet), findsOneWidget);
      expect(find.text('@lucaf'), findsOneWidget);
    });

    testWidgets('N277/N293: ⋯ del commento è 48×48; il chip ◻ scorre ai commenti; niente ⤴', (tester) async {
      final _FakeFeedApi api = apiWithSofia();
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(_wrap(const PostDetailScreen(postId: 'feed-sofia-1'), overrides: repoOverride(api)));
      await tester.pumpAndSettle();

      for (final Element e in find.bySemanticsLabel('More').evaluate()) {
        expect(e.size, const Size(48, 48));
      }
      expect(find.text('⤴'), findsNothing);
      expect(tester.getSemantics(find.text('◻ 2')), matchesSemantics(isButton: true, label: '2 commenti', hasTapAction: true));
      handle.dispose();
    });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/feed_test.dart` → N66: `A RenderFlex overflowed`; N80: `bySemanticsLabel('More')` trova 3; N81: trova `'▶ REPLAY THIS JUMP'`; N79: nessun `MiniProfileSheet`; N277: `Size(40, 40)`; N293: `'⤴'` trovato.

- [ ] **Step 3: Implementazione minima**

Rimuovere `_kReplayToastText` (riga 42). In `_PostDetailScreenState`: `final GlobalKey _commentsKey = GlobalKey();` e nel `data:`:

```dart
        final String? myId = ref.watch(authUserProvider).valueOrNull?.id;
        final bool isMine = myId != null && myId == post.authorId;
        // ...
                        _Header(
                          colors: colors,
                          post: post,
                          onBack: () => _goBack(context),
                          onAvatarTap: () => showMiniProfileSheet(context, ref, userId: post.authorId),
                          // N80: mai segnalare/bloccare sé stessi.
                          onMore: isMine ? null : () => showReportOrBlockSheet(/* invariato */),
                        ),
                        const SizedBox(height: 18),
                        _RecordCard(
                          colors: colors,
                          post: post,
                          // N81: nessun replay remoto (le metriche pubblicate
                          // non includono la traccia) — per una propria
                          // sessione si apre il dettaglio locale, altrimenti
                          // niente CTA.
                          onOpenSession: isMine ? () => context.push(KiteRoutes.sessionDetail(post.id)) : null,
                        ),
                        // ...
                        _ReactionBar(
                          colors: colors,
                          sendItCount: post.sendItCount,
                          commentCount: commentCount,
                          reacted: detail.reacted,
                          onSendIt: _reacting ? null : () => _handleSendIt(detail.reacted),
                          onComments: () {
                            final BuildContext? target = _commentsKey.currentContext;
                            if (target != null) Scrollable.ensureVisible(target, duration: KiteDurations.tick, curve: kiteCurve);
                          },
                        ),
                        const SizedBox(height: 22),
                        MonoLabel('$commentCount comments', key: _commentsKey, color: colors.textTertiary),
                        // ...
                                _CommentRow(
                                  colors: colors,
                                  comment: comments[i],
                                  onAuthorTap: () => showMiniProfileSheet(context, ref, userId: comments[i].authorId),
                                  onMore: myId == comments[i].authorId ? null : () => showReportOrBlockSheet(/* invariato */),
                                ),
```

`_Header` (N66, N80):

```dart
  final VoidCallback? onMore;

        Expanded(
          child: Row(
            children: [
              Semantics(/* avatar invariato */),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(post.authorName, maxLines: 1, overflow: TextOverflow.ellipsis, style: /* invariato */),
                    const SizedBox(height: 5),
                    Text('${post.spotName.toUpperCase()} · ${post.timeAgoLabel}', maxLines: 1, overflow: TextOverflow.ellipsis, style: /* invariato */),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (onMore != null)
          Semantics(button: true, label: 'More', excludeSemantics: true, child: GestureDetector(/* 48×48 invariato */)),
```

`_RecordCard` (N81): parametro `final VoidCallback? onOpenSession;` al posto di `onReplay`; in coda alla Column:

```dart
          if (onOpenSession != null) ...[
            const SizedBox(height: 12),
            KiteOutlineButton(colors: colors, label: 'Apri la sessione', onPressed: onOpenSession),
          ],
```

`_ReactionBar` (N293): `required this.onComments`; chip:

```dart
        const SizedBox(width: 8),
        _ReactionCountChip(colors: colors, text: '◻ $commentCount', semanticLabel: '$commentCount commenti', onTap: onComments),
```

`_ReactionCountChip`:

```dart
class _ReactionCountChip extends StatelessWidget {
  const _ReactionCountChip({required this.colors, required this.text, required this.semanticLabel, required this.onTap});

  final KiteColors colors;
  final String text;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Container(/* invariato: bordo hairlineStrong + Text */),
        ),
      ),
    );
  }
}
```

`_CommentRow` (N66, N79, N277):

```dart
class _CommentRow extends StatelessWidget {
  const _CommentRow({required this.colors, required this.comment, required this.onAuthorTap, required this.onMore});

  final KiteColors colors;
  final Comment comment;
  final VoidCallback onAuthorTap;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          label: '${comment.authorName} — open profile',
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onAuthorTap,
            child: Container(width: 30, height: 30, decoration: BoxDecoration(shape: BoxShape.circle, color: colors.bgRaised)),
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(
                    child: GestureDetector(
                      onTap: onAuthorTap,
                      child: Text(comment.authorName, maxLines: 1, overflow: TextOverflow.ellipsis, style: /* invariato */),
                    ),
                  ),
                  if (comment.isAuthor) ...[const SizedBox(width: 8), _AuthorBadge(colors: colors)],
                  const SizedBox(width: 8),
                  Text(comment.timeAgoLabel, style: /* invariato */),
                ],
              ),
              const SizedBox(height: 7),
              Text(comment.bodyText, style: /* invariato */),
            ],
          ),
        ),
        if (onMore != null)
          Semantics(
            button: true,
            label: 'More',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onMore,
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(child: KiteIcon.more(color: colors.textTertiary, size: 14)),
              ),
            ),
          ),
      ],
    );
  }
}
```

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/feed_test.dart` → verdi (i test T12 `"⋯" opens the action sheet…` continuano a passare: usano un utente diverso dall'autore). `flutter test` → verde. `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/ui/screens/feed/post_detail_screen.dart test/ui/feed_test.dart
git commit -m "fix(post): header/commenti senza overflow, niente self-report, CTA replay onesta, mini profilo dai commenti, tap target 48 (N66, N80, N81, N79, N277, N293)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

---

### Task E6.9: Leaderboard — stati loading/errore/vuoto, "non sei in classifica", righe tappabili, valori con unità

**Chiude:** A68, N77, N78, N314
**Files:**
- Modify: `lib/domain/community_models.dart:247-274` (`LeaderboardEntry.userId`)
- Modify: `lib/data/community/leaderboard_providers.dart:41-59` (`LeaderboardMetric` senza `unitLabel`), `:176-206` (`fetch`/`_parseEntry` propagano `user_id`), coda file (`formatLeaderboardValue`)
- Modify: `lib/ui/screens/leaderboard/leaderboard_screen.dart:88-155` (build: stati espliciti), `:211-263` (card di stato), `:265-360` (`_YouCard`), `:370-408` (`_RankedList`), `:433-513` (`_RankedRow`)
- Test: `test/ui/leaderboard_test.dart`
**Interfaces:**
- Consumes: `usePhoneSurface`, `kPhoneLogicalSize` (E6.1); `leaderboardProvider(LeaderboardQuery)`, `leaderboardRepositoryProvider`, `LeaderboardRepository(LeaderboardApi)` (`leaderboard_providers.dart`); `showMiniProfileSheet(BuildContext, WidgetRef, {required String userId})` e `MiniProfileSheet` (`ui/foundation/widgets/mini_profile_sheet.dart`); `KiteCard`, `KiteOutlineButton`, `KiteRoutes.history`; il floor 9px e l'header `Expanded` di E6.3 (già applicati a questo file).
- Produces: `LeaderboardEntry({..., this.userId})` con `final String? userId` (`null` sulle sole istanze mock di `mock_data.dart`); `({String value, String unit}) formatLeaderboardValue(LeaderboardMetric metric, double raw)` in `leaderboard_providers.dart`; `_RankedList({..., required LeaderboardMetric metric, required void Function(String userId) onOpenProfile})`, `_RankedRow({..., required this.metric, required this.onTap})` (`onTap` nullable = riga non tappabile); copy `kLeaderboardErrorText = 'Classifica non disponibile. Riprova.'`, `kLeaderboardEmptyText = 'Nessuna sessione pubblicata per questo periodo.'`, `kLeaderboardNoRankText = 'Non sei ancora in classifica. Pubblica una sessione pubblica per entrarci.'`.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/leaderboard_test.dart` — in `_FakeLeaderboardApi` aggiungi il campo e il guard (A68):

```dart
  /// A68 — fa fallire `get_leaderboard` come farebbe la RPC reale su
  /// matview non aggiornata / timeout / permessi.
  bool throwOnFetch = false;

  @override
  Future<List<Map<String, dynamic>>> fetchLeaderboard({
    required String period,
    required String sport,
    required String metric,
    String? spotId,
    int limit = 50,
  }) async {
    callLog.add('fetchLeaderboard:$period:$sport:$metric');
    if (throwOnFetch) throw Exception('rpc get_leaderboard failed');
    final List<Map<String, dynamic>> sorted = List.of(rows)
      ..sort((a, b) => (a['rank'] as int).compareTo(b['rank'] as int));
    return sorted;
  }
```

(`_row` non cambia: `user_id` è già nella mappa che restituisce.)

In coda al gruppo `LeaderboardScreen (ui-spec §3 6.1) — real data`, con `import 'harness/phone.dart';`, `import 'package:kite/data/community/profile_repository.dart';`, `import 'package:kite/ui/foundation/widgets/mini_profile_sheet.dart';`:

```dart
    testWidgets('A68: la RPC che fallisce mostra errore + RIPROVA, mai una classifica vuota', (
      tester,
    ) async {
      usePhoneSurface(tester);
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()..throwOnFetch = true;
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      expect(find.text('Classifica non disponibile. Riprova.'), findsOneWidget);
      expect(find.text('RIPROVA'), findsOneWidget);
      expect(find.text('Nessuna sessione pubblicata per questo periodo.'), findsNothing);

      // Il retry ri-esegue davvero la RPC: dopo il fix del fake la lista appare.
      api
        ..throwOnFetch = false
        ..rows.add(_row(rank: 1, userId: 'u1', displayName: 'Andrea Bianco', value: 14.80));
      await tester.tap(find.text('RIPROVA'));
      await tester.pumpAndSettle();

      expect(find.text('Classifica non disponibile. Riprova.'), findsNothing);
      expect(find.text('Andrea Bianco'), findsOneWidget);
    });

    testWidgets('A68: nessuna riga per il periodo → copy di vuoto esplicita, non una lista muta', (
      tester,
    ) async {
      usePhoneSurface(tester);
      final _FakeLeaderboardApi api = _FakeLeaderboardApi();
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      expect(find.text('Nessuna sessione pubblicata per questo periodo.'), findsOneWidget);
    });

    testWidgets('N77: loggato ma senza rank → card "non sei ancora in classifica"', (tester) async {
      usePhoneSurface(tester);
      // `myRankRow` resta null: `get_my_rank` non restituisce righe per chi
      // non ha ancora pubblicato nulla in questo periodo.
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.add(_row(rank: 1, userId: 'other', displayName: 'Andrea Bianco', value: 14.80));
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(
        wrapOnline(
          prefs,
          api,
          extra: [
            authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient(_fakeUser('me')))),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Non sei ancora in classifica. Pubblica una sessione pubblica per entrarci.'),
        findsOneWidget,
      );
      expect(find.text('ACCEDI'), findsNothing);
      expect(find.text('You'), findsNothing);
    });

    testWidgets('N78: tap su una riga apre il mini profilo di quel rider', (tester) async {
      usePhoneSurface(tester);
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.add(_row(rank: 1, userId: 'u-andrea', displayName: 'Andrea Bianco', value: 14.80));
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(wrapOnline(prefs, api));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Andrea Bianco'));
      await tester.pumpAndSettle();

      final Finder sheet = find.byType(MiniProfileSheet);
      expect(sheet, findsOneWidget);
      expect(tester.widget<MiniProfileSheet>(sheet).userId, 'u-andrea');
    });

    testWidgets('N314: DISTANCE in KM e AIRTIME in ore, riga e You card formattate allo stesso modo', (
      tester,
    ) async {
      usePhoneSurface(tester);
      final _FakeLeaderboardApi api = _FakeLeaderboardApi()
        ..rows.add(_row(rank: 1, userId: 'u1', displayName: 'Andrea Bianco', value: 15230))
        ..myRankRow = {'rank': 7, 'value': 4523};
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(
        wrapOnline(
          prefs,
          api,
          extra: [
            authRepositoryProvider.overrideWithValue(AuthRepository.withAuthClient(_FakeAuthClient(_fakeUser('me')))),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('DISTANCE'));
      await tester.pumpAndSettle();

      // 15230 m → 15.2 KM (mai '15230.00' senza unità).
      expect(find.text('15.2'), findsOneWidget);
      expect(find.text('KM'), findsNWidgets(2)); // riga + You card
      expect(find.text('15230.00'), findsNothing);

      await tester.tap(find.text('AIRTIME'));
      await tester.pumpAndSettle();

      // 4523 s → 1H15 sulla You card; 15230 s → 4H13 sulla riga.
      expect(find.text('1H15'), findsOneWidget);
      expect(find.text('4H13'), findsOneWidget);
      expect(find.text('4523.00'), findsNothing);
    });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/leaderboard_test.dart` → A68 errore: `Found 0 widgets with text "Classifica non disponibile. Riprova."` (la schermata resta vuota); A68 vuoto: `Found 0 widgets with text "Nessuna sessione..."`; N77: `Found 0 widgets with text "Non sei ancora in classifica..."`; N78: `Found 0 widgets with type "MiniProfileSheet"`; N314: `Found 0 widgets with text "15.2"` (trova `15230.00`).

- [ ] **Step 3: Implementazione minima**

`lib/domain/community_models.dart` — `LeaderboardEntry` (247-274):

```dart
class LeaderboardEntry {
  const LeaderboardEntry({
    required this.rank,
    required this.name,
    required this.sport,
    required this.jumpsCount,
    required this.valueM,
    this.userId,
    this.isYou = false,
    this.weekDeltaLabel,
  });

  final int rank;
  final String name;
  final Sport sport;

  /// `user_id` della RPC `get_leaderboard` (N78): serve ad aprire il mini
  /// profilo dalla riga. `null` solo sulle istanze mock di
  /// `data/mock/mock_data.dart` (nessun utente reale dietro) e sulla riga
  /// "You" sintetizzata da `get_my_rank`, che non è tappabile.
  final String? userId;

  /// `null` per le righe reali (T11): nessuna delle RPC `get_leaderboard`/
  /// `get_my_rank` (T5) restituisce un conteggio salti — mai un valore
  /// inventato (global-constraints.md). Le sole istanze mock continuano a
  /// valorizzarlo.
  final int? jumpsCount;
  final double valueM;
  final bool isYou;

  /// Solo la riga "You": `▲3 THIS WEEK · 0.4 M FROM #13`. Sempre `null`
  /// per le righe reali (T11) — nessun calcolo del delta esiste lato
  /// server.
  final String? weekDeltaLabel;
}
```

`lib/data/community/leaderboard_providers.dart` — l'enum perde `unitLabel` (era sbagliato per `distance_m`/`*_s`: la UI non deve suffissare l'unità grezza della colonna, ma formattare il valore, N314) (41-59):

```dart
enum LeaderboardMetric {
  height('max_jump_m', 'HEIGHT'),
  airtime('total_airtime_s', 'AIRTIME'),
  speed('max_speed_kn', 'SPEED'),
  distance('distance_m', 'DISTANCE'),
  foilTime('foil_time_s', 'FOIL TIME');

  const LeaderboardMetric(this.wire, this.label);

  /// `p_metric` wire value.
  final String wire;
  final String label;
}

/// Valore grezzo della RPC (metri per `max_jump_m`/`distance_m`, secondi per
/// `*_s`, nodi per `max_speed_kn`) → coppia numero/unità già pronta per la
/// UI (N314). Nessuna conversione inventata: `distance_m` è documentato in
/// metri lato server e `*_s` in secondi, quindi km e mm:ss sono riscritture
/// esatte dello stesso dato, non stime.
({String value, String unit}) formatLeaderboardValue(LeaderboardMetric metric, double raw) {
  switch (metric) {
    case LeaderboardMetric.height:
      return (value: raw.toStringAsFixed(2), unit: 'M');
    case LeaderboardMetric.speed:
      return (value: raw.toStringAsFixed(1), unit: 'KT');
    case LeaderboardMetric.distance:
      return (value: (raw / 1000).toStringAsFixed(1), unit: 'KM');
    case LeaderboardMetric.airtime:
    case LeaderboardMetric.foilTime:
      final int total = raw.round();
      final int h = total ~/ 3600;
      final int m = (total % 3600) ~/ 60;
      final int s = total % 60;
      return h > 0
          ? (value: '${h}H${m.toString().padLeft(2, '0')}', unit: 'ORE')
          : (value: '$m:${s.toString().padLeft(2, '0')}', unit: 'MIN');
  }
}
```

`_parseEntry` (:191-206) e la riga "You" (:176-190) propagano l'id:

```dart
      if (myRow != null) {
        you = LeaderboardEntry(
          rank: (myRow['rank'] as num).toInt(),
          name: 'You',
          sport: sport,
          // `get_my_rank` non restituisce `user_id` (è sempre `auth.uid()`)
          // e la riga You non apre un mini profilo di sé stessi.
          userId: null,
          jumpsCount: null,
          valueM: (myRow['value'] as num).toDouble(),
          isYou: true,
        );
      }
```

```dart
    return LeaderboardEntry(
      rank: (row['rank'] as num).toInt(),
      name: name,
      sport: sport,
      userId: row['user_id'] as String?,
      jumpsCount: null,
      valueM: (row['value'] as num).toDouble(),
    );
```

`lib/ui/screens/leaderboard/leaderboard_screen.dart` — costanti di copy accanto a `_kOfflineNote` (:59):

```dart
const String _kOfflineNote = 'Serve una connessione per la classifica.';
const String kLeaderboardErrorText = 'Classifica non disponibile. Riprova.';
const String kLeaderboardEmptyText = 'Nessuna sessione pubblicata per questo periodo.';
const String kLeaderboardNoRankText =
    'Non sei ancora in classifica. Pubblica una sessione pubblica per entrarci.';
```

`build` (:88-155): la query diventa una variabile locale (serve al retry), `valueOrNull ?? empty` sparisce e i tre stati sono espliciti. `hasValue` fa da guardia: durante un refresh della stessa famiglia i dati già mostrati restano, non lampeggia lo spinner.

```dart
    final LeaderboardQuery query = LeaderboardQuery(period: period, metric: metric);
    final bool offline = ref.watch(leaderboardRepositoryProvider) == null;
    final bool signedIn = ref.watch(isSignedInProvider);
    final AsyncValue<LeaderboardPage> pageAsync = ref.watch(leaderboardProvider(query));
    final AsyncValue<String> spotNameAsync = ref.watch(leaderboardSpotNameProvider);
    final LeaderboardPage? page = pageAsync.valueOrNull;

    final List<LeaderboardEntry> topThree = <LeaderboardEntry>[
      ...?page?.entries.where((e) => e.rank <= 3),
    ]..sort((a, b) => a.rank.compareTo(b.rank));
    final List<LeaderboardEntry> rest = <LeaderboardEntry>[
      ...?page?.entries.where((e) => e.rank > 3),
    ]..sort((a, b) => a.rank.compareTo(b.rank));
```

e, nella `Column`, al posto delle righe 143-150:

```dart
              const SizedBox(height: 20),
              if (offline)
                _OfflineCard(colors: colors)
              else if (page == null && pageAsync.hasError)
                _ErrorCard(
                  colors: colors,
                  onRetry: () => ref.invalidate(leaderboardProvider(query)),
                )
              else if (page == null)
                _LoadingCard(colors: colors)
              else ...[
                if (!signedIn)
                  _SignInCard(colors: colors)
                else if (page.you != null)
                  _YouCard(colors: colors, entry: page.you!, metric: metric)
                else
                  _NoRankCard(colors: colors),
                const SizedBox(height: 16),
                if (page.entries.isEmpty)
                  _EmptyCard(colors: colors)
                else
                  _RankedList(
                    colors: colors,
                    metric: metric,
                    topThree: topThree,
                    rest: rest,
                    onOpenProfile: (String userId) =>
                        showMiniProfileSheet(context, ref, userId: userId),
                  ),
              ],
              const SizedBox(height: 16),
              ToleranceNote(colors: colors, headline: null, body: _kFootnote),
```

(import nuovi: `../../foundation/widgets/mini_profile_sheet.dart`.)

Card di stato, accanto a `_OfflineCard` (:211):

```dart
/// A68 — la RPC ha fallito: mai una lista vuota al suo posto (letta come
/// "nessuno ha pubblicato"), sempre il motivo + un retry che rilancia
/// davvero `get_leaderboard`.
class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.colors, required this.onRetry});

  final KiteColors colors;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return KiteCard(
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(kLeaderboardErrorText, style: KiteText.note(color: colors.textSecondary)),
          const SizedBox(height: KiteSpacing.s3),
          KiteOutlineButton(colors: colors, label: 'Riprova', onPressed: onRetry),
        ],
      ),
    );
  }
}

/// A68 — prima emissione ancora in volo. Nessun numero, nessuna riga
/// scheletro con valori finti: solo l'indicatore.
class _LoadingCard extends StatelessWidget {
  const _LoadingCard({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return KiteCard(
      colors: colors,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2, color: colors.signal),
          ),
        ),
      ),
    );
  }
}

/// A68 — periodo/metrica senza nessuna sessione pubblica: lo dice, invece
/// di sparire (`_RankedList` restituiva `SizedBox.shrink`).
class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return KiteCard(
      colors: colors,
      child: Text(kLeaderboardEmptyText, style: KiteText.note(color: colors.textTertiary)),
    );
  }
}

/// N77 — loggato ma `get_my_rank` non restituisce righe: prima non veniva
/// renderizzato nulla al posto della You card e il rider non capiva perché
/// non compare. Nessun rank/valore inventato: solo la ragione e la strada
/// per entrarci.
class _NoRankCard extends StatelessWidget {
  const _NoRankCard({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context) {
    return KiteCard(
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(kLeaderboardNoRankText, style: KiteText.note(color: colors.textSecondary)),
          const SizedBox(height: KiteSpacing.s3),
          KiteOutlineButton(
            colors: colors,
            label: 'Le mie sessioni',
            // `go`, non `push`: /leaderboard è una route top-level fuori
            // dallo shell a tab, quindi la History va raggiunta ripartendo
            // dal branch corretto (stessa regola di E6.4 per il Feed).
            onPressed: () => context.go(KiteRoutes.history),
          ),
        ],
      ),
    );
  }
}
```

`_YouCard` (:265-360): `unitLabel` → `metric`, valore formattato (N314).

```dart
class _YouCard extends StatelessWidget {
  const _YouCard({required this.colors, required this.entry, required this.metric});

  final KiteColors colors;
  final LeaderboardEntry entry;
  final LeaderboardMetric metric;
  // ... build invariato fino alla Column finale, che diventa:
              final ({String value, String unit}) v = formatLeaderboardValue(metric, entry.valueM);
              // ...
              Text(
                v.value,
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w600,
                  fontSize: 20,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                v.unit,
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w400,
                  fontSize: 9,
                  color: colors.textTertiary,
                ),
              ),
```

(`v` va calcolato in cima a `build`, prima del `return`.)

`_RankedList` (:370-408): riceve `metric` e `onOpenProfile`, non restituisce più `SizedBox.shrink` (il vuoto lo gestisce `_EmptyCard`).

```dart
class _RankedList extends StatelessWidget {
  const _RankedList({
    required this.colors,
    required this.metric,
    required this.topThree,
    required this.rest,
    required this.onOpenProfile,
  });

  final KiteColors colors;
  final LeaderboardMetric metric;
  final List<LeaderboardEntry> topThree;
  final List<LeaderboardEntry> rest;
  final void Function(String userId) onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final bool genuineGap =
        topThree.isNotEmpty && rest.isNotEmpty && (rest.first.rank - topThree.last.rank) > 1;

    _RankedRow row(LeaderboardEntry entry, {required bool isTopThree}) {
      final String? userId = entry.userId;
      return _RankedRow(
        colors: colors,
        entry: entry,
        metric: metric,
        isTopThree: isTopThree,
        // Nessun id (righe mock): riga non tappabile, mai un tap che non
        // apre nulla.
        onTap: userId == null ? null : () => onOpenProfile(userId),
      );
    }

    final List<Widget> rows = [
      for (final entry in topThree) row(entry, isTopThree: true),
      if (genuineGap) _GapDivider(colors: colors),
      for (final entry in rest) row(entry, isTopThree: false),
    ];
    // ... resto invariato (withDividers + Container) ...
  }
}
```

`_RankedRow` (:433-513): tappabile con InkWell (Material lo fornisce lo `Scaffold`), valore formattato + unità.

```dart
class _RankedRow extends StatelessWidget {
  const _RankedRow({
    required this.colors,
    required this.entry,
    required this.metric,
    required this.isTopThree,
    required this.onTap,
  });

  final KiteColors colors;
  final LeaderboardEntry entry;
  final LeaderboardMetric metric;
  final bool isTopThree;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bool isWing = entry.sport == Sport.wing;
    final String metaCaption = entry.jumpsCount != null
        ? '${entry.sport.name.toUpperCase()} · ${entry.jumpsCount} JUMPS'
        : entry.sport.name.toUpperCase();
    final ({String value, String unit}) v = formatLeaderboardValue(metric, entry.valueM);

    return Semantics(
      button: onTap != null,
      label: onTap == null ? null : '${entry.name} — apri il profilo',
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 34,
                child: Text(
                  entry.rank.toString().padLeft(2, '0'),
                  style: TextStyle(
                    fontFamily: 'IBMPlexMono',
                    fontWeight: isTopThree ? FontWeight.w600 : FontWeight.w500,
                    fontSize: isTopThree ? 17 : 15,
                    color: isTopThree ? colors.signal : colors.textTertiary,
                  ),
                ),
              ),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(shape: BoxShape.circle, color: colors.bgRaised),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Archivo',
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      metaCaption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'IBMPlexMono',
                        fontWeight: FontWeight.w400,
                        fontSize: 9,
                        color: isWing ? colors.measure : colors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    v.value,
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w600,
                      fontSize: isTopThree ? 19 : 17,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    v.unit,
                    style: TextStyle(
                      fontFamily: 'IBMPlexMono',
                      fontWeight: FontWeight.w400,
                      fontSize: 9,
                      color: colors.textTertiary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
```

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/leaderboard_test.dart` → verdi, compresi i test preesistenti (`14.80`/`8.42` restano il testo del solo numerale, l'unità è un `Text` separato). `flutter test` → verde. `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/domain/community_models.dart lib/data/community/leaderboard_providers.dart lib/ui/screens/leaderboard/leaderboard_screen.dart test/ui/leaderboard_test.dart
git commit -m "fix(leaderboard): stati loading/errore/vuoto reali, card senza rank, righe tappabili e valori con unità (A68, N77, N78, N314)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E6.10: Session detail — sheet salti scrollabile, publish onesto, righe senza overflow, mappa che non si ridipinge

**Chiude:** A21, A23, N89, A77, A107, N254
**Files:**
- Create: `lib/ui/foundation/track_geometry.dart`
- Create: `test/ui/track_geometry_test.dart`
- Modify: `lib/ui/screens/session/session_detail_screen.dart:632-680` (`_MapPlateState`), `:828-970` (`_TrackPainter`), `:1051-1105` (`_HeroJumpCard`), `:994-1000` (`_BestJumpRow`), `:1198-1241` (`_showJumpsSheet`), `:1354-1398` (`_ConditionsRow`), `:1444-1445` + `:1472-1545` (`_PublishSectionState`)
- Modify: `lib/ui/screens/home/home_screen.dart:760-772` (call site `_SessionMapPainter`), `:1015-1025` (`reduce` → ricerca binaria)
- Test: `test/ui/session_detail_test.dart`
**Interfaces:**
- Consumes: `_TrackPainter({..., required double textScale})` e `_ConditionCell` a `fontSize: 9` (E6.3); `_PublishSectionState` con `KiteSegmentedControl(key: ValueKey('publish-visibility-control'))`, `_changeVisibility(int)`, `saveSessionMeta(ref, id, visibility:)` (E4.6); `KiteLog.w(String tag, String message, {Object? error, StackTrace? stackTrace})` da `lib/core/kite_log.dart` (E0.7); `usePhoneSurface`, `kSmallPhoneLogicalSize`, `useTextScale`, `expectNoOverflow` (E6.1); `SyncService.publishSession(String id, String visibility)`, `syncServiceProvider`, `ensureSignedIn`.
- Produces: `lib/ui/foundation/track_geometry.dart` → `List<TrackPoint> subsampleTrack(List<TrackPoint> track, {int maxPoints = 400})`, `int nearestTrackIndex(List<TrackPoint> track, int tMs)` (usati anche dalla Home e riusabili dai task grafici successivi); `const int kPublishDefaultVisibilityIndex = 1`; `const List<String> kVisibilityCaptions`; copy `'Pubblicazione non riuscita. Riprova.'`; `_showJumpsSheet` apre un foglio scrollabile alto al massimo l'85% dello schermo.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/track_geometry_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/ui/foundation/track_geometry.dart';

TrackPoint _p(int tMs) => TrackPoint(tMs: tMs, lat: 45.0, lon: 12.0, speedMs: 5);

void main() {
  group('subsampleTrack', () {
    test('tracce corte restano identiche (stessa istanza)', () {
      final List<TrackPoint> short = [for (int i = 0; i < 50; i++) _p(i * 1000)];
      expect(identical(subsampleTrack(short), short), isTrue);
    });

    test('10.800 punti → 400, con primo e ultimo conservati', () {
      final List<TrackPoint> long = [for (int i = 0; i < 10800; i++) _p(i * 1000)];
      final List<TrackPoint> out = subsampleTrack(long);
      expect(out, hasLength(400));
      expect(out.first.tMs, 0);
      expect(out.last.tMs, 10799 * 1000);
      // Monotona: mai punti fuori ordine temporale.
      for (int i = 1; i < out.length; i++) {
        expect(out[i].tMs, greaterThan(out[i - 1].tMs));
      }
    });
  });

  group('nearestTrackIndex', () {
    final List<TrackPoint> track = [for (int i = 0; i < 1000; i++) _p(i * 1000)];

    test('trova lo stesso indice del reduce lineare, agli estremi e nel mezzo', () {
      for (final int t in [-5000, 0, 1, 499_400, 499_600, 999_000, 5_000_000]) {
        final int expected = track.indexOf(
          track.reduce((a, b) => (a.tMs - t).abs() <= (b.tMs - t).abs() ? a : b),
        );
        expect(nearestTrackIndex(track, t), expected, reason: 't=$t');
      }
    });

    test('traccia vuota → -1', () {
      expect(nearestTrackIndex(const [], 100), -1);
    });
  });
}
```

`test/ui/session_detail_test.dart` — aggiungi in testa gli import `package:kite/data/remote/auth_repository.dart`, `package:kite/data/remote/supabase_providers.dart`, `package:kite/data/sync/sync_api.dart`, `package:kite/data/sync/sync_service.dart`, `package:kite/ui/foundation/widgets/kite_chips.dart`, `package:supabase_flutter/supabase_flutter.dart`, `harness/phone.dart` — e le fixture:

```dart
/// Sessione con [count] salti, per il foglio "ALL N JUMPS" (A21) e per il
/// numerale a due cifre della hero card (A77).
Future<void> _insertManyJumpsSession(KiteDb db, {int count = 20, double firstHeightM = 12.40}) {
  return db.sessionDao.insertFullSession(
    summary: SessionSummary(
      id: 'many-jumps',
      sport: Sport.kite,
      startedAt: DateTime(2026, 3, 1, 10),
      durationS: 3600,
    ),
    metrics: SessionMetrics(
      speed: const SpeedStats(maxSpeedMs: 0, avgMovingSpeedMs: 0, distanceM: 0, movingTimeS: 0),
      jumps: [
        for (int i = 0; i < count; i++)
          Jump(
            tTakeoffMs: 10000 + i * 60000,
            airtimeMs: 2000 + i * 10,
            // Il primo è il migliore: la hero card mostra 12.40.
            heightM: firstHeightM - i * 0.1,
            landingPeakG: 1.8,
          ),
      ],
      maneuvers: const [],
      foil: null,
      issues: const [],
    ),
    cleanedTrack: const [],
    spotName: 'Many Jumps Spot',
  );
}

/// `AuthClient` già loggato — stessa tecnica di `test/ui/leaderboard_test.dart`.
class _FakeAuthClient implements AuthClient {
  _FakeAuthClient(this._user);

  final User _user;

  @override
  User? get currentUser => _user;

  @override
  Stream<AuthState> get onAuthStateChange => Stream.value(
    AuthState(AuthChangeEvent.signedIn, Session(accessToken: 't', tokenType: 'bearer', user: _user)),
  );

  @override
  Future<AuthResponse> signInWithIdToken({required OAuthProvider provider, required String idToken, String? nonce}) =>
      throw UnimplementedError('non esercitato qui');

  @override
  Future<void> signOut() async {}
}

User _fakeUser(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-08-04T00:00:00.000Z',
);

/// `SyncApi` mai chiamata: con `autoDrain: false` il drain non parte e
/// `publishSession` fallisce prima, sul DB chiuso (N89).
class _UnusedSyncApi implements SyncApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
```

e i test:

```dart
  testWidgets('A21: il foglio "ALL 20 JUMPS" scrolla fino al ventesimo salto', (tester) async {
    usePhoneSurface(tester);
    await _insertManyJumpsSession(db);
    await tester.pumpWidget(_appWith(db, 'many-jumps'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('ALL 20 JUMPS'));
    await tester.pumpAndSettle();

    expectNoOverflow(tester);
    expect(find.text('#1'), findsOneWidget);
    expect(find.text('#20'), findsNothing); // fuori dalla finestra, ma raggiungibile

    final Finder sheetList = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(Scrollable),
    );
    expect(sheetList, findsOneWidget);

    await tester.scrollUntilVisible(find.text('#20'), -120, scrollable: sheetList);
    await tester.pumpAndSettle();
    expect(find.text('#20'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('A23: una sessione mai pubblicata non parte da "Privata" e spiega le opzioni', (
    tester,
  ) async {
    usePhoneSurface(tester);
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb'));
    await tester.pumpAndSettle();

    final Finder control = find.byKey(const ValueKey('publish-visibility-control'));
    await tester.scrollUntilVisible(control, 200);
    await tester.pumpAndSettle();

    // 1 = Follower. Prima era 0 (Privata): una sessione mai pubblicata ha
    // `visibility: 'private'` solo per default di colonna, non per scelta
    // dell'utente.
    expect(tester.widget<KiteSegmentedControl>(control).selectedIndex, 1);
    expect(
      find.text('Follower: la vedono i rider che ti seguono.'),
      findsOneWidget,
    );

    await tester.tap(find.text('PRIVATA'));
    await tester.pumpAndSettle();
    expect(
      find.text('Privata: solo tu. Non compare nel feed né in classifica.'),
      findsOneWidget,
    );

    await _settle(tester);
  });

  testWidgets('N89: publishSession che lancia mostra la SnackBar, non un errore async muto', (
    tester,
  ) async {
    usePhoneSurface(tester);
    await seedDevDataIfEmpty(db);

    // DB separato e già chiuso: la transazione di `publishSession` lancia,
    // mentre lo schermo continua a leggere il DB vero.
    final KiteDb brokenDb = KiteDb(NativeDatabase.memory());
    await brokenDb.close();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          kiteDbProvider.overrideWithValue(db),
          authRepositoryProvider.overrideWithValue(
            AuthRepository.withAuthClient(_FakeAuthClient(_fakeUser('me'))),
          ),
          syncServiceProvider.overrideWithValue(
            SyncService(db: brokenDb, api: _UnusedSyncApi(), autoDrain: false),
          ),
        ],
        child: MaterialApp(
          theme: kiteDarkTheme,
          home: const SessionDetailScreen(sessionId: 'dev-seed-wing-pb'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final Finder cta = find.text('PUBBLICA SESSIONE');
    await tester.scrollUntilVisible(cta, 200);
    await tester.tap(cta);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Pubblicazione non riuscita. Riprova.'), findsOneWidget);
    // Il bottone è tornato utilizzabile, non bloccato su "Pubblicazione…".
    expect(find.text('PUBBLICA SESSIONE'), findsOneWidget);

    await _settle(tester);
  });

  testWidgets('A77: hero card con altezza a due cifre a 375pt e 1.3× — nessun overflow', (
    tester,
  ) async {
    usePhoneSurface(tester, logical: kSmallPhoneLogicalSize, dpr: 2.0);
    useTextScale(tester, 1.3);
    await _insertManyJumpsSession(db);
    await tester.pumpWidget(_appWith(db, 'many-jumps'));
    await tester.pumpAndSettle();

    expect(find.text('12.40'), findsOneWidget);
    expectNoOverflow(tester);

    await _settle(tester);
  });

  testWidgets('A107: nome gear lungo a 375pt — la conditions row ellissizza, non sfora', (
    tester,
  ) async {
    usePhoneSurface(tester, logical: kSmallPhoneLogicalSize, dpr: 2.0);
    await _insertManyJumpsSession(db);
    await db.into(db.gearItems).insert(
      GearItemsCompanion.insert(
        id: 'gear-long',
        kind: 'foil',
        name: 'Armstrong High Aspect 1125 Front Wing Performance',
        sizeLabel: '1125',
      ),
    );
    await db
        .into(db.sessionGear)
        .insert(SessionGearCompanion.insert(sessionId: 'many-jumps', gearId: 'gear-long'));

    await tester.pumpWidget(_appWith(db, 'many-jumps'));
    await tester.pumpAndSettle();

    expectNoOverflow(tester);

    await _settle(tester);
  });

  testWidgets('N254: il plate della mappa è isolato in un RepaintBoundary', (tester) async {
    usePhoneSurface(tester);
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('sessionTrackPlate')),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey('sessionTrackPlate')),
        matching: find.byType(RepaintBoundary),
      ),
      findsWidgets,
    );

    await _settle(tester);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/track_geometry_test.dart test/ui/session_detail_test.dart` → il primo file non compila (`Target of URI doesn't exist: 'package:kite/ui/foundation/track_geometry.dart'`); A21: `Found 0 widgets with type "Scrollable"` sotto `BottomSheet` (e `A RenderFlex overflowed by … pixels` sul foglio); A23: `Expected: <1> Actual: <0>`; N89: `Found 0 widgets with text "Pubblicazione non riuscita. Riprova."` più l'eccezione async non gestita; A77/A107: `A RenderFlex overflowed`; N254: `Found 0 widgets with key [<'sessionTrackPlate'>]`.

- [ ] **Step 3: Implementazione minima**

`lib/ui/foundation/track_geometry.dart`:

```dart
/// Geometria condivisa dalle due mappe traccia (Session detail 3.1 e la card
/// "ultima sessione" della Home). Puro Dart, nessuna dipendenza da Flutter:
/// serve a togliere dal `paint()` il lavoro O(N) e O(J×N) che N254 misura
/// (10.800 punti, 20 salti → 2,7 ms per frame di solo calcolo).
library;

import '../../domain/track_point.dart';

/// Al massimo [maxPoints] punti, equispaziati per indice, con primo e ultimo
/// sempre conservati. Un plate da 170px non può mostrare più dettaglio di
/// così — sotto i ~400 segmenti la polilinea è già più densa dei pixel
/// disponibili — quindi il taglio non nasconde nulla di visibile; non è una
/// semplificazione dei dati (le metriche non passano di qui), solo del
/// disegno.
List<TrackPoint> subsampleTrack(List<TrackPoint> track, {int maxPoints = 400}) {
  if (maxPoints < 2 || track.length <= maxPoints) return track;
  final int last = track.length - 1;
  return <TrackPoint>[
    for (int i = 0; i < maxPoints - 1; i++) track[(i * last) ~/ (maxPoints - 1)],
    track[last],
  ];
}

/// Indice del punto con [TrackPoint.tMs] più vicino a [tMs], via ricerca
/// binaria: la traccia è ordinata per tempo per costruzione (l'ingest la
/// scrive in ordine di campionamento). Sostituisce il `reduce` lineare che
/// ogni salto ripeteva su tutta la traccia. `-1` su traccia vuota.
int nearestTrackIndex(List<TrackPoint> track, int tMs) {
  if (track.isEmpty) return -1;
  int lo = 0;
  int hi = track.length - 1;
  while (lo < hi) {
    final int mid = lo + (hi - lo) ~/ 2;
    if (track[mid].tMs < tMs) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  if (lo > 0 && (track[lo - 1].tMs - tMs).abs() <= (track[lo].tMs - tMs).abs()) {
    return lo - 1;
  }
  return lo;
}
```

`session_detail_screen.dart` — import `'../../foundation/track_geometry.dart';` e `'../../../core/kite_log.dart';`.

`_MapPlateState` (632-680): sottocampionamento memoizzato sull'identità della traccia + `RepaintBoundary` attorno al `CustomPaint` (N254).

```dart
class _MapPlateState extends State<_MapPlate> {
  _MapMode _mode = _MapMode.speed;

  /// Sottocampionamento ricalcolato solo quando cambia l'istanza della
  /// traccia, mai a ogni build (e quindi mai a ogni frame di scroll).
  List<TrackPoint>? _plottedSource;
  List<TrackPoint> _plotted = const <TrackPoint>[];

  List<TrackPoint> get _plottedTrack {
    if (!identical(_plottedSource, widget.track)) {
      _plottedSource = widget.track;
      _plotted = subsampleTrack(widget.track);
    }
    return _plotted;
  }

  @override
  Widget build(BuildContext context) {
    // ... invariato fino al ramo `if (hasTrack)`, che diventa:
          if (hasTrack)
            Positioned.fill(
              // N254: senza questo confine `_RenderSingleChildViewport`
              // marca l'intero sottoalbero come "needs paint" a ogni frame
              // di scroll e il painter riesegue `paint()` per intero,
              // qualunque cosa dica `shouldRepaint`.
              child: RepaintBoundary(
                key: const ValueKey('sessionTrackPlate'),
                child: CustomPaint(
                  isComplex: true,
                  willChange: false,
                  painter: _TrackPainter(
                    track: _plottedTrack,
                    jumps: widget.jumps,
                    mode: _mode,
                    trackColor: colors.measure,
                    offColor: colors.textTertiary,
                    jumpColor: colors.signal,
                    startColor: colors.textPrimary,
                    scaleColor: colors.hairlineStrong,
                    scaleLabelColor: colors.textTertiary,
                    textScale: MediaQuery.textScalerOf(context).scale(1),
                  ),
                ),
              ),
            )
```

`_TrackPainter` (828-970): niente più `const` (serve il memo del `TextPainter`), proiezione calcolata una volta per `paint`, salti via ricerca binaria, FOIL con due `Path` invece di N `drawLine`.

```dart
class _TrackPainter extends CustomPainter {
  _TrackPainter({
    required this.track,
    required this.jumps,
    required this.mode,
    required this.trackColor,
    required this.offColor,
    required this.jumpColor,
    required this.startColor,
    required this.scaleColor,
    required this.scaleLabelColor,
    required this.textScale,
  });

  /// Già sottocampionata dal chiamante (`_MapPlateState._plottedTrack`).
  final List<TrackPoint> track;
  final List<Jump> jumps;
  final _MapMode mode;
  final Color trackColor;
  final Color offColor;
  final Color jumpColor;
  final Color startColor;
  final Color scaleColor;
  final Color scaleLabelColor;
  final double textScale;

  static const double _pad = 16;
  static const double _scaleBarPx = 50;

  /// Memo dell'etichetta di scala: il layout di un `TextPainter` è la parte
  /// cara e dipende solo dal testo (colore e scala sono già nella chiave).
  String? _scaleKey;
  TextPainter? _scalePainter;

  @override
  void paint(Canvas canvas, Size size) {
    if (track.length < 2) return;

    double minLat = track.first.lat, maxLat = track.first.lat;
    double minLon = track.first.lon, maxLon = track.first.lon;
    for (final TrackPoint p in track) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }
    final double latSpan = (maxLat - minLat).abs() < 1e-9 ? 1e-9 : maxLat - minLat;
    final double lonSpan = (maxLon - minLon).abs() < 1e-9 ? 1e-9 : maxLon - minLon;

    // Una sola proiezione per paint, riusata da polilinea, salti e start.
    final List<Offset> pts = <Offset>[
      for (final TrackPoint p in track)
        Offset(
          _pad + ((p.lon - minLon) / lonSpan) * (size.width - 2 * _pad),
          _pad + (1 - (p.lat - minLat) / latSpan) * (size.height - 2 * _pad),
        ),
    ];

    if (mode == _MapMode.speed) {
      final Path path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      canvas.drawPath(path, _strokePaint(trackColor));
    } else {
      // Due soli Path (on/off foil) invece di un `Paint` + `drawLine` per
      // segmento (N254).
      final Path onFoil = Path();
      final Path offFoil = Path();
      for (var i = 1; i < pts.length; i++) {
        final Path target = track[i].speedMs >= kFoilMinSpeedMs ? onFoil : offFoil;
        target
          ..moveTo(pts[i - 1].dx, pts[i - 1].dy)
          ..lineTo(pts[i].dx, pts[i].dy);
      }
      canvas.drawPath(offFoil, _strokePaint(offColor));
      canvas.drawPath(onFoil, _strokePaint(trackColor));
    }

    final Paint jumpPaint = Paint()..color = jumpColor;
    for (final Jump jump in jumps) {
      final int i = nearestTrackIndex(track, jump.tTakeoffMs);
      if (i >= 0) canvas.drawCircle(pts[i], 4, jumpPaint);
    }
    canvas.drawCircle(pts.first, 3.5, Paint()..color = startColor);

    // Scale bar — invariata nella geometria, cambia solo il TextPainter.
    final double midLat = (minLat + maxLat) / 2;
    final double widthM = haversineM(midLat, minLon, midLat, maxLon);
    final double contentWidthPx = size.width - 2 * _pad;
    if (widthM > 0 && contentWidthPx > 0) {
      final double meters = (widthM / contentWidthPx) * _scaleBarPx;
      final String label = meters >= 1000
          ? '${(meters / 1000).toStringAsFixed(1)} KM'
          : '${meters.round()} M';
      final double right = size.width - 14;
      const double top = 14;
      canvas.drawLine(
        Offset(right - _scaleBarPx, top),
        Offset(right, top),
        Paint()
          ..color = scaleColor
          ..strokeWidth = 1,
      );
      final TextPainter tp = _scaleLabelPainter(label);
      tp.paint(canvas, Offset(right - tp.width, top + 4));
    }
  }

  Paint _strokePaint(Color color) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  TextPainter _scaleLabelPainter(String label) {
    final String key = '$label|${scaleLabelColor.toARGB32()}|$textScale';
    final TextPainter? cached = _scalePainter;
    if (cached != null && _scaleKey == key) return cached;
    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontSize: 9 * textScale,
          color: scaleLabelColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    _scaleKey = key;
    _scalePainter = tp;
    return tp;
  }

  @override
  bool shouldRepaint(covariant _TrackPainter oldDelegate) =>
      !identical(track, oldDelegate.track) ||
      !identical(jumps, oldDelegate.jumps) ||
      mode != oldDelegate.mode ||
      trackColor != oldDelegate.trackColor ||
      offColor != oldDelegate.offColor ||
      textScale != oldDelegate.textScale;
}
```

`home_screen.dart` — stesso trattamento sulla card ultima sessione (N254 la cita esplicitamente): import `'../../foundation/track_geometry.dart';`, call site (760-772)

```dart
                      Positioned.fill(
                        child: RepaintBoundary(
                          key: const ValueKey('homeTrackPlate'),
                          child: CustomPaint(
                            isComplex: true,
                            willChange: false,
                            painter: _SessionMapPainter(
                              // Plate da 88px: 200 punti sono già più dei
                              // pixel di larghezza disponibili.
                              track: subsampleTrack(track, maxPoints: 200),
                              jumps: jumps,
                              trackColor: colors.measure,
                              jumpColor: colors.signal,
                              gridColor: colors.hairlineSubtle,
                            ),
                          ),
                        ),
                      ),
```

e in `_SessionMapPainter.paint` (1015-1025) il `reduce` diventa:

```dart
    final Paint jumpPaint = Paint()..color = jumpColor;
    for (final Jump jump in jumps) {
      final int i = nearestTrackIndex(track, jump.tTakeoffMs);
      if (i >= 0) canvas.drawCircle(project(track[i]), 3.4, jumpPaint);
    }
```

`_showJumpsSheet` (1198-1241) — A21:

```dart
void _showJumpsSheet(
  BuildContext context,
  KiteColors colors,
  List<Jump> jumps,
  void Function(int index) onSelect,
) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.bgRaised,
    // A21: senza questo il foglio è alto al massimo metà schermo e il
    // contenuto oltre l'ottavo salto viene clippato in silenzio.
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) {
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
          ),
          child: Padding(
            padding: const EdgeInsets.all(KiteSpacing.s5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MonoLabel('All ${jumps.length} jumps', color: colors.textTertiary),
                const SizedBox(height: KiteSpacing.s4),
                // `Flexible` + `ListView`: la lista prende lo spazio che
                // resta e scrolla; le righe sono costruite pigramente, non
                // tutte e N in anticipo.
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: jumps.length,
                    separatorBuilder: (_, _) => const SizedBox(height: KiteSpacing.s2),
                    itemBuilder: (BuildContext context, int i) => _JumpRow(
                      colors: colors,
                      rank: i + 1,
                      jump: jumps[i],
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        onSelect(i);
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
```

`_HeroJumpCard` (1051-1105) — A77: numerale che si rimpicciolisce invece di sforare, SparkArc flessibile, niente `Spacer`.

```dart
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    flex: 4,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.bottomLeft,
                          child: Text(
                            jump.heightM.toStringAsFixed(2),
                            style: _heroHeightStyle(colors.signal),
                          ),
                        ),
                        const SizedBox(height: 7),
                        MonoLabel(
                          'Height m · ±0.2',
                          color: colors.textMuted,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Flexible(
                    flex: 3,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 100),
                      child: SizedBox(
                        height: 56,
                        child: SparkArc(color: colors.measure, showApexDot: true),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Flexible(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // ... i due blocchi airtime/landing restano identici,
                        // con `maxLines: 1, overflow: TextOverflow.ellipsis`
                        // aggiunti alle due MonoLabel.
                      ],
                    ),
                  ),
                ],
              ),
```

`_BestJumpRow` (994-1000) — stessa Row `spaceBetween` senza flex:

```dart
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: MonoLabel(
            'Best jump · #$index · $hm',
            color: colors.textTertiary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (pbLabel != null) ...[
          const SizedBox(width: 8),
          Flexible(
            child: MonoLabel(
              pbLabel!,
              color: colors.signal,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ],
    );
```

`_ConditionsRow` (1354-1398) — A107:

```dart
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ConditionCell(colors: colors, label: 'Wind'),
                const SizedBox(width: 18),
                _ConditionCell(colors: colors, label: 'Gust'),
                const SizedBox(width: 18),
                _ConditionCell(colors: colors, label: 'Dir'),
                const SizedBox(width: 18),
                _ConditionCell(colors: colors, label: 'Air'),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              gearText,
              textAlign: TextAlign.right,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'IBMPlexMono',
                fontWeight: FontWeight.w400,
                fontSize: 9,
                height: 1.4,
                color: colors.textMuted,
              ),
            ),
          ),
        ],
      ),
```

`_PublishSection` — A23 e N89. Costanti accanto a `_kVisibilityLabels` (1444):

```dart
const List<String> _kVisibilityValues = ['private', 'followers', 'public'];
const List<String> _kVisibilityLabels = ['Privata', 'Follower', 'Pubblica'];

/// A23: una sessione mai pubblicata ha `visibility: 'private'` solo per il
/// default di colonna (`Sessions.visibility`), non per una scelta
/// dell'utente. Preselezionare "Privata" faceva pubblicare sessioni che
/// consumano banda e quota ma non compaiono né in feed né in classifica
/// (RLS). Il default di prodotto è "Follower": condivide, resta ristretto.
const int kPublishDefaultVisibilityIndex = 1;

/// Didascalia sotto il selettore: dice cosa vede chi, per ciascuna opzione.
const List<String> kVisibilityCaptions = [
  'Privata: solo tu. Non compare nel feed né in classifica.',
  'Follower: la vedono i rider che ti seguono.',
  'Pubblica: la vedono tutti e conta per la classifica dello spot.',
];
```

`_PublishSectionState` (1472-1545), sopra la versione uscita da E4.6:

```dart
  @override
  void initState() {
    super.initState();
    final bool neverPublished = widget.syncStatus == 'local';
    _segmentIndex = (neverPublished && widget.visibility == 'private')
        ? kPublishDefaultVisibilityIndex
        : _indexForVisibility(widget.visibility);
  }
```

`_publish` prende il `catch` mancante (N89) — il `finally` di E4.6 resta:

```dart
    setState(() => _submitting = true);
    try {
      final bool signedIn = await ensureSignedIn(context, ref);
      if (!signedIn || !mounted) return;

      final SyncService? sync = ref.read(syncServiceProvider);
      if (sync == null) return;

      await sync.publishSession(widget.sessionId, _kVisibilityValues[_segmentIndex]);
    } catch (e, st) {
      // N89: la transazione Drift + enqueue outbox può fallire (DB
      // bloccato/corrotto). Prima l'eccezione diventava un errore async non
      // gestito e il bottone tornava com'era, come se nulla fosse.
      KiteLog.w('session-detail', 'publishSession fallita', error: e, stackTrace: st);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Pubblicazione non riuscita. Riprova.',
              style: KiteText.note(color: widget.colors.textPrimary),
            ),
            backgroundColor: widget.colors.bgRaised,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
```

e la didascalia sotto il selettore, nella `build` di E4.6:

```dart
        KiteSegmentedControl(
          key: const ValueKey('publish-visibility-control'),
          colors: colors,
          labels: _kVisibilityLabels,
          selectedIndex: _segmentIndex,
          onChanged: neverPublished
              ? (int i) => setState(() => _segmentIndex = i)
              : (int i) => _changeVisibility(i),
        ),
        const SizedBox(height: 8),
        Text(
          kVisibilityCaptions[_segmentIndex],
          style: KiteText.note(color: colors.textTertiary),
        ),
        const SizedBox(height: 12),
```

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/track_geometry_test.dart test/ui/session_detail_test.dart test/ui/home_test.dart` → verdi. `flutter test` → verde. `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/ui/foundation/track_geometry.dart lib/ui/screens/session/session_detail_screen.dart lib/ui/screens/home/home_screen.dart test/ui/track_geometry_test.dart test/ui/session_detail_test.dart
git commit -m "fix(session): foglio salti scrollabile, publish con default onesto e catch, righe senza overflow, mappe fuori dal repaint di scroll (A21, A23, N89, A77, A107, N254)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E6.11: Jump replay — trasporto onesto (play/pausa, rate, share), stati con uscita, numerale e slider accessibili, Reduce Motion, tick senza rebuild globale

**Chiude:** A104, A105, A106, N70, N279, N289, N283, N255
**Files:**
- Create: `lib/ui/screens/session/jump_stats.dart`
- Create: `test/ui/jump_stats_test.dart`
- Modify: `lib/ui/screens/session/jump_replay_screen.dart:62-143` (stato/controller), `:145-252` (tick, scrub, play/pausa, haptic), `:264-303` (`build`, stati con Close), `:305-467` (`_buildBody`: stats memoizzate + `ListenableBuilder`), `:508-526` (`_StatusMessage`), `:528-575` (`_TopBar`), `:578-617` (`_ChromeButton`), `:624-673` (`_NumeralBlock`), `:1040-1148` (`_ScrubAndTransport`), `:1193-1240` (`_ScrubTrack`), `:1005-1025` (`_paintLabel`, cache etichette asse)
- Test: `test/ui/jump_replay_test.dart`
**Interfaces:**
- Consumes: `_AltitudeArcPainter({..., required double textScale})` e `_paintLabel` a `fontSize: 9 * textScale` (E6.3); `KiteSegmentedControl` (`ui/foundation/widgets/kite_chips.dart`); `usePhoneSurface`, `useTextScale`, `expectNoOverflow` (E6.1); `KiteLog.w` (E0.7) per il `catch` dell'haptic; `SessionListItem`, `sessionsStreamProvider`, `sessionDetailProvider`.
- Produces: `lib/ui/screens/session/jump_stats.dart` → `double? previousBestExcludingJump(List<SessionListItem> allSessions, String sessionId, Jump thisJump)`, `double? popSpeedKtAt(List<TrackPoint> track, int tTakeoffMs)` (le due funzioni oggi private nello screen, ora testabili); chiavi widget `Key('jumpReplayPlayButton')`, `Key('jumpReplayRateControl')`, `Key('jumpReplayCloseButton')`; label semantiche `'Play'`/`'Pause'`; `_ChromeButton({..., required VoidCallback? onTap})` (null = disabilitato, `Semantics(enabled: false)`).

Nota su A106: qui si chiude solo il bottone Share del replay, che è l'unico caso nei file di questo task; gli altri tre siti citati nell'evidenza (filtro History, `CHANGE ›` della leaderboard, azioni Coach) appartengono ad altri task/epic e non vengono toccati. La chiusura scelta è quella minima e onesta — il bottone resta visibile ma disabilitato, con `Semantics(enabled: false)`: l'export dell'arco è una feature premium di fase 3 e fingerla con un handler vuoto è esattamente il difetto.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/jump_stats_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/session_providers.dart';
import 'package:kite/domain/jump.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/domain/track_point.dart';
import 'package:kite/metrics/speed_stats.dart';
import 'package:kite/ui/screens/session/jump_stats.dart';

Jump _jump({required int tMs, required double h}) =>
    Jump(tTakeoffMs: tMs, airtimeMs: 2000, heightM: h, landingPeakG: 1.8);

SessionListItem _session(String id, List<Jump> jumps) => SessionListItem(
  id: id,
  sport: Sport.wing,
  startedAt: DateTime(2026, 1, 1),
  durationS: 600,
  spotName: null,
  metrics: SessionMetrics(
    speed: const SpeedStats(maxSpeedMs: 0, avgMovingSpeedMs: 0, distanceM: 0, movingTimeS: 0),
    jumps: jumps,
    maneuvers: const [],
    foil: null,
    issues: const [],
  ),
  visibility: 'private',
  syncStatus: 'local',
  publishedAt: null,
);

void main() {
  test('previousBestExcludingJump esclude solo il salto indicato, non tutta la sua sessione', () {
    final Jump target = _jump(tMs: 1000, h: 9.0);
    final List<SessionListItem> sessions = [
      _session('s1', [target, _jump(tMs: 5000, h: 8.5)]),
      _session('s2', [_jump(tMs: 1000, h: 7.0)]),
    ];
    expect(previousBestExcludingJump(sessions, 's1', target), 8.5);
  });

  test('previousBestExcludingJump → null quando non esiste nessun altro salto', () {
    final Jump target = _jump(tMs: 1000, h: 9.0);
    expect(previousBestExcludingJump([_session('s1', [target])], 's1', target), isNull);
  });

  test('popSpeedKtAt usa il punto più vicino al decollo e null su traccia vuota', () {
    final List<TrackPoint> track = [
      for (int i = 0; i < 1000; i++)
        TrackPoint(tMs: i * 1000, lat: 45, lon: 12, speedMs: i.toDouble()),
    ];
    // 10.400 ms → punto 10 (10 m/s) = 19.44 kt.
    expect(popSpeedKtAt(track, 10400)!, closeTo(19.438, 0.01));
    expect(popSpeedKtAt(const [], 10400), isNull);
  });
}
```

`test/ui/jump_replay_test.dart` — sostituisci `_useTallSurface` con l'harness (`import 'harness/phone.dart';`, `usePhoneSurface(tester, logical: const Size(402, 1400), dpr: 1.0)`), aggiungi `import 'package:flutter/semantics.dart';` e i test:

```dart
  testWidgets('A104: scrub durante l\'entrance prende subito il comando dell\'arco', (tester) async {
    usePhoneSurface(tester, logical: const Size(402, 1400), dpr: 1.0);
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
    // Solo 400ms: l'entrance (1400ms) è ancora in corso.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.drag(find.byKey(const Key('jumpReplayScrubTrack')), const Offset(-400, 0));
    await tester.pump();

    final Finder elapsed = find.byKey(const Key('jumpReplayElapsedLabel'));
    expect(tester.widget<Text>(elapsed).data, '0.00 S');

    // L'arco NON continua per conto suo fino a fine entrance.
    await tester.pump(const Duration(milliseconds: 1200));
    expect(tester.widget<Text>(elapsed).data, '0.00 S');

    await tester.pumpAndSettle();
    await _settle(tester);
  });

  testWidgets('A105: il pulsante mette in pausa e i rate sono un controllo separato', (tester) async {
    usePhoneSurface(tester, logical: const Size(402, 1400), dpr: 1.0);
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
    await tester.pumpAndSettle();

    final Finder play = find.byKey(const Key('jumpReplayPlayButton'));
    final Finder rates = find.byKey(const Key('jumpReplayRateControl'));
    final Finder elapsed = find.byKey(const Key('jumpReplayElapsedLabel'));

    expect(tester.widget<KiteSegmentedControl>(rates).selectedIndex, 0); // 0.25×
    expect(find.text('▶ PLAY'), findsOneWidget);

    await tester.tap(play);
    await tester.pump();
    expect(find.text('❚❚ PAUSA'), findsOneWidget);

    // 2940ms di airtime a 0.25× = 11760ms totali: a metà siamo all'apice.
    await tester.pump(const Duration(milliseconds: 5880));
    expect(tester.widget<Text>(elapsed).data, '1.47 S');

    // Secondo tap = PAUSA (prima ripartiva al rate successivo).
    await tester.tap(play);
    await tester.pump();
    expect(find.text('▶ PLAY'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 3000));
    expect(tester.widget<Text>(elapsed).data, '1.47 S');

    // Il rate si sceglie, non si cicla: resta quello selezionato.
    await tester.tap(find.text('1×'));
    await tester.pump();
    expect(tester.widget<KiteSegmentedControl>(rates).selectedIndex, 2);

    await tester.pumpAndSettle();
    await _settle(tester);
  });

  testWidgets('A106: Share è disabilitato, non un handler vuoto che finge', (tester) async {
    usePhoneSurface(tester, logical: const Size(402, 1400), dpr: 1.0);
    final SemanticsHandle handle = tester.ensureSemantics();
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.bySemanticsLabel('Share')),
      matchesSemantics(label: 'Share', isButton: true, hasEnabledState: true, isEnabled: false),
    );
    handle.dispose();
    await _settle(tester);
  });

  testWidgets('N70: "Jump not found." ha comunque un Close', (tester) async {
    usePhoneSurface(tester, logical: const Size(402, 1400), dpr: 1.0);
    final SemanticsHandle handle = tester.ensureSemantics();
    await seedDevDataIfEmpty(db);
    // dev-seed-wing-pb ha 1 salto: l'indice 7 non esiste.
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 7));
    await tester.pumpAndSettle();

    expect(find.text('Jump not found.'), findsOneWidget);
    expect(find.byKey(const Key('jumpReplayCloseButton')), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Close')),
      matchesSemantics(label: 'Close', isButton: true, hasEnabledState: true, isEnabled: true, hasTapAction: true),
    );
    handle.dispose();
    await _settle(tester);
  });

  testWidgets('N279: numerale a due cifre con 1.6× resta intero, nessun overflow', (tester) async {
    usePhoneSurface(tester, logical: kSmallPhoneLogicalSize, dpr: 2.0);
    useTextScale(tester, 1.6);
    await db.sessionDao.insertFullSession(
      summary: SessionSummary(
        id: 'big-jump',
        sport: Sport.kite,
        startedAt: DateTime(2026, 1, 1, 10),
        durationS: 600,
      ),
      metrics: const SessionMetrics(
        speed: SpeedStats(maxSpeedMs: 0, avgMovingSpeedMs: 0, distanceM: 0, movingTimeS: 0),
        jumps: [Jump(tTakeoffMs: 1000, airtimeMs: 3200, heightM: 12.40, landingPeakG: 1.8)],
        maneuvers: [],
        foil: null,
        issues: [],
      ),
      cleanedTrack: const [],
      spotName: 'Big Air Spot',
    );
    await tester.pumpWidget(_appWith(db, 'big-jump', 0));
    await tester.pumpAndSettle();

    expect(find.text('12.40'), findsOneWidget);
    expectNoOverflow(tester);
    await _settle(tester);
  });

  testWidgets('N289: con Reduce Motion il valore finale è già lì al primo frame', (tester) async {
    usePhoneSurface(tester, logical: const Size(402, 1400), dpr: 1.0);
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [kiteDbProvider.overrideWithValue(db)],
        child: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            theme: kiteDarkTheme,
            home: const JumpReplayScreen(sessionId: 'dev-seed-wing-pb', jumpIndex: 0),
          ),
        ),
      ),
    );
    // Un solo pump dopo la risoluzione del provider: nessun count-up.
    await tester.pump();
    await tester.pump();

    expect(find.text('8.42'), findsOneWidget);
    expect(find.text('0.00'), findsNothing);
    await tester.pumpAndSettle();
    await _settle(tester);
  });

  testWidgets('N283: lo scrub è un vero slider VoiceOver (value + increase/decrease)', (tester) async {
    usePhoneSurface(tester, logical: const Size(402, 1400), dpr: 1.0);
    final SemanticsHandle handle = tester.ensureSemantics();
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
    await tester.pumpAndSettle();

    final SemanticsNode node = tester.getSemantics(find.bySemanticsLabel('Scrub jump replay'));
    expect(node.value, '2.94 s di 2.94 s');

    tester.binding.pipelineOwner.semanticsOwner!.performAction(node.id, SemanticsAction.decrease);
    await tester.pumpAndSettle();

    // 1/30 di 2.94 s indietro.
    expect(tester.widget<Text>(find.byKey(const Key('jumpReplayElapsedLabel'))).data, '2.84 S');
    handle.dispose();
    await _settle(tester);
  });

  testWidgets('N255: i tick di animazione non riscandiscono le sessioni', (tester) async {
    usePhoneSurface(tester, logical: const Size(402, 1400), dpr: 1.0);
    await seedDevDataIfEmpty(db);
    // Archivio sintetico ma realistico (200 sessioni × 5 salti): la
    // scansione di `previousBestExcludingJump` deve girare una volta sola.
    final _CountingSessions counting = _CountingSessions([
      for (int s = 0; s < 200; s++)
        SessionListItem(
          id: 'archive-$s',
          sport: Sport.wing,
          startedAt: DateTime(2026, 1, 1).add(Duration(days: s)),
          durationS: 3600,
          spotName: null,
          metrics: SessionMetrics(
            speed: const SpeedStats(maxSpeedMs: 0, avgMovingSpeedMs: 0, distanceM: 0, movingTimeS: 0),
            jumps: [
              for (int j = 0; j < 5; j++)
                Jump(tTakeoffMs: j * 60000, airtimeMs: 2000, heightM: 5.0 + j * 0.1, landingPeakG: 1.8),
            ],
            maneuvers: const [],
            foil: null,
            issues: const [],
          ),
          visibility: 'private',
          syncStatus: 'local',
          publishedAt: null,
        ),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          kiteDbProvider.overrideWithValue(db),
          sessionsStreamProvider.overrideWith((Ref ref) => Stream<List<SessionListItem>>.value(counting)),
        ],
        child: MaterialApp(
          theme: kiteDarkTheme,
          home: const JumpReplayScreen(sessionId: 'dev-seed-wing-pb', jumpIndex: 0),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final int afterLoad = counting.reads;
    expect(afterLoad, greaterThan(0), reason: 'le stats derivate girano almeno una volta');

    // 30 frame di scrub: nessuna nuova scansione dell\'archivio.
    for (int i = 0; i < 30; i++) {
      await tester.drag(find.byKey(const Key('jumpReplayScrubTrack')), const Offset(-4, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(counting.reads, afterLoad);

    await tester.pumpAndSettle();
    await _settle(tester);
  });
```

con la lista che conta, in fondo al file:

```dart
/// Lista che conta gli accessi per elemento: se le stats derivate
/// (`previousBestExcludingJump`) venissero ricalcolate a ogni tick, questo
/// contatore crescerebbe a ogni frame (N255).
class _CountingSessions extends ListBase<SessionListItem> {
  _CountingSessions(this._inner);

  final List<SessionListItem> _inner;
  int reads = 0;

  @override
  int get length => _inner.length;

  @override
  set length(int value) => throw UnsupportedError('read-only');

  @override
  SessionListItem operator [](int index) {
    reads++;
    return _inner[index];
  }

  @override
  void operator []=(int index, SessionListItem value) => throw UnsupportedError('read-only');
}
```

(in testa al file di test: `import 'dart:collection';`, `import 'package:flutter_riverpod/flutter_riverpod.dart';` per `Ref`, `import 'package:kite/data/session_providers.dart';`, `import 'package:kite/ui/foundation/widgets/kite_chips.dart';`.)

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/jump_stats_test.dart test/ui/jump_replay_test.dart` → il primo non compila (`Target of URI doesn't exist: 'package:kite/ui/screens/session/jump_stats.dart'`); A104: `Expected: '0.00 S' Actual: '1.32 S'` (l'entrance riprende il comando); A105: `Found 0 widgets with key [<'jumpReplayPlayButton'>]`; A106: `matchesSemantics` fallisce (`isEnabled: true`); N70: `Found 0 widgets with key [<'jumpReplayCloseButton'>]`; N279: `A RenderFlex overflowed` / numerale troncato; N289: trova un valore intermedio invece di `8.42`; N283: `node.value` è `''`; N255: il contatore cresce di ~30×N.

- [ ] **Step 3: Implementazione minima**

`lib/ui/screens/session/jump_stats.dart` — le due funzioni pure escono dallo screen (erano `_previousBestExcludingThisJump` :477-490 e `_popSpeedKt` :496-504) così si calcolano una volta sola e si testano da sole:

```dart
/// Statistiche derivate del Jump replay, estratte dallo screen (N255): sono
/// scansioni O(sessioni × salti) e O(log N) sulla traccia, da eseguire una
/// volta per dato — mai a ogni frame di animazione.
library;

import '../../../data/session_providers.dart';
import '../../../domain/jump.dart';
import '../../../domain/track_point.dart';
import '../../foundation/format.dart';
import '../../foundation/track_geometry.dart';

/// Miglior altezza fra tutti gli *altri* salti, inclusi quelli della stessa
/// sessione. Identifica "questo salto" con (sessionId, tTakeoffMs) perché
/// [Jump] non ha un id proprio. `null` se non esiste nessun altro salto.
double? previousBestExcludingJump(
  List<SessionListItem> allSessions,
  String sessionId,
  Jump thisJump,
) {
  double? best;
  for (final SessionListItem s in allSessions) {
    for (final Jump j in s.metrics.jumps) {
      if (s.id == sessionId && j.tTakeoffMs == thisJump.tTakeoffMs) continue;
      if (best == null || j.heightM > best) best = j.heightM;
    }
  }
  return best;
}

/// Velocità (kt) al punto di traccia più vicino a [tTakeoffMs] — ricerca
/// binaria invece del `reduce` lineare di prima. `null` su traccia vuota,
/// così il chiamante omette la tile invece di mostrare un valore inventato.
double? popSpeedKtAt(List<TrackPoint> track, int tTakeoffMs) {
  final int i = nearestTrackIndex(track, tTakeoffMs);
  return i < 0 ? null : track[i].speedMs * kMsToKt;
}
```

`jump_replay_screen.dart` — stato (62-143). `_scrubProgress`/`_rateIndex` diventano notifier, così i tick non passano più da `setState`:

```dart
  /// 0..1 dell'airtime. `ValueNotifier` e non `setState`: i tick devono
  /// ridisegnare solo numerale, arco e riga di trasporto (N255).
  final ValueNotifier<double> _scrub = ValueNotifier<double>(1.0);
  final ValueNotifier<bool> _playing = ValueNotifier<bool>(false);
  final ValueNotifier<int> _rate = ValueNotifier<int>(0);

  late final Listenable _stage = Listenable.merge([_entrance, _pbSweep, _scrub]);
  late final Listenable _transport = Listenable.merge([_scrub, _playing, _rate]);

  /// N289 — `MediaQuery.disableAnimationsOf` / `accessibleNavigationOf`,
  /// letti in [didChangeDependencies] (in `initState` il context non ha
  /// ancora un MediaQuery).
  bool _reduceMotion = false;
  bool _suppressHaptics = false;
  bool _entranceStarted = false;
```

`initState` perde `..addListener(_onTick)` su entrambi i controller e `_entrance.forward()` (riga 125); `_onTick` (145-147) sparisce. `dispose` aggiunge `_scrub.dispose(); _playing.dispose(); _rate.dispose();`.

```dart
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _suppressHaptics = _reduceMotion || MediaQuery.accessibleNavigationOf(context);
    if (_entranceStarted) return;
    _entranceStarted = true;
    if (_reduceMotion) {
      // Nessuna riproduzione automatica: valore finale subito (impostare
      // `value` porta il controller in stato `completed`, quindi tutti i
      // getter sotto passano già dal ramo "settled").
      _entrance.value = 1.0;
    } else {
      _entrance.forward();
    }
  }
```

`_maybeStartPbSweep` e il fallback in `_buildBody` rispettano lo stesso flag (e restano fuori dal frame corrente, mai un `value =` durante la build):

```dart
  void _startPbSweep() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_reduceMotion) {
        _pbSweep.value = 1.0;
      } else {
        _pbSweep.forward();
      }
    });
  }

  void _maybeStartPbSweep(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_pbSweepStarted && _isPbCache) {
      _pbSweepStarted = true;
      _startPbSweep();
    }
  }
```

Getter e comandi (176-252):

```dart
  double get _waterLineProgress => _entrance.isCompleted ? 1.0 : _waterLine.value;
  double get _revealProgress => _entrance.isCompleted ? _scrub.value : _arcReveal.value;
  double get _bandOpacity => _entrance.isCompleted ? 1.0 : _bandFade.value;
  double get _gradeOpacity => _entrance.isCompleted ? 1.0 : _gradeFade.value;

  /// A104: scrub e play devono prendere immediatamente il comando dell'arco.
  /// Prima, nei primi 1400ms, `_revealProgress` restava sul ramo entrance:
  /// la manopola andava a 0 ma l'arco continuava la traccia automatica e poi
  /// saltava indietro alla fine dell'entrance.
  void _finishEntrance() {
    if (!_entrance.isCompleted) {
      _entrance.stop();
      _entrance.value = 1.0;
    }
  }

  void _stopPlayback() {
    _playback?.stop();
    _playing.value = false;
  }

  void _setScrub(double value) {
    _finishEntrance();
    _stopPlayback();
    final double clamped = value.clamp(0.0, 1.0);
    if (_crossesApex(_scrub.value, clamped)) _fireApexHaptic();
    _scrub.value = clamped;
  }

  void _step(double delta) => _setScrub(_scrub.value + delta);

  /// A105: play ↔ pausa. Il rate non si cicla più a ogni tap — è un
  /// controllo separato (`_rate`) e la label del bottone dice cosa fa il
  /// prossimo tocco, non quale velocità verrà usata dopo.
  void _togglePlayPause(int airtimeMs) {
    _finishEntrance();
    final AnimationController? current = _playback;
    if (current != null && current.isAnimating) {
      _stopPlayback();
      return;
    }
    _startPlayback(airtimeMs);
  }

  void _startPlayback(int airtimeMs) {
    final double rate = _playRates[_rate.value];
    final double startFrom = _scrub.value >= 0.999 ? 0.0 : _scrub.value;
    final int remainingMs = (airtimeMs * (1 - startFrom) / rate).round();

    _playback?.dispose();
    _hapticFiredThisPlay = false;
    final AnimationController controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: remainingMs.clamp(1, 1 << 30)),
    );
    controller.addListener(() {
      final double t = startFrom + (1 - startFrom) * controller.value;
      if (!_hapticFiredThisPlay && t >= 0.5) {
        _hapticFiredThisPlay = true;
        _fireApexHaptic();
      }
      _scrub.value = t.clamp(0.0, 1.0);
    });
    controller.addStatusListener((AnimationStatus status) {
      if (status == AnimationStatus.completed) _playing.value = false;
    });
    _playback = controller;
    _scrub.value = startFrom;
    _playing.value = true;
    controller.forward();
  }

  /// N289: con Reduce Motion / VoiceOver attivi niente tick aptico.
  void _fireApexHaptic() {
    if (_suppressHaptics) return;
    try {
      HapticFeedback.lightImpact();
    } catch (e, st) {
      KiteLog.w('jump-replay', 'haptic non disponibile', error: e, stackTrace: st);
    }
  }
```

(`_rateLabel` :247-252 sparisce; import nuovi: `'../../../core/kite_log.dart'`, `'../../foundation/widgets/kite_chips.dart'`, `'jump_stats.dart'`.)

`build` (264-303) — N70: ogni stato riceve il Close.

```dart
        child: detailAsync.when(
          loading: () => Center(child: CircularProgressIndicator(color: colors.signal)),
          error: (Object error, StackTrace stack) => _StatusMessage(
            colors: colors,
            message: 'Could not load this jump.',
            onClose: () => _close(context),
          ),
          data: (SessionDetail? detail) {
            if (detail == null) {
              return _StatusMessage(
                colors: colors,
                message: 'Session not found.',
                onClose: () => _close(context),
              );
            }
            final List<Jump> jumps = detail.metrics.jumps;
            if (widget.jumpIndex < 0 || widget.jumpIndex >= jumps.length) {
              return _StatusMessage(
                colors: colors,
                message: 'Jump not found.',
                onClose: () => _close(context),
              );
            }
            return _buildBody(context, colors, detail, jumps, allSessions);
          },
        ),
```

`_buildBody` (305-467) — stats memoizzate (N255) e tre sole isole animate:

```dart
  /// Chiavi del memo: se non cambiano né l'archivio né il salto, le stats
  /// derivate non si ricalcolano (N255).
  List<SessionListItem>? _statsSessions;
  Jump? _statsJump;
  double? _previousBest;
  double? _popSpeedKt;

  void _ensureDerivedStats(SessionDetail detail, Jump jump, List<SessionListItem> allSessions) {
    if (identical(_statsSessions, allSessions) && identical(_statsJump, jump)) return;
    _statsSessions = allSessions;
    _statsJump = jump;
    _previousBest = previousBestExcludingJump(allSessions, widget.sessionId, jump);
    _popSpeedKt = popSpeedKtAt(detail.track, jump.tTakeoffMs);
  }

  Widget _buildBody(
    BuildContext context,
    KiteColors colors,
    SessionDetail detail,
    List<Jump> jumps,
    List<SessionListItem> allSessions,
  ) {
    final Jump jump = jumps[widget.jumpIndex];
    final double airtimeS = jump.airtimeMs / 1000;
    final JumpGrade grade = gradeForLandingG(jump.landingPeakG);
    final bool isGradeC = grade == JumpGrade.c;
    final double textScale = MediaQuery.textScalerOf(context).scale(1);

    _ensureDerivedStats(detail, jump, allSessions);
    final double? previousBest = _previousBest;
    final bool isPb = previousBest == null || jump.heightM > previousBest;

    _isPbCache = isPb;
    if (isPb && _entrance.isCompleted && !_pbSweepStarted) {
      _pbSweepStarted = true;
      _startPbSweep();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: _TopBar(
            colors: colors,
            current: widget.jumpIndex + 1,
            total: jumps.length,
            onClose: () => _close(context),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 30, 20, 0),
                  child: ListenableBuilder(
                    listenable: _stage,
                    builder: (BuildContext context, Widget? _) {
                      // N279: niente più `Stack(clipBehavior: Clip.hardEdge)`
                      // attorno al numerale (clippava le cifre esterne senza
                      // alcun errore visibile); il clip serve solo alla
                      // sweep PB, che ora è l'unica cosa dentro un ClipRect.
                      return Stack(
                        children: [
                          _NumeralBlock(
                            colors: colors,
                            heightM: jump.heightM,
                            revealValueT: _entrance.isCompleted ? 1.0 : _arcReveal.value,
                            previousBest: previousBest,
                            isPb: isPb,
                            pbStrikeOpacity: _pbFadeStrike.value,
                            pbLabelOpacity: _pbLabelType.value,
                          ),
                          Positioned.fill(
                            child: ClipRect(
                              child: IgnorePointer(
                                child: CustomPaint(
                                  painter: _PbSweepPainter(
                                    progress: _pbSweepLine.value,
                                    color: colors.signal,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 34),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(color: colors.hairlineSubtle),
                        bottom: BorderSide(color: colors.hairlineSubtle),
                      ),
                    ),
                    child: SizedBox(
                      height: 230,
                      width: double.infinity,
                      child: RepaintBoundary(
                        child: ListenableBuilder(
                          listenable: _stage,
                          builder: (BuildContext context, Widget? _) => CustomPaint(
                            painter: _AltitudeArcPainter(
                              heightM: jump.heightM,
                              airtimeS: airtimeS,
                              waterLineProgress: _waterLineProgress,
                              revealProgress: _revealProgress,
                              bandOpacity: _bandOpacity,
                              spikeOpacity: isGradeC ? _gradeOpacity : 0,
                              isGradeC: isGradeC,
                              signal: colors.signal,
                              measure: colors.measure,
                              ok: colors.ok,
                              alert: colors.alert,
                              textMuted: colors.textMuted,
                              gridStrong: colors.hairlineStrong,
                              gridSoft: colors.hairlineSubtle,
                              chartBg: colors.bgInk,
                              textScale: textScale,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                  child: ListenableBuilder(
                    listenable: _transport,
                    builder: (BuildContext context, Widget? _) => _ScrubAndTransport(
                      colors: colors,
                      progress: _scrub.value,
                      airtimeS: airtimeS,
                      isPlaying: _playing.value,
                      rateIndex: _rate.value,
                      onScrub: _setScrub,
                      onStepBack: () => _step(-_stepFraction),
                      onStepForward: () => _step(_stepFraction),
                      onPlayPause: () => _togglePlayPause(jump.airtimeMs),
                      onRateChanged: (int i) => _rate.value = i,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                  child: ListenableBuilder(
                    listenable: _entrance,
                    builder: (BuildContext context, Widget? _) => _MiniStatsRow(
                      colors: colors,
                      airtimeS: airtimeS,
                      popSpeedKt: _popSpeedKt,
                      landingPeakG: jump.landingPeakG,
                      grade: grade,
                      gradeOpacity: _gradeOpacity,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  child: Text(
                    'Altitude reconstructed from GPS + accelerometer fusion. '
                    'Shaded band = ±0.2 m tolerance.',
                    style: KiteText.note(color: colors.textTertiary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
```

Le due funzioni private `_previousBestExcludingThisJump` (477-490) e `_popSpeedKt` (496-504) vengono cancellate dallo screen (ora vivono in `jump_stats.dart`).

`_StatusMessage` (508-526) — N70:

```dart
class _StatusMessage extends StatelessWidget {
  const _StatusMessage({required this.colors, required this.message, required this.onClose});

  final KiteColors colors;
  final String message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Row(
            children: [
              _ChromeButton(
                key: const Key('jumpReplayCloseButton'),
                colors: colors,
                semanticLabel: 'Close',
                onTap: onClose,
                child: KiteIcon.close(color: colors.textSecondary, size: 15),
              ),
            ],
          ),
        ),
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(KiteSpacing.s5),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: KiteText.note(color: colors.textTertiary),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
```

`_TopBar` (528-575) — stessa key sul Close e Share disabilitato (A106):

```dart
        _ChromeButton(
          key: const Key('jumpReplayCloseButton'),
          colors: colors,
          semanticLabel: 'Close',
          onTap: onClose,
          child: KiteIcon.close(color: colors.textSecondary, size: 15),
        ),
        // ... titolo invariato ...
        _ChromeButton(
          colors: colors,
          semanticLabel: 'Share',
          // A106: non esiste ancora nessun export del replay (share_plus non
          // è in pubspec e le metriche pubblicate non includono la traccia).
          // Un handler vuoto sotto un `Semantics(button: true)` abilitato è
          // un'affordance che mente: qui il bottone resta visibile ma
          // disabilitato finché l'export non è reale (fase 3 premium).
          onTap: null,
          child: KiteIcon.share(color: colors.textSecondary, size: 15),
        ),
```

`_ChromeButton` (578-617):

```dart
class _ChromeButton extends StatelessWidget {
  const _ChromeButton({
    super.key,
    required this.colors,
    required this.semanticLabel,
    required this.onTap,
    required this.child,
  });

  final KiteColors colors;
  final String semanticLabel;

  /// `null` = disabilitato: nessuna azione semantica, opacità ridotta.
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      excludeSemantics: true,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.35,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border.all(color: colors.hairlineStrong),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
```

`_NumeralBlock` (624-673) — N279:

```dart
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.center,
            child: Text(
              displayed.toStringAsFixed(2),
              textAlign: TextAlign.center,
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'IBMPlexMono',
                fontWeight: FontWeight.w600,
                fontSize: 90,
                height: 0.82,
                letterSpacing: -0.055 * 90,
                color: colors.signal,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        // ... resto invariato ...
```

`_AltitudeArcPainter._paintLabel` (1005-1025) — cache delle sole etichette d'asse, che hanno colore costante (`textMuted`); POP/LAND/APEX hanno alpha animato e restano non cacheate:

```dart
  final Map<String, TextPainter> _axisLabelCache = <String, TextPainter>{};

  void _paintLabel(
    Canvas canvas,
    String text,
    Offset at,
    Color color, {
    bool center = false,
    bool cacheable = false,
  }) {
    final String key = '$text|${color.toARGB32()}|$textScale';
    TextPainter? tp = cacheable ? _axisLabelCache[key] : null;
    if (tp == null) {
      tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: 'IBMPlexMono',
            fontSize: 9 * textScale,
            letterSpacing: 1,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      if (cacheable) _axisLabelCache[key] = tp;
    }
    tp.paint(canvas, center ? Offset(at.dx - tp.width / 2, at.dy) : at);
  }
```

(le tre chiamate degli assi — `'$axisMaxM M'`, `'${axisMaxM/2} M'`, `'0'` — passano `cacheable: true`; il costruttore del painter perde `const`.)

`_ScrubAndTransport` (1040-1148) — A105 + N283:

```dart
class _ScrubAndTransport extends StatelessWidget {
  const _ScrubAndTransport({
    required this.colors,
    required this.progress,
    required this.airtimeS,
    required this.isPlaying,
    required this.rateIndex,
    required this.onScrub,
    required this.onStepBack,
    required this.onStepForward,
    required this.onPlayPause,
    required this.onRateChanged,
  });

  final KiteColors colors;
  final double progress;
  final double airtimeS;
  final bool isPlaying;
  final int rateIndex;
  final ValueChanged<double> onScrub;
  final VoidCallback onStepBack;
  final VoidCallback onStepForward;
  final VoidCallback onPlayPause;
  final ValueChanged<int> onRateChanged;

  @override
  Widget build(BuildContext context) {
    final double p = progress.clamp(0.0, 1.0);
    final double elapsedS = airtimeS * p;
    final double apexS = airtimeS / 2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ScrubTrack(colors: colors, progress: p, airtimeS: airtimeS, onScrub: onScrub),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('${elapsedS.toStringAsFixed(2)} S',
                key: const Key('jumpReplayElapsedLabel'), style: _timeStyle(colors.textTertiary)),
            Text('${apexS.toStringAsFixed(2)} S', style: _timeStyle(colors.textPrimary)),
            Text('${airtimeS.toStringAsFixed(2)} S', style: _timeStyle(colors.textTertiary)),
          ],
        ),
        const SizedBox(height: 14),
        // A105: la velocità si sceglie e resta visibile, non si cicla a ogni
        // tap sul play mostrando quella successiva.
        KiteSegmentedControl(
          key: const Key('jumpReplayRateControl'),
          colors: colors,
          labels: const ['0.25×', '0.5×', '1×'],
          selectedIndex: rateIndex,
          onChanged: onRateChanged,
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            _TransportButton(colors: colors, label: '◂◂', semanticLabel: 'Step back', onTap: onStepBack),
            const SizedBox(width: 10),
            Expanded(
              child: Semantics(
                button: true,
                label: isPlaying ? 'Pause' : 'Play',
                excludeSemantics: true,
                child: Material(
                  color: colors.signal,
                  borderRadius: BorderRadius.circular(KiteRadii.r1),
                  child: InkWell(
                    key: const Key('jumpReplayPlayButton'),
                    borderRadius: BorderRadius.circular(KiteRadii.r1),
                    onTap: onPlayPause,
                    child: SizedBox(
                      height: 54,
                      child: Center(
                        child: Text(
                          isPlaying ? '❚❚ PAUSA' : '▶ PLAY',
                          style: TextStyle(
                            fontFamily: 'IBMPlexMono',
                            fontWeight: FontWeight.w600,
                            fontSize: 11,
                            letterSpacing: 0.16 * 11,
                            color: colors.bgInk,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            _TransportButton(colors: colors, label: '▸▸', semanticLabel: 'Step forward', onTap: onStepForward),
          ],
        ),
      ],
    );
  }

  TextStyle _timeStyle(Color color) => TextStyle(
    fontFamily: 'IBMPlexMono',
    fontWeight: FontWeight.w400,
    fontSize: 9,
    color: color,
  );
}
```

`_ScrubTrack` (1193-1240) — N283: slider davvero regolabile.

```dart
class _ScrubTrack extends StatelessWidget {
  const _ScrubTrack({
    required this.colors,
    required this.progress,
    required this.airtimeS,
    required this.onScrub,
  });

  final KiteColors colors;
  final double progress;
  final double airtimeS;
  final ValueChanged<double> onScrub;

  /// Stesso passo dei bottoni ◂◂/▸▸ (1/30 dell'airtime).
  static const double _step = 1 / 30;

  String _valueLabel(double p) =>
      '${(airtimeS * p).toStringAsFixed(2)} s di ${airtimeS.toStringAsFixed(2)} s';

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final double width = constraints.maxWidth;

        void handle(Offset local) {
          if (width <= 0) return;
          onScrub((local.dx / width).clamp(0.0, 1.0));
        }

        final double left = math.max(0.0, width - 19) * progress;
        final double up = (progress + _step).clamp(0.0, 1.0);
        final double down = (progress - _step).clamp(0.0, 1.0);

        return Semantics(
          label: 'Scrub jump replay',
          slider: true,
          value: _valueLabel(progress),
          increasedValue: _valueLabel(up),
          decreasedValue: _valueLabel(down),
          onIncrease: () => onScrub(up),
          onDecrease: () => onScrub(down),
          child: GestureDetector(
            key: const Key('jumpReplayScrubTrack'),
            // ... corpo invariato ...
          ),
        );
      },
    );
  }
}
```

Infine, i due test preesistenti che dipendevano dal ciclo dei rate vanno riscritti (il comportamento è cambiato di proposito):

```dart
  testWidgets('playback runs to completion and pumpAndSettle terminates '
      '(no infinite tickers)', (tester) async {
    usePhoneSurface(tester, logical: const Size(402, 1400), dpr: 1.0);
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
    await tester.pumpAndSettle();

    await tester.tap(find.byWidgetPredicate((w) => w is Text && w.data == '◂◂'));
    await tester.pump();
    final Finder elapsed = find.byKey(const Key('jumpReplayElapsedLabel'));
    expect(tester.widget<Text>(elapsed).data, isNot('2.94 S'));

    await tester.tap(find.byKey(const Key('jumpReplayPlayButton')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(tester.widget<Text>(elapsed).data, '2.94 S');
    expect(find.text('▶ PLAY'), findsOneWidget); // tornato in pausa a fine corsa

    await _settle(tester);
  });

  testWidgets('il playback usa il rate selezionato nel controllo, non quello successivo', (
    tester,
  ) async {
    usePhoneSurface(tester, logical: const Size(402, 1400), dpr: 1.0);
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
    await tester.pumpAndSettle();

    expect(
      tester.widget<KiteSegmentedControl>(find.byKey(const Key('jumpReplayRateControl'))).selectedIndex,
      0,
    );

    await tester.tap(find.byKey(const Key('jumpReplayPlayButton')));
    await tester.pump();

    // 2940ms a 0.25× = 11760ms totali: metà corsa = apice, 1.47 S.
    await tester.pump(const Duration(milliseconds: 5880));
    expect(
      tester.widget<Text>(find.byKey(const Key('jumpReplayElapsedLabel'))).data,
      '1.47 S',
    );

    await tester.pumpAndSettle();
    await _settle(tester);
  });
```

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/jump_stats_test.dart test/ui/jump_replay_test.dart test/ui/session_detail_test.dart` → verdi. `flutter test` → verde. `flutter analyze` → 0.

- [ ] **Step 5: Commit**

```
git add lib/ui/screens/session/jump_stats.dart lib/ui/screens/session/jump_replay_screen.dart test/ui/jump_stats_test.dart test/ui/jump_replay_test.dart
git commit -m "fix(replay): scrub/play prendono il comando, play↔pausa con rate separato, share disabilitato, stati con Close, numerale e slider accessibili, Reduce Motion, tick senza rebuild globale (A104, A105, A106, N70, N279, N289, N283, N255)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E6.12: History — lista pigra a slivers, finestra SEASON senza overflow di mese, righe senza salti leggibili

**Chiude:** A65, A99, N288
**Files:**
- Modify: `lib/ui/foundation/format.dart:34-57` (doc + `monthsAgo`)
- Modify: `lib/ui/screens/history/history_screen.dart:86` (import), `:135-136` (`groups`/`entries`), `:156-258` (lista → `CustomScrollView`), `:308-316` (`_rangeFor` ramo `season`), `:361-381` (`_MonthGroup` + nuovo appiattimento), `:778-790` e `:825-900` (`_SessionRow`)
- Test: `test/ui/format_test.dart` (creato da E5.5, qui esteso), `test/ui/history_test.dart:22-28` (`_appWith` con override), `:203-225` (test opacità sostituito), nuovi test in coda
**Interfaces:**
- Consumes: `usePhoneSurface(WidgetTester)` / `kPhoneLogicalSize` (E6.1), `clockProvider` (`lib/data/providers.dart`, E6.1), `isPbHeight(double?, double?)` (`lib/ui/foundation/format.dart:71`), `_EmptyState({required KiteColors colors, required String text})` (E5.2), `Dismissible` con key `history-dismiss-<id>` e `confirmAndDeleteSession` (E4.8), `_SessionRow` già `ConsumerWidget` con `unitsProvider` (E4.3), `profileStatsProvider`/`ProfileStats.bestHeightM` (`session_providers.dart:339`)
- Produces: `sealed class _HistoryEntry` con `final class _MonthHeaderEntry` (`String label`) e `final class _SessionEntry` (`SessionListItem session`, `bool isFirstOfMonth`); `List<_HistoryEntry> _flattenGroups(List<_MonthGroup> groups)`; regola nuova per tutti i chiamanti di `monthsAgo`: il giorno viene clampato all'ultimo giorno del mese di destinazione (mai overflow nel mese successivo); `_SessionRow` non è più avvolta da `Opacity` (l'attenuazione al 55% resta solo sullo `SparkArc`) — E6.17 ci appoggia sopra la semantica.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/format_test.dart` (file creato da E5.5) — aggiungi in coda a `main()`:

```dart
  group('monthsAgo (A99)', () {
    test('clampa il giorno all\'ultimo giorno del mese di destinazione', () {
      // Senza clamp Dart normalizza DateTime(2026, 2, 31) in 2026-03-03.
      expect(monthsAgo(DateTime(2026, 8, 31), 6), DateTime(2026, 2, 28));
      expect(monthsAgo(DateTime(2026, 3, 31), 1), DateTime(2026, 2, 28));
      expect(monthsAgo(DateTime(2026, 10, 31), 1), DateTime(2026, 9, 30));
      // Anno bisestile: il 29 esiste davvero.
      expect(monthsAgo(DateTime(2024, 3, 31), 1), DateTime(2024, 2, 29));
      // Attraversa il cambio anno all'indietro.
      expect(monthsAgo(DateTime(2026, 1, 31), 2), DateTime(2025, 11, 30));
    });

    test('preserva giorno e orario quando il mese di destinazione è lungo abbastanza', () {
      expect(
        monthsAgo(DateTime(2026, 8, 15, 9, 30, 15), 6),
        DateTime(2026, 2, 15, 9, 30, 15),
      );
    });

    test('le due finestre di History restano ordinate e contigue', () {
      for (final DateTime now in [
        DateTime(2026, 8, 31, 10, 30),
        DateTime(2026, 3, 31),
        DateTime(2026, 10, 31),
        DateTime(2026, 5, 15, 18),
      ]) {
        final DateTime currentStart = monthsAgo(now, 6);
        final DateTime previousStart = monthsAgo(now, 12);
        expect(previousStart.isBefore(currentStart), isTrue);
        expect(currentStart.isBefore(now), isTrue);
        // La finestra precedente finisce esattamente dove inizia quella
        // corrente (previousEnd == currentStart in `_rangeFor`).
        expect(currentStart.difference(previousStart).inDays, greaterThan(178));
      }
    });
  });
```

`test/ui/history_test.dart` — sostituisci `_appWith` (righe 22-28) con la versione che accetta override e aggiungi gli import dell'harness/clock:

```dart
import 'package:kite/ui/foundation/format.dart';

import 'harness/phone.dart';

Widget _appWith(KiteDb db, {List<Override> extraOverrides = const []}) {
  return ProviderScope(
    overrides: [kiteDbProvider.overrideWithValue(db), ...extraOverrides],
    child: MaterialApp(theme: kiteDarkTheme, home: const HistoryScreen()),
  );
}
```

Sostituisci per intero il test `'no-jump row is dimmed to 55% opacity with NO JUMPS'` (righe 203-225) con:

```dart
  testWidgets(
    'N288: la riga senza salti attenua solo lo sparkline — data, meta e '
    '"NO JUMPS" restano a piena opacità',
    (tester) async {
      await seedFixtures();
      await tester.pumpWidget(_appWith(db));
      await tester.pumpAndSettle();

      expect(find.text('NO JUMPS'), findsOneWidget);

      final Finder rowFinder = find.byKey(
        const ValueKey('history-row-no-jump-session'),
      );
      expect(rowFinder, findsOneWidget);

      // Nessun Opacity avvolge più l'intera riga…
      expect(
        find.ancestor(of: rowFinder, matching: find.byType(Opacity)),
        findsNothing,
      );
      // …e nessuno avvolge i testi.
      expect(
        find.ancestor(of: find.text('NO JUMPS'), matching: find.byType(Opacity)),
        findsNothing,
      );
      // L'unico Opacity rimasto dentro la riga è quello dello sparkline.
      final Finder sparkOpacity = find.descendant(
        of: rowFinder,
        matching: find.byType(Opacity),
      );
      expect(sparkOpacity, findsOneWidget);
      expect(tester.widget<Opacity>(sparkOpacity).opacity, 0.55);

      // La riga con salti non attenua nulla.
      final Finder pbRow = find.byKey(const ValueKey('history-row-pb-session'));
      final Finder pbOpacity = find.descendant(
        of: pbRow,
        matching: find.byType(Opacity),
      );
      expect(tester.widget<Opacity>(pbOpacity).opacity, 1.0);

      await _settle(tester);
    },
  );
```

E aggiungi in coda a `main()` i due test nuovi:

```dart
  testWidgets(
    'A65: con 300 sessioni la lista costruisce solo le righe visibili',
    (tester) async {
      usePhoneSurface(tester);
      // 300 sessioni una ogni 2 ore all'indietro = ~25 giorni: stanno tutte
      // dentro la finestra MONTH di default, quindi la lista è davvero
      // lunga senza dover cambiare segmento.
      for (var i = 0; i < 300; i++) {
        await _insertSession(
          db,
          id: 's-${i.toString().padLeft(3, '0')}',
          sport: Sport.wing,
          startedAt: now.subtract(Duration(hours: 2 * i)),
          spotName: 'Lo Stagnone',
          durationS: 3600,
          jumps: [
            Jump(
              tTakeoffMs: 1000,
              airtimeMs: 2000,
              heightM: 4 + (i % 5) * 0.1,
              landingPeakG: 1.5,
            ),
          ],
        );
      }

      await tester.pumpWidget(_appWith(db));
      await tester.pumpAndSettle();

      // La prima riga è a schermo…
      expect(find.byKey(const ValueKey('history-row-s-000')), findsOneWidget);
      // …l'ultima (la più vecchia) non è mai stata costruita: prima del fix
      // la Column dentro il SingleChildScrollView le istanziava tutte e 300,
      // ognuna con il suo CustomPaint.
      expect(find.byKey(const ValueKey('history-row-s-299')), findsNothing);

      await _settle(tester);
    },
  );

  testWidgets(
    'A99: il 31 agosto SEASON include ancora le sessioni di inizio marzo',
    (tester) async {
      // monthsAgo(2026-08-31, 6) senza clamp calcola DateTime(2026, 2, 31),
      // che Dart normalizza in 2026-03-03: la finestra partiva DOPO questa
      // sessione, che spariva da grafico, gruppi e medie.
      final DateTime fixedNow = DateTime(2026, 8, 31, 10);
      await _insertSession(
        db,
        id: 'edge-session',
        sport: Sport.wing,
        startedAt: DateTime(2026, 3, 1, 9),
        spotName: 'Lo Stagnone',
        durationS: 3600,
      );

      await tester.pumpWidget(
        _appWith(
          db,
          extraOverrides: [clockProvider.overrideWithValue(() => fixedNow)],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('SEASON'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('history-row-edge-session')),
        findsOneWidget,
      );

      await _settle(tester);
    },
  );
```

(`clockProvider` arriva da `package:kite/data/providers.dart`, già importato dal file di test.)

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/format_test.dart test/ui/history_test.dart` →
- `monthsAgo`: `Expected: DateTime:<2026-02-28 00:00:00.000> Actual: DateTime:<2026-03-03 00:00:00.000>`;
- N288: `Expected: no matching candidates / Actual: Found 1 widget with type "Opacity"` (l'ancestor della riga);
- A65: `Expected: no matching candidates / Actual: Found 1 widget with key [<'history-row-s-299'>]`;
- A99: `Expected: exactly one matching candidate / Actual: Found 0 widgets with key [<'history-row-edge-session'>]`.

- [ ] **Step 3: Implementazione minima**

`lib/ui/foundation/format.dart` — sostituisci il doc comment (righe 34-51) e la funzione (52-57):

```dart
/// [months] mesi di calendario prima di [from], preservando giorno e ora —
/// aritmetica manuale sui mesi (non `Duration`: i mesi non hanno lunghezza
/// fissa), così "6 mesi fa" cade sullo stesso giorno del mese invece di
/// derivare con un conteggio approssimato di giorni.
///
/// Quando il mese di destinazione è più corto di [from], il giorno viene
/// **clampato all'ultimo giorno di quel mese** (A99): senza clamp Dart
/// normalizza l'overflow (`DateTime(2026, 2, 31)` → `2026-03-03`) e la
/// finestra "6 mesi fa" partirebbe dopo la fine di febbraio, perdendo le
/// sessioni di fine mese e falsando il confronto con la finestra
/// precedente. Con il clamp `previousEnd == currentStart` resta esatto in
/// `history_screen.dart`'s `_rangeFor`.
///
/// `screens/gear/gear_screen.dart` passa un [from] già senza giorno
/// (`DateTime(now.year, now.month)`, cioè giorno 1) per bucketizzare i mesi:
/// il giorno 1 esiste in ogni mese, quindi il clamp non lo tocca e il
/// comportamento di quel chiamante è invariato.
DateTime monthsAgo(DateTime from, int months) {
  final int totalMonths = from.year * 12 + (from.month - 1) - months;
  final int year = totalMonths ~/ 12;
  final int month = totalMonths % 12 + 1;
  // Giorno 0 del mese successivo = ultimo giorno del mese di destinazione.
  final int daysInMonth = DateTime(year, month + 1, 0).day;
  final int day = from.day <= daysInMonth ? from.day : daysInMonth;
  return DateTime(year, month, day, from.hour, from.minute, from.second);
}
```

`lib/ui/screens/history/history_screen.dart` — nessuna modifica a `_rangeFor` oltre al commento (il clamp risolve A99 alla radice, per tutti i chiamanti):

```dart
    case _Period.season:
      // `monthsAgo` clampa il giorno all'ultimo del mese di destinazione
      // (A99), quindi il 31 agosto la finestra parte dal 28/29 febbraio e
      // non "scivola" al 3 marzo.
      final DateTime currentStart = monthsAgo(now, 6);
      final DateTime previousStart = monthsAgo(now, 12);
```

Appiattimento dei gruppi — subito dopo `_groupByMonth` (riga 381):

```dart
/// Riga della lista: un'intestazione di mese oppure una sessione. Serve a
/// costruire l'archivio con un solo `SliverList.builder` pigro (A65) invece
/// della `Column` che istanziava eagerly una `_SessionRow` (con il suo
/// `CustomPaint`) per ogni sessione a ogni frame.
sealed class _HistoryEntry {
  const _HistoryEntry();
}

final class _MonthHeaderEntry extends _HistoryEntry {
  const _MonthHeaderEntry(this.label);

  final String label;
}

final class _SessionEntry extends _HistoryEntry {
  const _SessionEntry(this.session, {required this.isFirstOfMonth});

  final SessionListItem session;

  /// Prima riga del suo gruppo: non aggiunge la spaziatura fra righe.
  final bool isFirstOfMonth;
}

List<_HistoryEntry> _flattenGroups(List<_MonthGroup> groups) {
  final List<_HistoryEntry> entries = [];
  for (final _MonthGroup group in groups) {
    entries.add(_MonthHeaderEntry(group.label));
    for (var i = 0; i < group.sessions.length; i++) {
      entries.add(_SessionEntry(group.sessions[i], isFirstOfMonth: i == 0));
    }
  }
  return entries;
}
```

In `build`, dopo `final List<_MonthGroup> groups = _groupByMonth(periodSessions);` (riga 135):

```dart
    final List<_HistoryEntry> entries = _flattenGroups(groups);
```

E la lista (righe 156-258) diventa:

```dart
              Expanded(
                child: sessionsAsync.when(
                  loading: () => const SizedBox.shrink(),
                  error: (Object error, StackTrace stack) => _EmptyState(
                    colors: colors,
                    text: 'Sessions unavailable — try reopening the app',
                  ),
                  data: (List<SessionListItem> list) => list.isEmpty
                      ? _EmptyState(
                          colors: colors,
                          text:
                              'No sessions yet — your first ride will land here',
                        )
                      : CustomScrollView(
                          slivers: [
                            SliverToBoxAdapter(
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.stretch,
                                children: [
                                  KiteSegmentedControl(
                                    colors: colors,
                                    labels: const [
                                      'MONTH',
                                      'SEASON',
                                      'ALL TIME',
                                    ],
                                    selectedIndex: _period.index,
                                    onChanged: (i) => setState(
                                      () => _period = _Period.values[i],
                                    ),
                                  ),
                                  const SizedBox(height: KiteSpacing.s4),
                                  _MaxHeightChartCard(
                                    colors: colors,
                                    heights: chartHeights,
                                    dates: chartDates,
                                    pb: profile.bestHeightM,
                                    pct: pct,
                                  ),
                                  const SizedBox(height: KiteSpacing.s3),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: _foilTile(
                                          colors,
                                          currentAvg.avgFoilPct,
                                          previousAvg?.avgFoilPct,
                                        ),
                                      ),
                                      const SizedBox(width: KiteSpacing.s2),
                                      Expanded(
                                        child: _pumpTile(
                                          colors,
                                          currentAvg.avgPumpPerMin,
                                          previousAvg?.avgPumpPerMin,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: KiteSpacing.s6),
                                ],
                              ),
                            ),
                            if (entries.isEmpty)
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 24,
                                  ),
                                  child: Center(
                                    child: Text(
                                      'No sessions in this period',
                                      style: KiteText.note(
                                        color: colors.textTertiary,
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            else
                              SliverList.builder(
                                itemCount: entries.length,
                                itemBuilder:
                                    (BuildContext context, int index) {
                                  final _HistoryEntry entry = entries[index];
                                  switch (entry) {
                                    case _MonthHeaderEntry(:final label):
                                      return Padding(
                                        padding: EdgeInsets.only(
                                          top: index == 0
                                              ? 0
                                              : KiteSpacing.s5,
                                          bottom: KiteSpacing.s3,
                                        ),
                                        child: MonoLabel(
                                          label,
                                          color: colors.textTertiary,
                                        ),
                                      );
                                    case _SessionEntry(
                                          :final session,
                                          :final isFirstOfMonth,
                                        ):
                                      return Padding(
                                        padding: EdgeInsets.only(
                                          top: isFirstOfMonth
                                              ? 0
                                              : KiteSpacing.s2,
                                        ),
                                        child: Dismissible(
                                          key: ValueKey(
                                            'history-dismiss-${session.id}',
                                          ),
                                          direction:
                                              DismissDirection.endToStart,
                                          background: Container(
                                            alignment:
                                                Alignment.centerRight,
                                            padding: const EdgeInsets.only(
                                              right: 18,
                                            ),
                                            decoration: BoxDecoration(
                                              color: colors.alert
                                                  .withValues(alpha: 0.15),
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    KiteRadii.r2,
                                                  ),
                                            ),
                                            child: MonoLabel(
                                              'Elimina',
                                              color: colors.alert,
                                            ),
                                          ),
                                          confirmDismiss: (_) =>
                                              confirmAndDeleteSession(
                                                context,
                                                ref,
                                                sessionId: session.id,
                                                published:
                                                    session.publishedAt !=
                                                    null,
                                                leaveScreen: false,
                                              ),
                                          child: _SessionRow(
                                            colors: colors,
                                            session: session,
                                            // Un solo confronto per riga
                                            // sul PB già calcolato (A65):
                                            // niente `Provider.family` per
                                            // sessione, che rileggeva
                                            // l'intera lista ogni volta.
                                            isPB: isPbHeight(
                                              _bestHeight(session),
                                              profile.bestHeightM,
                                            ),
                                            // push, non go — tiene History
                                            // sullo stack, così il back da
                                            // Session Detail torna qui.
                                            onTap: () => context.push(
                                              KiteRoutes.sessionDetail(
                                                session.id,
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                  }
                                },
                              ),
                            const SliverToBoxAdapter(
                              child: SizedBox(height: KiteSpacing.s8),
                            ),
                          ],
                        ),
                ),
              ),
```

`_SessionRow` (righe 778-790 e la colonna del valore): via l'`Opacity` esterno, dentro resta solo quello dello sparkline.

```dart
    // N288: attenuare l'intera riga portava le caption a 8-9px sotto il 2.5:1
    // (ui-spec §1.3 chiede ≥4.5:1) — proprio il rider wing, che non salta
    // mai, si ritrovava tutto lo storico illeggibile. L'attenuazione resta
    // solo sullo sparkline vuoto; i testi restano a piena opacità e il
    // valore assente usa `textMuted`.
    return Semantics(
      button: true,
      label: '$spotLabel, $valueStr metres',
      child: GestureDetector(
        key: ValueKey('history-row-${session.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          // ... invariato ...
```

Nel `Row`, lo sparkline:

```dart
                SizedBox(
                  width: 54,
                  height: 30,
                  child: Opacity(
                    opacity: hasJumps ? 1.0 : 0.55,
                    child: SparkArc(
                      color: colors.measure,
                      progress: hasJumps ? 1.0 : 0.0,
                      showApexDot: hasJumps,
                      strokeWidth: 1.4,
                    ),
                  ),
                ),
```

e il valore trailing:

```dart
                    Text(
                      valueStr,
                      style: TextStyle(
                        fontFamily: 'IBMPlexMono',
                        fontWeight: FontWeight.w600,
                        fontSize: 17,
                        color: !hasJumps
                            ? colors.textMuted
                            : (isPB ? colors.signal : colors.textPrimary),
                      ),
                    ),
```

(la caption `unitCaption` resta `colors.textTertiary` a 9px — valore già conforme dopo E6.2/E6.3.)

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/format_test.dart test/ui/history_test.dart test/ui/gear_test.dart test/ui/router_test.dart` → verdi (Gear passa un `from` con giorno 1: il clamp non lo tocca; `router_test` continua a trovare l'empty state). `flutter analyze` → 0 issue. `flutter test` → verde.

- [ ] **Step 5: Commit**

```
git add lib/ui/foundation/format.dart lib/ui/screens/history/history_screen.dart test/ui/format_test.dart test/ui/history_test.dart
git commit -m "perf(history): lista pigra a slivers, SEASON senza overflow di mese, righe senza salti leggibili

Chiude A65, A99, N288.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E6.13: Home, Spot e Gear — meteo in caricamento, ore oneste, affordance morte rimosse, quiver senza empty state prematuro

**Chiude:** N71, N189, N312, N294, N311
**Files:**
- Modify: `lib/ui/foundation/format.dart` (in coda: `formatHours`/`formatHoursValue`/`formatHoursUnit`)
- Modify: `lib/data/session_providers.dart:231-241` (`gearRollupProvider` → wrapper su un nuovo `gearRollupAsyncProvider`)
- Modify: `lib/ui/screens/home/home_screen.dart:47-53` (caption), `:72-76` (`weatherAsync`), `:120-134` (banda spot), `:177-270` (`_Header`), `:286-478` (`_HomeSpotHero`), `:481-577` (`_SecondarySpotsRow`/`_AddSpotTile`/`_DashedRectPainter` rimossi), `:1067` (tile ore)
- Modify: `lib/ui/screens/spot/spot_screen.dart:152-181`, `:305-392` (`_NowHeroCard`), `:395-460` (`_ForecastCard`)
- Modify: `lib/ui/screens/history/history_screen.dart:454` (caption ore)
- Modify: `lib/ui/screens/profile/profile_screen.dart:693-697` (`_PbCell` "On water")
- Modify: `lib/ui/screens/gear/gear_screen.dart:124-180` (build), `:236-283` (`_Header`), `:321-330` (`_EmptyState`), `:509-514` (`_StatCell` "Time"), `:726-727` (caption riga)
- Test: `test/ui/format_test.dart`, `test/ui/home_test.dart:196-216` (test tile `+` sostituito) e nuovi test, `test/ui/spot_test.dart`, `test/ui/gear_test.dart:237-265` e `:267-279`, `test/ui/router_test.dart` (nuovo test avatar)
**Interfaces:**
- Consumes: `weatherProvider(String spotId)` → `AsyncValue<WeatherSnapshot?>` e `WeatherSnapshot.hourlyDay1/hourlyDay2`, `dayTabLabels(DateTime)` (E5.5); `_Header({required int? totalSessions, required double totalHours})` di History e `_Header({required int? windKt, required String riderName})` di Home (E5.2); `_EmptyState({required KiteColors colors, required String text})` di History (E5.2); `KiteRoutes.profile` (`router.dart:45`); `clockProvider` (E6.1); `usePhoneSurface` (E6.1); `gearLinkedHoursProvider` (`session_providers.dart:283`)
- Produces: `String formatHours(double hours)` (`'0 H'`, `'25 MIN'`, `'1.8 H'`, `'31 H'`), `String formatHoursValue(double hours)`, `String formatHoursUnit(double hours)` in `lib/ui/foundation/format.dart` — E7 li localizzerà, nessun altro call site può usare `.round()` sulle ore; `gearRollupAsyncProvider = Provider<AsyncValue<List<GearRollupItem>>>` (`gearRollupProvider` resta e ne è il `valueOrNull ?? const []`); `const String kWeatherLoadingCaption = 'Caricamento…'` in `home_screen.dart`, importato da `spot_screen.dart`; `_HomeSpotHero({..., required bool loading})`, `_NowHeroCard({..., required bool loading})`, `_ForecastCard({..., required bool loading})`; key `home-profile-avatar`; `_Header` di Gear con `int? itemCount` / `double? hoursTracked` (null = caricamento → `'— ITEMS · — H TRACKED'`); `_EmptyState` di Gear con `String text` opzionale.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/format_test.dart` — in coda a `main()`:

```dart
  group('formatHours (N189)', () {
    test('sotto l\'ora mostra i minuti reali, mai "0 H"', () {
      expect(formatHours(25 / 60), '25 MIN');
      expect(formatHours(1 / 60), '1 MIN');
      expect(formatHours(0.99), '59 MIN');
    });

    test('fra 1 e 10 ore usa un decimale', () {
      expect(formatHours(1.8), '1.8 H');
      expect(formatHours(7.1833), '7.2 H');
      expect(formatHours(9.95), '9.9 H');
    });

    test('sopra le 10 ore arrotonda all\'intero', () {
      expect(formatHours(10.4), '10 H');
      expect(formatHours(31.2), '31 H');
    });

    test('zero resta "0 H" (nessuna sessione è uno stato dati legittimo)', () {
      expect(formatHours(0), '0 H');
    });

    test('valore non finito → segnaposto, mai un numero inventato', () {
      expect(formatHours(double.nan), '—');
      expect(formatHours(double.infinity), '—');
    });

    test('valore e unità separati combaciano con la stringa intera', () {
      expect('${formatHoursValue(25 / 60)} ${formatHoursUnit(25 / 60)}', formatHours(25 / 60));
      expect('${formatHoursValue(1.8)} ${formatHoursUnit(1.8)}', formatHours(1.8));
      expect('${formatHoursValue(31.2)} ${formatHoursUnit(31.2)}', formatHours(31.2));
    });
  });
```

`test/ui/home_test.dart` — aggiungi `import 'dart:async';` (già presente), l'api meteo che non risponde e l'import dell'harness:

```dart
import 'harness/phone.dart';

/// Meteo che non risolve finché il test non apre il cancello — serve a
/// osservare lo stato di caricamento, che prima era indistinguibile
/// dall'errore.
class _HangingWeatherApi implements WeatherApi {
  final Completer<List<Map<String, dynamic>>> gate = Completer<List<Map<String, dynamic>>>();

  @override
  Future<List<Map<String, dynamic>>> fetchHourly({required double lat, required double lon}) => gate.future;
}
```

Sostituisci il test `'secondary spot row: mock tiles are gone …'` (righe 196-216) con:

```dart
  testWidgets(
    'N312: sotto la hero non resta nessuna affordance morta — il tile "+" '
    'tratteggiato è stato rimosso insieme ai vecchi tile mock',
    (tester) async {
      final KitePreferences prefs = await _freshPrefs(homeSpot: _kHomeSpotUuid);
      await tester.pumpWidget(_appWith(db, prefs));
      await tester.pumpAndSettle();

      expect(find.text('Punta S. Teodoro'), findsNothing);
      expect(find.text('Torre Sibiliana'), findsNothing);
      // Il riquadro tratteggiato non aveva né onTap né rotta: via.
      expect(find.text('+'), findsNothing);

      await _settle(tester);
    },
  );
```

E aggiungi in coda a `main()`:

```dart
  testWidgets(
    'N71: mentre il meteo è in volo la hero dice "Caricamento…", non '
    '"Meteo non disponibile", e non disegna una rosa a Nord',
    (tester) async {
      final KitePreferences prefs = await _freshPrefs(homeSpot: _kHomeSpotUuid);
      final _FakeSpotApi spotApi = _FakeSpotApi({
        'id': _kHomeSpotUuid,
        'name': 'Lo Stagnone',
        'lat': 37.86,
        'lon': 12.46,
        'country': 'IT',
      });
      final _HangingWeatherApi weatherApi = _HangingWeatherApi();
      addTearDown(() {
        if (!weatherApi.gate.isCompleted) weatherApi.gate.complete(const []);
      });

      await tester.pumpWidget(
        _appWith(
          db,
          prefs,
          extraOverrides: [
            spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi)),
            weatherRepositoryProvider.overrideWithValue(
              WeatherRepository(weatherApi, SpotRepository(spotApi)),
            ),
          ],
        ),
      );
      // Lo spot si risolve, il meteo no.
      await tester.pump();
      await tester.pump();

      expect(find.text('Lo Stagnone'), findsOneWidget);
      expect(find.text('Caricamento…'), findsOneWidget);
      expect(find.text('Meteo non disponibile'), findsNothing);
      expect(find.byType(WindRose), findsNothing);

      // Risposta vuota = nessun dato: ora (e solo ora) la caption onesta.
      weatherApi.gate.complete(const []);
      await tester.pumpAndSettle();

      expect(find.text('Caricamento…'), findsNothing);
      expect(find.text('Meteo non disponibile'), findsOneWidget);

      await _settle(tester);
    },
  );

  testWidgets(
    'N294: l\'avatar della Home è un bottone reale, non solo un\'etichetta',
    (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(_appWith(db, prefs));
      await tester.pumpAndSettle();

      final SemanticsNode node = tester.getSemantics(
        find.byKey(const ValueKey('home-profile-avatar')),
      );
      expect(node.getSemanticsData().hasFlag(SemanticsFlag.isButton), isTrue);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(node.label, 'Profile');

      handle.dispose();
      await _settle(tester);
    },
  );

  testWidgets(
    'N189: una sessione di 25 minuti non diventa "0 H" nella riga 30 giorni',
    (tester) async {
      await db.sessionDao.insertFullSession(
        summary: SessionSummary(
          id: 'short-session',
          sport: Sport.wing,
          startedAt: DateTime.now().subtract(const Duration(hours: 2)),
          durationS: 1500, // 25 minuti
        ),
        metrics: const SessionMetrics(
          speed: SpeedStats(maxSpeedMs: 9, avgMovingSpeedMs: 6, distanceM: 4000, movingTimeS: 1200),
          jumps: [],
          maneuvers: [],
          foil: null,
          issues: [],
        ),
        cleanedTrack: const [],
        spotName: 'Lo Stagnone',
      );
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_appWith(db, prefs));
      await tester.pumpAndSettle();

      expect(find.text('25 MIN'), findsOneWidget);
      expect(find.text('0 H'), findsNothing);

      await _settle(tester);
    },
  );
```

(gli import aggiuntivi del file di test: `package:flutter/semantics.dart`, `package:kite/domain/session_metrics.dart`, `package:kite/domain/session_summary.dart`, `package:kite/domain/sport.dart`, `package:kite/metrics/speed_stats.dart`, `package:kite/ui/foundation/widgets/wind_rose.dart` — gli ultimi quattro sono già aggiunti da E5.2.)

`test/ui/spot_test.dart` — stesso `_HangingWeatherApi` (aggiungi `import 'dart:async';`) e, nel gruppo `'real spot + real weather'`:

```dart
    testWidgets('N71: meteo in caricamento → "Caricamento…" nella hero e nel grafico', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotApi spotApi = _FakeSpotApi(spotRow());
      final _HangingWeatherApi weatherApi = _HangingWeatherApi();
      addTearDown(() {
        if (!weatherApi.gate.isCompleted) weatherApi.gate.complete(const []);
      });

      await tester.pumpWidget(
        _wrap(
          _kSpotUuid,
          prefs,
          overrides: [
            spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi)),
            weatherRepositoryProvider.overrideWithValue(
              WeatherRepository(weatherApi, SpotRepository(spotApi)),
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Lo Stagnone'), findsOneWidget);
      expect(find.text('Caricamento…'), findsNWidgets(2)); // hero + card previsioni
      expect(find.text('Meteo non disponibile'), findsNothing);

      weatherApi.gate.complete(const []);
      await tester.pumpAndSettle();

      expect(find.text('Caricamento…'), findsNothing);
      expect(find.text('Meteo non disponibile'), findsNWidgets(2));
    });
```

`test/ui/gear_test.dart` — aggiorna le due asserzioni sulle ore e aggiungi il test di caricamento:

- riga ~196: `expect(find.text('1 SESSIONS · 2 H'), findsOneWidget);` → `expect(find.text('1 SESSIONS · 1.8 H'), findsOneWidget);`
- righe 261-262: `'3 ITEMS · 7 H TRACKED'` → `'3 ITEMS · 7.2 H TRACKED'`, `'3 ITEMS · 8 H TRACKED'` → `'3 ITEMS · 8.2 H TRACKED'`

```dart
  testWidgets(
    'N311: finché gli stream non hanno emesso, niente empty state né "0 ITEMS"',
    (tester) async {
      // `sessionsStreamProvider` guidato a mano: gli altri due stream drift
      // emettono da soli, ma il rollup resta in caricamento finché manca
      // questo — esattamente il primo frame reale.
      final controller = StreamController<List<SessionListItem>>();
      addTearDown(controller.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            kiteDbProvider.overrideWithValue(db),
            sessionsStreamProvider.overrideWith((ref) => controller.stream),
          ],
          child: MaterialApp(theme: kiteDarkTheme, home: const GearScreen()),
        ),
      );
      await tester.pump();

      expect(find.text('No gear yet — add your quiver'), findsNothing);
      expect(find.textContaining('0 ITEMS'), findsNothing);
      expect(find.text('— ITEMS · — H TRACKED'), findsOneWidget);

      controller.add(const []);
      await tester.pumpAndSettle();

      expect(find.text('No gear yet — add your quiver'), findsOneWidget);
      expect(find.text('0 ITEMS · 0 H TRACKED'), findsOneWidget);

      await _settle(tester);
    },
  );
```

(import aggiuntivi in `gear_test.dart`: `dart:async` e `package:kite/data/session_providers.dart`.)

`test/ui/router_test.dart` — nuovo test con un router minimo (stessa tecnica del test "pushing Session Detail from History"):

```dart
  testWidgets('N294: l\'avatar della Home porta al profilo', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final prefs = await SharedPreferences.getInstance();

    final GoRouter router = GoRouter(
      initialLocation: KiteRoutes.home,
      routes: [
        GoRoute(path: KiteRoutes.home, builder: (context, state) => const HomeScreen()),
        GoRoute(
          path: KiteRoutes.profile,
          builder: (context, state) => const Scaffold(body: Center(child: Text('PROFILE STUB'))),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          preferencesProvider.overrideWithValue(KitePreferences(prefs)),
          kiteDbProvider.overrideWithValue(db),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('home-profile-avatar')));
    await tester.pumpAndSettle();

    expect(find.text('PROFILE STUB'), findsOneWidget);

    await _settle(tester);
  });
```

(import aggiuntivo: `package:kite/ui/screens/home/home_screen.dart`.)

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/format_test.dart test/ui/home_test.dart test/ui/spot_test.dart test/ui/gear_test.dart test/ui/router_test.dart` →
- `format_test`: `Undefined name 'formatHours'` (errore di compilazione);
- home N71: `Expected: exactly one matching candidate` per `'Caricamento…'` (trovato invece `'Meteo non disponibile'`);
- home N294: `hasFlag(SemanticsFlag.isButton)` → `false` (e la key non esiste: `Found 0 widgets`);
- home N189: trova `'0 H'`;
- home N312: `'+'` trovato;
- gear N311: `Expected: exactly one matching candidate` per `'— ITEMS · — H TRACKED'` (c'è `'0 ITEMS · 0 H TRACKED'` e l'empty state);
- router N294: `Found 0 widgets with key [<'home-profile-avatar'>]`.

- [ ] **Step 3: Implementazione minima**

`lib/ui/foundation/format.dart` (in coda):

```dart
/// Ore in acqua in forma leggibile — mai `0 H` per una sessione reale
/// (N189): sotto l'ora si mostrano i minuti, fra 1 e 10 ore un decimale,
/// oltre le 10 l'intero (a quel punto il decimale è rumore). `0` resta
/// `'0 H'`: nessuna sessione è uno stato dati legittimo, non un dato
/// mancante. Un valore non finito non è un dato: `'—'`.
String formatHours(double hours) {
  if (hours.isNaN || hours.isInfinite) return '—';
  return '${formatHoursValue(hours)} ${formatHoursUnit(hours)}';
}

/// Solo il numero — per le celle che rendono l'unità con uno stile proprio
/// (`MetricTile.delta`, `_PbCell`, `_StatCell`).
String formatHoursValue(double hours) {
  if (hours.isNaN || hours.isInfinite) return '—';
  if (hours <= 0) return '0';
  final int minutes = (hours * 60).round();
  if (minutes < 60) return '$minutes';
  if (hours < 10) return hours.toStringAsFixed(1);
  return '${hours.round()}';
}

/// `'MIN'` o `'H'`, coerente con [formatHoursValue] sullo stesso input.
String formatHoursUnit(double hours) {
  if (hours.isNaN || hours.isInfinite) return 'H';
  if (hours <= 0) return 'H';
  return (hours * 60).round() < 60 ? 'MIN' : 'H';
}
```

`lib/data/session_providers.dart` — `gearRollupProvider` (righe 231-241) diventa una proiezione del nuovo provider asincrono:

```dart
/// Come [gearRollupProvider], ma conservando lo stato degli stream sotto
/// (N311): `AsyncLoading` finché gear, link e sessioni non hanno emesso
/// almeno una volta, così S10 non può mostrare "0 ITEMS" e l'empty state
/// "No gear yet" durante il caricamento — indistinguibili da un quiver
/// davvero vuoto quando si legge solo `valueOrNull ?? const []`.
final gearRollupAsyncProvider = Provider<AsyncValue<List<GearRollupItem>>>((
  ref,
) {
  final AsyncValue<List<GearRow>> gearRows = ref.watch(_gearItemsStreamProvider);
  final AsyncValue<List<SessionGearData>> links = ref.watch(
    _sessionGearStreamProvider,
  );
  final AsyncValue<List<SessionListItem>> sessions = ref.watch(
    sessionsStreamProvider,
  );

  for (final AsyncValue<Object> source in [gearRows, links, sessions]) {
    if (source.hasError) {
      return AsyncValue<List<GearRollupItem>>.error(
        source.error!,
        source.stackTrace ?? StackTrace.empty,
      );
    }
  }
  if (!gearRows.hasValue || !links.hasValue || !sessions.hasValue) {
    return const AsyncValue<List<GearRollupItem>>.loading();
  }

  final List<SessionGearData> linkRows = links.requireValue;
  final sessionById = {for (final s in sessions.requireValue) s.id: s};
  return AsyncValue<List<GearRollupItem>>.data([
    for (final gear in gearRows.requireValue)
      _rollupFor(gear, linkRows, sessionById),
  ]);
});

/// Sincrono, per i chiamanti che non distinguono il caricamento (E4.4/E4.5
/// lo usano per popolare le sheet gear).
final gearRollupProvider = Provider<List<GearRollupItem>>(
  (ref) => ref.watch(gearRollupAsyncProvider).valueOrNull ?? const [],
);
```

`lib/ui/screens/home/home_screen.dart`:

```dart
/// T11 data-honesty fallback: home spot presente ma nessun dato meteo
/// (offline, errore upstream, risposta vuota).
const String _kNoWeatherCaption = 'Meteo non disponibile';

/// Fetch ancora in corso — distinto dall'assenza di dato (N71): mostrarne
/// uno al posto dell'altro faceva sembrare rotto ogni cold start.
const String kWeatherLoadingCaption = 'Caricamento…';
```

`build` (righe 72-76 e 120-134):

```dart
    final AsyncValue<WeatherSnapshot?> weatherAsync = homeSpotId == null
        ? const AsyncValue.data(null)
        : ref.watch(weatherProvider(homeSpotId));
    final SpotInfo? homeSpot = homeSpotAsync.valueOrNull;
    final WeatherSnapshot? weather = weatherAsync.valueOrNull;
    final bool weatherLoading = weatherAsync.isLoading;
```

```dart
              if (homeSpotId != null) ...[
                const SizedBox(height: KiteSpacing.s5),
                _HomeSpotHero(
                  colors: colors,
                  homeSpot: homeSpot,
                  weather: weather,
                  loading: weatherLoading,
                  onFullForecastTap: () => context.push(KiteRoutes.spot(homeSpotId)),
                ),
                // N312: il tile tratteggiato "+" sotto la hero non aveva né
                // handler né rotta (nessun flusso multi-spot esiste): via.
                // La scelta dello spot vive nella CTA "Set your home spot"
                // (E4.2) e in Profilo → Home spot.
              ] else ...[
                // ... ramo CTA di E4.2 invariato ...
              ],
```

`_Header` (avatar, N294) — il chiamante passa la rotta:

```dart
              _Header(
                colors: colors,
                riderName: riderName,
                now: now,
                windKt: weather?.now.speedKt,
                onProfileTap: () => context.go(KiteRoutes.profile),
              ),
```

```dart
class _Header extends StatelessWidget {
  const _Header({
    required this.colors,
    required this.riderName,
    required this.now,
    required this.windKt,
    required this.onProfileTap,
  });

  // ... campi esistenti ...
  final VoidCallback onProfileTap;
```

e, al posto del `Semantics(label: 'Profile', child: Container(...))` (righe 249-270):

```dart
        Semantics(
          button: true,
          label: 'Profile',
          excludeSemantics: true,
          child: GestureDetector(
            key: const ValueKey('home-profile-avatar'),
            behavior: HitTestBehavior.opaque,
            onTap: onProfileTap,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.bgRaised,
                    border: Border.all(color: colors.hairline),
                  ),
                  child: Text(
                    initial,
                    style: TextStyle(
                      fontFamily: 'Archivo',
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
```

`_HomeSpotHero` — nuovo campo e caption/rosa (N71), sopra il layout già sistemato da E6.3:

```dart
class _HomeSpotHero extends StatelessWidget {
  const _HomeSpotHero({
    required this.colors,
    required this.homeSpot,
    required this.weather,
    required this.loading,
    required this.onFullForecastTap,
  });

  // ... campi esistenti ...
  /// Fetch meteo in corso: caption "Caricamento…" e nessuna rosa dei venti
  /// (una freccia a Nord senza dato è un numero inventato in forma grafica).
  final bool loading;
```

```dart
                          Flexible(
                            flex: 2,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Text(
                                wind != null
                                    ? 'GUST ${wind.gustKt} · ${wind.dirLabel}'
                                    : (loading
                                          ? kWeatherLoadingCaption
                                          : _kNoWeatherCaption),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'IBMPlexMono',
                                  fontWeight: FontWeight.w400,
                                  fontSize: 11,
                                  color: colors.textTertiary,
                                ),
                              ),
                            ),
                          ),
```

```dart
                if (wind != null)
                  WindRose(
                    colors: colors,
                    directionDegrees: _compass[wind.dirLabel] ?? 0,
                    size: 56,
                  )
                else
                  const SizedBox(width: 56, height: 56),
```

Rimuovi `_SecondarySpotsRow`, `_AddSpotTile` e `_DashedRectPainter` (righe 481-577) — nessun altro chiamante (`grep -n "_DashedRectPainter\|_AddSpotTile" lib/` non restituisce altro) — e aggiorna il paragrafo del doc comment di libreria che li citava.

`_ThirtyDayTiles` (riga 1067):

```dart
          child: MetricTile.plain(
            colors: colors,
            value: formatHours(stats.hoursOnWater),
            label: 'On water',
          ),
```

`lib/ui/screens/spot/spot_screen.dart` (import `'../home/home_screen.dart' show kWeatherLoadingCaption;` non serve: definisci qui la stessa costante per non incrociare due schermate — `const String _kWeatherLoadingCaption = 'Caricamento…';` accanto a `_kNoWeatherCaption` alla riga 55):

```dart
        final AsyncValue<WeatherSnapshot?> weatherAsync = ref.watch(weatherProvider(widget.spotId));
        final WeatherSnapshot? weather = weatherAsync.valueOrNull;
        final bool weatherLoading = weatherAsync.isLoading;
```

```dart
                  _NowHeroCard(colors: colors, wind: weather?.now, loading: weatherLoading),
                  const SizedBox(height: KiteSpacing.s3),
                  _ForecastCard(
                    colors: colors,
                    forecast: activeForecast,
                    dayIndex: _dayIndex,
                    loading: weatherLoading,
                    onDayChanged: (int i) => setState(() => _dayIndex = i),
                  ),
```

`_NowHeroCard`:

```dart
  const _NowHeroCard({required this.colors, required this.wind, required this.loading});

  final KiteColors colors;
  final WindNow? wind;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final WindNow? w = wind;
    final String caption = w == null
        ? (loading ? _kWeatherLoadingCaption : _kNoWeatherCaption)
        : [
            'GUST ${w.gustKt}',
            if (w.dirDeg != null) '${w.dirLabel} ${w.dirDeg}°' else w.dirLabel,
            if (w.tempC != null) '${w.tempC}°C',
            if (w.tideM != null) '${w.tideM} M TIDE',
          ].join(' · ');
```

e la rosa (riga 382):

```dart
          if (w != null)
            WindRose(
              colors: colors,
              directionDegrees: w.dirDeg?.toDouble() ?? (_kCompass[w.dirLabel] ?? 0),
              size: 58,
            )
          else
            const SizedBox(width: 58, height: 58),
```

`_ForecastCard` — `required this.loading;` / `final bool loading;` e il ramo vuoto (riga 450-455):

```dart
          if (forecast.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                loading ? _kWeatherLoadingCaption : _kNoWeatherCaption,
                style: KiteText.note(color: colors.textTertiary),
              ),
            )
```

`lib/ui/screens/history/history_screen.dart:454` (dentro il `_Header` di E5.2):

```dart
            Text(
              totalSessions == null
                  ? '— SESSIONS · — H ON WATER'
                  : '$totalSessions SESSIONS · ${formatHours(totalHours)} ON WATER',
```

`lib/ui/screens/profile/profile_screen.dart:693-697`:

```dart
              child: _PbCell(
                colors: colors,
                value: formatHoursValue(stats.hoursOnWater),
                unit: formatHoursUnit(stats.hoursOnWater),
                label: 'On water',
              ),
```

`lib/ui/screens/gear/gear_screen.dart` — build (righe 124-180):

```dart
    final AsyncValue<List<GearRollupItem>> rollupsAsync = ref.watch(
      gearRollupAsyncProvider,
    );
    final List<GearRollupItem> rollups = rollupsAsync.valueOrNull ?? const [];
    final ProfileStats profile = ref.watch(profileStatsProvider);
    final double gearLinkedHours = ref.watch(gearLinkedHoursProvider);
```

```dart
              _Header(
                colors: colors,
                // null finché gli stream non hanno emesso: "0 ITEMS · 0 H"
                // durante il caricamento era una bugia (N311).
                itemCount: rollupsAsync.hasValue ? rollups.length : null,
                hoursTracked: rollupsAsync.hasValue ? gearLinkedHours : null,
                onBack: () => _goBack(context),
              ),
              // ... KiteFilterRow invariato ...
              Expanded(
                child: rollupsAsync.when(
                  loading: () => const SizedBox.shrink(),
                  error: (Object error, StackTrace stack) => _EmptyState(
                    colors: colors,
                    text: 'Quiver non disponibile — riapri l\'app',
                  ),
                  data: (List<GearRollupItem> items) => items.isEmpty
                      ? _EmptyState(colors: colors)
                      : SingleChildScrollView(
                          // ... corpo invariato (usa `filtered`/`featured`/
                          // `plainRows`, già calcolati da `rollups`) ...
                        ),
                ),
              ),
```

`_Header` di Gear:

```dart
  const _Header({
    required this.colors,
    required this.itemCount,
    required this.hoursTracked,
    required this.onBack,
  });

  final KiteColors colors;

  /// `null` = rollup ancora in caricamento.
  final int? itemCount;
  final double? hoursTracked;
```

```dart
              Text(
                itemCount == null || hoursTracked == null
                    ? '— ITEMS · — H TRACKED'
                    : '$itemCount ITEMS · ${formatHours(hoursTracked!)} TRACKED',
```

`_EmptyState` di Gear:

```dart
class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.colors,
    this.text = 'No gear yet — add your quiver',
  });

  final KiteColors colors;
  final String text;
```

(`Text(text, ...)` al posto della stringa letterale; la CTA "+ ADD GEAR" cablata da E4.4 resta invariata.)

`_StatCell` "Time" (righe 509-514) e caption della riga (726-727):

```dart
      _StatCell(
        colors: colors,
        value: formatHoursValue(item.hoursTracked),
        unit: formatHoursUnit(item.hoursTracked),
        label: 'Time',
      ),
```

```dart
    final String caption =
        '${item.sessionCount} SESSIONS · ${formatHours(item.hoursTracked)}';
```

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/format_test.dart test/ui/home_test.dart test/ui/spot_test.dart test/ui/gear_test.dart test/ui/history_test.dart test/ui/router_test.dart test/ui/profile_paywall_test.dart` → verdi. `flutter analyze` → 0 issue (nessun simbolo orfano dopo la rimozione di `_AddSpotTile`/`_DashedRectPainter`). `flutter test` → verde.

- [ ] **Step 5: Commit**

```
git add lib/ui/foundation/format.dart lib/data/session_providers.dart lib/ui/screens/home/home_screen.dart lib/ui/screens/spot/spot_screen.dart lib/ui/screens/history/history_screen.dart lib/ui/screens/profile/profile_screen.dart lib/ui/screens/gear/gear_screen.dart test/ui/format_test.dart test/ui/home_test.dart test/ui/spot_test.dart test/ui/gear_test.dart test/ui/router_test.dart
git commit -m "fix(home,spot,gear): meteo in caricamento distinto dall'assenza di dato, ore reali, avatar navigabile, quiver senza empty state prematuro

Chiude N71, N189, N312, N294, N311.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E6.14: Profilo — identità con stati reali, foglio Modifica che si aggiorna, avatar limitato e compresso fuori dalla UI, campi etichettati

**Chiude:** A71, A72, N301, N285
**Files:**
- Modify: `lib/data/community/profile_repository.dart:250-300` (doc + `kMaxAvatarSourceBytes`, `AvatarCompressor`, `compressAvatarInIsolate`), `:324-327` (costruttore `ProfileRepository`), `:369-385` (`uploadAvatar`), `:506-518` (`profileCountsProvider`)
- Modify: `lib/ui/screens/profile/profile_screen.dart:355-448` (`_RealIdentitySection`), `:493-509` (stato del foglio), `:510-517` (`_pickAvatar`), `:530-545` (`_save`), `:561-600` (`build` del foglio), `:611-645` (`_EditField`)
- Test: `test/data/profile_repository_test.dart` (nuovo gruppo), `test/ui/profile_paywall_test.dart` (fake esteso + 4 test nuovi)
**Interfaces:**
- Consumes: `KiteLog.w(String tag, String message, {Object? error, StackTrace? stackTrace})` (E0.7), `myProfileProvider` / `profileCountsProvider(userId)` / `uploadAvatarAction(WidgetRef, Uint8List)` (`profile_repository.dart:493,506,560`), `ProfileValidationException` (`:76`), `_useTallSurface`/`_profileApp`/`realProfileOverrides`/`_FakeProfileApi` (`test/ui/profile_paywall_test.dart:238,466`), `riderDisplayName` (E5.2)
- Produces: `const int kMaxAvatarSourceBytes = 10 * 1024 * 1024;`, `typedef AvatarCompressor = Future<Uint8List> Function(Uint8List bytes);`, `Future<Uint8List> compressAvatarInIsolate(Uint8List bytes)`, `ProfileRepository(ProfileApi api, {DateTime Function()? now, AvatarCompressor? compressAvatar})` (default = `compressAvatarInIsolate`); `profileCountsProvider` ora propaga l'errore (`AsyncError`) invece di restituire `ProfileCounts(0, 0)` — ogni consumatore nuovo (E4.15 liste follower) deve usare `.when`; `_EditField({required KiteColors colors, required String label, required TextEditingController controller})` con `MergeSemantics` + `Semantics(label: ...)`; copy identità: `'Profilo non disponibile'`, `'Riprova ›'`, `'— follower · — following'`.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/profile_repository_test.dart` — aggiungi in coda a `main()`:

```dart
  group('ProfileRepository.uploadAvatar — compressione fuori dalla UI (A72)', () {
    test('la compressione passa dal seam iniettabile e riceve i byte grezzi', () async {
      final FakeProfileApi api = FakeProfileApi();
      final List<int> seen = [];
      final ProfileRepository repo = ProfileRepository(
        api,
        now: () => DateTime.utc(2026, 8, 4),
        compressAvatar: (Uint8List bytes) async {
          seen.add(bytes.lengthInBytes);
          return Uint8List.fromList(const [1, 2, 3]);
        },
      );

      await repo.uploadAvatar(userId: 'u1', bytes: _noisyJpeg());

      expect(seen, hasLength(1));
      expect(seen.single, greaterThan(1000));
      // Sull'API arrivano i byte compressi, non i grezzi.
      expect(api.callLog, contains('uploadAvatarBytes:u1:3'));
    });

    test('rifiuta un sorgente oltre kMaxAvatarSourceBytes senza decodificarlo', () async {
      final FakeProfileApi api = FakeProfileApi();
      var compressed = false;
      final ProfileRepository repo = ProfileRepository(
        api,
        compressAvatar: (Uint8List bytes) async {
          compressed = true;
          return bytes;
        },
      );

      await expectLater(
        () => repo.uploadAvatar(
          userId: 'u1',
          bytes: Uint8List(kMaxAvatarSourceBytes + 1),
        ),
        throwsA(isA<ProfileValidationException>()),
      );
      expect(compressed, isFalse);
      expect(api.callLog, isEmpty);
    });
  });
```

`test/ui/profile_paywall_test.dart` — estendi `_FakeProfileApi` (righe 32-92) con il cancello e il fallimento del fetch, usati dai test N301:

```dart
  /// N301: blocca fetch e conteggi finché il test non apre il cancello —
  /// serve a osservare lo stato di caricamento, prima indistinguibile da
  /// "profilo vuoto".
  Completer<void>? gate;

  /// N301: fetch del profilo che fallisce (rete giù, Supabase in errore).
  bool throwOnFetch = false;

  Future<void> _awaitGate() async {
    final Completer<void>? g = gate;
    if (g != null) await g.future;
  }

  @override
  Future<Map<String, dynamic>?> fetchProfile(String userId) async {
    await _awaitGate();
    if (throwOnFetch) throw Exception('network down');
    final Map<String, dynamic>? row = profiles[userId];
    return row == null ? null : Map<String, dynamic>.of(row);
  }

  @override
  Future<int> countFollowers(String userId) async {
    await _awaitGate();
    return 0;
  }

  @override
  Future<int> countFollowing(String userId) async {
    await _awaitGate();
    return 0;
  }
```

(import aggiuntivi nel file di test: `dart:async`, `package:flutter/semantics.dart`.)

Aggiungi i 4 test nel gruppo `ProfileScreen`, dopo `realProfileOverrides`:

```dart
    testWidgets(
      'N301: durante il caricamento mostra "—", mai "Scegli uno username", e '
      'la riga non apre il foglio',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeProfileApi api = _FakeProfileApi()
          ..profiles['u1'] = {'id': 'u1', 'username': 'riderone', 'display_name': 'Rider One'}
          ..gate = Completer<void>();
        addTearDown(() {
          if (!api.gate!.isCompleted) api.gate!.complete();
        });

        await tester.pumpWidget(
          _profileApp(prefs, db, extraOverrides: realProfileOverrides('u1', api)),
        );
        await tester.pump();

        expect(find.text('Scegli uno username'), findsNothing);
        expect(find.text('— follower · — following'), findsOneWidget);
        expect(find.text('0 follower · 0 following'), findsNothing);

        // Nessun foglio: non c'è ancora niente da modificare.
        await tester.tap(find.byKey(const ValueKey('profile-identity-row')));
        await tester.pumpAndSettle();
        expect(find.text('Modifica profilo'), findsNothing);

        api.gate!.complete();
        await tester.pumpAndSettle();
        expect(find.text('@riderone'), findsOneWidget);
        expect(find.text('0 follower · 0 following'), findsOneWidget);

        await _settle(tester);
      },
    );

    testWidgets(
      'N301: fetch fallito → "Profilo non disponibile" e la riga riprova, '
      'invece di aprire il foglio con i campi vuoti',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeProfileApi api = _FakeProfileApi()
          ..profiles['u1'] = {'id': 'u1', 'username': 'riderone', 'display_name': 'Rider One'}
          ..throwOnFetch = true;

        await tester.pumpWidget(
          _profileApp(prefs, db, extraOverrides: realProfileOverrides('u1', api)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Profilo non disponibile'), findsOneWidget);
        expect(find.text('Scegli uno username'), findsNothing);
        expect(find.text('Riprova ›'), findsOneWidget);

        api.throwOnFetch = false;
        await tester.tap(find.byKey(const ValueKey('profile-identity-row')));
        await tester.pumpAndSettle();

        // Il tap ha riletto il profilo, non aperto un foglio vuoto.
        expect(find.text('Modifica profilo'), findsNothing);
        expect(find.text('@riderone'), findsOneWidget);

        await _settle(tester);
      },
    );

    testWidgets(
      'A71: dopo un upload riuscito l\'avatar cambia anche dentro il foglio, '
      'senza chiuderlo',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeProfileApi api = _FakeProfileApi()..profiles['u1'] = {'id': 'u1'};

        await tester.pumpWidget(
          _profileApp(prefs, db, extraOverrides: realProfileOverrides('u1', api)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('profile-identity-row')));
        await tester.pumpAndSettle();
        expect(find.text('Modifica profilo'), findsOneWidget);
        expect(find.byType(Image), findsNothing);

        // Esito di un upload riuscito: `uploadAvatarAction` scrive la riga e
        // invalida `myProfileProvider`.
        api.profiles['u1']!['avatar_url'] = 'https://storage.test/avatars/u1/avatar.jpg?v=1';
        final ProviderContainer container = ProviderScope.containerOf(
          tester.element(find.byType(ProfileScreen)),
        );
        container.invalidate(myProfileProvider);
        await tester.pumpAndSettle();

        // Riga sottostante + foglio aperto: due avatar, entrambi aggiornati.
        final List<Image> avatars = tester.widgetList<Image>(find.byType(Image)).toList();
        expect(avatars, hasLength(2));
        for (final Image avatar in avatars) {
          expect((avatar.image as NetworkImage).url, endsWith('avatar.jpg?v=1'));
        }

        await _settle(tester);
      },
    );

    testWidgets(
      'N285: i due campi del foglio sono annunciati come "Nome" e "Username"',
      (tester) async {
        _useTallSurface(tester);
        final KitePreferences prefs = await _prefsWith({});
        final _FakeProfileApi api = _FakeProfileApi()..profiles['u1'] = {'id': 'u1'};
        final SemanticsHandle handle = tester.ensureSemantics();

        await tester.pumpWidget(
          _profileApp(prefs, db, extraOverrides: realProfileOverrides('u1', api)),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('profile-identity-row')));
        await tester.pumpAndSettle();

        final SemanticsNode nome = tester.getSemantics(find.byType(TextField).at(0));
        expect(nome.label, 'Nome');
        expect(nome.getSemanticsData().hasFlag(SemanticsFlag.isTextField), isTrue);

        final SemanticsNode username = tester.getSemantics(find.byType(TextField).at(1));
        expect(username.label, 'Username');

        handle.dispose();
        await _settle(tester);
      },
    );
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/data/profile_repository_test.dart test/ui/profile_paywall_test.dart` →
- A72: `No named parameter with the name 'compressAvatar'` e `Undefined name 'kMaxAvatarSourceBytes'` (errori di compilazione);
- N301 (loading): `Expected: exactly one matching candidate` per `'— follower · — following'` (c'è `'Scegli uno username'` + `'0 follower · 0 following'`);
- N301 (errore): `Found 0 widgets with text "Profilo non disponibile"`;
- A71: `Expected: an object with length of <2> Actual: [Image] which has length of <1>`;
- N285: `Expected: 'Nome' Actual: ''`.

- [ ] **Step 3: Implementazione minima**

`lib/data/community/profile_repository.dart` — accanto a `compressAvatarBytes` (riga 265), aggiungi (e `import 'dart:isolate';` in cima):

```dart
/// Tetto sui byte grezzi accettati dal picker (A72). Oltre questo non si
/// prova nemmeno a decodificare: `img.decodeImage` allocherebbe il bitmap
/// decompresso (una foto da 48 MP ≈ 190 MB) prima di scoprire che è troppo
/// grande, e su un telefono con poca RAM l'OS termina l'app.
const int kMaxAvatarSourceBytes = 10 * 1024 * 1024;

/// Seam di compressione — iniettabile perché [compressAvatarInIsolate] gira
/// su un isolate vero, cosa che `testWidgets` (zona a tempo finto) non può
/// attendere: i widget test passano una funzione sincrona.
typedef AvatarCompressor = Future<Uint8List> Function(Uint8List bytes);

/// [compressAvatarBytes] fuori dall'isolate UI (A72) — decodifica, resize e
/// fino a 8 `encodeJpg` sono centinaia di ms su un'immagine grande, e
/// bloccavano l'interfaccia con il solo feedback di un'opacità a 0.5.
/// Funzione pura, quindi trasferibile senza catturare stato.
Future<Uint8List> compressAvatarInIsolate(Uint8List bytes) =>
    Isolate.run(() => compressAvatarBytes(bytes));
```

Costruttore (riga 324) e `uploadAvatar` (369-385):

```dart
class ProfileRepository {
  ProfileRepository(
    this._api, {
    DateTime Function()? now,
    AvatarCompressor? compressAvatar,
  }) : _now = now ?? DateTime.now,
       _compressAvatar = compressAvatar ?? compressAvatarInIsolate;

  final ProfileApi _api;
  final DateTime Function() _now;
  final AvatarCompressor _compressAvatar;
```

```dart
  Future<String> uploadAvatar({required String userId, required Uint8List bytes}) async {
    if (bytes.lengthInBytes > kMaxAvatarSourceBytes) {
      throw const ProfileValidationException(
        'Immagine troppo grande — scegline una più piccola.',
      );
    }
    final Uint8List compressed = await _compressAvatar(bytes);
    final String publicUrl = await _api.uploadAvatarBytes(userId: userId, bytes: compressed);
    final String bustedUrl = '$publicUrl?v=${_now().millisecondsSinceEpoch}';
    await _api.updateProfile(userId, {'avatar_url': bustedUrl});
    return bustedUrl;
  }
```

`profileCountsProvider` (506-518) — l'errore smette di travestirsi da zero (N301):

```dart
final profileCountsProvider = FutureProvider.family<ProfileCounts, String>((ref, userId) async {
  final ProfileRepository? repo = ref.watch(profileRepositoryProvider);
  if (repo == null) return const ProfileCounts(followers: 0, following: 0);
  try {
    return await repo.counts(userId);
  } catch (e, st) {
    // Prima tornava `ProfileCounts(0, 0)`: "0 follower" è un dato, non un
    // errore, e l'utente non aveva modo di distinguerli.
    KiteLog.w('profile', 'counts follower falliti per $userId', error: e, stackTrace: st);
    rethrow;
  }
});
```

`lib/ui/screens/profile/profile_screen.dart` — `_RealIdentitySection.build` (355-448):

```dart
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(profileRepositoryProvider) == null) return const SizedBox.shrink();

    final AsyncValue<Profile?> profileAsync = ref.watch(myProfileProvider);
    final AsyncValue<ProfileCounts> countsAsync = ref.watch(profileCountsProvider(userId));
    final Profile? profile = profileAsync.valueOrNull;
    final bool loading = profileAsync.isLoading;
    // Dopo E0.7 un fetch fallito viene loggato e restituisce `null`: a
    // caricamento finito `null` significa "profilo non recuperato", non
    // "profilo vuoto" (N301) — il trigger `handle_new_user` garantisce che
    // una riga esista sempre per un utente reale.
    final bool unavailable = !loading && profile == null;

    final String usernameLabel;
    if (loading) {
      usernameLabel = '—';
    } else if (profile == null) {
      usernameLabel = 'Profilo non disponibile';
    } else {
      final String? username = profile.username;
      usernameLabel = username != null ? '@$username' : 'Scegli uno username';
    }

    final ProfileCounts? counts = unavailable ? null : countsAsync.valueOrNull;
    final String countsLabel = counts == null
        ? '— follower · — following'
        : '${counts.followers} follower · ${counts.following} following';
    final String trailingLabel = loading
        ? '—'
        : (unavailable ? 'Riprova ›' : 'Modifica ›');

    VoidCallback? onTap;
    if (unavailable) {
      onTap = () {
        ref.invalidate(myProfileProvider);
        ref.invalidate(profileCountsProvider(userId));
      };
    } else if (!loading) {
      onTap = () => showModalBottomSheet<void>(
        context: context,
        backgroundColor: colors.bgRaised,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
        ),
        builder: (BuildContext sheetContext) =>
            _EditProfileSheet(userId: userId, profile: profile),
      );
    }

    return Semantics(
      button: onTap != null,
      label: unavailable ? 'Riprova' : 'Modifica profilo',
      child: InkWell(
        key: const ValueKey('profile-identity-row'),
        borderRadius: BorderRadius.circular(KiteRadii.r2),
        onTap: onTap,
        child: Container(
          // ... invariato, con:
          //   _AvatarCircle(colors: colors, avatarUrl: profile?.avatarUrl, size: 40)
          //   Text(usernameLabel, ...)
          //   Text(countsLabel, ...)
          //   Text(trailingLabel, ...)
        ),
      ),
    );
  }
```

`_EditProfileSheetState` — profilo vivo (A71). Aggiungi il getter dopo `String? _error;` (riga 509):

```dart
  /// `widget.profile` è la fotografia del momento in cui il foglio si è
  /// aperto: dopo un upload avatar riuscito è già vecchia (A71).
  /// `myProfileProvider` viene invalidato da ogni azione di mutazione, quindi
  /// è la sola fonte aggiornata.
  Profile? get _liveProfile => ref.read(myProfileProvider).valueOrNull ?? widget.profile;
```

`_pickAvatar` (514) — limiti del picker:

```dart
      final XFile? file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        // A72: il ridimensionamento avviene già lato piattaforma, così i byte
        // che arrivano a `compressAvatarBytes` non sono mai un bitmap da
        // decine di megapixel.
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
```

`_save` (530-545) — confronta con il profilo vivo:

```dart
      final Profile? current = _liveProfile;
      final String displayName = _displayNameController.text.trim();
      final String username = _usernameController.text.trim();
      if (displayName.isNotEmpty && displayName != (current?.displayName ?? '')) {
        await setDisplayNameAction(ref, displayName);
      }
      if (username.isNotEmpty && username != (current?.username ?? '')) {
        await claimUsernameAction(ref, username);
      }
```

`build` del foglio (561-600) — l'avatar segue il provider:

```dart
  @override
  Widget build(BuildContext context) {
    final KiteColors colors = context.kiteColors;
    // A71: `watch`, non `widget.profile` — dopo `uploadAvatarAction` il
    // provider è invalidato e il cerchio deve mostrare la nuova immagine
    // senza chiudere e riaprire il foglio.
    final Profile? profile = ref.watch(myProfileProvider).valueOrNull ?? widget.profile;
    return SafeArea(
      // ... invariato fino all'avatar ...
                  child: Opacity(
                    opacity: _pickingAvatar ? 0.5 : 1,
                    child: _AvatarCircle(colors: colors, avatarUrl: profile?.avatarUrl, size: 72),
                  ),
      // ... resto invariato ...
```

`_EditField` (611-645) — etichetta associata al campo (N285):

```dart
class _EditField extends StatelessWidget {
  const _EditField({required this.colors, required this.label, required this.controller});

  final KiteColors colors;
  final String label;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    // N285: la MonoLabel sopra il campo è solo visiva — VoiceOver annunciava
    // "campo di testo" senza sapere quale. `MergeSemantics` + `Semantics`
    // fondono etichetta e campo in un unico nodo ("Nome, campo di testo,
    // <valore>"); la label visiva viene esclusa per non farsi leggere due
    // volte (e in maiuscolo).
    return MergeSemantics(
      child: Semantics(
        label: label,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(child: MonoLabel(label, color: colors.textTertiary)),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                border: Border.all(color: colors.hairline),
                borderRadius: BorderRadius.circular(KiteRadii.r2),
              ),
              child: TextField(
                controller: controller,
                style: TextStyle(fontFamily: 'Archivo', fontSize: 13.5, color: colors.textPrimary),
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(vertical: 13),
                  border: InputBorder.none,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
```

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/data/profile_repository_test.dart test/ui/profile_paywall_test.dart test/ui/feed_test.dart` → verdi (`feed_test` costruisce `ProfileRepository(api)` posizionalmente: il nuovo parametro è opzionale; il test "compresses, uploads, then writes a cache-busted avatar_url" continua a usare il percorso reale con `Isolate.run`, che in un `test()` normale — zona asincrona vera — funziona). `flutter analyze` → 0 issue. `flutter test` → verde.

- [ ] **Step 5: Commit**

```
git add lib/data/community/profile_repository.dart lib/ui/screens/profile/profile_screen.dart test/data/profile_repository_test.dart test/ui/profile_paywall_test.dart
git commit -m "fix(profile): identità con loading/errore reali, foglio Modifica che segue il profilo, avatar limitato e compresso fuori dalla UI, campi etichettati

Chiude A71, A72, N301, N285.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

---

### Task E6.15: Onboarding step 3 — la selezione muore con la query, SKIP scarta davvero, ricerca in corso visibile

**Chiude:** A69, N113, N306
**Files:**
- Modify: `lib/ui/screens/onboarding/step3_home_spot.dart:27-31, 46-49, 74-79, 87-99, 118-129, 143-147`
- Modify: `lib/ui/screens/onboarding/onboarding_flow.dart:114-122`
- Test: `test/ui/onboarding_test.dart` (fake `_FakeSpotApi` esistente + gruppo `Step 3 home spot`)
**Interfaces:**
- Consumes: `spotRepositoryProvider` / `spotSearchProvider` (`lib/data/community/spot_repository.dart:144, 174`), `SpotInfo` (`lib/domain/community_models.dart`), `OnboardingScaffold`/`OnboardingSelectableCard` (`onboarding_common.dart`), `KitePreferences.setHomeSpot` (`lib/data/providers.dart`), `_FakeSpotApi`/`_appWith`/`_freshPrefs`/`_freshDb`/`_settle` già in `test/ui/onboarding_test.dart:18-81`
- Produces: `HomeSpotStep.onSelect` cambia tipo in `ValueChanged<String?>` (`null` = deseleziona); costante `_kSearchingMessage = 'Ricerca in corso…'`; invariante su cui contano E6.16 e E7: la CTA dello step 3 legge `Set as home spot` **solo** quando lo spot selezionato è fra i risultati a schermo, altrimenti `Continue without one`.

- [ ] **Step 1: Scrivi il test che fallisce**

In testa a `test/ui/onboarding_test.dart` aggiungere `import 'dart:async';` e il cancello nel fake esistente (`_FakeSpotApi`, righe 18-39):

```dart
class _FakeSpotApi implements SpotApi {
  final List<Map<String, dynamic>> rows = [];
  final List<String> callLog = [];

  /// N306 — finché è aperto, `searchByName` resta appesa: è così che il test
  /// osserva lo stato "ricerca in corso" senza dipendere da timing reale.
  Completer<void>? gate;

  @override
  Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async {
    callLog.add('searchByName:$query');
    final Completer<void>? pending = gate;
    if (pending != null) await pending.future;
    final String needle = query.toLowerCase();
    return [
      for (final row in rows)
        if ((row['name'] as String).toLowerCase().contains(needle)) row,
    ];
  }

  @override
  Future<Map<String, dynamic>?> fetchById(String id) async {
    for (final row in rows) {
      if (row['id'] == id) return row;
    }
    return null;
  }
}
```

Accanto a `_kSpotUuid` (riga 12):

```dart
const String _kOtherSpotUuid = '550e8400-e29b-41d4-a716-446655440001';

/// Porta il flusso allo step 3 (1 → CONTINUE → 2 → SKIP → 3), il percorso
/// che ogni test del gruppo ripete identico.
Future<void> _toStep3(WidgetTester tester) async {
  await tester.tap(find.text('CONTINUE'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('SKIP'));
  await tester.pumpAndSettle();
}
```

In coda al gruppo `Step 3 home spot (ui-spec §3 1.3) — real search as of T11` (dopo il test di riga 306):

```dart
    testWidgets(
      'A69: cambiando ricerca dopo una selezione la CTA torna "CONTINUE WITHOUT ONE" '
      'e non salva lo spot che non è più a schermo',
      (tester) async {
        final KitePreferences prefs = await _freshPrefs();
        final _FakeSpotApi spotApi = _FakeSpotApi()
          ..rows.add({'id': _kSpotUuid, 'name': 'Lo Stagnone', 'lat': 37.86, 'lon': 12.46, 'country': 'IT'})
          ..rows.add({'id': _kOtherSpotUuid, 'name': 'Punta San Teodoro', 'lat': 40.79, 'lon': 9.67, 'country': 'IT'});

        await tester.pumpWidget(
          _appWith(
            prefs,
            _freshDb(),
            extraOverrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
          ),
        );
        await tester.pumpAndSettle();
        await _toStep3(tester);

        await tester.enterText(find.byType(TextField), 'stagnone');
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lo Stagnone'));
        await tester.pumpAndSettle();
        expect(find.text('SET AS HOME SPOT'), findsOneWidget);

        // La selezione appartiene alla query che l'ha prodotta: decade al
        // primo carattere nuovo, non 300ms dopo.
        await tester.enterText(find.byType(TextField), 'punta');
        await tester.pump();
        expect(find.text('CONTINUE WITHOUT ONE'), findsOneWidget);
        expect(find.text('SET AS HOME SPOT'), findsNothing);

        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        expect(find.text('Punta San Teodoro'), findsOneWidget);
        expect(find.text('SET AS HOME SPOT'), findsNothing);

        // Toccare la CTA ora prosegue senza spot, non salva Lo Stagnone.
        await tester.tap(find.byType(ElevatedButton));
        await tester.pumpAndSettle();
        expect(find.text('Three permissions, three reasons'), findsOneWidget);
        await tester.tap(find.text('START RIDING'));
        await tester.pumpAndSettle();

        expect(prefs.homeSpot, isNull);
        await _settle(tester);
      },
    );

    testWidgets('N113: SKIP dopo aver toccato uno spot non lo persiste come home spot', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      final _FakeSpotApi spotApi = _FakeSpotApi()
        ..rows.add({'id': _kSpotUuid, 'name': 'Lo Stagnone', 'lat': 37.86, 'lon': 12.46, 'country': 'IT'});

      await tester.pumpWidget(
        _appWith(
          prefs,
          _freshDb(),
          extraOverrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
        ),
      );
      await tester.pumpAndSettle();
      await _toStep3(tester);

      await tester.enterText(find.byType(TextField), 'stagnone');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lo Stagnone'));
      await tester.pumpAndSettle();
      expect(find.text('SET AS HOME SPOT'), findsOneWidget);

      // Ci ripensa e usa il link SKIP in alto: deve scartare la selezione.
      await tester.tap(find.text('SKIP'));
      await tester.pumpAndSettle();
      expect(find.text('Three permissions, three reasons'), findsOneWidget);
      await tester.tap(find.text('START RIDING'));
      await tester.pumpAndSettle();

      expect(prefs.onboardingDone, isTrue);
      expect(prefs.homeSpot, isNull);
      await _settle(tester);
    });

    testWidgets('N306: durante la ricerca dice "Ricerca in corso…", non mostra un elenco RESULTS vuoto', (
      tester,
    ) async {
      final KitePreferences prefs = await _freshPrefs();
      final Completer<void> gate = Completer<void>();
      final _FakeSpotApi spotApi = _FakeSpotApi()
        ..gate = gate
        ..rows.add({'id': _kSpotUuid, 'name': 'Lo Stagnone', 'lat': 37.86, 'lon': 12.46, 'country': 'IT'});

      await tester.pumpWidget(
        _appWith(
          prefs,
          _freshDb(),
          extraOverrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))],
        ),
      );
      await tester.pumpAndSettle();
      await _toStep3(tester);

      await tester.enterText(find.byType(TextField), 'stagnone');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

      expect(find.text('Ricerca in corso…'), findsOneWidget);
      expect(find.text('RESULTS'), findsNothing);
      expect(find.text('Nessuno spot trovato.'), findsNothing);

      gate.complete();
      await tester.pumpAndSettle();

      expect(find.text('Ricerca in corso…'), findsNothing);
      expect(find.text('RESULTS'), findsOneWidget);
      expect(find.text('Lo Stagnone'), findsOneWidget);
    });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/onboarding_test.dart` → tre rossi:
- A69: `Expected: exactly one matching candidate / Actual: _TextFinder:<zero widgets with text "CONTINUE WITHOUT ONE">` (la CTA resta `SET AS HOME SPOT`) e, se si arriva in fondo, `Expected: null / Actual: '550e8400-e29b-41d4-a716-446655440000'`;
- N113: `Expected: null / Actual: '550e8400-e29b-41d4-a716-446655440000'`;
- N306: `Expected: exactly one matching candidate / Actual: _TextFinder:<zero widgets with text "Ricerca in corso…">` seguito da `Actual: _TextFinder:<exactly one widget with text "RESULTS">` (l'intestazione vuota che il difetto descrive).

- [ ] **Step 3: Implementazione minima**

`lib/ui/screens/onboarding/step3_home_spot.dart` — nuova costante accanto alle altre tre (righe 29-31):

```dart
const String _kOfflineMessage = 'Serve una connessione per cercare uno spot.';
const String _kEmptyPromptMessage = 'Cerca uno spot per nome.';
const String _kNoResultsMessage = 'Nessuno spot trovato.';
const String _kSearchingMessage = 'Ricerca in corso…';
```

Firma del callback (righe 46-49):

```dart
  /// `null` — nulla di selezionato: né appena aperto lo step, né dopo che
  /// l'utente ha cambiato ricerca (A69: una selezione non sopravvive alla
  /// query che l'ha prodotta). Con `null` la CTA legge "Continue without
  /// one" e prosegue senza salvare.
  final String? selectedSpotId;
  final ValueChanged<String?> onSelect;
```

`_onChanged` (righe 74-79):

```dart
  void _onChanged(String value) {
    // A69 — la selezione decade *subito*, prima del debounce: fra il tasto
    // premuto e i nuovi risultati la CTA non deve mai promettere di salvare
    // uno spot che non è più a schermo.
    if (widget.selectedSpotId != null) widget.onSelect(null);
    _debounce?.cancel();
    _debounce = Timer(_kSearchDebounce, () {
      if (mounted) setState(() => _query = value.trim());
    });
  }
```

`build` — stati e CTA (righe 87-99 e 143-147):

```dart
    final bool offline = ref.watch(spotRepositoryProvider) == null;
    final AsyncValue<List<SpotInfo>> resultsAsync = (_query.isEmpty || offline)
        ? const AsyncValue.data(<SpotInfo>[])
        : ref.watch(spotSearchProvider(_query));
    final List<SpotInfo> results = resultsAsync.valueOrNull ?? const [];

    // N306 — la richiesta in volo ha un suo stato: prima si mostrava
    // l'intestazione "Results" con zero righe sotto, indistinguibile da
    // "nessun risultato".
    final bool searching =
        !offline && _query.isNotEmpty && resultsAsync.isLoading;

    final String statusMessage = offline
        ? _kOfflineMessage
        : _query.isEmpty
        ? _kEmptyPromptMessage
        : searching
        ? _kSearchingMessage
        : results.isEmpty
        ? _kNoResultsMessage
        : '';

    // A69, seconda barriera: anche se il parent conservasse un id vecchio, la
    // CTA promette di salvare solo uno spot effettivamente visibile.
    final bool canSetHome =
        widget.selectedSpotId != null &&
        results.any((SpotInfo s) => s.id == widget.selectedSpotId);
```

```dart
      footer: KitePrimaryButton(
        colors: widget.colors,
        label: canSetHome ? 'Set as home spot' : 'Continue without one',
        // Senza uno spot visibile la CTA prosegue *scartando* (onSkip azzera
        // la selezione nel parent), non salva silenziosamente.
        onPressed: canSetHome ? widget.onContinue : widget.onSkip,
      ),
```

`lib/ui/screens/onboarding/onboarding_flow.dart` — `case 3` (righe 114-122):

```dart
      case 3:
        return HomeSpotStep(
          colors: colors,
          selectedSpotId: _homeSpotId,
          onSelect: (String? v) => setState(() => _homeSpotId = v),
          onContinue: _next,
          // N113 — "prosegui senza" deve davvero scartare: sia il link SKIP
          // sia la CTA "Continue without one" passano di qui, e `_finish`
          // scriverebbe altrimenti lo spot toccato per sbaglio.
          onSkip: () => setState(() {
            _homeSpotId = null;
            _step += 1;
          }),
          onBack: _back,
        );
```

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/onboarding_test.dart` → verde, compresi i test preesistenti `a real search result can be selected…` (riga 247) e `completing all 4 steps with a searched home spot…` (riga 367): nessuno dei due ri-digita dopo la selezione, quindi `canSetHome` resta vero e `prefs.homeSpot` vale ancora `_kSpotUuid`. Poi `flutter test` → verde e `flutter analyze` → 0 issue.

- [ ] **Step 5: Commit**

```
git add lib/ui/screens/onboarding/step3_home_spot.dart lib/ui/screens/onboarding/onboarding_flow.dart test/ui/onboarding_test.dart
git commit -m "fix(onboarding): step 3 — la selezione decade col cambio ricerca, SKIP la scarta, ricerca in corso visibile (A69, N113, N306)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E6.16: Controlli condivisi — toggle, chip, segmenti, card e step indicator parlanti e toccabili

**Chiude:** N271, N276, N284, N286
**Files:**
- Modify: `lib/ui/foundation/widgets/kite_toggle.dart:16-68`
- Modify: `lib/ui/foundation/widgets/kite_chips.dart:13-59, 143-183`
- Modify: `lib/ui/foundation/widgets/step_indicator.dart:29-47`
- Modify: `lib/ui/screens/onboarding/onboarding_common.dart:225-248, 266-289`
- Modify: `lib/ui/screens/onboarding/step4_permissions.dart:157`
- Modify: `lib/ui/screens/onboarding/step1_sport.dart:38`
- Test: `test/ui/widgets_test.dart`, `test/ui/onboarding_test.dart`
**Interfaces:**
- Consumes: `KiteColors` (`lib/ui/foundation/tokens.dart`), `KiteText.uppercase` (`typography.dart`), `_wrap`/`_colors` già in `test/ui/widgets_test.dart:15-20`, `_appWith`/`_freshPrefs`/`_freshDb` (`test/ui/onboarding_test.dart:48-66`), `_toStep3` (E6.15)
- Produces: `KiteToggle({..., String? semanticLabel})` e `KiteToggle.minTapTarget` (già esistente, ora anche `KiteChip.minTapTarget = 48`); `KiteChip`/`_Segment` espongono `button + selected + label + onTap` con contenuto escluso; `OnboardingSelectableCard` espone `checked + inMutuallyExclusiveGroup` senza label propria; `StepIndicator` espone la label `'Step $currentStep of $stepCount'`. **Regola che vale per tutti i task successivi (E6.17 compreso):** `Semantics(excludeSemantics: true)` scarta anche le azioni dei figli, quindi ogni nodo che esclude deve dichiarare la propria `onTap`, altrimenti VoiceOver e Switch Control lo vedono inattivabile.

- [ ] **Step 1: Scrivi il test che fallisce**

In coda a `test/ui/widgets_test.dart` (dentro `main()`, dopo il test `KiteIcon renders every required icon…`):

```dart
  group('a11y dei controlli condivisi (E6.16)', () {
    testWidgets('N271: KiteToggle ha label, stato toggled e azione di tap', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      bool value = false;
      await tester.pumpWidget(
        _wrap(
          StatefulBuilder(
            builder: (BuildContext context, StateSetter setState) => KiteToggle(
              colors: _colors,
              value: value,
              semanticLabel: 'Apple Health',
              onChanged: (bool v) => setState(() => value = v),
            ),
          ),
        ),
      );

      expect(
        tester.getSemantics(find.byType(KiteToggle)),
        containsSemantics(
          label: 'Apple Health',
          isToggled: false,
          isEnabled: true,
          hasEnabledState: true,
          hasToggledState: true,
          hasTapAction: true,
        ),
      );

      await tester.tap(find.byType(KiteToggle));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.byType(KiteToggle)),
        containsSemantics(label: 'Apple Health', isToggled: true),
      );
      handle.dispose();
    });

    testWidgets('N271: un KiteToggle bloccato (onChanged null) si annuncia disabilitato', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _wrap(
          const KiteToggle(colors: _colors, value: true, onChanged: null, semanticLabel: 'Location'),
        ),
      );
      expect(
        tester.getSemantics(find.byType(KiteToggle)),
        containsSemantics(label: 'Location', isToggled: true, isEnabled: false, hasEnabledState: true),
      );
      handle.dispose();
    });

    testWidgets('N276/N284: KiteChip è alto >= 48 e dichiara selected, non solo il colore', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 320,
            child: KiteFilterRow(
              colors: _colors,
              labels: const ['Height', 'Airtime'],
              selectedIndex: 1,
              onChanged: (_) {},
            ),
          ),
        ),
      );

      expect(tester.getSize(find.byType(KiteChip).first).height, greaterThanOrEqualTo(48));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));

      expect(
        tester.getSemantics(find.byType(KiteChip).at(1)),
        containsSemantics(label: 'Airtime', isButton: true, isSelected: true, hasTapAction: true),
      );
      expect(
        tester.getSemantics(find.byType(KiteChip).first),
        containsSemantics(label: 'Height', isSelected: false),
      );
      // Il chip resta disegnato 28px: cresce solo l'area toccabile.
      expect(find.text('HEIGHT'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('N284: il segmento attivo di KiteSegmentedControl si annuncia selected', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 320,
            child: KiteSegmentedControl(
              colors: _colors,
              labels: const ['Week', 'Month'],
              selectedIndex: 0,
              onChanged: (_) {},
            ),
          ),
        ),
      );

      expect(
        tester.getSemantics(find.text('WEEK')),
        containsSemantics(label: 'Week', isButton: true, isSelected: true, hasTapAction: true),
      );
      expect(
        tester.getSemantics(find.text('MONTH')),
        containsSemantics(label: 'Month', isSelected: false),
      );
      handle.dispose();
    });

    testWidgets('N286: StepIndicator annuncia a che passo siamo', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _wrap(
          const SizedBox(
            width: 300,
            child: StepIndicator(colors: _colors, stepCount: 4, currentStep: 2),
          ),
        ),
      );
      expect(find.bySemanticsLabel('Step 2 of 4'), findsOneWidget);
      handle.dispose();
    });
  });
```

In coda a `test/ui/onboarding_test.dart` (dentro `main()`, dopo il gruppo `Step 4 permissions`), la verifica end-to-end sul flusso reale:

```dart
  testWidgets(
    'N271/N284/N286: onboarding — progresso annunciato, card di scelta con stato, toggle con nome',
    (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_appWith(prefs, _freshDb()));
      await tester.pumpAndSettle();

      // Il progresso è annunciato una volta sola: il testo visibile
      // "STEP 1 OF 4" è escluso, la label vive sull'indicatore.
      expect(find.text('STEP 1 OF 4'), findsOneWidget);
      expect(find.bySemanticsLabel('Step 1 of 4'), findsOneWidget);

      expect(
        tester.getSemantics(find.text('Wingfoil')),
        containsSemantics(isChecked: true, isInMutuallyExclusiveGroup: true),
      );
      expect(tester.getSemantics(find.text('Kitesurf')), containsSemantics(isChecked: false));
      // Il '✓' del checkbox non va letto come "check mark".
      expect(find.bySemanticsLabel('✓'), findsNothing);

      await tester.tap(find.text('CONTINUE')); // 1 -> 2
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Step 2 of 4'), findsOneWidget);

      await tester.tap(find.text('SKIP')); // 2 -> 3
      await tester.pumpAndSettle();
      await tester.tap(find.text('SKIP')); // 3 -> 4
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Step 4 of 4'), findsOneWidget);

      final Finder healthToggle = find.byType(KiteToggle).at(2);
      await tester.ensureVisible(healthToggle);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(healthToggle),
        containsSemantics(label: 'Apple Health', isToggled: false, hasTapAction: true),
      );
      expect(
        tester.getSemantics(find.byType(KiteToggle).first),
        containsSemantics(label: 'Location', isEnabled: false),
      );
      handle.dispose();
    },
  );
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/widgets_test.dart test/ui/onboarding_test.dart` → cinque rossi:
- N271: `containsSemantics` fallisce su `label: 'Apple Health'` (nessuna label sul nodo) e la firma `semanticLabel:` non compila — `flutter test` si ferma con `Error: No named parameter with the name 'semanticLabel'`;
- N276: `Expected: a value greater than or equal to <48.0> / Actual: <28.35>` e `meetsGuideline(iOSTapTargetGuideline)` riporta il chip sotto i 44pt;
- N284 chip/segmenti: `isSelected` non impostato (`SemanticsFlag.isSelected` assente);
- N284 card onboarding: `isChecked`/`isInMutuallyExclusiveGroup` assenti, e `find.bySemanticsLabel('✓')` trova un nodo;
- N286: `Expected: exactly one matching candidate / Actual: _SemanticsFinder:<zero widgets with semantic label "Step 2 of 4">`.

- [ ] **Step 3: Implementazione minima**

`lib/ui/foundation/widgets/kite_toggle.dart` — il widget intero:

```dart
class KiteToggle extends StatelessWidget {
  const KiteToggle({
    super.key,
    required this.colors,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final KiteColors colors;
  final bool value;
  final ValueChanged<bool>? onChanged;

  /// N271 — il pill non ha testo: senza questo, VoiceOver annuncia un nodo
  /// senza nome e l'utente non sa cosa sta accendendo. Il chiamante passa il
  /// titolo della riga che il toggle governa ('Notifications', 'Apple
  /// Health', 'Location').
  final String? semanticLabel;

  /// ui-spec §1.5: "min tap target 48×48".
  static const double minTapTarget = 48;

  @override
  Widget build(BuildContext context) {
    final Color track = value ? colors.ok : colors.bgRaised;
    final Color knob = value ? colors.bgInk : colors.textTertiary;
    // `excludeSemantics` scarta anche l'azione del GestureDetector figlio:
    // l'`onTap` va ridichiarata qui, altrimenti il nodo resta inattivabile
    // da VoiceOver e Switch Control (regola valida in tutto il repo).
    return Semantics(
      label: semanticLabel,
      toggled: value,
      enabled: onChanged != null,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: minTapTarget,
          height: minTapTarget,
          child: Center(
            child: AnimatedContainer(
              duration: KiteDurations.tick,
              curve: kiteCurve,
              width: 42,
              height: 26,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: track,
                borderRadius: BorderRadius.circular(KiteRadii.rFull),
                border: value ? null : Border.all(color: colors.hairline),
              ),
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: AnimatedContainer(
                duration: KiteDurations.tick,
                curve: kiteCurve,
                width: 18,
                height: 18,
                decoration: BoxDecoration(color: knob, shape: BoxShape.circle),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
```

`lib/ui/screens/onboarding/step4_permissions.dart:157` — passare il titolo della card:

```dart
              KiteToggle(
                colors: colors,
                value: value,
                onChanged: onChanged,
                semanticLabel: title,
              ),
```

`lib/ui/foundation/widgets/kite_chips.dart` — `KiteChip.build` e la costante:

```dart
  /// ui-spec §1.5: "min tap target 48×48". Il chip resta disegnato ~28px
  /// alto (ui-spec §2); a crescere è solo l'area toccabile attorno.
  static const double minTapTarget = 48;

  @override
  Widget build(BuildContext context) {
    final Color background = selected ? colors.textPrimary : Colors.transparent;
    final Color foreground = selected ? colors.bgInk : colors.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      // Label in caso naturale ('Airtime'), non il testo UPPERCASE del
      // figlio: si legge meglio ed evita il doppio annuncio.
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KiteRadii.r1),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: minTapTarget),
          // `widthFactor: 1` — nel Wrap di KiteFilterRow il chip deve
          // mantenere la propria larghezza intrinseca, non espandersi.
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(KiteRadii.r1),
                border: selected ? null : Border.all(color: colors.hairline),
              ),
              child: Text(
                KiteText.uppercase(label),
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  fontSize: 9.5,
                  letterSpacing: 0.1 * 9.5,
                  color: foreground,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
```

`_Segment.build` (già alto 48 dentro `KiteSegmentedControl`, manca solo lo stato):

```dart
  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: active,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? colors.bgRaised : Colors.transparent,
            border: showLeftDivider
                ? Border(left: BorderSide(color: colors.hairline))
                : null,
          ),
          child: Text(
            KiteText.uppercase(label),
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              fontSize: 10,
              letterSpacing: 0.1 * 10,
              color: active ? colors.textPrimary : colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
```

`lib/ui/foundation/widgets/step_indicator.dart:29-47`:

```dart
  @override
  Widget build(BuildContext context) {
    return Semantics(
      // N286 — le barre ambra sono l'unico indizio di progresso e sono mute.
      // La label sta qui una volta sola: gli step non ripetono più il testo
      // "Step N of 4" nell'albero semantico (vedi step1_sport.dart).
      label: 'Step $currentStep of $stepCount',
      excludeSemantics: true,
      child: Row(
        children: [
          for (int i = 1; i <= stepCount; i++) ...[
            if (i > 1) const SizedBox(width: KiteSpacing.s2),
            Expanded(
              child: Container(
                height: 2,
                decoration: BoxDecoration(
                  color: i <= currentStep ? colors.signal : colors.bgRaised,
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
```

`lib/ui/screens/onboarding/step1_sport.dart:38` — il testo resta a schermo (è nel mockup) ma smette di duplicare l'annuncio:

```dart
          ExcludeSemantics(child: MonoLabel('Step 1 of 4', color: colors.textTertiary)),
```

`lib/ui/screens/onboarding/onboarding_common.dart` — `OnboardingSelectableCard.build` (righe 225-248):

```dart
  @override
  Widget build(BuildContext context) {
    return Semantics(
      // N284 — nessuna `label` qui: il contenuto della card (sport, caption
      // metriche, nome dello spot) è informativo e va letto com'è. Si
      // aggiunge solo lo stato, che il bordo colorato da solo non comunica.
      checked: selected,
      inMutuallyExclusiveGroup: true,
      container: true,
      child: MergeSemantics(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(KiteRadii.r3),
            child: Container(
              padding: padding,
              decoration: BoxDecoration(
                color: selected ? colors.bgSurface : Colors.transparent,
                borderRadius: BorderRadius.circular(KiteRadii.r3),
                border: Border.all(
                  color: selected
                      ? accentColor.withValues(alpha: 0.5)
                      : colors.hairline,
                ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
```

`OnboardingCheckbox.build` (righe 266-289) — il quadratino è pura ridondanza visiva dello stato che ora la card dichiara:

```dart
  @override
  Widget build(BuildContext context) {
    // N284 — decorativo: lo stato lo porta OnboardingSelectableCard, e il
    // '✓' letterale verrebbe letto "check mark".
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? accentColor : null,
          borderRadius: BorderRadius.circular(3),
          border: selected ? null : Border.all(color: colors.hairlineStrong),
        ),
        child: selected
            ? Text(
                '✓',
                style: TextStyle(
                  fontFamily: 'IBMPlexMono',
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                  color: colors.bgInk,
                ),
              )
            : null,
      ),
    );
  }
```

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/widgets_test.dart test/ui/onboarding_test.dart` → verde. Attenzione ai test preesistenti che dipendono dai `✓`: `onboarding_test.dart:99` e `:120` usano `find.text('✓')`, che continua a trovarlo (`ExcludeSemantics` nasconde il nodo semantico, non il widget). Poi `flutter test` → verde (`feed_test.dart`, `leaderboard_test.dart`, `gear_test.dart` toccano i chip: `find.text('SPOT')`/`tester.tap` restano validi, il hit test non passa dall'albero semantico) e `flutter analyze` → 0 issue.

- [ ] **Step 5: Commit**

```
git add lib/ui/foundation/widgets/kite_toggle.dart lib/ui/foundation/widgets/kite_chips.dart lib/ui/foundation/widgets/step_indicator.dart lib/ui/screens/onboarding/onboarding_common.dart lib/ui/screens/onboarding/step4_permissions.dart lib/ui/screens/onboarding/step1_sport.dart test/ui/widgets_test.dart test/ui/onboarding_test.dart
git commit -m "fix(a11y): toggle, chip, segmenti, card e step indicator con nome, stato e tap target 48 (N271, N276, N284, N286)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E6.17: A11y trasversale — intestazioni navigabili, glifi parlanti, grafici con riassunto, label non duplicate

**Chiude:** N272, N281, N282, N287
**Files:**
- Create: `lib/ui/foundation/widgets/kite_semantics.dart`
- Create: `test/ui/a11y_semantics_test.dart`
- Modify: `lib/domain/weather_utils.dart` (due helper puri in coda al file)
- Modify: `lib/ui/foundation/widgets/mono_label.dart:12-42`
- Modify: `lib/ui/foundation/widgets/forecast_bars.dart:14-96`
- Modify: `lib/ui/foundation/widgets/wind_rose.dart:11-51`
- Modify: `lib/ui/foundation/widgets/metric_tile.dart:210-219`
- Modify: `lib/ui/foundation/widgets/delta_chip.dart:36-52`
- Modify: `lib/ui/shell/app_shell.dart:101-104`
- Modify: `lib/ui/screens/home/home_screen.dart:417-421, 431, 519-521, 603, 628-631`
- Modify: `lib/ui/screens/spot/spot_screen.dart:251, 382-386, 456-463, 615-618, 659-663`
- Modify: `lib/ui/screens/history/history_screen.dart:451, 780-783`
- Modify: `lib/ui/screens/feed/feed_screen.dart:108, 310-312, 756-774`
- Modify: `lib/ui/screens/feed/post_detail_screen.dart` (blocco `_ReactionBar` prodotto da E6.7/E6.8)
- Modify: `lib/ui/screens/leaderboard/leaderboard_screen.dart:123`
- Modify: `lib/ui/screens/gear/gear_screen.dart:266`
- Modify: `lib/ui/screens/coach/coach_screen.dart:149-152`
- Modify: `lib/ui/screens/session/session_detail_screen.dart:536-540, 761-765`
- Modify: `lib/ui/screens/session/jump_replay_screen.dart:1101-1114, 1160-1165`
- Modify: `lib/ui/screens/profile/profile_screen.dart:203, 881-884`
- Test: `test/domain/weather_utils_test.dart`, `test/ui/a11y_semantics_test.dart`
**Interfaces:**
- Consumes: `KiteText.titleLg`/`KiteText.label` (`lib/ui/foundation/typography.dart`), `HourlyForecast`/`WindNow` (`lib/domain/community_models.dart:118-157`), `MonoLabel` (`lib/ui/foundation/widgets/mono_label.dart`), la regola di E6.16 (`Semantics(excludeSemantics: true)` porta sempre la propria `onTap`), `_ReactionBar` e `_ReactionCountChip` prodotti da E6.7/E6.8 (`post_detail_screen.dart`), il bottone play/pausa prodotto da E6.11 (`jump_replay_screen.dart`)
- Produces: `class KiteScreenTitle extends StatelessWidget { const KiteScreenTitle(String text, {Key? key, required Color color, int? maxLines, TextOverflow? overflow}); }`; `class SpokenAs extends StatelessWidget { const SpokenAs({Key? key, required String label, required Widget child, VoidCallback? onTap}); }`; `MonoLabel({..., bool isHeader = false})`; `String hourlyWindSummary(List<HourlyForecast> hours)`; `String windRoseSummary({required String dirLabel, int? dirDeg})`; `ForecastBars({..., String? semanticsLabel})` e `WindRose({..., String? semanticsLabel})` (`null` = grafico decorativo, escluso dall'albero semantico). E7 localizzerà le stringhe introdotte qui.

- [ ] **Step 1: Scrivi il test che fallisce**

In coda a `test/domain/weather_utils_test.dart`, dentro `main()`:

```dart
  group('hourlyWindSummary / windRoseSummary (N272)', () {
    test('elenca ogni ora e chiude con la finestra migliore', () {
      expect(
        hourlyWindSummary(const [
          HourlyForecast(hourLabel: '08:00', windKt: 12, isBestWindow: false),
          HourlyForecast(hourLabel: '09:00', windKt: 14, isBestWindow: true),
          HourlyForecast(hourLabel: '10:00', windKt: 16, isBestWindow: true),
        ]),
        'Vento orario: 08:00 12 nodi, 09:00 14 nodi, 10:00 16 nodi. '
        'Finestra migliore 09:00–10:00.',
      );
    });

    test('senza finestra migliore si ferma alle ore, non ne inventa una', () {
      expect(
        hourlyWindSummary(const [
          HourlyForecast(hourLabel: '08:00', windKt: 12, isBestWindow: false),
        ]),
        'Vento orario: 08:00 12 nodi.',
      );
    });

    test('senza ore dichiara il dato mancante (data honesty)', () {
      expect(hourlyWindSummary(const []), 'Previsione oraria non disponibile.');
    });

    test('la rosa senza gradi si ferma alla sigla', () {
      expect(windRoseSummary(dirLabel: 'SSE'), 'Vento da SSE.');
      expect(windRoseSummary(dirLabel: 'SSE', dirDeg: 157), 'Vento da SSE, 157 gradi.');
    });
  });
```

Nuovo file `test/ui/a11y_semantics_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/domain/community_models.dart';
import 'package:kite/domain/weather_utils.dart';
import 'package:kite/ui/foundation/tokens.dart';
import 'package:kite/ui/foundation/widgets/delta_chip.dart';
import 'package:kite/ui/foundation/widgets/forecast_bars.dart';
import 'package:kite/ui/foundation/widgets/kite_semantics.dart';
import 'package:kite/ui/foundation/widgets/metric_tile.dart';
import 'package:kite/ui/foundation/widgets/mono_label.dart';
import 'package:kite/ui/foundation/widgets/wind_rose.dart';

const KiteColors _colors = KiteColors.dark;

Widget _wrap(Widget child) =>
    MaterialApp(home: Scaffold(body: Center(child: child)));

const List<HourlyForecast> _hours = [
  HourlyForecast(hourLabel: '08:00', windKt: 12, isBestWindow: false),
  HourlyForecast(hourLabel: '09:00', windKt: 14, isBestWindow: true),
  HourlyForecast(hourLabel: '10:00', windKt: 16, isBestWindow: true),
];

void main() {
  testWidgets('N272: ForecastBars col riassunto lo espone; senza riassunto sparisce dall\'ordine di lettura', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _wrap(
        SizedBox(
          width: 300,
          child: ForecastBars(
            colors: _colors,
            values: const [0.5, 0.8, 1.0],
            bestWindow: const {1, 2},
            semanticsLabel: hourlyWindSummary(_hours),
          ),
        ),
      ),
    );
    expect(
      find.bySemanticsLabel(
        'Vento orario: 08:00 12 nodi, 09:00 14 nodi, 10:00 16 nodi. '
        'Finestra migliore 09:00–10:00.',
      ),
      findsOneWidget,
    );

    await tester.pumpWidget(
      _wrap(
        const SizedBox(
          width: 300,
          child: ForecastBars(colors: _colors, values: [0.5, 0.8, 1.0]),
        ),
      ),
    );
    expect(find.bySemanticsLabel(RegExp('Vento')), findsNothing);
    handle.dispose();
  });

  testWidgets('N272: WindRose annuncia direzione e gradi, MetricTile.progress espone label e valore', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _wrap(
        WindRose(
          colors: _colors,
          directionDegrees: 157,
          semanticsLabel: windRoseSummary(dirLabel: 'SSE', dirDeg: 157),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Vento da SSE, 157 gradi.'), findsOneWidget);

    await tester.pumpWidget(
      _wrap(
        MetricTile.progress(
          colors: _colors,
          value: '71',
          fraction: '71%',
          progress: 0.71,
          label: 'Foil time',
        ),
      ),
    );
    expect(
      tester.getSemantics(find.byType(LinearProgressIndicator)),
      containsSemantics(label: 'Foil time', value: '71%'),
    );
    handle.dispose();
  });

  testWidgets('N282: DeltaChip non si legge "black up-pointing triangle"', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _wrap(const DeltaChip(colors: _colors, value: '1.2', direction: DeltaDirection.up)),
    );
    expect(find.bySemanticsLabel('in aumento di 1.2'), findsOneWidget);
    expect(find.bySemanticsLabel('▲ 1.2'), findsNothing);

    await tester.pumpWidget(
      _wrap(const DeltaChip(colors: _colors, value: '0.4', direction: DeltaDirection.down)),
    );
    expect(find.bySemanticsLabel('in calo di 0.4'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('N287: KiteScreenTitle e MonoLabel(isHeader) sono intestazioni, le caption no', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _wrap(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            KiteScreenTitle('History', color: _colors.textPrimary),
            MonoLabel('Settings', color: _colors.textTertiary, isHeader: true),
            MonoLabel('Foil time', color: _colors.textTertiary),
          ],
        ),
      ),
    );
    expect(tester.getSemantics(find.text('History')), containsSemantics(isHeader: true));
    expect(tester.getSemantics(find.text('SETTINGS')), containsSemantics(isHeader: true));
    expect(tester.getSemantics(find.text('FOIL TIME')), containsSemantics(isHeader: false));
    handle.dispose();
  });

  testWidgets('N281: SpokenAs sostituisce il contenuto invece di anteporsi, e porta la propria azione', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    bool tapped = false;
    await tester.pumpWidget(
      _wrap(
        SpokenAs(
          label: 'Step back',
          onTap: () => tapped = true,
          child: const Text('◂◂'),
        ),
      ),
    );

    expect(find.bySemanticsLabel('Step back'), findsOneWidget);
    // Il difetto era esattamente questo: label + testo figlio concatenati.
    expect(find.bySemanticsLabel('Step back ◂◂'), findsNothing);

    final SemanticsNode node = tester.getSemantics(find.text('◂◂'));
    expect(node, containsSemantics(isButton: true, hasTapAction: true));
    tester.binding.pipelineOwner.semanticsOwner!
        .performAction(node.id, SemanticsAction.tap);
    expect(tapped, isTrue);
    handle.dispose();
  });
}
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/domain/weather_utils_test.dart test/ui/a11y_semantics_test.dart` → non compila nemmeno: `Error: Method not found: 'hourlyWindSummary'`, `Error: Couldn't resolve the package 'kite/ui/foundation/widgets/kite_semantics.dart'`, `Error: No named parameter with the name 'semanticsLabel'` (ForecastBars, WindRose), `Error: No named parameter with the name 'isHeader'` (MonoLabel). È il rosso atteso: l'API su cui poggia il task non esiste ancora.

- [ ] **Step 3: Implementazione minima**

Nuovo file `lib/ui/foundation/widgets/kite_semantics.dart`:

```dart
/// Semantica condivisa (E6.17). Due soli mattoni più il flag `isHeader` di
/// [MonoLabel] coprono tutti e quattro i difetti dell'audit:
///
/// - [KiteScreenTitle] marca i titoli come intestazioni, così il rotore
///   "Intestazioni" di VoiceOver smette di essere vuoto (N287);
/// - [SpokenAs] *sostituisce* il contenuto letterale del figlio con una
///   frase — glifi Unicode usati come icone (N282) e grafici che altrimenti
///   sono buchi muti nell'ordine di lettura (N272).
///
/// Regola valida in tutto il repo (vedi E6.16): `Semantics(excludeSemantics:
/// true)` scarta anche le azioni dei figli, quindi ogni nodo che esclude
/// dichiara la propria `onTap`. Per questo [SpokenAs] la accetta.
library;

import 'package:flutter/material.dart';

import '../typography.dart';

/// Titolo di schermata — identico a prima nel disegno (`titleLg`), marcato
/// `header: true` nell'albero semantico.
class KiteScreenTitle extends StatelessWidget {
  const KiteScreenTitle(
    this.text, {
    super.key,
    required this.color,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final Color color;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(
        text,
        maxLines: maxLines,
        overflow: overflow,
        style: KiteText.titleLg(color: color),
      ),
    );
  }
}

/// Legge [label] al posto di quel che il figlio disegna. Usare solo quando
/// la label dice *tutto* quel che il figlio comunica: se il contenuto porta
/// informazione che la label non ripete, va letto il contenuto (niente
/// `Semantics(label:)` sopra, altrimenti Flutter li concatena — N281).
class SpokenAs extends StatelessWidget {
  const SpokenAs({
    super.key,
    required this.label,
    required this.child,
    this.onTap,
  });

  final String label;
  final Widget child;

  /// Presente solo se il nodo è attivabile: rende `button: true` e ridà
  /// l'azione che `excludeSemantics` avrebbe scartato.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      button: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      child: child,
    );
  }
}
```

In coda a `lib/domain/weather_utils.dart` (funzioni pure, testabili senza widget):

```dart
/// Riassunto parlato della striscia oraria (N272) — la previsione è una
/// feature Must e a VoiceOver arrivava solo come barre mute.
/// Elenca ogni ora e chiude con la finestra migliore quando esiste; con zero
/// ore lo dichiara invece di inventare un intervallo (data honesty).
String hourlyWindSummary(List<HourlyForecast> hours) {
  if (hours.isEmpty) return 'Previsione oraria non disponibile.';
  final String body = [
    for (final HourlyForecast h in hours) '${h.hourLabel} ${h.windKt} nodi',
  ].join(', ');
  final List<HourlyForecast> best = [
    for (final HourlyForecast h in hours)
      if (h.isBestWindow) h,
  ];
  if (best.isEmpty) return 'Vento orario: $body.';
  return 'Vento orario: $body. '
      'Finestra migliore ${best.first.hourLabel}–${best.last.hourLabel}.';
}

/// Riassunto parlato della rosa dei venti (N272). I gradi compaiono solo se
/// la sorgente li ha ([WindNow.dirDeg] è `null` su Home).
String windRoseSummary({required String dirLabel, int? dirDeg}) {
  if (dirDeg == null) return 'Vento da $dirLabel.';
  return 'Vento da $dirLabel, $dirDeg gradi.';
}
```

`lib/ui/foundation/widgets/mono_label.dart:12-42` — nuovo flag e wrapping:

```dart
class MonoLabel extends StatelessWidget {
  const MonoLabel(
    this.text, {
    super.key,
    required this.color,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.isHeader = false,
  });

  final String text;
  final Color color;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  /// N287 — `true` per le *section label* ('LAST SESSION', '30 DAYS',
  /// 'SETTINGS', 'TODAY AT THIS SPOT'): entrano nel rotore "Intestazioni".
  /// Le caption di metrica restano `false`, non sono titoli di sezione.
  final bool isHeader;

  @override
  Widget build(BuildContext context) {
    final Widget label = Text(
      KiteText.uppercase(text),
      style: KiteText.label(color: color),
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
    );
    return isHeader ? Semantics(header: true, child: label) : label;
  }
}
```

`lib/ui/foundation/widgets/forecast_bars.dart` — nuovo parametro e wrapping del `build` (il corpo della `Column` resta identico):

```dart
    this.bestWindowLabel,
    this.height = 48,
    this.semanticsLabel,
  });
```

```dart
  /// N272 — riassunto parlato della striscia, di norma `hourlyWindSummary`.
  /// `null` = grafico decorativo: viene escluso del tutto dall'albero
  /// semantico invece di restare un nodo muto nell'ordine di lettura.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final Widget chart = Column(
      // ...corpo invariato (righe 40-94)...
    );
    final String? label = semanticsLabel;
    return label == null
        ? ExcludeSemantics(child: chart)
        : SpokenAs(label: label, child: chart);
  }
```

(aggiungere `import 'kite_semantics.dart';` accanto a `import 'mono_label.dart';`)

`lib/ui/foundation/widgets/wind_rose.dart:11-51` — stesso schema:

```dart
    this.needleColor,
    this.semanticsLabel,
  });
```

```dart
  /// N272 — di norma `windRoseSummary(dirLabel: …, dirDeg: …)`. `null` =
  /// nessun dato vento a schermo: la rosa è decorativa e resta esclusa.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final Widget gauge = SizedBox(
      // ...corpo invariato (righe 34-49)...
    );
    final String? label = semanticsLabel;
    return label == null
        ? ExcludeSemantics(child: gauge)
        : SpokenAs(label: label, child: gauge);
  }
```

`lib/ui/foundation/widgets/metric_tile.dart:210-219` — la barra è l'unico segnale della frazione:

```dart
            child: LinearProgressIndicator(
              value: progress ?? 0,
              backgroundColor: colors.bgRaised,
              valueColor: AlwaysStoppedAnimation<Color>(colors.measure),
              // N272 — senza questi la barra è un nodo muto.
              semanticsLabel: label,
              semanticsValue: fraction ?? '${((progress ?? 0) * 100).round()}%',
            ),
```

`lib/ui/foundation/widgets/delta_chip.dart:36-52`:

```dart
  @override
  Widget build(BuildContext context) {
    final bool up = direction == DeltaDirection.up;
    final Color color = up ? colors.ok : colors.alert;
    final String glyph = up ? '▲' : '▼';
    return SpokenAs(
      // N282 — '▲ 1.2' letto letteralmente diventa "black up-pointing
      // triangle 1.2"; la direzione la porta solo il glifo (e il colore).
      label: up ? 'in aumento di $value' : 'in calo di $value',
      child: Text(
        '$glyph $value',
        style: TextStyle(
          fontFamily: 'IBMPlexMono',
          fontWeight: FontWeight.w500,
          fontSize: 9,
          height: 1,
          color: color,
        ),
      ),
    );
  }
```

`lib/ui/shell/app_shell.dart:101-104` — la tab bar diceva "Home HOME":

```dart
    return Semantics(
      button: true,
      selected: active,
      label: item.label,
      onTap: () => onTap(index),
      excludeSemantics: true,
      child: GestureDetector(
        // ...invariato...
```

Stessa identica correzione (aggiungere `excludeSemantics: true` **e** l'`onTap` sul nodo) sui cinque wrapper che oggi concatenano label e testo figlio:

| file:riga | nodo | `onTap` da ridichiarare |
|---|---|---|
| `lib/ui/screens/home/home_screen.dart:628-631` | `_TapLink` ('FULL FORECAST ›', 'TRENDS ›', 'ALL 214 ›') | `onTap: onTap` |
| `lib/ui/screens/spot/spot_screen.dart:615-618` | `_JoinButton` ('JOIN'/'LEAVE' letto due volte) | `onTap: busy ? null : onTap` |
| `lib/ui/screens/spot/spot_screen.dart:659-663` | link 'ALL ›' della section header | `onTap: onTap` |
| `lib/ui/screens/session/session_detail_screen.dart:761-765` | `_ToggleChip` | `onTap: onTap` |
| `lib/ui/screens/profile/profile_screen.dart:881-884` | `_SettingsRow` | `onTap: onTap` |
| `lib/ui/screens/session/jump_replay_screen.dart:1160-1165` | `_TransportButton` ('Step back ◂◂') | `onTap: onTap` |

Sostituire i titoli di schermata con `KiteScreenTitle` (N287) — sei sostituzioni meccaniche, `import '../../foundation/widgets/kite_semantics.dart';` in ognuno dei file:

```dart
// history_screen.dart:451
KiteScreenTitle('History', color: colors.textPrimary),
// feed_screen.dart:108
KiteScreenTitle('Feed', color: colors.textPrimary),
// leaderboard_screen.dart:123
KiteScreenTitle('Leaderboards', color: colors.textPrimary),
// gear_screen.dart:266
KiteScreenTitle('Quiver', color: colors.textPrimary),
// coach_screen.dart:149-152
KiteScreenTitle('Coach', color: colors.textPrimary),
// spot_screen.dart:251
KiteScreenTitle(spot.name, color: colors.textPrimary),
// session_detail_screen.dart:536-540
KiteScreenTitle(title, color: colors.textPrimary, maxLines: 2, overflow: TextOverflow.ellipsis),
```

Section label come intestazioni (N287): `home_screen.dart:603` → `MonoLabel(title, color: colors.textTertiary, isHeader: true)`; `spot_screen.dart:659` → idem; `profile_screen.dart:203` → `MonoLabel('Settings', color: colors.textTertiary, isHeader: true)`.

`lib/ui/screens/home/home_screen.dart` — grafici e glifo `+`:

```dart
                // riga 417 — la rosa parla solo se un dato vento esiste.
                WindRose(
                  colors: colors,
                  directionDegrees: wind == null ? 0 : (_compass[wind.dirLabel] ?? 0),
                  size: 56,
                  semanticsLabel: wind == null
                      ? null
                      : windRoseSummary(dirLabel: wind.dirLabel, dirDeg: wind.dirDeg),
                ),
```

```dart
                  // riga 431
                  ForecastBars(
                    colors: colors,
                    values: normalized,
                    bestWindow: bestIdx.toSet(),
                    height: 40,
                    semanticsLabel: hourlyWindSummary(forecast),
                  ),
```

```dart
          // righe 519-521 — N282: il '+' del tile vuoto è decorativo. Quando
          // E6.13 lo rende toccabile la label vive sul Semantics esterno del
          // tile, non su questo glifo.
          child: Center(
            child: ExcludeSemantics(
              child: Text(
                '+',
                // ...stile invariato...
              ),
            ),
          ),
```

(`import '../../../domain/weather_utils.dart';` in `home_screen.dart` e `spot_screen.dart` se non già presente)

`lib/ui/screens/spot/spot_screen.dart` — stessi due grafici:

```dart
          // riga 382
          WindRose(
            colors: colors,
            directionDegrees: w?.dirDeg?.toDouble() ?? (w != null ? (_kCompass[w.dirLabel] ?? 0) : 0),
            size: 58,
            semanticsLabel: w == null
                ? null
                : windRoseSummary(dirLabel: w.dirLabel, dirDeg: w.dirDeg),
          ),
```

```dart
            // riga 456
            ForecastBars(
              colors: colors,
              values: normalized,
              bestWindow: bestIdx,
              hourLabels: hourLabels,
              bestWindowLabel: best?.label,
              height: 76,
              semanticsLabel: hourlyWindSummary(forecast),
            ),
```

`lib/ui/screens/history/history_screen.dart:780-783` — N282, `'— metres'` letto come "dash metres":

```dart
      child: Semantics(
        button: true,
        label: hasJumps ? '$spotLabel, $valueStr metri' : '$spotLabel, nessun salto',
        onTap: onTap,
        excludeSemantics: true,
        child: GestureDetector(
          // ...invariato...
```

`lib/ui/screens/feed/feed_screen.dart:310-312` — N281, la card ha contenuto informativo: si toglie la label, si tiene l'azione:

```dart
    return Semantics(
      button: true,
      onTap: onTap,
      // Nessuna `label`: autore, spot e metriche vanno letti come sono,
      // non riassunti e poi ripetuti riga per riga.
      child: GestureDetector(
        // ...invariato...
```

`lib/ui/screens/feed/feed_screen.dart:756-774` — N282, `_ActionBar` (le celle sono indicatori, non bottoni: nessun `onTap` qui, l'interazione la porta E6.6):

```dart
      child: Row(
        children: [
          Expanded(
            child: SpokenAs(
              label: 'Send it, ${post.sendItCount}',
              child: _ActionCell(colors: colors, text: '$sendItGlyph ${post.sendItCount}'),
            ),
          ),
          _ActionDivider(colors: colors),
          Expanded(
            child: SpokenAs(
              label: '${post.commentCount} commenti',
              child: _ActionCell(colors: colors, text: '◻ ${post.commentCount}'),
            ),
          ),
          _ActionDivider(colors: colors),
          Expanded(
            child: SpokenAs(
              label: 'Condividi',
              child: _ActionCell(colors: colors, text: '⤴'),
            ),
          ),
        ],
      ),
```

Se E6.6 (A98) ha già sostituito le celle inerti con controlli reali, la terza cella `⤴` non esiste più: restano le prime due `SpokenAs`, con `onTap` passato al posto del `child` inerte.

`lib/ui/screens/feed/post_detail_screen.dart` — il bottone reagisci prodotto da E6.7 porta ancora il glifo nella label ('▲ send it · 168' → "black up-pointing triangle"). Avvolgere la sua istanza dentro `_ReactionBar`:

```dart
        Expanded(
          child: SpokenAs(
            label: reacted ? 'Sent it, $sendItCount' : 'Send it, $sendItCount',
            onTap: onSendIt,
            child: reacted
                ? KiteOutlineButton(colors: colors, label: '▲ sent it · $sendItCount', onPressed: onSendIt)
                : KitePrimaryButton(colors: colors, label: '△ send it · $sendItCount', onPressed: onSendIt),
          ),
        ),
```

`lib/ui/screens/session/jump_replay_screen.dart:1101-1114` — N282, `rateLabel` è `'▶ 0.25× SLOW'`:

```dart
              child: Semantics(
                button: true,
                label: 'Riproduci a ${rateLabel.replaceFirst('▶ ', '')}',
                onTap: onPlay,
                excludeSemantics: true,
                child: Material(
                  // ...invariato...
```

Dopo E6.11 (A105) il bottone è play/pausa: la label diventa `playing ? 'Pausa' : 'Riproduci a ${rateLabel.replaceFirst('▶ ', '')}'` e `onTap: onPlayPause`, il resto identico.

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/domain/weather_utils_test.dart test/ui/a11y_semantics_test.dart` → verde. Poi la suite intera: `flutter test` → verde. Attenzione ai due punti che possono tingersi di rosso e vanno sistemati nello stesso commit, non aggirati:
- i test che cercano un titolo con `find.text('History')`/`'Feed'`/`'Quiver'` continuano a passare (`KiteScreenTitle` rende comunque un `Text`), ma quelli che asseriscono `find.byType(Text)` per posizione vanno riletti;
- `history_test.dart` e `shell_test.dart` usano `find.bySemanticsLabel`: le label cambiano da `'Unnamed spot, — metres'` a `'Unnamed spot, nessun salto'` e la tab bar non concatena più — aggiornare le stringhe attese.

Infine `flutter analyze` → 0 issue.

- [ ] **Step 5: Commit**

```
git add lib/ui/foundation/widgets/kite_semantics.dart lib/ui/foundation/widgets/mono_label.dart lib/ui/foundation/widgets/forecast_bars.dart lib/ui/foundation/widgets/wind_rose.dart lib/ui/foundation/widgets/metric_tile.dart lib/ui/foundation/widgets/delta_chip.dart lib/domain/weather_utils.dart lib/ui/shell/app_shell.dart lib/ui/screens/home/home_screen.dart lib/ui/screens/spot/spot_screen.dart lib/ui/screens/history/history_screen.dart lib/ui/screens/feed/feed_screen.dart lib/ui/screens/feed/post_detail_screen.dart lib/ui/screens/leaderboard/leaderboard_screen.dart lib/ui/screens/gear/gear_screen.dart lib/ui/screens/coach/coach_screen.dart lib/ui/screens/session/session_detail_screen.dart lib/ui/screens/session/jump_replay_screen.dart lib/ui/screens/profile/profile_screen.dart test/domain/weather_utils_test.dart test/ui/a11y_semantics_test.dart
git commit -m "fix(a11y): intestazioni navigabili, grafici con riassunto parlato, glifi con label, niente doppie letture (N272, N281, N282, N287)

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---
