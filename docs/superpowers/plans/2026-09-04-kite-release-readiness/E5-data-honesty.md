## E5 — Dati finti fuori dalle schermate reali

Nessun valore inventato nelle schermate che mostrano dati reali: abbonamento, nome rider, home spot, stato watch, badge "Spot record", tracciati/archi decorativi, tab meteo, contatori, footer profilo, "FOIL" su sessioni kite; dove il dato manca si mostra `—`/empty state, dove la feature è mock (Coach/Paywall finché E10 non è fatto) resta il banner ANTEPRIMA.

**Ordine e dipendenze:** E5.1 → E5.2 → E5.3 → E5.5 → E5.6 → E5.7 → E5.10 → E5.9 → E5.4 → E5.8. Tutto l'epic parte dopo E4 (che tocca `profile_screen.dart`/`session_detail_screen.dart` per logout, settings, crop). E5.4 richiede `KiteLog` di E0. E5.8 richiede lo stato finale dello schema Drift di E1 (bump `schemaVersion`) e del `SessionRecorder` di E3. E10 sostituirà i mock di E5.1 con StoreKit; E7 localizzerà le stringhe qui introdotte (oggi restano EN come il resto della UI).

**Difetti coperti**
- E5.1 — A19 Profilo mostra "Kite Pro ACTIVE" mock senza ANTEPRIMA; C3 copy paywall/profilo contro le decisioni prodotto (GPX free, 39 €, trial 14 gg).
- E5.2 — A66 Home "0:00 FOIL" per sessioni kite; A67 nome onboarding mai mostrato ("Rider"); A100 empty state "No sessions yet" durante il loading (Home e History); N182 saluto "Wind's up" statico.
- E5.3 — A74 Profilo mostra UUID o inventa "Lo Stagnone" come home spot; N85 subtitle "profilo completo in arrivo" + chevron morto; N173 footer con iCloud inesistente e versione falsa.
- E5.4 — A103 "Watch app · ULTRA 2" con pallino verde hardcoded.
- E5.5 — A24 tab meteo TODAY/TUE/WED su bucket relativi; N183 "NOW · 22 KT" è previsione, presentata come dato live.
- E5.6 — A58 stesso tracciato decorativo su ogni post del feed; A61 ogni post detail etichettato "Spot record"; N179 arco di salto fisso dal mockup nel post detail.
- E5.7 — N87 toggle FOIL sulla mappa per sessioni kite; N178 replay dichiara "reconstructed from GPS + accelerometer fusion" su una parabola sintetica; N180 SparkArc identico in ogni riga di History.
- E5.8 — N181 header sessione "WATCH ULTRA" hardcoded.
- E5.9 — N177 seed di debug nel DB condiviso con la release, pubblicabile.
- E5.10 — N74 copy onboarding promette leaderboard filtrate per livello; N187 footnote Gear generalizza da un solo PB.

---

### Task E5.1: Abbonamento e paywall — mock onesti dietro ANTEPRIMA

**Chiude:** A19, C3
**Files:**
- Modify: `lib/data/mock/mock_data.dart:564-570` (`mockSubscriptionStatus`), `:580-599` (`mockPaywallBenefits`), `:601-622` (`PaywallPricing`/`mockPaywallPricing`), `:624-634` (`mockPaywallFreeFeatures`)
- Modify: `lib/ui/screens/profile/profile_screen.dart:62-76` (import), `:206-207` (banner sopra la card), `:960-1004` (`_SubscriptionCard.build`)
- Modify: `lib/ui/screens/paywall/paywall_screen.dart:311-330` (`_benefitVisual`), `:465-471` (CTA)
- Test: `test/ui/profile_paywall_test.dart:328-334`, `:621-660`, `:695-710`; `test/data/mock_providers_test.dart:37-49`
**Interfaces:**
- Consumes: `PreviewBanner(colors:, text:)` (`lib/ui/foundation/widgets/preview_banner.dart`), `KiteRoutes.paywall`.
- Produces: `PaywallPricing({required double monthlyPriceEur, required double yearlyPriceEur, required int yearlyDiscountPct})` (campo `trialDays` rimosso); `mockSubscriptionStatus.isActive == false`; costante `kProfileBillingPreviewText = 'Anteprima · billing in arrivo'` in `profile_screen.dart`. E10 sostituirà `subscriptionStatusProvider`/`paywallPricingProvider` con i provider StoreKit mantenendo questi tipi.

- [ ] **Step 1: Scrivi il test che fallisce**

In `test/ui/profile_paywall_test.dart` sostituisci le righe 328-334 con:

```dart
        // Subscription card — MOCK dietro ANTEPRIMA (E5.1): mai "ACTIVE",
        // mai una data di rinnovo o un prezzo inventati.
        expect(find.byKey(const ValueKey('profile-subscription-card')), findsOneWidget);
        expect(find.text('Kite Pro'), findsOneWidget);
        expect(find.text('NOT ACTIVE'), findsOneWidget);
        expect(find.textContaining('RENEWS'), findsNothing);
        expect(find.textContaining('€/YR'), findsNothing);
        expect(find.text('ANTEPRIMA · BILLING IN ARRIVO'), findsOneWidget);
```

Nel gruppo `PaywallScreen` sostituisci le righe 627-655 con:

```dart
        // Free-tier banner: GPX export è premium (spec §3/§9), non può stare
        // nella lista "gratis".
        expect(find.text('Tracking stays free. Forever.'), findsOneWidget);
        expect(
          find.text('Jumps, height, airtime, foil time, speed, full history. No trial, no limits, no card.'),
          findsOneWidget,
        );
        expect(find.textContaining('GPX export.'), findsNothing);

        // Prezzi decisi dal founder: 4,99 €/mese, 34,99 €/anno.
        expect(find.byKey(const ValueKey('paywall-monthly-card')), findsOneWidget);
        expect(find.byKey(const ValueKey('paywall-yearly-card')), findsOneWidget);
        expect(find.text('4,99 €'), findsOneWidget);
        expect(find.text('34,99 €'), findsOneWidget);
        expect(find.text('39 €'), findsNothing);
        expect(find.textContaining('−42%'), findsOneWidget);

        // Benefit grid allineata alla spec §9 (coach, trend, spot
        // intelligence, GPX export).
        expect(find.text('AI Coach'), findsOneWidget);
        expect(find.text('Deep trends'), findsOneWidget);
        expect(find.text('Spot intelligence'), findsOneWidget);
        expect(find.text('GPX export'), findsOneWidget);
        expect(find.text('10-day forecast'), findsNothing);
```

e il test `CTA tap shows the billing-coming-soon mono snack` (righe 695-710) con:

```dart
    testWidgets('CTA has no trial promise and shows the billing-coming-soon mono snack', (tester) async {
      await tester.pumpWidget(wrap(const PaywallScreen()));
      await tester.pumpAndSettle();

      // Nessuna offerta introduttiva è configurata su App Store Connect:
      // niente "free for 14 days".
      expect(find.textContaining('FREE FOR'), findsNothing);
      expect(find.text('GO PRO'), findsOneWidget);
      await tester.tap(find.text('GO PRO'));
      await tester.pump();

      expect(find.text('Fase 2 — billing in arrivo'), findsOneWidget);
      await tester.pumpAndSettle();
    });
```

In `test/data/mock_providers_test.dart` sostituisci le righe 37-49 con:

```dart
  test('subscriptionStatusProvider è inattivo e senza rinnovo/prezzo inventati (E5.1)', () {
    final sub = container.read(subscriptionStatusProvider);
    expect(sub.planLabel, 'Kite Pro');
    expect(sub.isActive, isFalse);
    expect(sub.renewsOnLabel, isEmpty);
    expect(sub.priceLabel, isEmpty);
  });

  test('paywallPricingProvider riflette il listino deciso (34,99 €/anno, 4,99 €/mese)', () {
    final pricing = container.read(paywallPricingProvider);
    expect(pricing.monthlyPriceEur, 4.99);
    expect(pricing.yearlyPriceEur, 34.99);
    expect(pricing.yearlyDiscountPct, 42);
  });

  test('paywallFreeFeaturesProvider non promette GPX export gratis', () {
    expect(container.read(paywallFreeFeaturesProvider), isNot(contains('GPX export')));
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/profile_paywall_test.dart test/data/mock_providers_test.dart` → fallisce con `Expected: exactly one matching candidate ... Actual: _TextWidgetFinder:<Found 0 widgets with text "NOT ACTIVE">` e `The getter 'trialDays'`... no: il test compila (nessun riferimento a `trialDays`) e fallisce sulle asserzioni `NOT ACTIVE`, `34,99 €`, `GO PRO`, `isFalse`.

- [ ] **Step 3: Implementazione minima**

`lib/data/mock/mock_data.dart`:

```dart
/// Profile 10.1 — MOCK dietro banner ANTEPRIMA finché E10 non collega
/// StoreKit: nessun abbonamento esiste, quindi inattivo e senza rinnovo/
/// prezzo (data honesty: mai una data o una cifra inventate).
const SubscriptionStatus mockSubscriptionStatus = SubscriptionStatus(
  isActive: false,
  planLabel: 'Kite Pro',
  renewsOnLabel: '',
  priceLabel: '',
);

/// Paywall 11.1 griglia 2×2 — allineata a spec §9: AI coach, trend
/// avanzati, spot intelligence, export GPX.
const List<PaywallBenefit> mockPaywallBenefits = [
  PaywallBenefit(
    title: 'AI Coach',
    body: 'Patterns and progression pulled from your own sessions.',
  ),
  PaywallBenefit(
    title: 'Deep trends',
    body: 'Season-long charts beyond the free 30-day window.',
  ),
  PaywallBenefit(
    title: 'Spot intelligence',
    body: 'Best periods at your spots, from your history and the community.',
  ),
  PaywallBenefit(
    title: 'GPX export',
    body: 'Take any track with you, in the format every tool reads.',
  ),
];

/// Paywall 11.1 pricing card — listino deciso dal founder (BRIEF):
/// 4,99 €/mese, 34,99 €/anno (−42% rispetto a 12 mensilità). Nessun
/// `trialDays`: non esiste alcuna introductory offer configurata.
class PaywallPricing {
  const PaywallPricing({
    required this.monthlyPriceEur,
    required this.yearlyPriceEur,
    required this.yearlyDiscountPct,
  });

  final double monthlyPriceEur;
  final double yearlyPriceEur;
  final int yearlyDiscountPct;
}

const PaywallPricing mockPaywallPricing = PaywallPricing(
  monthlyPriceEur: 4.99,
  yearlyPriceEur: 34.99,
  yearlyDiscountPct: 42,
);

/// Paywall 11.1 free-tier banner. GPX export NON è qui: spec §3/§9 lo
/// pone nel premium.
const List<String> mockPaywallFreeFeatures = [
  'Jumps',
  'Height',
  'Airtime',
  'Foil time',
  'Speed',
  'Full history',
];
```

`lib/ui/screens/paywall/paywall_screen.dart` — `_benefitVisual` (righe 311-330):

```dart
_BenefitVisual _benefitVisual(String title, KiteColors colors) {
  switch (title) {
    case 'AI Coach':
      return _BenefitVisual(
        KiteIcon.coach(color: colors.coach, size: 19),
        colors.coach.withValues(alpha: 0.35),
      );
    case 'Deep trends':
      return _BenefitVisual(KiteIcon.trends(color: colors.measure, size: 19), colors.hairline);
    case 'Spot intelligence':
      return _BenefitVisual(KiteIcon.wind(color: colors.measure, size: 19), colors.hairline);
    case 'GPX export':
      return _BenefitVisual(KiteIcon.jump(color: colors.measure, size: 19), colors.hairline);
    default:
      return _BenefitVisual(
        KiteIcon.coach(color: colors.textSecondary, size: 19),
        colors.hairline,
      );
  }
}
```

CTA (righe 465-471):

```dart
            // The one amber element on this screen (ui-spec §1.3 "one
            // signal"). Nessuna promessa di trial: non esiste un'offerta
            // introduttiva configurata (C3).
            KitePrimaryButton(
              colors: colors,
              label: 'Go Pro',
              onPressed: () => _showBillingSnack(context, colors),
            ),
```

`lib/ui/screens/profile/profile_screen.dart` — aggiungi l'import `import '../../foundation/widgets/preview_banner.dart';` e la costante:

```dart
/// Stesso testo del banner del Paywall: la card abbonamento resta mock
/// finché E10 non collega StoreKit (A19).
const String kProfileBillingPreviewText = 'Anteprima · billing in arrivo';
```

righe 206-207 diventano:

```dart
              const SizedBox(height: KiteSpacing.s4),
              Align(
                alignment: Alignment.centerLeft,
                child: PreviewBanner(colors: colors, text: kProfileBillingPreviewText),
              ),
              const SizedBox(height: KiteSpacing.s2),
              _SubscriptionCard(colors: colors, subscription: subscription),
```

`_SubscriptionCard.build` (righe 960-1004): sostituisci il calcolo di `statusWord` e la seconda riga:

```dart
  @override
  Widget build(BuildContext context) {
    final String statusWord = subscription.isActive ? 'ACTIVE' : 'NOT ACTIVE';
    // Solo i segmenti realmente valorizzati: con il mock inattivo la riga
    // è il solo `NOT ACTIVE`, mai "· RENEWS … · …€/YR" vuoti o inventati.
    final String detail = [
      statusWord,
      if (subscription.renewsOnLabel.isNotEmpty) subscription.renewsOnLabel,
      if (subscription.priceLabel.isNotEmpty) subscription.priceLabel,
    ].join(' · ');
```

e a riga 997 `'$statusWord · ${subscription.renewsOnLabel} · ${subscription.priceLabel}'` → `detail`. Aggiorna il doc comment di libreria (righe 10-13) con "MOCK dietro `PreviewBanner` finché E10".

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/profile_paywall_test.dart test/data/mock_providers_test.dart` → verde. `flutter analyze` → 0 issue. `flutter test` → verde.

- [ ] **Step 5: Commit**

```
git add lib/data/mock/mock_data.dart lib/ui/screens/profile/profile_screen.dart lib/ui/screens/paywall/paywall_screen.dart test/ui/profile_paywall_test.dart test/data/mock_providers_test.dart
git commit -m "fix(profile,paywall): abbonamento mock inattivo dietro ANTEPRIMA, listino 34,99/4,99, GPX premium

Chiude A19, C3.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E5.2: Home — saluto, nome rider, card ultima sessione onesta, loading state (Home e History)

**Chiude:** A66, A67, A100, N182
**Files:**
- Modify: `lib/ui/screens/home/home_screen.dart:19-22` (doc), `:47-49` (`_riderName`), `:60-62` e `:114` (build), `:149-157` (card), `:177-274` (`_Header`), `:656-677` (`_EmptyLastSessionCard`), `:717-721` e `:738-739` e `:839-853` (`_LastSessionCard`)
- Modify: `lib/ui/screens/history/history_screen.dart:86-87`, `:150-158`, `:430-468` (`_Header`), `:505-523` (`_EmptyState`)
- Modify: `lib/ui/screens/profile/profile_screen.dart:78-81` (`_riderName`), `:162-184` (build), `:223-231` (`_IdentityHeader`), `:265-266`
- Modify: `test/ui/router_test.dart:74,90`, `test/ui/onboarding_test.dart:417`
- Test: `test/ui/home_test.dart`, `test/ui/history_test.dart`, `test/ui/profile_paywall_test.dart`
**Interfaces:**
- Consumes: `KitePreferences.displayName` (`lib/data/providers.dart:77`), `myProfileProvider` (`lib/data/community/profile_repository.dart:493`), `WeatherSnapshot.now.speedKt`, `FoilMetrics` (`lib/metrics/foil_metrics.dart`).
- Produces: `const String kRiderFallbackName = 'Rider'` e `String riderDisplayName(String? raw)` in `lib/ui/foundation/format.dart` (usati da Home e Profile, e da E5.3); `const int kWindsUpMinKt = 12` in `home_screen.dart`; `_Header({required int? windKt})`; `_IdentityHeader({required String riderName})` in Profile (E5.3 lo estende).

- [ ] **Step 1: Scrivi il test che fallisce**

In `test/ui/home_test.dart` aggiungi in cima (dopo gli import) `import 'package:kite/domain/jump.dart'; import 'package:kite/domain/session_metrics.dart'; import 'package:kite/domain/session_summary.dart'; import 'package:kite/domain/sport.dart'; import 'package:kite/metrics/speed_stats.dart';` e, in fondo a `main()`:

```dart
  group('E5.2 — data honesty on Home', () {
    Future<void> insertKiteSession(KiteDb db) {
      return db.sessionDao.insertFullSession(
        summary: SessionSummary(
          id: 'kite-only',
          sport: Sport.kite,
          startedAt: DateTime.now().subtract(const Duration(hours: 3)),
          durationS: 5400,
        ),
        metrics: const SessionMetrics(
          speed: SpeedStats(maxSpeedMs: 14, avgMovingSpeedMs: 8, distanceM: 12000, movingTimeS: 3000),
          jumps: [Jump(tTakeoffMs: 1000, airtimeMs: 2350, heightM: 4.2, landingPeakG: 1.9)],
          maneuvers: [],
          foil: null,
          issues: [],
        ),
        cleanedTrack: const [],
        spotName: 'Talamone',
      );
    }

    testWidgets('kite session: no "0:00 FOIL" mini-stat, airtime shown instead', (tester) async {
      await insertKiteSession(db);
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(_appWith(db, prefs));
      await tester.pumpAndSettle();

      expect(find.text('0:00'), findsNothing);
      expect(find.text('FOIL'), findsNothing);
      expect(find.text('AIRTIME S'), findsOneWidget);
      expect(find.text('2.35'), findsOneWidget);

      await _settle(tester);
    });

    testWidgets('greeting uses the onboarding display name', (tester) async {
      SharedPreferences.setMockInitialValues({'pref_display_name': 'Enzo'});
      final KitePreferences prefs = KitePreferences(await SharedPreferences.getInstance());
      await tester.pumpWidget(_appWith(db, prefs));
      await tester.pumpAndSettle();

      expect(find.text('Hi, Enzo'), findsOneWidget);
      expect(find.textContaining('Rider'), findsNothing);
      expect(find.text('E'), findsOneWidget); // avatar initial

      await _settle(tester);
    });

    testWidgets('greeting says "Wind\'s up" only with a real forecast ≥ 12 kt', (tester) async {
      final KitePreferences prefs = await _freshPrefs(homeSpot: _kHomeSpotUuid);
      final DateTime fixedNow = DateTime(2026, 8, 4, 12);
      final _FakeSpotApi spotApi = _FakeSpotApi({
        'id': _kHomeSpotUuid, 'name': 'Lo Stagnone', 'lat': 37.86, 'lon': 12.46, 'country': 'IT',
      });
      Widget appWithWind(double windKn) => _appWith(
        db,
        prefs,
        extraOverrides: [
          spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi)),
          weatherRepositoryProvider.overrideWithValue(
            WeatherRepository(
              _FakeWeatherApi([_hourAtLocal(DateTime(2026, 8, 4, 12), windKn: windKn, gustKn: windKn + 4)]),
              SpotRepository(spotApi),
              now: () => fixedNow,
            ),
          ),
        ],
      );

      await tester.pumpWidget(appWithWind(22));
      await tester.pumpAndSettle();
      expect(find.text("Wind's up, Rider"), findsOneWidget);
      await _settle(tester);

      await tester.pumpWidget(appWithWind(5));
      await tester.pumpAndSettle();
      expect(find.text("Wind's up, Rider"), findsNothing);
      expect(find.text('Hi, Rider'), findsOneWidget);
      await _settle(tester);
    });

    testWidgets('no "No sessions yet" while the sessions stream is still loading', (tester) async {
      final controller = StreamController<List<SessionListItem>>();
      addTearDown(controller.close);
      final KitePreferences prefs = await _freshPrefs();

      await tester.pumpWidget(
        _appWith(db, prefs, extraOverrides: [sessionsStreamProvider.overrideWith((ref) => controller.stream)]),
      );
      await tester.pump();

      expect(find.text('No sessions yet — your first ride will land here'), findsNothing);

      controller.add(const []);
      await tester.pump();
      await tester.pump();
      expect(find.text('No sessions yet — your first ride will land here'), findsOneWidget);

      await _settle(tester);
    });
  });
```

In `test/ui/history_test.dart` aggiungi `import 'dart:async';` e `import 'package:kite/data/session_providers.dart';` e in fondo a `main()`:

```dart
  testWidgets('History: no empty state and no "0 SESSIONS" while the stream is loading', (tester) async {
    final controller = StreamController<List<SessionListItem>>();
    addTearDown(controller.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          kiteDbProvider.overrideWithValue(db),
          sessionsStreamProvider.overrideWith((ref) => controller.stream),
        ],
        child: MaterialApp(theme: kiteDarkTheme, home: const HistoryScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('No sessions yet — your first ride will land here'), findsNothing);
    expect(find.textContaining('0 SESSIONS'), findsNothing);
    expect(find.text('— SESSIONS · — H ON WATER'), findsOneWidget);

    controller.add(const []);
    await tester.pump();
    await tester.pump();
    expect(find.text('No sessions yet — your first ride will land here'), findsOneWidget);
    expect(find.text('0 SESSIONS · 0 H ON WATER'), findsOneWidget);

    await _settle(tester);
  });
```

In `test/ui/profile_paywall_test.dart` aggiungi nel gruppo `ProfileScreen`:

```dart
    testWidgets('identity header shows the onboarding display name, not "Rider" (A67)', (tester) async {
      final KitePreferences prefs = await _prefsWith({'pref_display_name': 'Enzo'});
      await tester.pumpWidget(_profileApp(prefs, db));
      await tester.pumpAndSettle();

      expect(find.text('Enzo'), findsOneWidget);
      expect(find.text('Rider'), findsNothing);

      await _settle(tester);
    });
```

In `test/ui/router_test.dart` righe 74 e 90 e in `test/ui/onboarding_test.dart` riga 417 sostituisci `"Wind's up, Rider"` con `'Hi, Rider'` (nessun home spot in quei test → nessun vento → saluto neutro).

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/home_test.dart test/ui/history_test.dart test/ui/profile_paywall_test.dart test/ui/router_test.dart test/ui/onboarding_test.dart` → i nuovi test falliscono (`Found 0 widgets with text "AIRTIME S"`, `"Hi, Enzo"`, `"— SESSIONS · — H ON WATER"`, `"Enzo"`; `router_test` fallisce su `'Hi, Rider'`).

- [ ] **Step 3: Implementazione minima**

`lib/ui/foundation/format.dart` — aggiungi:

```dart
/// Fallback quando l'utente non ha inserito un nome (onboarding step 4 è
/// opzionale) — unica definizione per Home e Profile.
const String kRiderFallbackName = 'Rider';

/// Nome da mostrare: `raw` ripulito, oppure [kRiderFallbackName] se null/
/// vuoto. Mai una stringa vuota in UI.
String riderDisplayName(String? raw) {
  final String name = raw?.trim() ?? '';
  return name.isEmpty ? kRiderFallbackName : name;
}
```

`lib/ui/screens/home/home_screen.dart`:
- rimuovi le righe 47-49 (`_riderName`) e aggiorna il doc comment 19-22: "Header name: `KitePreferences.displayName` (onboarding step 4), fallback `kRiderFallbackName`."
- aggiungi `import '../../../data/providers.dart';` e `import '../../../metrics/foil_metrics.dart';`
- aggiungi dopo `_kNoWeatherCaption`:

```dart
/// Sotto questa soglia il saluto non afferma "Wind's up": 12 kt è il
/// minimo di pianata per un'ala/kite medio (N182). Senza forecast (nessun
/// home spot, offline) il saluto resta neutro.
const int kWindsUpMinKt = 12;
```

- in `build`, dopo riga 76:

```dart
    final String riderName = riderDisplayName(ref.watch(preferencesProvider).displayName);
```

- riga 114: `_Header(colors: colors, riderName: riderName, now: now, windKt: weather?.now.speedKt),`
- righe 149-157:

```dart
              sessionsAsync.when(
                // Nessun placeholder "No sessions yet" finché il DB non ha
                // risposto: sarebbe indistinguibile da "sessione persa"
                // (A100).
                loading: () => const SizedBox.shrink(),
                error: (Object error, StackTrace stack) => _NoteCard(
                  colors: colors,
                  text: 'Sessions unavailable — try reopening the app',
                ),
                data: (List<SessionListItem> list) => list.isEmpty
                    ? _NoteCard(
                        colors: colors,
                        text: 'No sessions yet — your first ride will land here',
                      )
                    : _LastSessionCard(
                        colors: colors,
                        session: list.first,
                        track: lastSessionTrack,
                        isPB: isPB,
                        now: now,
                      ),
              ),
```

- `_Header`: aggiungi `required this.windKt` / `final int? windKt;` e sostituisci riga 237 con `_greeting`:

```dart
  /// "Wind's up" solo quando c'è un forecast reale sopra [kWindsUpMinKt];
  /// altrimenti un saluto che non afferma nulla sul vento (N182).
  String get _greeting {
    final int? kt = windKt;
    return kt != null && kt >= kWindsUpMinKt ? "Wind's up, $riderName" : 'Hi, $riderName';
  }
```

- `_EmptyLastSessionCard` (righe 656-677) → `_NoteCard` con `required this.text` e `Text(text, ...)`.
- `_LastSessionCard.build`, riga 738 e blocco 839-853:

```dart
    final FoilMetrics? foil = session.metrics.foil;
    // Foil time esiste solo per il wing (metrics_engine.dart:21-23): per il
    // kite la mini-stat mostra il miglior airtime, mai "0:00 FOIL" (A66).
    final String primaryValue;
    final String primaryLabel;
    if (foil != null) {
      primaryValue = _foilTimeLabel(foil.foilTimeS);
      primaryLabel = 'Foil';
    } else {
      final int? bestAirtimeMs = hasJumps
          ? jumps.map((j) => j.airtimeMs).reduce((a, b) => a > b ? a : b)
          : null;
      primaryValue = bestAirtimeMs == null ? '—' : (bestAirtimeMs / 1000).toStringAsFixed(2);
      primaryLabel = 'Airtime s';
    }
```

e nella `Row` delle mini-stat: `_MiniStat(colors: colors, value: primaryValue, label: primaryLabel),`.

`lib/ui/screens/history/history_screen.dart`:
- righe 86-87:

```dart
    final AsyncValue<List<SessionListItem>> sessionsAsync = ref.watch(sessionsStreamProvider);
    final List<SessionListItem> allSessions = sessionsAsync.valueOrNull ?? const [];
```

- riga 152: `totalSessions: sessionsAsync.valueOrNull?.length,`
- righe 156-158:

```dart
              Expanded(
                child: sessionsAsync.when(
                  loading: () => const SizedBox.shrink(),
                  error: (Object error, StackTrace stack) => _EmptyState(
                    colors: colors,
                    text: 'Sessions unavailable — try reopening the app',
                  ),
                  data: (List<SessionListItem> list) => list.isEmpty
                      ? _EmptyState(colors: colors, text: 'No sessions yet — your first ride will land here')
                      : SingleChildScrollView(
```

(chiudi la parentesi di `when` dopo lo `SingleChildScrollView` esistente).
- `_Header`: `final int? totalSessions;` e caption:

```dart
            Text(
              totalSessions == null
                  ? '— SESSIONS · — H ON WATER'
                  : '$totalSessions SESSIONS · ${totalHours.round()} H ON WATER',
```

- `_EmptyState`: `required this.text` / `final String text;` e `Text(text, ...)`.

`lib/ui/screens/profile/profile_screen.dart`:
- rimuovi righe 78-81 (`_riderName`); aggiungi `import '../../foundation/format.dart';`
- in `build` dopo riga 169:

```dart
    // Nome: profilo remoto se loggato e online, altrimenti quello inserito
    // in onboarding, altrimenti il fallback (A67).
    final String riderName = riderDisplayName(
      ref.watch(myProfileProvider).valueOrNull?.displayName ?? prefs.displayName,
    );
```

- riga 184: `_IdentityHeader(colors: colors, prefs: prefs, riderName: riderName),`
- `_IdentityHeader`: aggiungi `required this.riderName` / `final String riderName;`; riga 231 `riderName[0].toUpperCase()`; riga 266 `riderName`. Aggiorna il doc comment 15-18.

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/home_test.dart test/ui/history_test.dart test/ui/profile_paywall_test.dart test/ui/router_test.dart test/ui/onboarding_test.dart` → verde. `flutter analyze` → 0. `flutter test` → verde.

- [ ] **Step 5: Commit**

```
git add lib/ui/foundation/format.dart lib/ui/screens/home/home_screen.dart lib/ui/screens/history/history_screen.dart lib/ui/screens/profile/profile_screen.dart test/ui/home_test.dart test/ui/history_test.dart test/ui/profile_paywall_test.dart test/ui/router_test.dart test/ui/onboarding_test.dart
git commit -m "fix(home,history): nome rider reale, saluto onesto sul vento, niente FOIL su kite, nessun empty state in loading

Chiude A66, A67, A100, N182.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E5.3: Profilo — home spot reale, riga account, footer versione

**Chiude:** A74, N85, N173
**Files:**
- Modify: `pubspec.yaml:32-46` (dependencies)
- Create: `lib/data/app_info_providers.dart`
- Modify: `lib/ui/screens/profile/profile_screen.dart:20-25` (doc), `:62-76` (import), `:83-86` (`_kFootnote`), `:106-114` (`_homeSpotName`), `:209-212` (footer), `:223-235` (`_IdentityHeader`), `:341-350` (`_AccountRow`), `:855-950` (`_SettingsRow`)
- Test: `test/ui/profile_paywall_test.dart:254-264` (setUp), `:289-305`
**Interfaces:**
- Consumes: `homeSpotIdProvider`, `spotInfoRealProvider(id)` (`lib/data/community/spot_repository.dart:151-167`), `SpotRepository(SpotApi)`; `riderDisplayName` (E5.2).
- Produces: `appVersionLabelProvider = FutureProvider<String>` (`'v<version> (<build>)'`); `_SettingsRow({bool showChevron = true})`; footer `'$version · Sessions are stored on this device.'` (E9 aggiungerà la riga "Elimina account" e potrà estendere la frase).

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/profile_paywall_test.dart`: aggiungi `import 'package:kite/data/community/spot_repository.dart';` e `import 'package:package_info_plus/package_info_plus.dart';`. Nel `setUp` del gruppo `ProfileScreen` (riga 258) aggiungi:

```dart
      PackageInfo.setMockInitialValues(
        appName: 'Kite',
        packageName: 'com.enzocorsiero.kite',
        version: '1.0.0',
        buildNumber: '3',
        buildSignature: '',
      );
```

Sostituisci le righe 289-305 del primo test con:

```dart
        // Home spot: pref legacy non-uuid → nessun lookup, caption '—'
        // (mai il vecchio fallback "LO STAGNONE" inventato — A74).
        final KitePreferences prefs = await _prefsWith({
          'pref_sport': 'both',
          'pref_level': 'advanced',
          'pref_home_spot': 'lo-stagnone',
        });

        await tester.pumpWidget(_profileApp(prefs, db));
        await tester.pumpAndSettle();

        expect(find.text('WING + KITE · ADVANCED · —'), findsOneWidget);
        expect(find.textContaining('LO STAGNONE'), findsNothing);
```

e aggiungi nel gruppo:

```dart
    class _FakeSpotApi implements SpotApi {
      _FakeSpotApi(this.row);
      final Map<String, dynamic> row;
      @override
      Future<Map<String, dynamic>?> fetchById(String id) async => id == row['id'] ? row : null;
      @override
      Future<List<Map<String, dynamic>>> searchByName(String query, {int limit = 20}) async => const [];
    }
```

(come classe top-level del file, accanto a `_FakeProfileApi`) e i test:

```dart
    testWidgets('identity caption resolves the real home spot name by uuid (A74)', (tester) async {
      const String uuid = '550e8400-e29b-41d4-a716-446655440000';
      final KitePreferences prefs = await _prefsWith({'pref_home_spot': uuid});
      final _FakeSpotApi spotApi = _FakeSpotApi({
        'id': uuid, 'name': 'Punta Trettu', 'lat': 39.1, 'lon': 8.6, 'country': 'IT',
      });

      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: [spotRepositoryProvider.overrideWithValue(SpotRepository(spotApi))]),
      );
      await tester.pumpAndSettle();

      expect(find.text('WING · INTERMEDIATE · PUNTA TRETTU'), findsOneWidget);
      expect(find.textContaining(uuid.toUpperCase()), findsNothing);

      await _settle(tester);
    });

    testWidgets('footer reads the real version/build and never mentions iCloud (N173)', (tester) async {
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(_profileApp(prefs, db));
      await tester.pumpAndSettle();

      expect(find.text('v1.0.0 (3) · Sessions are stored on this device.'), findsOneWidget);
      expect(find.textContaining('iCloud'), findsNothing);
      expect(find.textContaining('v0.1.0'), findsNothing);

      await _settle(tester);
    });

    testWidgets('signed-in account row: no "in arrivo" subtitle and no dead chevron (N85)', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      final User signedInUser = User(
        id: 'u1', appMetadata: const {}, userMetadata: const {}, aud: 'authenticated',
        email: 'rider@example.com', createdAt: '2026-08-04T00:00:00.000Z',
      );
      await tester.pumpWidget(
        _profileApp(prefs, db, extraOverrides: [authUserProvider.overrideWith((ref) => Stream.value(signedInUser))]),
      );
      await tester.pumpAndSettle();

      expect(find.text('Community collegata'), findsOneWidget);
      expect(find.textContaining('in arrivo'), findsNothing);
      final Finder row = find.byKey(const ValueKey('profile-account-row'));
      expect(find.descendant(of: row, matching: find.text('›')), findsNothing);

      await _settle(tester);
    });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/profile_paywall_test.dart` → errore di compilazione `Target of URI doesn't exist: 'package:package_info_plus/package_info_plus.dart'`; dopo `flutter pub add package_info_plus` (Step 3) fallisce su `WING + KITE · ADVANCED · —`, `PUNTA TRETTU`, `v1.0.0 (3)`, `Community collegata`.

- [ ] **Step 3: Implementazione minima**

`pubspec.yaml` (dependencies): `package_info_plus: ^10.2.1` (verificato: latest 10.2.1, Dart ≥3.10, Flutter ≥3.38.1). Poi `flutter pub get`.

`lib/data/app_info_providers.dart`:

```dart
/// Versione/build reali dal bundle (`CFBundleShortVersionString` /
/// `CFBundleVersion`), mai una costante scritta a mano (N173).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// `'v1.0.0 (3)'`. Errore/plugin assente → il provider va in `error` e la UI
/// mostra `—` (mai un numero inventato).
final appVersionLabelProvider = FutureProvider<String>((ref) async {
  final PackageInfo info = await PackageInfo.fromPlatform();
  return 'v${info.version} (${info.buildNumber})';
});
```

`lib/ui/screens/profile/profile_screen.dart`:
- import: aggiungi `import '../../../data/app_info_providers.dart';` e `import '../../../data/community/spot_repository.dart';`; rimuovi la funzione `_homeSpotName` (righe 106-114) e il doc comment 20-25 (sostituiscilo con "App version: `appVersionLabelProvider` (package_info_plus)").
- righe 83-86:

```dart
/// Footer: solo affermazioni vere — le sessioni vivono nel DB locale (nessun
/// backup iCloud esiste: `Runner.entitlements` non ha ubiquity). La versione
/// arriva da [appVersionLabelProvider].
const String kFootnoteBody = 'Sessions are stored on this device.';
```

- righe 209-212:

```dart
              Text(
                '${ref.watch(appVersionLabelProvider).when(
                  data: (String v) => v,
                  loading: () => '—',
                  error: (Object e, StackTrace st) => '—',
                )} · $kFootnoteBody',
                style: KiteText.note(color: colors.textTertiary),
              ),
```

- `_IdentityHeader` → `ConsumerWidget`:

```dart
class _IdentityHeader extends ConsumerWidget {
  const _IdentityHeader({required this.colors, required this.prefs, required this.riderName});

  final KiteColors colors;
  final KitePreferences prefs;
  final String riderName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Stesso percorso di Home: solo un uuid valido interroga `spots`; una
    // pref legacy/non impostata → '—', mai un nome inventato (A74).
    final String? homeSpotId = ref.watch(homeSpotIdProvider);
    final String? homeSpotName = homeSpotId == null
        ? null
        : ref.watch(spotInfoRealProvider(homeSpotId)).valueOrNull?.name;
    final String initial = riderName[0].toUpperCase();
    final String caption =
        '${_sportLabel(prefs.sport)} · '
        '${(prefs.level ?? 'intermediate').toUpperCase()} · '
        '${(homeSpotName ?? '—').toUpperCase()}';
```

(il resto del `build` invariato).
- `_AccountRow` (righe 341-350):

```dart
      child: _SettingsRow(
        colors: colors,
        label: signedIn ? (user!.email ?? 'Account Apple collegato') : 'OSPITE',
        subtitle: signedIn ? 'Community collegata' : 'Accedi per pubblicare e seguire altri rider',
        trailingDotColor: signedIn ? colors.ok : null,
        // Nessun chevron senza azione: E4 collega qui il logout.
        showChevron: !signedIn,
        onTap: signedIn ? null : onSignInTap,
      ),
```

- `_SettingsRow`: aggiungi `this.showChevron = true,` / `final bool showChevron;` e sostituisci il `Text` finale (righe 935-943):

```dart
              if (trailingText != null || showChevron)
                Text(
                  trailingText == null ? '›' : (showChevron ? '$trailingText ›' : trailingText!),
                  style: TextStyle(
                    fontFamily: trailingText == null ? 'Archivo' : 'IBMPlexMono',
                    fontWeight: FontWeight.w400,
                    fontSize: trailingText == null ? 13 : 11,
                    color: valueColor,
                  ),
                ),
```

Se `mockSpotsById`/`mockSpotLoStagnone` non sono più referenziati nel file, l'import `mock_data.dart` resta solo per `SubscriptionStatus` (verifica con `flutter analyze`: nessun unused import).

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/profile_paywall_test.dart` → verde. `flutter analyze` → 0. `flutter test` → verde. `cd ios && pod install` (nuovo plugin) → `Podfile.lock` aggiornato.

- [ ] **Step 5: Commit**

```
git add pubspec.yaml pubspec.lock ios/Podfile.lock lib/data/app_info_providers.dart lib/ui/screens/profile/profile_screen.dart test/ui/profile_paywall_test.dart
git commit -m "fix(profile): home spot reale in caption, riga account senza chevron morto, footer con versione reale e senza iCloud

Chiude A74, N85, N173.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E5.4: Stato reale dell'Apple Watch nel Profilo

> **Coordinamento con E3.12 (C1).** Il bridge nativo dello stato Watch — canale `kite/watch_status`, `WatchStatus`, `WatchPairing`, `WatchStatusSource`, `MethodChannelWatchStatusSource`, `FakeWatchStatusSource`, `watchStatusSourceProvider`, `watchStatusProvider` — è prodotto **una volta sola** da E3.12, che nell'ordine di esecuzione viene prima. Se E3.12 è già stato completato, questo task NON ricrea nulla di tutto ciò: consuma `watchStatusProvider` e si limita alla riga "Watch app" del Profilo (mappatura `ready` → `PAIRED`, `appNotInstalled` → `APP NOT INSTALLED`, `notPaired` → `NOT PAIRED`, `unsupported`/`unknown` → `—`), saltando gli step che creano canale, tipi e sorgente. Il codice che segue resta la specifica di riferimento di quei tipi, ed è identico a quello di E3.12: serve solo se per qualche ragione questo task viene eseguito per primo.

**Chiude:** A103
**Files:**
- Modify: `ios/Runner/AppDelegate.swift:52` (property), `:76-85` (`didInitializeImplicitFlutterEngine`), `:183-196` (`WCSessionDelegate`)
- Create: `lib/platform/watch_status.dart`
- Modify: `lib/ui/screens/profile/profile_screen.dart:34-36` (doc), `:810-816` (riga Watch app)
- Test: `test/platform/watch_status_test.dart` (nuovo), `test/ui/profile_paywall_test.dart:318-326`
**Interfaces:**
- Consumes: `KiteLog.warn(String tag, Object error, StackTrace stack)` (E0); `_SettingsRow` con `trailingText/trailingColor/trailingDotColor/onTap`.
- Produces: canale `kite/watch_status` (iOS → Dart: metodo `watchStatus` → `{supported, isPaired, isWatchAppInstalled, activationState}`; push `watchStatusChanged` con lo stesso map); `enum WatchPairing { unknown, unsupported, notPaired, appNotInstalled, ready }`; `class WatchStatus` con `WatchPairing get pairing`; `abstract interface class WatchStatusSource { Future<WatchStatus?> current(); Stream<WatchStatus> changes(); }`; `watchStatusSourceProvider = Provider<WatchStatusSource>`; `watchStatusProvider = StreamProvider<WatchStatus?>`. E13 verifica sul device: riga "PAIRED" con watch abbinato, "APP NOT INSTALLED" dopo rimozione dell'app watch.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/platform/watch_status_test.dart`:

```dart
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/platform/watch_status.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel channel = MethodChannel('kite/watch_status');
  final TestDefaultBinaryMessenger messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('current() decodifica la risposta nativa di watchStatus', () async {
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      expect(call.method, 'watchStatus');
      return {'supported': true, 'isPaired': true, 'isWatchAppInstalled': false, 'activationState': 'activated'};
    });

    final WatchStatus? state = await MethodChannelWatchStatusSource().current();

    expect(state, isNotNull);
    expect(state!.pairing, WatchPairing.appNotInstalled);
  });

  test('current() → null senza bridge nativo (MissingPluginException), nessun crash', () async {
    expect(await MethodChannelWatchStatusSource().current(), isNull);
  });

  test('changes() emette gli aggiornamenti push watchStatusChanged', () async {
    final MethodChannelWatchStatusSource source = MethodChannelWatchStatusSource();
    final Future<WatchStatus> next = source.changes().first;

    await messenger.handlePlatformMessage(
      'kite/watch_status',
      const StandardMethodCodec().encodeMethodCall(const MethodCall('watchStatusChanged', {
        'supported': true, 'isPaired': true, 'isWatchAppInstalled': true, 'activationState': 'activated',
      })),
      (_) {},
    );

    expect((await next).pairing, WatchPairing.ready);
  });

  test('WatchStatus.pairing copre ogni combinazione', () {
    WatchStatus make({bool supported = true, bool paired = true, bool installed = true}) => WatchStatus(
      supported: supported, isPaired: paired, isWatchAppInstalled: installed, activationState: 'activated',
    );
    expect(make(supported: false).pairing, WatchPairing.unsupported);
    expect(make(paired: false).pairing, WatchPairing.notPaired);
    expect(make(installed: false).pairing, WatchPairing.appNotInstalled);
    expect(make().pairing, WatchPairing.ready);
  });
}
```

`test/ui/profile_paywall_test.dart`: aggiungi `import 'dart:async';` e `import 'package:kite/platform/watch_status.dart';`, la classe top-level:

```dart
class FakeWatchStatusSource implements WatchStatusSource {
  FakeWatchStatusSource(this.state);
  final WatchStatus? state;
  final StreamController<WatchStatus> controller = StreamController<WatchStatus>.broadcast();
  @override
  Future<WatchStatus?> current() async => state;
  @override
  Stream<WatchStatus> changes() => controller.stream;
}
```

e nel gruppo `ProfileScreen`, dopo il primo test, sostituisci la riga 323 `expect(find.text('Watch app'), findsOneWidget);` con:

```dart
        expect(find.text('Watch app'), findsOneWidget);
        // Senza bridge nativo (test host) lo stato è sconosciuto: '—', mai
        // "ULTRA 2" con pallino verde (A103).
        expect(find.text('— ›'), findsWidgets);
        expect(find.textContaining('ULTRA 2'), findsNothing);
```

e aggiungi:

```dart
    testWidgets('Watch app row reflects the real WCSession state (A103)', (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      Widget app(WatchStatus state) => _profileApp(
        prefs, db,
        extraOverrides: [watchStatusSourceProvider.overrideWithValue(FakeWatchStatusSource(state))],
      );

      await tester.pumpWidget(app(const WatchStatus(
        supported: true, isPaired: true, isWatchAppInstalled: true, activationState: 'activated',
      )));
      await tester.pumpAndSettle();
      expect(find.text('PAIRED ›'), findsOneWidget);
      await _settle(tester);

      await tester.pumpWidget(app(const WatchStatus(
        supported: true, isPaired: true, isWatchAppInstalled: false, activationState: 'activated',
      )));
      await tester.pumpAndSettle();
      expect(find.text('APP NOT INSTALLED ›'), findsOneWidget);

      await tester.tap(find.text('Watch app'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Watch app on your iPhone'), findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      await _settle(tester);
    });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/platform/watch_status_test.dart test/ui/profile_paywall_test.dart` → `Target of URI doesn't exist: 'package:kite/platform/watch_status.dart'`.

- [ ] **Step 3: Implementazione minima**

`lib/platform/watch_status.dart`:

```dart
/// Stato reale di abbinamento Apple Watch, letto da `WCSession` lato iOS
/// via il canale `kite/watch_status` (A103). Separato da `kite/watch_sync`
/// perché un canale ha un solo `setMethodCallHandler` per lato.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/kite_log.dart';

enum WatchPairing { unknown, unsupported, notPaired, appNotInstalled, ready }

class WatchStatus {
  const WatchStatus({
    required this.supported,
    required this.isPaired,
    required this.isWatchAppInstalled,
    required this.activationState,
  });

  /// `WCSession.isSupported()` — false su iPad e Android.
  final bool supported;
  final bool isPaired;
  final bool isWatchAppInstalled;

  /// `notActivated` | `inactive` | `activated` | `unknown` (diagnostica).
  final String activationState;

  WatchPairing get pairing {
    if (!supported) return WatchPairing.unsupported;
    if (!isPaired) return WatchPairing.notPaired;
    if (!isWatchAppInstalled) return WatchPairing.appNotInstalled;
    return WatchPairing.ready;
  }

  factory WatchStatus.fromMap(Map<Object?, Object?> m) => WatchStatus(
    supported: m['supported'] == true,
    isPaired: m['isPaired'] == true,
    isWatchAppInstalled: m['isWatchAppInstalled'] == true,
    activationState: (m['activationState'] as String?) ?? 'unknown',
  );
}

abstract interface class WatchStatusSource {
  /// `null` = sconosciuto (nessun bridge nativo: Android, test host).
  Future<WatchStatus?> current();
  Stream<WatchStatus> changes();
}

class MethodChannelWatchStatusSource implements WatchStatusSource {
  static const MethodChannel _channel = MethodChannel('kite/watch_status');
  final StreamController<WatchStatus> _changes = StreamController<WatchStatus>.broadcast();

  MethodChannelWatchStatusSource() {
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'watchStatusChanged') {
        _changes.add(WatchStatus.fromMap((call.arguments as Map).cast<Object?, Object?>()));
      }
      return null;
    });
  }

  @override
  Future<WatchStatus?> current() async {
    try {
      final Map<Object?, Object?>? raw = await _channel.invokeMapMethod<Object?, Object?>('watchStatus');
      return raw == null ? null : WatchStatus.fromMap(raw);
    } on MissingPluginException {
      // Atteso senza bridge nativo (Android, widget test): stato sconosciuto,
      // non un errore da loggare.
      return null;
    } on PlatformException catch (e, st) {
      KiteLog.warn('watch_state', e, st);
      return null;
    }
  }

  @override
  Stream<WatchStatus> changes() => _changes.stream;
}

final watchStatusSourceProvider = Provider<WatchStatusSource>((ref) => MethodChannelWatchStatusSource());

/// Primo valore da `watchStatus`, poi ogni push `watchStatusChanged`.
final watchStatusProvider = StreamProvider<WatchStatus?>((ref) async* {
  final WatchStatusSource source = ref.watch(watchStatusSourceProvider);
  yield await source.current();
  yield* source.changes();
});
```

(`../core/kite_log.dart` è il file introdotto da E0; se E0 lo ha collocato altrove, correggere solo il percorso dell'import.)

`ios/Runner/AppDelegate.swift`:
- dopo riga 52: `private var watchStatusChannel: FlutterMethodChannel?`
- in `didInitializeImplicitFlutterEngine`, prima di `drainInbox()`:

```swift
    watchStatusChannel = FlutterMethodChannel(
      name: "kite/watch_status",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    watchStatusChannel?.setMethodCallHandler { [weak self] call, result in
      guard call.method == "watchStatus" else { result(FlutterMethodNotImplemented); return }
      result(self?.watchStatusMap() ?? AppDelegate.unsupportedWatchStatus)
    }
```

- nuova extension:

```swift
// MARK: - Watch state (A103)

extension AppDelegate {
  static let unsupportedWatchStatus: [String: Any] = [
    "supported": false, "isPaired": false, "isWatchAppInstalled": false, "activationState": "unsupported",
  ]

  /// Snapshot di `WCSession` per Dart. `isPaired`/`isWatchAppInstalled`
  /// sono API iOS-only di `WCSession` (WCSession.h).
  fileprivate func watchStatusMap() -> [String: Any] {
    guard let session = watchSession else { return Self.unsupportedWatchStatus }
    let activation: String
    switch session.activationState {
    case .activated: activation = "activated"
    case .inactive: activation = "inactive"
    case .notActivated: activation = "notActivated"
    @unknown default: activation = "unknown"
    }
    return [
      "supported": true,
      "isPaired": session.isPaired,
      "isWatchAppInstalled": session.isWatchAppInstalled,
      "activationState": activation,
    ]
  }

  fileprivate func pushWatchStatus() {
    DispatchQueue.main.async { [weak self] in
      guard let self, let channel = self.watchStatusChannel else { return }
      channel.invokeMethod("watchStatusChanged", arguments: self.watchStatusMap())
    }
  }
}
```

- in `extension AppDelegate: WCSessionDelegate`: il corpo di `activationDidCompleteWith` diventa `{ pushWatchStatus() }` e aggiungi:

```swift
  /// iOS-only: cambio di `isPaired`/`isWatchAppInstalled` (l'utente
  /// installa/rimuove l'app watch o cambia orologio).
  func sessionWatchStatusDidChange(_ session: WCSession) {
    pushWatchStatus()
  }
```

`lib/ui/screens/profile/profile_screen.dart`:
- import `import '../../../platform/watch_status.dart';`; doc comment 34-36 → "Watch app status: REALE via `watchStatusProvider` (WCSession), `—` quando sconosciuto."
- righe 810-816 → `_WatchRow(colors: colors),` e la nuova classe:

```dart
/// Stato reale del Watch (A103): mai "ULTRA 2" con pallino verde. Il tap
/// apre le istruzioni per lo stato corrente.
class _WatchRow extends ConsumerWidget {
  const _WatchRow({required this.colors});

  final KiteColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final WatchPairing pairing =
        ref.watch(watchStatusProvider).valueOrNull?.pairing ?? WatchPairing.unknown;
    final (String text, Color? color) = switch (pairing) {
      WatchPairing.ready => ('PAIRED', colors.ok),
      WatchPairing.notPaired => ('NOT PAIRED', colors.alert),
      WatchPairing.appNotInstalled => ('APP NOT INSTALLED', colors.alert),
      WatchPairing.unsupported || WatchPairing.unknown => ('—', null),
    };
    return _SettingsRow(
      colors: colors,
      label: 'Watch app',
      trailingText: text,
      trailingColor: color,
      trailingDotColor: color,
      onTap: () => _showWatchHelpSheet(context, colors, pairing),
    );
  }
}

String _watchHelpText(WatchPairing pairing) => switch (pairing) {
  WatchPairing.ready => 'Your Apple Watch is paired and the Kite watch app is installed. Sessions land here automatically after you stop a recording.',
  WatchPairing.notPaired => 'No Apple Watch is paired with this iPhone. Pair one in the Watch app on your iPhone, then install Kite from its App Store tab.',
  WatchPairing.appNotInstalled => 'The Kite watch app is not installed. Open the Watch app on your iPhone, scroll to Available Apps and install Kite.',
  WatchPairing.unsupported => 'This device cannot pair with an Apple Watch. Recording requires an Apple Watch.',
  WatchPairing.unknown => 'Watch status is not available yet. Reopen the app with your Apple Watch nearby.',
};

void _showWatchHelpSheet(BuildContext context, KiteColors colors, WatchPairing pairing) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.bgRaised,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(KiteRadii.r3)),
    ),
    builder: (BuildContext sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(KiteSpacing.s5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Watch app', style: KiteText.titleSm(color: colors.textPrimary)),
            const SizedBox(height: KiteSpacing.s4),
            Text(_watchHelpText(pairing), style: KiteText.note(color: colors.textSecondary)),
          ],
        ),
      ),
    ),
  );
}
```

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/platform/watch_status_test.dart test/ui/profile_paywall_test.dart` → verde. `flutter analyze` → 0. `flutter build ios --debug --no-codesign` → compila (verifica Swift). Sul device (E13): YOU → "Watch app · PAIRED".

- [ ] **Step 5: Commit**

```
git add ios/Runner/AppDelegate.swift lib/platform/watch_status.dart lib/ui/screens/profile/profile_screen.dart test/platform/watch_status_test.dart test/ui/profile_paywall_test.dart
git commit -m "feat(profile): stato reale dell'Apple Watch via WCSession al posto di 'ULTRA 2' hardcoded

Chiude A103.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E5.5: Spot e meteo — tab giorno reali, "forecast" non "now"

**Chiude:** A24, N183
**Files:**
- Modify: `lib/data/community/weather_providers.dart:48-64` (`WeatherSnapshot`), `:157-162` (`_map`)
- Modify: `lib/ui/foundation/format.dart` (nuovi `kWeekdayAbbrevs`, `dayTabLabels`)
- Modify: `lib/ui/screens/spot/spot_screen.dart:51` (`_kDayTabLabels`), `:152-157`, `:176-181`, `:306-391` (`_NowHeroCard`), `:395-448` (`_ForecastCard`)
- Modify: `lib/ui/screens/home/home_screen.dart:368-413` (hero)
- Modify: `lib/ui/screens/onboarding/step3_home_spot.dart:111-114`
- Test: `test/ui/format_test.dart` (nuovo), `test/data/weather_providers_test.dart:153-155`, `test/ui/spot_test.dart:335-365`, `test/ui/home_test.dart`, `test/ui/onboarding_test.dart`
**Interfaces:**
- Consumes: `WeatherRepository(WeatherApi, SpotRepository, {DateTime Function()? now})`.
- Produces: `WeatherSnapshot({required WindNow now, required DateTime today, required List<HourlyForecast> hourly, List<HourlyForecast> hourlyDay1 = const [], List<HourlyForecast> hourlyDay2 = const []})` (`hourlyTue`/`hourlyWed` rinominati); `List<String> dayTabLabels(DateTime today)` → `['TODAY', 'TOMORROW', <GIORNO+2 a 3 lettere>]`; `const List<String> kWeekdayAbbrevs`. E1 (fuso dello spot) sostituirà `today` con la mezzanotte nel fuso dello spot mantenendo la firma.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/format_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/ui/foundation/format.dart';

void main() {
  test('dayTabLabels: TODAY, TOMORROW, then the real weekday of +2 (A24)', () {
    // 2026-08-07 è venerdì → +2 = domenica.
    expect(dayTabLabels(DateTime(2026, 8, 7)), ['TODAY', 'TOMORROW', 'SUN']);
    // Martedì → giovedì: mai 'TUE'/'WED' fissi.
    expect(dayTabLabels(DateTime(2026, 8, 4)), ['TODAY', 'TOMORROW', 'THU']);
    // Attraversa il cambio mese.
    expect(dayTabLabels(DateTime(2026, 8, 31)), ['TODAY', 'TOMORROW', 'WED']);
  });
}
```

`test/data/weather_providers_test.dart` righe 153-155:

```dart
      expect(snapshot.today, DateTime(2026, 8, 4));
      expect(snapshot.hourlyDay1, hasLength(1));
      expect(snapshot.hourlyDay2, hasLength(1));
      expect(snapshot.hourlyDay1.single.windKt, 20);
```

`test/ui/spot_test.dart`: nel test a riga 335 cambia `fixedNow` in `DateTime(2026, 8, 7, 8)` (venerdì), le ore fixture in `DateTime(2026, 8, 7, 8)`, `(2026, 8, 7, 9)`, `(2026, 8, 8, 8)` e `find.text('TUE')` → `find.text('TOMORROW')`; aggiungi dopo `await tester.pumpAndSettle();`:

```dart
      expect(find.text('TODAY'), findsOneWidget);
      expect(find.text('SUN'), findsOneWidget);
      expect(find.text('TUE'), findsNothing);
      expect(find.text('WED'), findsNothing);
```

e dopo il tap: `expect(find.text('TOMORROW · KT'), findsOneWidget);`. Aggiungi al gruppo "real spot + real weather":

```dart
    testWidgets('hero is labelled as a forecast, never "NOW" (N183)', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await tester.pumpWidget(
        _wrap(_kSpotUuid, prefs, overrides: onlineOverrides(
          spotRow: spotRow(), hourly: [_hourAtLocal(DateTime(2026, 8, 4, 12))], now: DateTime(2026, 8, 4, 12),
        )),
      );
      await tester.pumpAndSettle();

      expect(find.text('FORECAST NOW'), findsOneWidget);
      expect(find.text('NOW'), findsNothing);
      expect(find.text('Open-Meteo model · not a live station'), findsOneWidget);
    });
```

`test/ui/home_test.dart`, nel test `real home spot + real weather` (riga 152) aggiungi `expect(find.text('OPEN-METEO FORECAST'), findsOneWidget);`.

`test/ui/onboarding_test.dart`, nel primo test del gruppo step 3 (riga 165) aggiungi `expect(find.textContaining('live wind'), findsNothing); expect(find.textContaining('wind forecast'), findsOneWidget);`.

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/format_test.dart test/data/weather_providers_test.dart test/ui/spot_test.dart test/ui/home_test.dart test/ui/onboarding_test.dart` → errori di compilazione (`dayTabLabels`, `today`, `hourlyDay1` non definiti).

- [ ] **Step 3: Implementazione minima**

`lib/ui/foundation/format.dart`:

```dart
/// MON..SUN, indice = `DateTime.weekday - 1`.
const List<String> kWeekdayAbbrevs = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

/// Etichette delle tab giorno del forecast: i bucket di `WeatherSnapshot`
/// sono relativi (oggi/+1/+2), quindi le etichette lo sono anch'esse — mai
/// "TUE/WED" fissi (A24). [today] è la mezzanotte locale del bucket 0.
List<String> dayTabLabels(DateTime today) {
  final DateTime dayAfter = DateTime(today.year, today.month, today.day + 2);
  return ['TODAY', 'TOMORROW', kWeekdayAbbrevs[dayAfter.weekday - 1]];
}
```

`lib/data/community/weather_providers.dart` righe 48-64:

```dart
/// Current wind + hourly forecast for one spot, bucketed into up to 3 local
/// calendar days relative to [today] (bucket 0/1/2). Only [hourly] (today)
/// drives the Home hero, which has no day tabs.
class WeatherSnapshot {
  const WeatherSnapshot({
    required this.now,
    required this.today,
    required this.hourly,
    this.hourlyDay1 = const [],
    this.hourlyDay2 = const [],
  });

  final WindNow now;

  /// Local midnight of the day [hourly] refers to — the screens derive the
  /// day-tab labels from this, never from a hardcoded weekday.
  final DateTime today;
  final List<HourlyForecast> hourly;
  final List<HourlyForecast> hourlyDay1;
  final List<HourlyForecast> hourlyDay2;
}
```

righe 157-162:

```dart
    return WeatherSnapshot(
      now: windNow,
      today: today,
      hourly: _toForecast(buckets[0]),
      hourlyDay1: _toForecast(buckets[1]),
      hourlyDay2: _toForecast(buckets[2]),
    );
```

`lib/ui/screens/spot/spot_screen.dart`:
- riga 51: elimina `_kDayTabLabels`; aggiungi `import '../../foundation/format.dart';`
- righe 152-157:

```dart
        final AsyncValue<WeatherSnapshot?> weatherAsync = ref.watch(weatherProvider(widget.spotId));
        final WeatherSnapshot? weather = weatherAsync.valueOrNull;
        final List<List<HourlyForecast>> dayForecasts = weather == null
            ? const [<HourlyForecast>[], <HourlyForecast>[], <HourlyForecast>[]]
            : [weather.hourly, weather.hourlyDay1, weather.hourlyDay2];
        final List<HourlyForecast> activeForecast = dayForecasts[_dayIndex];
        final List<String> dayLabels = dayTabLabels(weather?.today ?? DateTime.now());
```

- riga 176-181: `_ForecastCard(colors: colors, forecast: activeForecast, dayIndex: _dayIndex, dayLabels: dayLabels, onDayChanged: ...)`.
- `_ForecastCard`: aggiungi `required this.dayLabels` / `final List<String> dayLabels;`; riga 441 → `MonoLabel('${dayLabels[dayIndex]} · KT', ...)`; riga 445 → `labels: dayLabels,`.
- `_NowHeroCard`: riga 336 → `MonoLabel('Forecast now', color: colors.signal),`; dopo il `Text(caption, ...)` (riga 378) aggiungi:

```dart
                const SizedBox(height: 6),
                // Il numero è l'ora corrente del modello Open-Meteo, non una
                // stazione: dirlo dove si legge il numero (N183).
                Text(
                  'Open-Meteo model · not a live station',
                  style: TextStyle(fontFamily: 'IBMPlexMono', fontWeight: FontWeight.w400, fontSize: 9, color: colors.textTertiary),
                ),
```

`lib/ui/screens/home/home_screen.dart`, nel `Column` della hero dopo la `Row` del vento (riga 413), aggiungi:

```dart
                      if (wind != null) ...[
                        const SizedBox(height: 8),
                        MonoLabel('Open-Meteo forecast', color: colors.textTertiary),
                      ],
```

`lib/ui/screens/onboarding/step3_home_spot.dart` riga 112: `'Pinned to your dashboard with the wind forecast and the best window today.'`.

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/format_test.dart test/data/weather_providers_test.dart test/ui/spot_test.dart test/ui/home_test.dart test/ui/onboarding_test.dart` → verde. `flutter analyze` → 0. `flutter test` → verde.

- [ ] **Step 5: Commit**

```
git add lib/ui/foundation/format.dart lib/data/community/weather_providers.dart lib/ui/screens/spot/spot_screen.dart lib/ui/screens/home/home_screen.dart lib/ui/screens/onboarding/step3_home_spot.dart test/ui/format_test.dart test/data/weather_providers_test.dart test/ui/spot_test.dart test/ui/home_test.dart test/ui/onboarding_test.dart
git commit -m "fix(spot,home): tab forecast relative al giorno reale, vento etichettato come previsione Open-Meteo

Chiude A24, N183.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E5.6: Feed e post detail — via i disegni trascritti dal mockup

**Chiude:** A58, A61, N179
**Files:**
- Modify: `lib/ui/screens/feed/feed_screen.dart:325-344` (`_FeedCard`), `:453-559` (rimozione `_MapSparklineStrip`/`_TrackSparklinePainter`)
- Modify: `lib/ui/screens/feed/post_detail_screen.dart:380-478` (`_RecordCard`), `:480-549` (rimozione `_RecordArcPainter`)
- Test: `test/ui/feed_test.dart:378-413`, `:548-567`
**Interfaces:**
- Consumes: `FeedPost.isSpotRecord`, `FeedPost.airtimeS`, `KiteCard`.
- Produces: nessuna API nuova. Quando E8/E10 aggiungeranno un aggregato server-side per il record di spot, `isSpotRecord` tornerà `true` e la label "Spot record · height" riapparirà da sola.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/feed_test.dart`: aggiungi `import 'package:kite/ui/foundation/widgets/kite_card.dart';`. Nel test `renders a real post with the contract field mapping` (riga 412) aggiungi:

```dart
      // Nessun tracciato decorativo: la card di un post reale non contiene
      // alcun CustomPaint (A58) finché non esiste una traccia vera.
      expect(find.descendant(of: find.byType(KiteCard), matching: find.byType(CustomPaint)), findsNothing);
```

Nel test `renders header/stats/reaction count/comments for a real post` (riga 566) aggiungi:

```dart
      // A61/N179: etichetta onesta, niente airtime fabbricato, niente arco
      // trascritto dal mockup.
      expect(find.text('BEST JUMP · HEIGHT'), findsOneWidget);
      expect(find.textContaining('SPOT RECORD'), findsNothing);
      expect(find.textContaining('S AIRTIME'), findsNothing);
      expect(find.descendant(of: find.byType(KiteCard), matching: find.byType(CustomPaint)), findsNothing);
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/feed_test.dart` → `Expected: no matching candidates ... Actual: ... Found 1 widget with type "CustomPaint"` e `Found 0 widgets with text "BEST JUMP · HEIGHT"`.

- [ ] **Step 3: Implementazione minima**

`lib/ui/screens/feed/feed_screen.dart`:
- righe 325-344: rimuovi `_MapSparklineStrip(colors: colors),` (riga 328), lasciando `_MetricRow` e la caption.
- elimina le classi `_MapSparklineStrip` e `_TrackSparklinePainter` (righe 453-559). Aggiorna il doc comment di `_FeedCard` (286-289): "the 4-metric grid variant has no track strip: no per-post track series exists server-side (A58)".

`lib/ui/screens/feed/post_detail_screen.dart`, `_RecordCard.build`:

```dart
  @override
  Widget build(BuildContext context) {
    // `isSpotRecord` è sempre false per i post reali (feed_repository.dart:
    // 405): l'etichetta lo dice, invece di dichiarare un record inesistente.
    final String label = post.isSpotRecord ? 'Spot record · height' : 'Best jump · height';
    final double? airtimeS = post.airtimeS;
    return KiteCard(
      colors: colors,
      accentColor: colors.signal.withValues(alpha: 0.4),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MonoLabel(label, color: colors.signal),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(post.heightM?.toStringAsFixed(1) ?? '—', style: _heroStyle(colors.signal)),
              const SizedBox(width: 14),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'METRES ±0.2',
                      style: TextStyle(
                        fontFamily: 'IBMPlexMono',
                        fontWeight: FontWeight.w500,
                        fontSize: 10,
                        letterSpacing: 0.14 * 10,
                        color: colors.textMuted,
                      ),
                    ),
                    // Riga airtime solo quando il dato esiste (mai "— S
                    // AIRTIME"): `feed_repository.dart:411` lo lascia null.
                    if (airtimeS != null) ...[
                      const SizedBox(height: 7),
                      Text(
                        '${airtimeS.toStringAsFixed(2)} S AIRTIME',
                        style: TextStyle(
                          fontFamily: 'IBMPlexMono',
                          fontWeight: FontWeight.w400,
                          fontSize: 10,
                          color: colors.textTertiary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          KiteOutlineButton(colors: colors, label: '▶ replay this jump', onPressed: onReplay),
        ],
      ),
    );
  }
```

Elimina `_RecordArcPainter` (righe 480-549) e aggiorna il doc comment di `_RecordCard` (382-387): "no arc chart: no per-jump altitude profile is published (N179)".

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/feed_test.dart` → verde. `flutter analyze` → 0 (nessun simbolo orfano). `flutter test` → verde.

- [ ] **Step 5: Commit**

```
git add lib/ui/screens/feed/feed_screen.dart lib/ui/screens/feed/post_detail_screen.dart test/ui/feed_test.dart
git commit -m "fix(feed): rimossi tracciato e arco trascritti dal mockup, etichetta 'Best jump' e airtime solo se reale

Chiude A58, A61, N179.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E5.7: Sessione, replay e History — glifi e toggle coerenti con il dato

**Chiude:** N87, N178, N180
**Files:**
- Modify: `lib/ui/foundation/widgets/spark_arc.dart:11-55` (`SparkArc`), `:57-157` (`_SparkArcPainter`)
- Modify: `lib/ui/screens/session/session_detail_screen.dart:223-228` (`_MapPlate` call), `:615-633`, `:689-709`
- Modify: `lib/ui/screens/session/jump_replay_screen.dart:453-460`
- Modify: `lib/ui/screens/history/history_screen.dart:228-235` (`_SessionRow` call), `:750-765`, `:829-838`
- Test: `test/ui/widgets_test.dart:182-203`, `test/ui/session_detail_test.dart`, `test/ui/jump_replay_test.dart`, `test/ui/history_test.dart`
**Interfaces:**
- Consumes: `Sport`, `SessionDetail.sport`, `ProfileStats.bestHeightM`, `_bestHeight(SessionListItem)`.
- Produces: `SparkArc({double apexScale = 1.0})` (0..1: altezza dell'apice relativa al box; 0 = arco piatto); `_MapPlate({required Sport sport})`; `_SessionRow({required double? pbHeightM})`.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/widgets_test.dart`, dopo il gruppo `SparkArc` esistente:

```dart
  testWidgets('SparkArc.apexScale scales the arc: 0 paints flat, 1 full height', (tester) async {
    for (final double scale in [0.0, 0.5, 1.0]) {
      await tester.pumpWidget(
        _wrap(SizedBox(width: 80, height: 50, child: SparkArc(color: _colors.measure, apexScale: scale))),
      );
      expect(tester.takeException(), isNull);
      expect(tester.widget<SparkArc>(find.byType(SparkArc)).apexScale, scale);
    }
  });
```

`test/ui/session_detail_test.dart`:

```dart
  testWidgets('kite session: no FOIL map toggle, SPEED only (N87)', (tester) async {
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-kite-1'));
    await tester.pumpAndSettle();

    expect(find.text('SPEED'), findsOneWidget);
    expect(find.text('FOIL'), findsNothing);

    await _settle(tester);
  });
```

`test/ui/jump_replay_test.dart`:

```dart
  testWidgets('caption describes the arc as stylised, not a sensor reconstruction (N178)', (tester) async {
    _useTallSurface(tester);
    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-wing-pb', 0));
    await tester.pumpAndSettle();

    expect(find.textContaining('reconstructed'), findsNothing);
    expect(find.textContaining('Stylised arc from measured height and airtime'), findsOneWidget);

    await _settle(tester);
  });
```

`test/ui/history_test.dart`: aggiungi `import 'package:kite/ui/foundation/widgets/spark_arc.dart';` e:

```dart
  testWidgets('row sparkline apex scales with the jump height vs PB (N180)', (tester) async {
    await seedFixtures();
    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    SparkArc arcIn(String rowId) => tester.widget<SparkArc>(
      find.descendant(of: find.byKey(ValueKey('history-row-$rowId')), matching: find.byType(SparkArc)),
    );
    expect(arcIn('pb-session').apexScale, 1.0);
    expect(arcIn('second-wing-session').apexScale, closeTo(5.5 / 8.42, 1e-9));
    expect(arcIn('no-jump-session').apexScale, 0.0);

    await _settle(tester);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/widgets_test.dart test/ui/session_detail_test.dart test/ui/jump_replay_test.dart test/ui/history_test.dart` → `No named parameter with the name 'apexScale'`; poi `Found 1 widget with text "FOIL"` e `Found 0 widgets with text containing "Stylised arc"`.

- [ ] **Step 3: Implementazione minima**

`lib/ui/foundation/widgets/spark_arc.dart`:
- in `SparkArc`: aggiungi `this.apexScale = 1.0,` e

```dart
  /// 0..1 — quanto in alto sale l'apice rispetto al box: 1 = arco pieno
  /// (default storico), 0 = piatto. History lo lega a `altezza / PB` così
  /// due salti diversi non disegnano lo stesso glifo (N180).
  final double apexScale;
```

  e nel `build` passa `apexScale: apexScale.clamp(0, 1).toDouble()`.
- in `_SparkArcPainter`: campo `final double apexScale;` (required nel costruttore), riga 87:

```dart
    // Control point: a scala 1 vale l'originale `-size.height * 0.12`, a
    // scala 0 coincide con la baseline (arco piatto).
    final Offset control = Offset(
      size.width / 2,
      baselineY - apexScale * (baselineY + size.height * 0.12),
    );
```

  e in `shouldRepaint` aggiungi `|| apexScale != oldDelegate.apexScale`.

`lib/ui/screens/session/session_detail_screen.dart`:
- riga 223-228: aggiungi `sport: detail.sport,`.
- `_MapPlate`: aggiungi `required this.sport,` / `final Sport sport;`.
- righe 689-709:

```dart
            Positioned(
              right: 14,
              bottom: 12,
              child: Row(
                children: [
                  _ToggleChip(
                    colors: colors,
                    label: 'SPEED',
                    active: _mode == _MapMode.speed,
                    onTap: () => setState(() => _mode = _MapMode.speed),
                  ),
                  // Foil esiste solo per il wing (metrics_engine.dart:21-23):
                  // per il kite il toggle non avrebbe un dato dietro (N87).
                  if (widget.sport == Sport.wing) ...[
                    const SizedBox(width: 6),
                    _ToggleChip(
                      colors: colors,
                      label: 'FOIL',
                      active: _mode == _MapMode.foil,
                      onTap: () => setState(() => _mode = _MapMode.foil),
                    ),
                  ],
                ],
              ),
            ),
```

`lib/ui/screens/session/jump_replay_screen.dart` righe 455-458:

```dart
                  child: Text(
                    'Stylised arc from measured height and airtime — not a sensor '
                    'trace. Shaded band = ±0.2 m tolerance.',
                    style: KiteText.note(color: colors.textTertiary),
                  ),
```

`lib/ui/screens/history/history_screen.dart`:
- riga 228-235: aggiungi `pbHeightM: profile.bestHeightM,`.
- `_SessionRow`: `required this.pbHeightM,` / `final double? pbHeightM;`.
- righe 829-838:

```dart
                SizedBox(
                  width: 54,
                  height: 30,
                  child: SparkArc(
                    color: colors.measure,
                    progress: hasJumps ? 1.0 : 0.0,
                    showApexDot: hasJumps,
                    strokeWidth: 1.4,
                    apexScale: _apexScale(bestHeight, pbHeightM),
                  ),
                ),
```

e l'helper puro accanto a `_bestHeight`:

```dart
/// Altezza dell'apice del glifo relativa al PB (0..1); 0 senza salti o
/// senza PB, così il glifo porta un dato reale o nessuno (N180).
double _apexScale(double? bestHeightM, double? pbHeightM) {
  if (bestHeightM == null || pbHeightM == null || pbHeightM <= 0) return 0;
  return (bestHeightM / pbHeightM).clamp(0.0, 1.0);
}
```

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/widgets_test.dart test/ui/session_detail_test.dart test/ui/jump_replay_test.dart test/ui/history_test.dart` → verde. `flutter analyze` → 0. `flutter test` → verde.

- [ ] **Step 5: Commit**

```
git add lib/ui/foundation/widgets/spark_arc.dart lib/ui/screens/session/session_detail_screen.dart lib/ui/screens/session/jump_replay_screen.dart lib/ui/screens/history/history_screen.dart test/ui/widgets_test.dart test/ui/session_detail_test.dart test/ui/jump_replay_test.dart test/ui/history_test.dart
git commit -m "fix(session,history): toggle FOIL solo wing, caption replay onesta, sparkline History scalata sul PB

Chiude N87, N178, N180.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E5.8: Modello del Watch nel payload e nell'header sessione

**Chiude:** N181
**Files:**
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/Payload.swift:46-58` (`SessionSummary`)
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/CrashSafeStore.swift:3-10` (`SessionSummaryDraft`)
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift:95-117` (`start`), `:157-160` (`stop`)
- Modify: `ios/KiteWatchCore/Sources/KiteWatchCore/PayloadAssembler.swift:54-55`
- Modify: `ios/KiteWatch/AppModel.swift:133`
- Modify: `lib/domain/session_summary.dart`
- Modify: `lib/data/db.dart:9-55` (`Sessions`), `:101-149` (migrazione)
- Modify: `lib/data/session_dao.dart:20-40` (`insertFullSession`)
- Modify: `lib/data/session_providers.dart:96-140` (`SessionDetail`)
- Modify: `lib/ui/screens/session/session_detail_screen.dart:213-221` (`_Header` call), `:489-575` (`_Header`)
- Test: `ios/KiteWatchCore/Tests/KiteWatchCoreTests/PayloadTests.swift`, `test/data/migration_v3_test.dart` (nuovo), `test/data/session_dao_test.dart`, `test/ui/session_detail_test.dart`
**Interfaces:**
- Consumes: schema Drift come lasciato da E1 (oggi `schemaVersion => 2`; se E1 lo ha già portato a 3 il blocco qui sotto diventa `from < 4` e `schemaVersion => 4`, stessa struttura); `SessionRecorder.start(sport:)` come lasciato da E3.
- Produces: JSON `summary.deviceModel: String?` (schemaVersion payload invariato = 1, campo opzionale); Swift `SessionSummary(id:sport:startedAt:durationS:deviceModel:)` con default `nil`; `SessionRecorder.start(sport:deviceModel:)`; Dart `SessionSummary.deviceModel`, colonna `Sessions.deviceModel` (text nullable), `SessionDetail.deviceModel`. `RemoteSession` (sync) NON cambia: il modello resta locale.

- [ ] **Step 1: Scrivi il test che fallisce**

`ios/KiteWatchCore/Tests/KiteWatchCoreTests/PayloadTests.swift` — in `makePayload()` passa `deviceModel: "Apple Watch Ultra 2"` a `SessionSummary(...)`, in `testGoldenKeysMatchDartSchema` aggiungi `XCTAssertEqual(summary["deviceModel"] as? String, "Apple Watch Ultra 2")` e il test:

```swift
  func testDeviceModelIsOptionalOnDecode() throws {
    // Payload scritto da una watch app precedente (senza deviceModel):
    // deve ancora decodificare, deviceModel nil.
    let json = """
    {"schemaVersion":1,"summary":{"id":"old-1","sport":"wing","startedAt":"2026-08-01T10:30:00.000Z","durationS":60},
     "track":[],"imu":[],"jumpsOnDevice":[]}
    """
    let back = try JSONDecoder().decode(WatchPayload.self, from: Data(json.utf8))
    XCTAssertNil(back.summary.deviceModel)
  }
```

`test/data/session_dao_test.dart` — aggiungi:

```dart
  test('deviceModel del summary viene persistito e riletto', () async {
    final s = buildKiteSession();
    final r = analyzeSession(s.payload);
    final withModel = SessionSummary(
      id: s.payload.summary.id,
      sport: s.payload.summary.sport,
      startedAt: s.payload.summary.startedAt,
      durationS: s.payload.summary.durationS,
      deviceModel: 'Apple Watch Series 9',
    );
    await db.sessionDao.insertFullSession(
        summary: withModel, metrics: r.metrics, cleanedTrack: r.cleanedTrack);

    final row = await db.sessionDao.sessionById('synth-kite-1');
    expect(row!.deviceModel, 'Apple Watch Series 9');
    expect(SessionSummary.fromJson(withModel.toJson()).deviceModel, 'Apple Watch Series 9');
    // Payload senza il campo (watch app precedente) → null, non errore.
    expect(SessionSummary.fromJson(s.payload.summary.toJson()..remove('deviceModel')).deviceModel, isNull);
  });
```

(aggiungi `import 'package:kite/domain/session_summary.dart';`).

`test/data/migration_v3_test.dart`:

```dart
// Migrazione v2 -> v3 (E5.8): colonna nullable `device_model` su Sessions.
// Copre anche la catena v1 -> v3 in un solo `onUpgrade(1, 3)`: il blocco
// `from < 2` ricrea `sessions` con lo schema CORRENTE (drift TableMigration),
// quindi deve già dichiarare `deviceModel` fra le newColumns, altrimenti
// drift tenta di copiare `device_model` da una tabella che non ce l'ha.
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/domain/sport.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;

const _v1Sessions = '''
CREATE TABLE sessions (
  id TEXT NOT NULL, sport INTEGER NOT NULL, started_at INTEGER NOT NULL,
  duration_s INTEGER NOT NULL, spot_name TEXT, notes TEXT,
  metrics_json TEXT NOT NULL, track_json TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE gear_items (id TEXT NOT NULL, kind TEXT NOT NULL, name TEXT NOT NULL,
  size_label TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE session_gear (session_id TEXT NOT NULL REFERENCES sessions (id),
  gear_id TEXT NOT NULL REFERENCES gear_items (id), PRIMARY KEY (session_id, gear_id));
''';

const _v2Sessions = '''
CREATE TABLE sessions (
  id TEXT NOT NULL, sport TEXT NOT NULL, started_at INTEGER NOT NULL,
  duration_s INTEGER NOT NULL, spot_name TEXT, notes TEXT,
  metrics_json TEXT NOT NULL, track_json TEXT NOT NULL,
  spot_id TEXT, visibility TEXT NOT NULL DEFAULT 'private',
  published_at INTEGER, client_updated_at INTEGER,
  sync_status TEXT NOT NULL DEFAULT 'local', feeling INTEGER,
  metrics_version INTEGER NOT NULL DEFAULT 1, track_version INTEGER NOT NULL DEFAULT 1,
  PRIMARY KEY (id));
CREATE TABLE gear_items (id TEXT NOT NULL, kind TEXT NOT NULL, name TEXT NOT NULL,
  size_label TEXT NOT NULL, PRIMARY KEY (id));
CREATE TABLE session_gear (session_id TEXT NOT NULL REFERENCES sessions (id),
  gear_id TEXT NOT NULL REFERENCES gear_items (id), PRIMARY KEY (session_id, gear_id));
CREATE TABLE sync_outbox (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL,
  ref_id TEXT NOT NULL, attempts INTEGER NOT NULL DEFAULT 0, last_error TEXT,
  next_retry_at INTEGER, created_at INTEGER NOT NULL);
''';

sqlite3.Database _open(String ddl, int userVersion, Object sport) {
  final raw = sqlite3.sqlite3.openInMemory();
  raw.execute(ddl);
  raw.execute(
    'INSERT INTO sessions (id, sport, started_at, duration_s, spot_name, notes, metrics_json, track_json) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
    ['s-1', sport, 1767000000, 1800, 'Talamone', null, '{}', '[]'],
  );
  raw.execute('PRAGMA user_version = $userVersion;');
  return raw;
}

void main() {
  test('v2 -> v3: device_model aggiunta, nullable, dati intatti', () async {
    final db = KiteDb(NativeDatabase.opened(_open(_v2Sessions, 2, 'kite')));
    addTearDown(db.close);

    final row = await db.sessionDao.sessionById('s-1');
    expect(row, isNotNull);
    expect(row!.sport, Sport.kite);
    expect(row.deviceModel, isNull);
    expect(row.visibility, 'private');
  });

  test('v1 -> v3 in un colpo solo: sport testuale + device_model presente', () async {
    final db = KiteDb(NativeDatabase.opened(_open(_v1Sessions, 1, 0)));
    addTearDown(db.close);

    final row = await db.sessionDao.sessionById('s-1');
    expect(row!.sport, Sport.kite);
    expect(row.deviceModel, isNull);
    expect(row.syncStatus, 'local');
  });
}
```

`test/ui/session_detail_test.dart` — aggiungi:

```dart
  testWidgets('header shows the recording device model, or "—" when unknown (N181)', (tester) async {
    await db.sessionDao.insertFullSession(
      summary: SessionSummary(
        id: 'series9', sport: Sport.kite, startedAt: DateTime(2026, 1, 1, 10), durationS: 600,
        deviceModel: 'Apple Watch Series 9',
      ),
      metrics: const SessionMetrics(
        speed: SpeedStats(maxSpeedMs: 0, avgMovingSpeedMs: 0, distanceM: 0, movingTimeS: 0),
        jumps: [], maneuvers: [], foil: null, issues: [],
      ),
      cleanedTrack: const [],
    );
    await tester.pumpWidget(_appWith(db, 'series9'));
    await tester.pumpAndSettle();
    expect(find.text('APPLE WATCH SERIES 9'), findsOneWidget);
    expect(find.text('WATCH ULTRA'), findsNothing);
    await _settle(tester);

    await seedDevDataIfEmpty(db);
    await tester.pumpWidget(_appWith(db, 'dev-seed-kite-1'));
    await tester.pumpAndSettle();
    expect(find.text('WATCH ULTRA'), findsNothing);
    await _settle(tester);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`cd ios/KiteWatchCore && swift test` → `extra argument 'deviceModel' in call`. `flutter test test/data/session_dao_test.dart test/data/migration_v3_test.dart test/ui/session_detail_test.dart` → `No named parameter with the name 'deviceModel'`.

- [ ] **Step 3: Implementazione minima**

`Payload.swift` (`SessionSummary`):

```swift
public struct SessionSummary: Codable, Equatable {
  public let id: String
  public let sport: Sport
  /// ISO-8601 UTC con millisecondi e suffisso Z.
  public let startedAt: String
  public let durationS: Int
  /// `WKInterfaceDevice.current().model` (es. "Apple Watch Ultra 2"); nil
  /// per payload di versioni precedenti — la chiave manca dal JSON quando
  /// nil (Codable sintetizzato usa encodeIfPresent per gli Optional).
  public let deviceModel: String?

  public init(id: String, sport: Sport, startedAt: String, durationS: Int,
              deviceModel: String? = nil) {
    self.id = id; self.sport = sport
    self.startedAt = startedAt; self.durationS = durationS
    self.deviceModel = deviceModel
  }
}
```

`CrashSafeStore.swift` (`SessionSummaryDraft`): aggiungi `public let deviceModel: String?` e `init(id:sport:startedAt:deviceModel: String? = nil)`.

`SessionRecorder.swift`: campo `private var deviceModel: String?`; `public func start(sport: Sport, deviceModel: String? = nil) throws { ...; self.deviceModel = deviceModel; ... store.append(.started(SessionSummaryDraft(id: id, sport: sport, startedAt: startedAt, deviceModel: deviceModel))) }`; in `stop()`: `SessionSummary(id: id, sport: sport, startedAt: startedAt, durationS: lastTMs / 1000, deviceModel: deviceModel)`.

`PayloadAssembler.swift` riga 54: `SessionSummary(id: draft.id, sport: draft.sport, startedAt: draft.startedAt, durationS: lastTMs / 1000, deviceModel: draft.deviceModel)`.

`AppModel.swift` riga 133: `try recorder.start(sport: sport, deviceModel: WKInterfaceDevice.current().model)`.

`lib/domain/session_summary.dart`:

```dart
import 'sport.dart';

class SessionSummary {
  final String id;
  final Sport sport;
  final DateTime startedAt;
  final int durationS;

  /// Modello del Watch che ha registrato (`WKInterfaceDevice.model`);
  /// `null` per payload precedenti o sessioni non registrate da un watch.
  final String? deviceModel;

  const SessionSummary({
    required this.id,
    required this.sport,
    required this.startedAt,
    required this.durationS,
    this.deviceModel,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'sport': sport.name,
        'startedAt': startedAt.toIso8601String(),
        'durationS': durationS,
        if (deviceModel != null) 'deviceModel': deviceModel,
      };

  factory SessionSummary.fromJson(Map<String, dynamic> j) => SessionSummary(
        id: j['id'] as String,
        sport: Sport.fromName(j['sport'] as String),
        startedAt: DateTime.parse(j['startedAt'] as String),
        durationS: j['durationS'] as int,
        deviceModel: j['deviceModel'] as String?,
      );
}
```

`lib/data/db.dart`:
- in `Sessions`, dopo `trackVersion`:

```dart
  /// Modello del Watch che ha registrato la sessione (E5.8); `null` per
  /// righe precedenti alla v3 o payload senza il campo.
  TextColumn get deviceModel => text().nullable()();
```

- `schemaVersion => 3`; in `onUpgrade`: aggiungi `sessions.deviceModel` alla lista `newColumns` del blocco `from < 2` (la `TableMigration` ricrea la tabella con lo schema corrente) e dopo quel blocco:

```dart
      } else if (from < 3) {
        // v2 -> v3: solo una colonna nullable, nessuna ricreazione.
        await m.addColumn(sessions, sessions.deviceModel);
      }
```

Rigenera: `dart run build_runner build --delete-conflicting-outputs`.

`lib/data/session_dao.dart` `insertFullSession`: `deviceModel: Value(summary.deviceModel),` nella `SessionsCompanion.insert`.

`lib/data/session_providers.dart` `SessionDetail`: campo `final String? deviceModel;` (required nel costruttore) e `deviceModel: row.deviceModel,` in `fromRow`.

`lib/ui/screens/session/session_detail_screen.dart`: `_Header(... deviceModel: detail.deviceModel, ...)`; in `_Header` aggiungi `required this.deviceModel` / `final String? deviceModel;` e riga 562: `deviceModel?.toUpperCase() ?? '—',`.

- [ ] **Step 4: Esegui e verifica che passi**

`cd ios/KiteWatchCore && swift test` → verde. `flutter test test/data/session_dao_test.dart test/data/migration_v3_test.dart test/data/migration_v2_test.dart test/data/migration_v2_interrupted_test.dart test/ui/session_detail_test.dart` → verde. `flutter analyze` → 0. `flutter test` → verde. `flutter build ios --debug --no-codesign` → compila anche il target watch.

- [ ] **Step 5: Commit**

```
git add ios/KiteWatchCore ios/KiteWatch/AppModel.swift lib/domain/session_summary.dart lib/data/db.dart lib/data/db.g.dart lib/data/session_dao.dart lib/data/session_providers.dart lib/ui/screens/session/session_detail_screen.dart test/data/migration_v3_test.dart test/data/session_dao_test.dart test/ui/session_detail_test.dart
git commit -m "feat(session): modello del Watch nel payload e nell'header sessione al posto di 'WATCH ULTRA' fisso

Chiude N181.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E5.9: Seed di sviluppo isolato dalla release

**Chiude:** N177
**Files:**
- Modify: `lib/main.dart:1-6` (import), `:31`, `:35`
- Modify: `lib/dev/dev_seed.dart:36-55`
- Modify: `lib/data/sync/sync_service.dart:107-110`
- Modify: `DEPLOY.md` (nuova sezione "Prima del field test")
- Test: `test/data/dev_seed_purge_test.dart` (nuovo), `test/data/sync_service_test.dart`
**Interfaces:**
- Consumes: `KiteDb`, `SessionDao.allSessions()`, `SyncService.publishSession(String id, String visibility)`.
- Produces: `const String kDevSeedIdPrefix = 'dev-seed-'` e `Future<int> purgeDevSeedData(KiteDb db)` in `lib/dev/dev_seed.dart`; DB debug `kite-dev`, DB release `kite`; `publishSession` lancia `StateError` su id `dev-seed-*`.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/dev_seed_purge_test.dart`:

```dart
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/db.dart';
import 'package:kite/dev/dev_seed.dart';
import 'package:kite/domain/session_metrics.dart';
import 'package:kite/domain/session_summary.dart';
import 'package:kite/domain/sport.dart';
import 'package:kite/metrics/speed_stats.dart';

void main() {
  late KiteDb db;
  setUp(() => db = KiteDb(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> insert(String id) => db.sessionDao.insertFullSession(
    summary: SessionSummary(id: id, sport: Sport.wing, startedAt: DateTime(2026, 8, 1), durationS: 600),
    metrics: const SessionMetrics(
      speed: SpeedStats(maxSpeedMs: 1, avgMovingSpeedMs: 1, distanceM: 1, movingTimeS: 1),
      jumps: [], maneuvers: [], foil: null, issues: [],
    ),
    cleanedTrack: const [],
  );

  test('purgeDevSeedData rimuove solo sessioni, gear, link e outbox del seed', () async {
    // kDebugMode è true sotto `flutter test`: il seed reale popola il DB.
    await seedDevDataIfEmpty(db);
    await insert('real-session-1');
    await db.into(db.gearItems).insert(
      GearItemsCompanion.insert(id: 'real-gear', kind: 'kite', name: 'Mine', sizeLabel: '9'),
    );
    await db.into(db.syncOutbox).insert(
      SyncOutboxCompanion.insert(kind: 'publish_session', refId: 'dev-seed-wing-pb', createdAt: DateTime(2026, 8, 1)),
    );
    expect((await db.sessionDao.allSessions()).length, 5);

    final int removed = await purgeDevSeedData(db);

    expect(removed, 4);
    final rows = await db.sessionDao.allSessions();
    expect(rows.map((r) => r.id), ['real-session-1']);
    expect((await db.select(db.gearItems).get()).map((g) => g.id), ['real-gear']);
    expect(await db.select(db.sessionGear).get(), isEmpty);
    expect(await db.select(db.syncOutbox).get(), isEmpty);
  });

  test('purgeDevSeedData è idempotente su un DB pulito', () async {
    await insert('real-session-1');
    expect(await purgeDevSeedData(db), 0);
    expect(await purgeDevSeedData(db), 0);
  });
}
```

`test/data/sync_service_test.dart` — aggiungi nel gruppo `publishSession happy path`:

```dart
    test('rifiuta una sessione seed di sviluppo: nessun outbox, riga intatta', () async {
      await db.sessionDao.insertFullSession(
        summary: SessionSummary(id: 'dev-seed-wing-pb', sport: Sport.wing, startedAt: DateTime(2026, 8, 1), durationS: 60),
        metrics: const SessionMetrics(
          speed: SpeedStats(maxSpeedMs: 1, avgMovingSpeedMs: 1, distanceM: 1, movingTimeS: 1),
          jumps: [], maneuvers: [], foil: null, issues: [],
        ),
        cleanedTrack: const [],
      );
      final SyncService service = SyncService(db: db, api: FakeSyncApi(), currentUserId: () => 'user-1', autoDrain: false);

      await expectLater(service.publishSession('dev-seed-wing-pb', 'public'), throwsStateError);

      expect((await db.sessionDao.sessionById('dev-seed-wing-pb'))!.syncStatus, 'local');
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    });
```

(aggiungi gli import `session_summary.dart`, `session_metrics.dart`, `sport.dart`, `speed_stats.dart`).

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/data/dev_seed_purge_test.dart test/data/sync_service_test.dart` → `Undefined name 'purgeDevSeedData'`; il test sync fallisce con `Expected: throws <Instance of 'StateError'> Actual: <Instance of 'Future<void>'> Which: emitted <null>`.

- [ ] **Step 3: Implementazione minima**

`lib/dev/dev_seed.dart`, dopo il doc di libreria:

```dart
/// Prefisso di TUTTI gli id inseriti dal seed (sessioni e gear): unica
/// chiave per riconoscerli e rimuoverli fuori dal debug (N177).
const String kDevSeedIdPrefix = 'dev-seed-';

/// Rimuove ogni riga del seed (sessioni, gear, link, outbox) — chiamata da
/// `main()` in ogni build NON debug, perché un device passato da `flutter
/// run` a una build Ad Hoc condivide lo stesso DB `kite` e avrebbe 4
/// sessioni finte pubblicabili. Ritorna il numero di sessioni rimosse.
Future<int> purgeDevSeedData(KiteDb db) {
  final String pattern = '$kDevSeedIdPrefix%';
  return db.transaction(() async {
    await (db.delete(db.sessionGear)
          ..where((t) => t.sessionId.like(pattern) | t.gearId.like(pattern)))
        .go();
    await (db.delete(db.gearItems)..where((t) => t.id.like(pattern))).go();
    await (db.delete(db.syncOutbox)..where((t) => t.refId.like(pattern))).go();
    return (db.delete(db.sessions)..where((t) => t.id.like(pattern))).go();
  });
}
```

`lib/main.dart`: aggiungi `import 'package:flutter/foundation.dart' show kDebugMode;`; riga 31:

```dart
  // DB separato per il debug: il seed di sviluppo non può mai finire nel DB
  // che una build Ad Hoc/release apre sullo stesso device (N177).
  final db = KiteDb(driftDatabase(name: kDebugMode ? 'kite-dev' : 'kite'));
```

riga 35:

```dart
  if (kDebugMode) {
    await seedDevDataIfEmpty(db);
  } else {
    // Difesa per i device già contaminati prima di questo cambio.
    await purgeDevSeedData(db);
  }
```

`lib/data/sync/sync_service.dart`: `import '../../dev/dev_seed.dart' show kDevSeedIdPrefix;` e in cima a `publishSession`:

```dart
    // Difesa in profondità (N177): una sessione seed non deve mai raggiungere
    // feed/leaderboard, nemmeno in debug. Errore esplicito, non un no-op.
    if (id.startsWith(kDevSeedIdPrefix)) {
      throw StateError('Sessione seed di sviluppo, non pubblicabile: $id');
    }
```

`DEPLOY.md`, dopo "## Comando":

```markdown
## Prima del field test

La build debug (`flutter run`) usa il DB `kite-dev` con 4 sessioni finte
(`lib/dev/dev_seed.dart`); la build Ad Hoc usa `kite` e all'avvio rimuove
comunque ogni riga `dev-seed-*`. Per un field test pulito: **disinstalla la
build debug dall'iPhone** prima di installare l'Ad Hoc (stesso bundle id),
così anche `SharedPreferences` (onboarding, home spot) ripartono da zero.
```

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/data/dev_seed_purge_test.dart test/data/sync_service_test.dart` → verde. `flutter analyze` → 0. `flutter test` → verde.

- [ ] **Step 5: Commit**

```
git add lib/main.dart lib/dev/dev_seed.dart lib/data/sync/sync_service.dart DEPLOY.md test/data/dev_seed_purge_test.dart test/data/sync_service_test.dart
git commit -m "fix(dev): DB debug separato, purge del seed in release, publish rifiuta sessioni dev-seed

Chiude N177.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```

---

### Task E5.10: Copy onesta — livello in onboarding e insight Gear

**Chiude:** N74, N187
**Files:**
- Modify: `lib/ui/screens/onboarding/step2_level.dart:73-76`
- Modify: `lib/ui/screens/gear/gear_screen.dart:881-931` (`_RecommendationFootnote`)
- Test: `test/ui/onboarding_test.dart`, `test/ui/gear_test.dart`
**Interfaces:**
- Consumes: `GearRollupItem.sessionCount/bestHeightM/gear.name`, `isPbHeight`.
- Produces: regola "under-used" = `sessionCount * 5 <= totale sessioni con gear` (≤ 20 %) con almeno 2 item; altrimenti solo la frase sul PB.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/onboarding_test.dart`, nel test che raggiunge lo step 2 (riga 127 `back chevron on step 2`), dopo il primo `CONTINUE`:

```dart
    // N74: il livello non filtra alcuna leaderboard (get_leaderboard ignora
    // level) — il copy non può prometterlo.
    expect(find.textContaining('discouraging'), findsNothing);
    expect(find.textContaining('leaderboard'), findsNothing);
    expect(find.text('Only used to calibrate Coach advice. It never gates a metric.'), findsOneWidget);
```

`test/ui/gear_test.dart` — aggiungi:

```dart
  testWidgets('insight footnote states the PB fact and calls under-used only a ≤20% item (N187)', (tester) async {
    await seedQuiver();
    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    // 4.5: 0 sessioni su 3 con gear → davvero sottoutilizzata.
    expect(find.textContaining('Your PB (8.42 m) came on the Duotone Slick 6.0.'), findsOneWidget);
    expect(find.textContaining('The Duotone Slick 4.5 is under-used — 0 sessions of 3.'), findsOneWidget);
    expect(find.textContaining('all come'), findsNothing);
    await _settle(tester);
  });

  testWidgets('no "under-used" when the least-used item still has >20% of sessions', (tester) async {
    // 6.0: 1 sessione (il PB); 4.5: 12 sessioni → nessun item sottoutilizzato.
    await _insertSession(db, id: 'pb', sport: Sport.wing, startedAt: now.subtract(const Duration(days: 1)),
      durationS: 3600, jumps: const [Jump(tTakeoffMs: 1000, airtimeMs: 2900, heightM: 8.42, landingPeakG: 1.8)]);
    await _insertGear(db, id: 'g60', kind: 'wing', name: 'Duotone Slick 6.0', sizeLabel: '6.0');
    await _insertGear(db, id: 'g45', kind: 'wing', name: 'Duotone Slick 4.5', sizeLabel: '4.5');
    await _linkGear(db, 'pb', 'g60');
    for (int i = 0; i < 12; i++) {
      await _insertSession(db, id: 's$i', sport: Sport.wing, startedAt: now.subtract(Duration(days: 2 + i)), durationS: 3600);
      await _linkGear(db, 's$i', 'g45');
    }

    await tester.pumpWidget(_appWith(db));
    await tester.pumpAndSettle();

    expect(find.textContaining('Your PB (8.42 m) came on the Duotone Slick 6.0.'), findsOneWidget);
    expect(find.textContaining('under-used'), findsNothing);
    await _settle(tester);
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

`flutter test test/ui/onboarding_test.dart test/ui/gear_test.dart` → `Found 1 widget with text containing "discouraging"`, `Found 0 widgets with text containing "Your PB (8.42 m)"`.

- [ ] **Step 3: Implementazione minima**

`lib/ui/screens/onboarding/step2_level.dart` righe 73-76:

```dart
          Text(
            'Only used to calibrate Coach advice. It never gates a metric.',
            style: onboardingBody(color: colors.textMuted),
          ),
```

`lib/ui/screens/gear/gear_screen.dart`, `_RecommendationFootnote.build` (righe 898-931):

```dart
  /// Un item è "under-used" solo se ha ≤ 20 % delle sessioni con gear
  /// (N187): con 1 sessione PB e 12 sull'altra ala non c'è nulla di
  /// sottoutilizzato da dire.
  static const int _kUnderusedDivisor = 5;

  @override
  Widget build(BuildContext context) {
    final double? pb = allTimeBestHeight;
    if (rollups.length < 2 || pb == null) return const SizedBox.shrink();

    GearRollupItem? pbItem;
    for (final item in rollups) {
      if (isPbHeight(item.bestHeightM, pb)) {
        pbItem = item;
        break;
      }
    }
    if (pbItem == null) return const SizedBox.shrink();

    final int totalSessions = rollups.fold(0, (sum, r) => sum + r.sessionCount);
    GearRollupItem? leastUsed;
    for (final item in rollups) {
      if (identical(item, pbItem)) continue;
      if (leastUsed == null || item.sessionCount < leastUsed.sessionCount) leastUsed = item;
    }
    final GearRollupItem? underused =
        (leastUsed != null && leastUsed.sessionCount * _kUnderusedDivisor <= totalSessions) ? leastUsed : null;

    // Fatti, non generalizzazioni: il PB è una misura, "all your best
    // heights" no.
    final String pbSentence = 'Your PB (${pb.toStringAsFixed(2)} m) came on the ${pbItem.gear.name}.';
    final String copy = underused == null
        ? pbSentence
        : '$pbSentence The ${underused.gear.name} is under-used — '
              '${underused.sessionCount} ${underused.sessionCount == 1 ? 'session' : 'sessions'} of $totalSessions.';
```

(il resto del `build` — `Container` con `MonoLabel('Insight · Anteprima')` e `Text(copy)` — invariato). Aggiorna il doc comment 881-886.

- [ ] **Step 4: Esegui e verifica che passi**

`flutter test test/ui/onboarding_test.dart test/ui/gear_test.dart` → verde. `flutter analyze` → 0. `flutter test` → verde.

- [ ] **Step 5: Commit**

```
git add lib/ui/screens/onboarding/step2_level.dart lib/ui/screens/gear/gear_screen.dart test/ui/onboarding_test.dart test/ui/gear_test.dart
git commit -m "fix(onboarding,gear): copy livello senza promesse sulle leaderboard, insight Gear fattuale

Chiude N74, N187.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>"
```
