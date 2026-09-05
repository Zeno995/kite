## E12 — Android: base sana per la fase successiva

Lasciare Android in uno stato onesto e pronto per la fase successiva, senza rallentare il lancio iOS: una decisione di prodotto scritta su come Android ottiene (o non ottiene) le sessioni, una build che non promette tracking inesistente, un percorso di accesso che funziona davvero fuori dall'ecosistema Apple (Sign in with Apple con `webAuthenticationOptions` o gatato, Google Sign-In), e le impostazioni di piattaforma che oggi sono sbagliate (nome app minuscolo, Auto Backup che spedisce refresh token e DB su Google Drive).

**Ordine e dipendenze:** E12.1 → E12.2 → E12.3 → E12.4 → E12.5 → E12.6. È l'**ultimo epic per ordine**: iOS prima, sempre — nessun task qui è prerequisito di E11 (release App Store) e nessun difetto qui blocca la submission iOS (tutti `blocks: quality|none`, il più grave è `medium`).

Dipendenze da altri epic:
- **E0** — `KiteLog.w(String tag, String message, {Object? error, StackTrace? stackTrace})` (`lib/core/kite_log.dart`, E0.7): ogni `catch (e, st)` di questo epic passa da lì; `analysis_options.yaml` stretto (E0.4) e il test `test/core/no_silent_catch_test.dart` (E0.7) valgono anche qui. La CI di E0.5 esegue le suite che questo epic estende.
- **E1.7** — `typedef AppleCredentialGetter = Future<AuthorizationCredentialAppleID> Function({required String nonce})`, `AuthRepository(SupabaseClient client, {AppleCredentialGetter? getAppleCredential})` / `AuthRepository.withAuthClient(AuthClient, {AppleCredentialGetter? getAppleCredential})`, `class SupabaseEnv { … bool get configured; }` + `supabaseEnvProvider`, `KitePreferences.onboardingOwnerUid`. E12.2, E12.3 ed E12.4 lavorano **tutti** sopra quel seam: senza di esso non esiste un modo di testare l'auth senza rete.
- **E4.16** — `PermissionsStep({required colors, required displayName, required onDisplayNameChanged, required onFinish, required onBack})` con due info card (`Location`, `Apple Health`) e nessun toggle: E12.6 gata quelle card, non le due vecchie con `KiteToggle`.
- **E4.1** — `Future<void> signOutAction(WidgetRef ref)` e `_AccountRow({required onSignInTap, required onSignOutTap})`: E12.6 tocca la `label` della stessa riga.
- **E5.4** — `watchStatusProvider = StreamProvider<WatchStatus?>`, `enum WatchPairing`: E12.6 nasconde la riga "Watch app" fuori da iOS invece di mostrarla `unsupported`.
- **E5.8** — `Sessions.deviceModel` e `_Header` di `session_detail_screen.dart` che legge la sorgente dal payload: **chiude già** la parte di N214 su `'WATCH ULTRA'` hardcoded (riga 562 di oggi). E12.6 non la ritocca e lo dichiara.
- **E7** — `AppLocalizations` (`package:kite/l10n/app_localizations.dart`), `pumpLocalized(...)`, `lookupAppLocalizations(Locale)`, ARB `lib/l10n/app_en.arb` + `lib/l10n/app_it.arb`. Vale il vincolo globale "da E7 in poi ogni stringa nuova nasce localizzata": **ogni copy introdotta in questo epic nasce come chiave ARB in entrambe le lingue**, e il test di parità di E7.1 la fa rispettare.
- **E9** — cancellazione account in-app + privacy policy/termini pubblicati: sono **prerequisiti Play Store** (Data safety form e "account deletion" URL), non lavoro di E12. Il documento di E12.1 li elenca senza duplicarli.
- **E11** — icona adaptive Android + splash Android 12+ (N212) e signing config di release al posto della debug keystore (A28/A86) sono **già** assegnati lì: E12.5 li consuma, non li rifà.
- **E10** — StoreKit/`in_app_purchase` è iOS-only: Google Play Billing è lavoro nuovo della fase Android, elencato nel documento di E12.1 e fuori dallo scope di questo epic.

**Difetti coperti**

- E12.1 — N209 (build Android priva di qualsiasi sorgente sessioni: decisione di prodotto + empty state onesti).
- E12.2 — A91 (scope `fullName` richiesto ad Apple e poi buttato via).
- E12.3 — A92 (Sign in with Apple senza `webAuthenticationOptions`: su Android lancia sempre eccezione, con RIPROVA infinito).
- E12.4 — N46 (Google Sign-In assente, spec §4.3).
- E12.5 — N213 (nome app `kite` minuscolo), N215 (Auto Backup non configurato: refresh token Supabase e DB Drift su Google Drive).
- E12.6 — N214 (copy iOS/Watch-only non gatata per piattaforma).

Nota sulle righe: i numeri in **Files** sono quelli letti oggi (HEAD `c54f8ce` + working tree). E12 è l'ultimo epic: dopo E0–E11 i file citati saranno stati riscritti a fondo. **Cercare l'ancora di codice citata, non il numero di riga.**

---

### Task E12.1: Decisione di prodotto sulla sorgente sessioni Android + build onesta

**Chiude:** N209

Il difetto non è un bug: è che nessuno ha ancora deciso *come* un utente Android ottiene una sessione. Oggi l'unico produttore è il `MethodChannel('kite/watch_sync')` (`lib/platform/watch_sync.dart:16`), implementato solo in `ios/Runner/AppDelegate.swift:78`; `android/app/src/main/kotlin/com/enzocorsiero/kite/MainActivity.kt:5` è una `FlutterActivity` vuota, non c'è un plugin di location/sensori in `pubspec.yaml:30-50` e `AndroidManifest.xml:2` ha il solo `INTERNET`. Il task fa due cose: (a) scrive le opzioni con costi e conseguenze perché il founder scelga, (b) **finché non ha scelto**, rende la build Android onesta — nessuna schermata promette un tracking che su quel dispositivo non esiste. Introduce anche il seam di piattaforma (`hostPlatformProvider`) che E12.3, E12.4 ed E12.6 consumano.

**Files:**
- Create: `docs/notes/2026-09-05-android-fase-successiva.md`
- Create: `lib/platform/host_platform.dart`
- Create: `test/platform/host_platform_test.dart`
- Modify: `lib/ui/screens/home/home_screen.dart:149-150` (call site `_EmptyLastSessionCard`), `:656-679` (`_EmptyLastSessionCard`)
- Modify: `lib/ui/screens/history/history_screen.dart:157-158` (call site `_EmptyState`), `:505-523` (`_EmptyState`)
- Modify: `lib/l10n/app_en.arb`, `lib/l10n/app_it.arb` (2 chiavi nuove)
- Modify: `test/ui/history_test.dart:23-28` (`_appWith` accetta `extraOverrides`, come già fa `test/ui/home_test.dart:55`)
- Test: `test/platform/host_platform_test.dart`, `test/ui/home_test.dart`, `test/ui/history_test.dart`

**Interfaces:**
- Consumes: `AppLocalizations` / `pumpLocalized` / `lookupAppLocalizations` (E7.1); `sessionsStreamProvider` (`lib/data/session_providers.dart`) e la struttura loading/empty lasciata da E5.2 (A100) su Home e History.
- Produces:
  - `enum KiteHostPlatform { ios, android, other }` con `bool get isIos`, `bool get isAndroid`, `bool get hasSessionSource` (`lib/platform/host_platform.dart`);
  - `KiteHostPlatform hostPlatformFromTarget(TargetPlatform platform)`;
  - `final hostPlatformProvider = Provider<KiteHostPlatform>(...)` — **il seam** che E12.3/E12.4/E12.6 sovrascrivono nei widget test (`hostPlatformProvider.overrideWithValue(KiteHostPlatform.android)`), mai `debugDefaultTargetPlatformOverride`;
  - chiavi ARB `homeEmptyNoSessionSource`, `historyEmptyNoSessionSource`;
  - `docs/notes/2026-09-05-android-fase-successiva.md` — le tre opzioni e la checklist Play Store, riferita dal ledger e da E13.

**Prerequisito [UTENTE]:** scegliere fra le opzioni A/B/C del documento (una riga in fondo al file: "Decisione: <A|B|C>, <data>"). Il lavoro autonomo **non** attende la scelta: la parte (b) del task vale per tutte e tre le opzioni, perché in nessuna delle tre Android registra sessioni *oggi*.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/platform/host_platform_test.dart` (nuovo):

```dart
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/platform/host_platform.dart';

void main() {
  test('hostPlatformFromTarget mappa iOS/Android e collassa il resto su other', () {
    expect(hostPlatformFromTarget(TargetPlatform.iOS), KiteHostPlatform.ios);
    expect(hostPlatformFromTarget(TargetPlatform.android), KiteHostPlatform.android);
    expect(hostPlatformFromTarget(TargetPlatform.macOS), KiteHostPlatform.other);
    expect(hostPlatformFromTarget(TargetPlatform.linux), KiteHostPlatform.other);
  });

  test('solo iOS ha una sorgente di sessioni (N209)', () {
    // L'unico produttore di sessioni è il MethodChannel kite/watch_sync,
    // implementato solo in ios/Runner/AppDelegate.swift. Finché non esiste
    // un secondo produttore questa tabella è la verità dell'app.
    expect(KiteHostPlatform.ios.hasSessionSource, isTrue);
    expect(KiteHostPlatform.android.hasSessionSource, isFalse);
    expect(KiteHostPlatform.other.hasSessionSource, isFalse);
  });

  test('isIos/isAndroid sono mutuamente esclusivi', () {
    expect(KiteHostPlatform.ios.isIos, isTrue);
    expect(KiteHostPlatform.ios.isAndroid, isFalse);
    expect(KiteHostPlatform.android.isAndroid, isTrue);
    expect(KiteHostPlatform.android.isIos, isFalse);
    expect(KiteHostPlatform.other.isIos, isFalse);
    expect(KiteHostPlatform.other.isAndroid, isFalse);
  });
}
```

In `test/ui/home_test.dart`, nuovo gruppo in fondo a `main()`:

```dart
  group('Empty state onesto per piattaforma (N209)', () {
    testWidgets('iOS senza sessioni: la copy promette la prima uscita', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await pumpLocalized(
        tester,
        home: const HomeScreen(),
        overrides: [
          kiteDbProvider.overrideWithValue(db),
          preferencesProvider.overrideWithValue(prefs),
          hostPlatformProvider.overrideWithValue(KiteHostPlatform.ios),
        ],
      );
      await tester.pumpAndSettle();

      final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l10n.homeEmptySessions), findsOneWidget);
      expect(find.text(l10n.homeEmptyNoSessionSource), findsNothing);
      await _settle(tester);
    });

    testWidgets('Android senza sessioni: dice che il tracking richiede Apple Watch, non "la tua prima uscita"', (tester) async {
      final KitePreferences prefs = await _freshPrefs();
      await pumpLocalized(
        tester,
        home: const HomeScreen(),
        overrides: [
          kiteDbProvider.overrideWithValue(db),
          preferencesProvider.overrideWithValue(prefs),
          hostPlatformProvider.overrideWithValue(KiteHostPlatform.android),
        ],
      );
      await tester.pumpAndSettle();

      final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l10n.homeEmptyNoSessionSource), findsOneWidget);
      expect(find.text(l10n.homeEmptySessions), findsNothing);
      await _settle(tester);
    });
  });
```

con, in testa al file, gli import `package:kite/l10n/app_localizations.dart`, `package:kite/platform/host_platform.dart` e `../support/pump_localized.dart` (E7.1).

In `test/ui/history_test.dart`, stesso schema (History è l'altra schermata con la promessa "your first ride will land here", `history_screen.dart:516`):

```dart
  group('Empty state onesto per piattaforma (N209)', () {
    testWidgets('Android: History dice che il tracking richiede Apple Watch', (tester) async {
      await pumpLocalized(
        tester,
        home: const HistoryScreen(),
        overrides: [
          kiteDbProvider.overrideWithValue(db),
          hostPlatformProvider.overrideWithValue(KiteHostPlatform.android),
        ],
      );
      await tester.pumpAndSettle();

      final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l10n.historyEmptyNoSessionSource), findsOneWidget);
      expect(find.text(l10n.historyEmptySessions), findsNothing);
      await _settle(tester);
    });

    testWidgets('iOS: History mantiene la copy della prima uscita', (tester) async {
      await pumpLocalized(
        tester,
        home: const HistoryScreen(),
        overrides: [
          kiteDbProvider.overrideWithValue(db),
          hostPlatformProvider.overrideWithValue(KiteHostPlatform.ios),
        ],
      );
      await tester.pumpAndSettle();

      final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l10n.historyEmptySessions), findsOneWidget);
      await _settle(tester);
    });
  });
```

> Le chiavi `homeEmptySessions`/`historyEmptySessions` sono quelle con cui E7 ha estratto la copy odierna `'No sessions yet — your first ride will land here'`. Se E7 le ha chiamate diversamente, usare i nomi reali: `lookupAppLocalizations` fallisce in compilazione, non silenziosamente.

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/platform/host_platform_test.dart test/ui/home_test.dart test/ui/history_test.dart
```

Atteso: `Error: Couldn't resolve the package 'kite' … 'package:kite/platform/host_platform.dart'` (il file non esiste) e, una volta creato il file ma non ancora la copy, `The getter 'homeEmptyNoSessionSource' isn't defined for the class 'AppLocalizations'`.

- [ ] **Step 3: Implementazione minima**

`lib/platform/host_platform.dart` (nuovo):

```dart
/// Piattaforma ospite, come seam iniettabile (N209).
///
/// Non è uno zucchero su `Platform.isAndroid`: è la risposta a una domanda
/// di prodotto — *questo dispositivo può produrre una sessione?* Oggi la
/// risposta è "solo iOS", perché l'unico produttore è il
/// `MethodChannel('kite/watch_sync')` (`lib/platform/watch_sync.dart`),
/// implementato esclusivamente in `ios/Runner/AppDelegate.swift`. Quando la
/// fase Android sceglierà una sorgente (vedi
/// `docs/notes/2026-09-05-android-fase-successiva.md`), cambia
/// [KiteHostPlatformX.hasSessionSource] e il resto della UI segue.
///
/// La UI legge sempre [hostPlatformProvider], mai `defaultTargetPlatform`
/// diretto: così un widget test può forzare Android con un
/// `overrideWithValue` invece di sporcare
/// `debugDefaultTargetPlatformOverride` (che va ripulito a mano e altera
/// anche transizioni e scrollbar).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum KiteHostPlatform { ios, android, other }

extension KiteHostPlatformX on KiteHostPlatform {
  bool get isIos => this == KiteHostPlatform.ios;

  bool get isAndroid => this == KiteHostPlatform.android;

  /// `true` solo dove esiste un produttore di sessioni. Vedi il doc di
  /// libreria: cambiare questa riga è la decisione di prodotto, non un
  /// dettaglio implementativo.
  bool get hasSessionSource => this == KiteHostPlatform.ios;
}

KiteHostPlatform hostPlatformFromTarget(TargetPlatform platform) =>
    switch (platform) {
      TargetPlatform.iOS => KiteHostPlatform.ios,
      TargetPlatform.android => KiteHostPlatform.android,
      _ => KiteHostPlatform.other,
    };

/// `Provider` (non `const`): il valore è fisso per l'intero processo, ma
/// deve restare sovrascrivibile nei test.
final Provider<KiteHostPlatform> hostPlatformProvider =
    Provider<KiteHostPlatform>(
      (Ref ref) => kIsWeb
          ? KiteHostPlatform.other
          : hostPlatformFromTarget(defaultTargetPlatform),
    );
```

`lib/l10n/app_en.arb` — aggiungi:

```json
  "homeEmptyNoSessionSource": "No tracking on this device — sessions are recorded by the Kite app on Apple Watch. Feed, leaderboards and forecast work here.",
  "@homeEmptyNoSessionSource": {
    "description": "Home empty state on platforms with no session source (Android). N209."
  },
  "historyEmptyNoSessionSource": "Nothing to show — sessions are recorded by the Kite app on Apple Watch, and this device can't record them.",
  "@historyEmptyNoSessionSource": {
    "description": "History empty state on platforms with no session source (Android). N209."
  },
```

`lib/l10n/app_it.arb` — aggiungi:

```json
  "homeEmptyNoSessionSource": "Su questo dispositivo non c'è tracking — le sessioni le registra l'app Kite su Apple Watch. Feed, classifiche e previsioni funzionano qui.",
  "historyEmptyNoSessionSource": "Niente da mostrare — le sessioni le registra l'app Kite su Apple Watch, questo dispositivo non può registrarle.",
```

`lib/ui/screens/home/home_screen.dart` — call site (riga 149-150 di oggi) e widget:

```dart
              lastSession == null
                  ? _EmptyLastSessionCard(
                      colors: colors,
                      hasSessionSource: ref
                          .watch(hostPlatformProvider)
                          .hasSessionSource,
                    )
                  : _LastSessionCard(
```

```dart
/// Empty state della card "ultima sessione". Due copy, non una: dove non
/// esiste un produttore di sessioni (Android, N209) promettere "la tua
/// prima uscita atterrerà qui" è una bugia — quell'uscita non arriverà mai
/// finché il founder non sceglie una sorgente
/// (`docs/notes/2026-09-05-android-fase-successiva.md`).
class _EmptyLastSessionCard extends StatelessWidget {
  const _EmptyLastSessionCard({
    required this.colors,
    required this.hasSessionSource,
  });

  final KiteColors colors;
  final bool hasSessionSource;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return KiteCard(
      colors: colors,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 22),
          child: Text(
            hasSessionSource
                ? l10n.homeEmptySessions
                : l10n.homeEmptyNoSessionSource,
            textAlign: TextAlign.center,
            style: KiteText.note(color: colors.textTertiary),
          ),
        ),
      ),
    );
  }
}
```

`lib/ui/screens/history/history_screen.dart` — identico:

```dart
                child: allSessions.isEmpty
                    ? _EmptyState(
                        colors: colors,
                        hasSessionSource: ref
                            .watch(hostPlatformProvider)
                            .hasSessionSource,
                      )
                    : SingleChildScrollView(
```

```dart
/// Vedi `_EmptyLastSessionCard` in home_screen.dart: stessa regola N209.
class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.colors, required this.hasSessionSource});

  final KiteColors colors;
  final bool hasSessionSource;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: KiteSpacing.s5),
        child: Text(
          hasSessionSource
              ? l10n.historyEmptySessions
              : l10n.historyEmptyNoSessionSource,
          textAlign: TextAlign.center,
          style: KiteText.note(color: colors.textTertiary),
        ),
      ),
    );
  }
}
```

`test/ui/history_test.dart:23-28` — allinea l'helper a quello di `home_test.dart`:

```dart
Widget _appWith(KiteDb db, {List<Override> extraOverrides = const []}) {
  return ProviderScope(
    overrides: [
      kiteDbProvider.overrideWithValue(db),
      ...extraOverrides,
    ],
    child: MaterialApp(theme: kiteDarkTheme, home: const HistoryScreen()),
  );
}
```

`docs/notes/2026-09-05-android-fase-successiva.md` (nuovo):

```markdown
# Android — decisione di prodotto e prerequisiti Play Store

Stato al 2026-09-05 (verificato sul codice, non a memoria):

- L'unico produttore di sessioni è `MethodChannel('kite/watch_sync')`
  (`lib/platform/watch_sync.dart:16`), registrato in `lib/main.dart:33`.
- L'unico write path è `SessionRepository.ingestWatchPayload`
  (`lib/data/session_repository.dart:12`).
- Il lato nativo esiste solo su iOS (`ios/Runner/AppDelegate.swift:78`).
  `android/app/src/main/kotlin/com/enzocorsiero/kite/MainActivity.kt` è una
  `FlutterActivity` vuota.
- `pubspec.yaml` non ha plugin di location/sensori;
  `android/app/src/main/AndroidManifest.xml` ha il solo `INTERNET`.

**Conseguenza:** un utente Android che installa l'app oggi vede Home,
History, Stats e Gear vuoti per sempre. Non è un bug da correggere: è una
decisione mai presa. La spec la mette fuori dall'MVP
(`docs/superpowers/specs/2026-08-03-kite-app-design.md:62`, `:155`, `:168`)
e il founder ha deciso "iOS + Watch prima, Android dopo".

Finché la decisione non è presa, la build Android è resa **onesta** (task
E12.1(b), E12.6): nessuna schermata promette tracking, Apple Health o un
Apple Watch su un dispositivo dove non esistono.

## Le tre opzioni

### A — Tracking dal telefono

Il telefono registra la sessione: GPS continuo in foreground service, IMU
dai sensori, riuso integrale di `analyzeSession` (il motore metriche è Dart
puro e non sa da dove arrivano i punti).

- Pacchetti: `geolocator` 14.0.3, `sensors_plus` 7.1.0 (versioni verificate
  su pub.dev il 2026-09-05, compatibili Dart ^3.11.5 / Flutter 3.41.7).
- Permessi nuovi: `ACCESS_FINE_LOCATION`, `ACCESS_BACKGROUND_LOCATION`,
  `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_LOCATION`, `POST_NOTIFICATIONS`
  (la notifica persistente del foreground service è obbligatoria).
- Costo di review Play: `ACCESS_BACKGROUND_LOCATION` richiede il
  **Location Permissions form** con video dimostrativo; i rifiuti sono
  frequenti e allungano ogni rilascio.
- Costo tecnico: nessun telefono Android garantisce un **barometro**, che è
  ciò da cui la watch app ricava l'altezza del salto
  (`ios/KiteWatch/Sensors/...`, cfr. N317). Senza barometro l'altezza va
  stimata dal solo tempo di volo: metrica diversa, tolleranza diversa,
  leaderboard non confrontabile con quella iOS senza una colonna `source`.
- Costo sulla batteria e sull'affidabilità: Doze e i killer OEM (Xiaomi,
  Samsung, OnePlus) uccidono i foreground service; serve una recovery come
  quella della watch app (E3.4).
- Ricadute: `Sessions.deviceModel` (E5.8) diventa la sorgente reale; la nota
  di tolleranza (E2) va differenziata per sorgente; le classifiche vanno
  separate o marcate.
- Stima: 5-7 task, effort L. **Non prima del lancio iOS.**

### B — Android come companion / viewer

Android non registra: legge. Feed, leaderboard, spot, meteo, profilo,
community e — dopo E1.16 (pull delle proprie sessioni) — anche lo storico
sincronizzato del proprio account iOS.

- Costo: ~0 codice nuovo oltre a questo epic (E12.1(b) ed E12.6 sono
  esattamente questo).
- Conseguenza: la scheda Play deve dirlo nella **prima riga** della
  descrizione ("companion per chi registra con Apple Watch"), altrimenti le
  recensioni a 1 stella arrivano il primo giorno.
- Rischio: nessun utente Android puro può usare il prodotto. Il valore è
  tenere in community i rider che hanno un iPhone e un Android in famiglia,
  e presidiare il nome nello store.

### C — App Wear OS nativa

Speculare alla watch app: Kotlin/Compose + Health Services + Data Layer API.

- Costo: nuova codebase (la logica di `KiteWatchCore` è Swift, non
  riutilizzabile), matrice dispositivi da testare (Galaxy Watch, Pixel
  Watch), nuovo ciclo di rilascio.
- Il barometro c'è su alcuni Wear OS, non su tutti: stesso problema di A a
  metà.
- Stima: effort XL, ordine di grandezza della fase 1b intera.
  **Non prima di ricavi.**

## Raccomandazione

**B ora, A dopo il lancio iOS**, e solo se i dati d'uso mostrano domanda
Android. B è già implementata da questo epic; A resta un piano scritto e non
del codice a metà.

## Prerequisiti prima di poter pubblicare su Play (nessuno è lavoro di E12)

- [ ] **[UTENTE]** Account Play Console (25 $ una tantum) e verifica identità
      dello sviluppatore.
- [ ] **[UTENTE]** Keystore di release + signing config al posto della debug
      keystore — difetti A28/A86, task in **E11**.
- [ ] `targetSdk` esplicito e allineato al minimo Play corrente:
      `android/app/build.gradle.kts:28` usa `flutter.targetSdkVersion`, che
      segue l'SDK Flutter installato invece di essere una decisione scritta.
      Da fissare nel task Play, non qui.
- [ ] Icona adaptive + splash Android 12+ — difetti N33/N212, task in **E11**.
- [ ] **Data safety form**: dichiara account, email, posizione (tracce),
      dati di salute; richiede la privacy policy pubblicata di **E9**.
- [ ] **Account deletion**: Play esige sia la cancellazione in-app sia un URL
      web di richiesta. La parte in-app è **E9**; l'URL è un prerequisito
      [UTENTE] dello stesso epic.
- [ ] **Google Play Billing**: E10 implementa StoreKit (iOS). Gli abbonamenti
      a 34,99 €/anno e 4,99 €/mese vanno ricreati in Play Console e
      l'`in_app_purchase_android` va integrato e validato server-side:
      lavoro nuovo, non incluso in E10.
- [ ] Accesso: su Android serve Google Sign-In (E12.4) o Sign in with Apple
      via Service ID (E12.3). Entrambi hanno prerequisiti [UTENTE].

Decisione: _(da compilare — A | B | C, con data)_
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter analyze
flutter test test/platform/host_platform_test.dart test/ui/home_test.dart test/ui/history_test.dart
flutter test
```

Atteso: `flutter analyze` 0 issue; i tre test file verdi (i nuovi gruppi "Empty state onesto per piattaforma (N209)" inclusi); suite completa verde.

- [ ] **Step 5: Commit**

```bash
git add lib/platform/host_platform.dart \
        lib/ui/screens/home/home_screen.dart \
        lib/ui/screens/history/history_screen.dart \
        lib/l10n/app_en.arb lib/l10n/app_it.arb \
        docs/notes/2026-09-05-android-fase-successiva.md \
        test/platform/host_platform_test.dart \
        test/ui/home_test.dart test/ui/history_test.dart
git commit -m "$(cat <<'EOF'
feat(android): seam di piattaforma ed empty state onesti senza sorgente sessioni

Su Android non esiste alcun produttore di sessioni (il MethodChannel
kite/watch_sync è implementato solo su iOS): Home e History promettevano
"your first ride will land here" a un utente che non potrà mai registrarne
una. Introduce hostPlatformProvider/KiteHostPlatform.hasSessionSource e due
copy dedicate, e scrive le tre opzioni di prodotto (tracking da telefono,
companion, Wear OS) con costi e conseguenze più la checklist Play Store.

Chiude N209.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E12.2: Il nome che Apple restituisce una volta sola viene davvero usato

**Chiude:** A91

`SignInWithApple.getAppleIDCredential` chiede lo scope `fullName` (`lib/data/remote/auth_repository.dart:143-146`) ma di `credential` viene letto solo `identityToken` (`:150`): `givenName`/`familyName` non compaiono da nessuna parte in `lib/` né in `test/`. Apple restituisce il nome **solo alla primissima autorizzazione**: chi salta il campo "Nome" in onboarding e poi concede nome e cognome ad Apple resta `Rider` (`Profile.displayLabel`) per sempre, e rifare logout/login non aiuta. Il nome va scritto in `KitePreferences.displayName` **prima** di `signInWithIdToken`, perché è quella chiamata a far emettere `authUserProvider` e quindi a far partire `pushOnboardingProfileIfNeeded` (`lib/data/community/profile_repository.dart:629-652`) che legge `prefs.displayName`.

**Files:**
- Modify: `lib/data/remote/auth_repository.dart:106-165` (`AuthRepository`: nuovo sink, uso del credential, helper puri)
- Modify: `lib/data/remote/supabase_providers.dart:26-29` (`authRepositoryProvider` cabla prefs → sink)
- Test: `test/data/auth_repository_test.dart`

**Interfaces:**
- Consumes: `AppleCredentialGetter = Future<AuthorizationCredentialAppleID> Function({required String nonce})` e `AuthRepository(SupabaseClient, {AppleCredentialGetter? getAppleCredential})` / `AuthRepository.withAuthClient(AuthClient, {AppleCredentialGetter? getAppleCredential})` (E1.7); `KitePreferences.displayName` / `setDisplayName(String)` (`lib/data/providers.dart:76-79`); `preferencesProvider`; `KiteLog.w(...)` (E0.7).
- Produces:
  - `String? appleDisplayName(AuthorizationCredentialAppleID credential)` (`@visibleForTesting`, esportato dalla libreria);
  - `typedef ProviderNameSink = Future<void> Function(String fullName)`;
  - `AuthRepository(SupabaseClient client, {AppleCredentialGetter? getAppleCredential, ProviderNameSink? onProviderFullName})` e la stessa coppia di named su `AuthRepository.withAuthClient`;
  - `Future<void> storeProviderDisplayName(KitePreferences prefs, String fullName)` — la regola "non sovrascrivere un nome già scelto dall'utente", in una funzione che un test può chiamare da sola.
  - E12.3 ed E12.4 estendono lo **stesso** costruttore: chi li esegue deve aggiungere named parameter, non riscrivere la firma.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/auth_repository_test.dart` — aggiungi in fondo a `main()` (il file ha già `_RecordingAuthClient` da E1.7; qui serve una variante che osservi le prefs **nel momento** della chiamata a Supabase):

```dart
  group('Nome Apple al primo login (A91)', () {
    AuthorizationCredentialAppleID credentialWith({
      String? givenName,
      String? familyName,
    }) => AuthorizationCredentialAppleID(
      userIdentifier: 'apple-uid',
      givenName: givenName,
      familyName: familyName,
      email: null,
      authorizationCode: 'code',
      identityToken: 'id-token',
      state: null,
    );

    test('appleDisplayName compone, normalizza e collassa gli spazi', () {
      expect(appleDisplayName(credentialWith(givenName: 'Enzo', familyName: 'Corsiero')), 'Enzo Corsiero');
      expect(appleDisplayName(credentialWith(givenName: '  Enzo  ', familyName: null)), 'Enzo');
      expect(appleDisplayName(credentialWith(givenName: null, familyName: 'Corsiero')), 'Corsiero');
      expect(appleDisplayName(credentialWith(givenName: '', familyName: '   ')), isNull);
      expect(appleDisplayName(credentialWith(givenName: null, familyName: null)), isNull);
    });

    test('storeProviderDisplayName scrive solo se il nome locale è vuoto', () async {
      SharedPreferences.setMockInitialValues({});
      final KitePreferences empty = KitePreferences(await SharedPreferences.getInstance());
      await storeProviderDisplayName(empty, 'Enzo Corsiero');
      expect(empty.displayName, 'Enzo Corsiero');

      SharedPreferences.setMockInitialValues({'pref_display_name': 'Zeno'});
      final KitePreferences chosen = KitePreferences(await SharedPreferences.getInstance());
      await storeProviderDisplayName(chosen, 'Enzo Corsiero');
      expect(chosen.displayName, 'Zeno', reason: 'il nome scelto dall\'utente vince su quello di Apple');

      SharedPreferences.setMockInitialValues({'pref_display_name': '   '});
      final KitePreferences blank = KitePreferences(await SharedPreferences.getInstance());
      await storeProviderDisplayName(blank, 'Enzo Corsiero');
      expect(blank.displayName, 'Enzo Corsiero', reason: 'un nome fatto di spazi non è un nome');
    });

    test('signInWithApple invoca il sink PRIMA di signInWithIdToken', () async {
      final List<String> order = [];
      final _OrderingAuthClient client = _OrderingAuthClient(order);
      final AuthRepository repo = AuthRepository.withAuthClient(
        client,
        getAppleCredential: ({required String nonce}) async =>
            credentialWith(givenName: 'Enzo', familyName: 'Corsiero'),
        onProviderFullName: (String name) async => order.add('sink:$name'),
      );

      await repo.signInWithApple();

      // L'ordine è il punto del difetto: profileBootstrapProvider legge
      // prefs.displayName appena authUserProvider emette, cioè dentro
      // signInWithIdToken. Scrivere dopo sarebbe scrivere troppo tardi.
      expect(order, ['sink:Enzo Corsiero', 'signInWithIdToken']);
    });

    test('signInWithApple non invoca il sink quando Apple non dà il nome', () async {
      final List<String> order = [];
      final _OrderingAuthClient client = _OrderingAuthClient(order);
      final AuthRepository repo = AuthRepository.withAuthClient(
        client,
        getAppleCredential: ({required String nonce}) async => credentialWith(),
        onProviderFullName: (String name) async => order.add('sink:$name'),
      );

      await repo.signInWithApple();

      expect(order, ['signInWithIdToken']);
    });

    test('un sink che fallisce non fa fallire il login', () async {
      final _OrderingAuthClient client = _OrderingAuthClient([]);
      final AuthRepository repo = AuthRepository.withAuthClient(
        client,
        getAppleCredential: ({required String nonce}) async =>
            credentialWith(givenName: 'Enzo', familyName: null),
        onProviderFullName: (String name) async => throw StateError('disco pieno'),
      );

      await expectLater(repo.signInWithApple(), completes);
      expect(client.idTokens, ['id-token']);
    });
  });
```

e la fake in fondo al file:

```dart
/// Come `_RecordingAuthClient` ma annota anche *quando* è stata chiamata,
/// così un test può asserire l'ordine relativo fra sink e Supabase.
class _OrderingAuthClient implements AuthClient {
  _OrderingAuthClient(this.order);

  final List<String> order;
  final List<String> idTokens = [];

  @override
  User? get currentUser => null;

  @override
  Stream<AuthState> get onAuthStateChange => const Stream<AuthState>.empty();

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? nonce,
  }) async {
    order.add('signInWithIdToken');
    idTokens.add(idToken);
    return AuthResponse();
  }

  @override
  Future<void> signOut() async {}
}
```

Import da aggiungere al file di test: `package:kite/data/providers.dart`, `package:shared_preferences/shared_preferences.dart`.

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/data/auth_repository_test.dart
```

Atteso: errori di compilazione `Undefined name 'appleDisplayName'`, `Undefined name 'storeProviderDisplayName'` e `No named parameter with the name 'onProviderFullName'`.

- [ ] **Step 3: Implementazione minima**

`lib/data/remote/auth_repository.dart` — aggiungi sopra la classe:

```dart
/// Nome completo così come Apple lo restituisce, normalizzato, o `null` se
/// Apple non l'ha dato (A91).
///
/// Apple consegna `givenName`/`familyName` **solo alla primissima
/// autorizzazione** di questa app per quell'Apple ID: se lo buttiamo via
/// non torna più, nemmeno con logout/login, e all'utente sembra di averlo
/// già fornito. Vale la pena leggerlo anche quando è parziale (solo nome,
/// solo cognome).
@visibleForTesting
String? appleDisplayName(AuthorizationCredentialAppleID credential) {
  final String joined = <String?>[credential.givenName, credential.familyName]
      .whereType<String>()
      .map((String part) => part.trim())
      .where((String part) => part.isNotEmpty)
      .join(' ');
  final String collapsed = joined.replaceAll(RegExp(r'\s+'), ' ').trim();
  return collapsed.isEmpty ? null : collapsed;
}

/// Dove finisce il nome che un provider d'identità restituisce al primo
/// login (Apple una volta sola, Google a ogni accesso — E12.4 riusa questo
/// stesso sink). Iniettato invece che letto qui dentro perché
/// `AuthRepository` vive in `data/remote` e non deve conoscere
/// `SharedPreferences`; il cablaggio reale è in `authRepositoryProvider`.
typedef ProviderNameSink = Future<void> Function(String fullName);

/// Regola "il provider riempie il vuoto, non sovrascrive una scelta": se
/// l'utente ha già digitato un nome (onboarding step 4 o Profilo → identità)
/// quello vince. Funzione a sé, non un `if` dentro una closure, così ha un
/// test suo.
Future<void> storeProviderDisplayName(
  KitePreferences prefs,
  String fullName,
) async {
  final String current = prefs.displayName?.trim() ?? '';
  if (current.isNotEmpty) return;
  await prefs.setDisplayName(fullName);
}
```

con l'import `import '../providers.dart';` in testa al file.

Nella classe, costruttori e campo:

```dart
class AuthRepository {
  AuthRepository(
    SupabaseClient client, {
    AppleCredentialGetter? getAppleCredential,
    ProviderNameSink? onProviderFullName,
  }) : _auth = _GoTrueAuthClient(client.auth),
       _getAppleCredential = getAppleCredential ?? _defaultAppleCredential,
       _onProviderFullName = onProviderFullName;

  @visibleForTesting
  AuthRepository.withAuthClient(
    this._auth, {
    AppleCredentialGetter? getAppleCredential,
    ProviderNameSink? onProviderFullName,
  }) : _getAppleCredential = getAppleCredential ?? _defaultAppleCredential,
       _onProviderFullName = onProviderFullName;

  final AuthClient _auth;
  final AppleCredentialGetter _getAppleCredential;
  final ProviderNameSink? _onProviderFullName;
```

e il corpo di `signInWithApple` (sostituisce le righe 137-162 di oggi, sopra la versione lasciata da E1.7):

```dart
  Future<void> signInWithApple() async {
    final String rawNonce = generateRawNonce();
    final String hashedNonce = hashNonce(rawNonce);

    final AuthorizationCredentialAppleID credential =
        await _getAppleCredential(nonce: hashedNonce);

    final String? idToken = credential.identityToken;
    if (idToken == null) {
      throw const AuthRepositoryException(
        'Apple non ha restituito un identity token.',
      );
    }

    // PRIMA di signInWithIdToken: è quella chiamata a far emettere
    // authUserProvider, e profileBootstrapProvider legge prefs.displayName
    // in quell'istante (profile_repository.dart, pushOnboardingProfileIfNeeded).
    // Scrivere dopo l'await significherebbe scrivere troppo tardi.
    final String? fullName = appleDisplayName(credential);
    final ProviderNameSink? sink = _onProviderFullName;
    if (fullName != null && sink != null) {
      try {
        await sink(fullName);
      } catch (e, st) {
        // Un nome non salvato è un fastidio; un login fallito è un muro.
        KiteLog.w(
          'auth',
          'Nome Apple non salvato nelle preferenze',
          error: e,
          stackTrace: st,
        );
      }
    }

    await _auth.signInWithIdToken(
      provider: OAuthProvider.apple,
      idToken: idToken,
      nonce: rawNonce,
    );
  }
```

più l'import `import '../../core/kite_log.dart';` (E0.7).

`lib/data/remote/supabase_providers.dart:26-29` — cabla il sink:

```dart
final authRepositoryProvider = Provider<AuthRepository?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  if (client == null) return null;
  final KitePreferences prefs = ref.watch(preferencesProvider);
  return AuthRepository(
    client,
    onProviderFullName: (String fullName) =>
        storeProviderDisplayName(prefs, fullName),
  );
});
```

(`providers.dart` è già importato in questo file, riga 7.)

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter analyze
flutter test test/data/auth_repository_test.dart test/ui/login_sheet_test.dart test/data/profile_repository_test.dart
flutter test
```

Atteso: gruppo "Nome Apple al primo login (A91)" verde (5 test), nessuna regressione su login sheet e profilo, `flutter analyze` 0 issue.

- [ ] **Step 5: Commit**

```bash
git add lib/data/remote/auth_repository.dart \
        lib/data/remote/supabase_providers.dart \
        test/data/auth_repository_test.dart
git commit -m "$(cat <<'EOF'
fix(auth): usa il nome che Apple restituisce una volta sola

Lo scope fullName veniva richiesto e poi scartato: chi saltava il campo
"Nome" in onboarding restava "Rider" per sempre, perché Apple non ripete
givenName/familyName ai login successivi. Il nome viene ora normalizzato e
scritto in KitePreferences.displayName prima di signInWithIdToken, cioè
prima che profileBootstrapProvider lo legga; un nome già scelto dall'utente
non viene mai sovrascritto e un errore di scrittura non fa fallire il login.

Chiude A91.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E12.3: Sign in with Apple fuori da iOS — `webAuthenticationOptions` o niente bottone

**Chiude:** A92

`SignInWithApple.getAppleIDCredential` viene chiamato con i soli `scopes` e `nonce` (`lib/data/remote/auth_repository.dart:141-148`). Su Android il platform interface lancia `Exception('webAuthenticationOptions argument must be provided on Android.')` (`~/.pub-cache/hosted/pub.dev/sign_in_with_apple_platform_interface-2.0.0/lib/method_channel_sign_in_with_apple.dart:43-46`): una `Exception` generica, quindi il `catch` del login sheet non la riconosce come "annullato" e mostra il SnackBar con RIPROVA — e ogni RIPROVA rilancia la stessa eccezione. Nessuna via d'uscita.

Le due opzioni del difetto non si escludono: si implementa il flusso web (che serve comunque, per chi un Google account non lo vuole usare) **e** si gata il bottone quando il flusso web non è configurato, invece di offrire un pulsante che non può funzionare. La configurazione è un `--dart-define` singolo, `APPLE_SERVICE_ID`: il redirect URI si deriva da `SupabaseEnv.url` (è sempre `<supabase-url>/auth/v1/callback`), quindi non c'è una seconda costante da tenere in sincrono.

**Files:**
- Create: `lib/data/remote/apple_auth_config.dart`
- Create: `test/data/apple_auth_config_test.dart`
- Modify: `lib/data/remote/auth_repository.dart` (default credential getter consapevole della piattaforma, eccezione dedicata)
- Modify: `lib/data/remote/supabase_providers.dart:26-29` (`authRepositoryProvider`) + coda del file (`appleAuthConfigProvider`, `appleSignInAvailableProvider`)
- Modify: `lib/ui/foundation/widgets/login_sheet.dart:110-165` (`build`: bottone Apple solo se disponibile)
- Modify: `lib/l10n/app_en.arb`, `lib/l10n/app_it.arb` (1 chiave)
- Modify: `tool/gen_env_app.sh:29-32`, `.env.example`
- Modify: `DEPLOY.md` (riga di build: aggiungere `APPLE_SERVICE_ID` all'elenco dei define richiesti)
- Test: `test/data/apple_auth_config_test.dart`, `test/data/auth_repository_test.dart`, `test/ui/login_sheet_test.dart`

**Interfaces:**
- Consumes: `KiteHostPlatform` / `hostPlatformProvider` (E12.1); `AppleCredentialGetter`, `SupabaseEnv({required String url, required String anonKey})` + `supabaseEnvProvider` (E1.7); `ProviderNameSink` / `onProviderFullName` (E12.2); `AppLocalizations` (E7.1); `KiteLog` (E0.7).
- Produces:
  - `class AppleAuthConfig { const AppleAuthConfig({required this.serviceId, required this.callbackUri}); final String serviceId; final Uri? callbackUri; bool get configured; WebAuthenticationOptions? get webOptions; factory AppleAuthConfig.fromEnv(SupabaseEnv env); static const String serviceIdFromDefines; }`;
  - `Uri? supabaseAppleCallbackUri(String supabaseUrl)`;
  - `AppleCredentialGetter appleCredentialGetterFor({required KiteHostPlatform host, required AppleAuthConfig config})`;
  - `class AppleSignInUnavailableException implements Exception` (`lib/data/remote/auth_repository.dart`);
  - `final appleAuthConfigProvider = Provider<AppleAuthConfig>`, `final appleSignInAvailableProvider = Provider<bool>` (`supabase_providers.dart`) — E12.4 legge quest'ultimo per decidere se mostrare due bottoni o uno;
  - chiave ARB `loginAppleUnavailable`;
  - define `APPLE_SERVICE_ID` in `.env.app`.

**Prerequisito [UTENTE]:** serve solo per far *funzionare* Sign in with Apple su Android (senza, il bottone semplicemente non compare e i test passano lo stesso):
1. Developer Portal → Identifiers → **Services ID** nuovo, es. `com.enzocorsiero.kite.web`, abilitato per Sign in with Apple, con **Return URL** `https://xwjmljzunlhhexthtsuf.supabase.co/auth/v1/callback` e il domain associato.
2. Supabase Dashboard → Authentication → Providers → Apple: aggiungere quel Services ID all'elenco **Client IDs** (accanto al bundle id `com.enzocorsiero.kite`) e compilare Secret Key con la chiave `.p8` (dipende dal provider Apple abilitato, difetto N130 in E11).
3. `APPLE_SERVICE_ID=com.enzocorsiero.kite.web` in `.env`.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/apple_auth_config_test.dart` (nuovo):

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/remote/apple_auth_config.dart';
import 'package:kite/data/remote/supabase_env.dart';

void main() {
  group('supabaseAppleCallbackUri', () {
    test('deriva il callback dal solo SUPABASE_URL', () {
      expect(
        supabaseAppleCallbackUri('https://xwjmljzunlhhexthtsuf.supabase.co'),
        Uri.parse('https://xwjmljzunlhhexthtsuf.supabase.co/auth/v1/callback'),
      );
      expect(
        supabaseAppleCallbackUri('https://xwjmljzunlhhexthtsuf.supabase.co/'),
        Uri.parse('https://xwjmljzunlhhexthtsuf.supabase.co/auth/v1/callback'),
      );
    });

    test('url vuoto o non https → null (Apple rifiuta un redirect non https)', () {
      expect(supabaseAppleCallbackUri(''), isNull);
      expect(supabaseAppleCallbackUri('non-un-url'), isNull);
      expect(supabaseAppleCallbackUri('http://localhost:54321'), isNull);
    });
  });

  group('AppleAuthConfig', () {
    const SupabaseEnv env = SupabaseEnv(
      url: 'https://xwjmljzunlhhexthtsuf.supabase.co',
      anonKey: 'anon',
    );

    test('configured solo con service id E callback', () {
      final AppleAuthConfig ok = AppleAuthConfig(
        serviceId: 'com.enzocorsiero.kite.web',
        callbackUri: supabaseAppleCallbackUri(env.url),
      );
      expect(ok.configured, isTrue);
      expect(ok.webOptions?.clientId, 'com.enzocorsiero.kite.web');
      expect(ok.webOptions?.redirectUri.path, '/auth/v1/callback');

      const AppleAuthConfig noServiceId = AppleAuthConfig(serviceId: '', callbackUri: null);
      expect(noServiceId.configured, isFalse);
      expect(noServiceId.webOptions, isNull);

      final AppleAuthConfig noCallback = AppleAuthConfig(
        serviceId: 'com.enzocorsiero.kite.web',
        callbackUri: null,
      );
      expect(noCallback.configured, isFalse);
    });

    test('fromEnv senza define APPLE_SERVICE_ID non è configurata', () {
      // I test girano senza --dart-define: è esattamente lo scenario
      // "build Android non configurata" che il gating deve reggere.
      expect(AppleAuthConfig.fromEnv(env).configured, isFalse);
    });
  });
}
```

`test/data/auth_repository_test.dart` — nuovo gruppo:

```dart
  group('Sign in with Apple per piattaforma (A92)', () {
    const AppleAuthConfig configured = AppleAuthConfig(
      serviceId: 'com.enzocorsiero.kite.web',
      callbackUri: null,
    );
    final AppleAuthConfig withCallback = AppleAuthConfig(
      serviceId: 'com.enzocorsiero.kite.web',
      callbackUri: Uri.parse('https://xwjmljzunlhhexthtsuf.supabase.co/auth/v1/callback'),
    );

    test('su Android senza configurazione web il getter rifiuta subito, con un tipo riconoscibile', () async {
      final AppleCredentialGetter getter = appleCredentialGetterFor(
        host: KiteHostPlatform.android,
        config: configured, // serviceId c'è, callback no → non configurata
      );
      await expectLater(
        getter(nonce: 'abc'),
        throwsA(isA<AppleSignInUnavailableException>()),
      );
    });

    test('su Android configurata il getter passa webAuthenticationOptions', () async {
      // Non si può chiamare il plugin in un unit test: si verifica che il
      // getter costruisca le opzioni giuste, che è l'unica cosa che il
      // difetto riguarda.
      expect(withCallback.webOptions, isNotNull);
      expect(withCallback.webOptions!.clientId, 'com.enzocorsiero.kite.web');
      expect(
        withCallback.webOptions!.redirectUri,
        Uri.parse('https://xwjmljzunlhhexthtsuf.supabase.co/auth/v1/callback'),
      );
      expect(
        appleCredentialGetterFor(host: KiteHostPlatform.android, config: withCallback),
        isNotNull,
      );
    });

    test('fuori da iOS/Android Sign in with Apple non è offerto', () async {
      final AppleCredentialGetter getter = appleCredentialGetterFor(
        host: KiteHostPlatform.other,
        config: withCallback,
      );
      await expectLater(getter(nonce: 'abc'), throwsA(isA<AppleSignInUnavailableException>()));
    });
  });
```

`test/ui/login_sheet_test.dart` — nuovo gruppo:

```dart
  group('Bottone Apple gatato per piattaforma (A92)', () {
    testWidgets('Android senza APPLE_SERVICE_ID: nessun bottone Apple, spiegazione al posto suo', (tester) async {
      await pumpLocalized(
        tester,
        home: const LoginSheet(),
        overrides: [
          supabaseClientProvider.overrideWithValue(null),
          authRepositoryProvider.overrideWithValue(
            AuthRepository.withAuthClient(_FakeAuthClient()),
          ),
          hostPlatformProvider.overrideWithValue(KiteHostPlatform.android),
          appleSignInAvailableProvider.overrideWithValue(false),
        ],
      );
      await tester.pumpAndSettle();

      final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.byType(SignInWithAppleButton), findsNothing);
      expect(find.text(l10n.loginAppleUnavailable), findsOneWidget);
    });

    testWidgets('iOS: il bottone Apple resta', (tester) async {
      await pumpLocalized(
        tester,
        home: const LoginSheet(),
        overrides: [
          authRepositoryProvider.overrideWithValue(
            AuthRepository.withAuthClient(_FakeAuthClient()),
          ),
          hostPlatformProvider.overrideWithValue(KiteHostPlatform.ios),
          appleSignInAvailableProvider.overrideWithValue(true),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.byType(SignInWithAppleButton), findsOneWidget);
      expect(
        find.text(lookupAppLocalizations(const Locale('en')).loginAppleUnavailable),
        findsNothing,
      );
    });
  });
```

> `supabaseClientProvider.overrideWithValue(null)` nel primo test tiene fuori dal test la macchina Supabase reale; `authRepositoryProvider` viene sovrascritto esplicitamente perché la sheet lo legge per abilitare il bottone (`login_sheet.dart:113-114`).

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/data/apple_auth_config_test.dart test/data/auth_repository_test.dart test/ui/login_sheet_test.dart
```

Atteso: `Target of URI doesn't exist: 'package:kite/data/remote/apple_auth_config.dart'`, poi `Undefined name 'appleCredentialGetterFor'` e `Undefined name 'appleSignInAvailableProvider'`.

- [ ] **Step 3: Implementazione minima**

`lib/data/remote/apple_auth_config.dart` (nuovo):

```dart
/// Configurazione del flusso **web** di Sign in with Apple (A92).
///
/// Su iOS il flusso è nativo e non serve niente. Su Android il plugin
/// `sign_in_with_apple` apre una Chrome Custom Tab e **pretende**
/// `webAuthenticationOptions`: senza, lancia una `Exception` generica che
/// nessun `catch` a monte sa distinguere da un errore vero, con un RIPROVA
/// che rilancia sempre la stessa cosa.
///
/// Il redirect non è una seconda costante da tenere allineata a mano: è
/// sempre `<SUPABASE_URL>/auth/v1/callback`, quindi si deriva. L'unico
/// valore da configurare è il **Services ID** Apple, via
/// `--dart-define APPLE_SERVICE_ID` (`tool/gen_env_app.sh`).
library;

import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import 'supabase_env.dart';

/// Callback di Supabase per i provider OAuth, o `null` se [supabaseUrl] non
/// è un `https://` valido (build senza define, o refuso in `.env`). Apple
/// rifiuta qualunque Return URL non https, quindi un `http://localhost`
/// vale quanto una stringa vuota.
Uri? supabaseAppleCallbackUri(String supabaseUrl) {
  if (supabaseUrl.isEmpty) return null;
  final Uri? parsed = Uri.tryParse(supabaseUrl);
  if (parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty) {
    return null;
  }
  return parsed.replace(path: '/auth/v1/callback', query: null, fragment: null);
}

class AppleAuthConfig {
  const AppleAuthConfig({required this.serviceId, required this.callbackUri});

  factory AppleAuthConfig.fromEnv(SupabaseEnv env) => AppleAuthConfig(
    serviceId: serviceIdFromDefines,
    callbackUri: supabaseAppleCallbackUri(env.url),
  );

  /// Services ID Apple (Developer Portal → Identifiers → Services IDs),
  /// diverso dal bundle id. Vuoto in ogni build che non passa il define —
  /// incluse tutte le build di test.
  static const String serviceIdFromDefines = String.fromEnvironment(
    'APPLE_SERVICE_ID',
  );

  final String serviceId;
  final Uri? callbackUri;

  bool get configured => serviceId.isNotEmpty && callbackUri != null;

  WebAuthenticationOptions? get webOptions => configured
      ? WebAuthenticationOptions(clientId: serviceId, redirectUri: callbackUri!)
      : null;
}
```

`lib/data/remote/auth_repository.dart` — eccezione e getter di default consapevole della piattaforma (sostituisce il `_defaultAppleCredential` di E1.7):

```dart
/// Sign in with Apple non è utilizzabile su questa piattaforma con questa
/// configurazione (A92). Tipo dedicato — e non la `Exception` generica del
/// plugin — così il login sheet può decidere di non mostrare affatto il
/// bottone e il log dice *perché*, invece di far girare un RIPROVA che non
/// riuscirà mai.
class AppleSignInUnavailableException implements Exception {
  const AppleSignInUnavailableException(this.reason);

  final String reason;

  @override
  String toString() => 'AppleSignInUnavailableException: $reason';
}

/// Getter di credenziali Apple adatto alla piattaforma ospite.
///
/// - iOS: flusso nativo, nessuna opzione web (passarle sarebbe innocuo ma
///   inutile).
/// - Android: flusso web, che **richiede** `webAuthenticationOptions`; se il
///   Services ID non è configurato si fallisce subito con un tipo
///   riconoscibile invece di lasciar lanciare al plugin una `Exception` nuda.
/// - Tutto il resto: non offerto.
AppleCredentialGetter appleCredentialGetterFor({
  required KiteHostPlatform host,
  required AppleAuthConfig config,
}) {
  return ({required String nonce}) async {
    const List<AppleIDAuthorizationScopes> scopes = [
      AppleIDAuthorizationScopes.email,
      AppleIDAuthorizationScopes.fullName,
    ];
    switch (host) {
      case KiteHostPlatform.ios:
        return SignInWithApple.getAppleIDCredential(
          scopes: scopes,
          nonce: nonce,
        );
      case KiteHostPlatform.android:
        final WebAuthenticationOptions? options = config.webOptions;
        if (options == null) {
          throw const AppleSignInUnavailableException(
            'APPLE_SERVICE_ID non configurato: su Android il flusso web è '
            'obbligatorio.',
          );
        }
        return SignInWithApple.getAppleIDCredential(
          scopes: scopes,
          nonce: nonce,
          webAuthenticationOptions: options,
        );
      case KiteHostPlatform.other:
        throw const AppleSignInUnavailableException(
          'Piattaforma senza Sign in with Apple.',
        );
    }
  };
}
```

con gli import `import '../../platform/host_platform.dart';` e `import 'apple_auth_config.dart';`.

`lib/data/remote/supabase_providers.dart` — provider nuovi e cablaggio:

```dart
/// Configurazione del flusso web di Sign in with Apple, derivata
/// dall'ambiente (A92).
final appleAuthConfigProvider = Provider<AppleAuthConfig>(
  (ref) => AppleAuthConfig.fromEnv(ref.watch(supabaseEnvProvider)),
);

/// `true` quando ha senso mostrare il bottone Apple: sempre su iOS, su
/// Android solo se il Services ID è configurato, mai altrove. La UI legge
/// questo, non la piattaforma: un bottone che non può funzionare è peggio
/// di un bottone assente.
final appleSignInAvailableProvider = Provider<bool>((ref) {
  final KiteHostPlatform host = ref.watch(hostPlatformProvider);
  return switch (host) {
    KiteHostPlatform.ios => true,
    KiteHostPlatform.android => ref.watch(appleAuthConfigProvider).configured,
    KiteHostPlatform.other => false,
  };
});
```

e `authRepositoryProvider` (sostituisce la versione di E12.2):

```dart
final authRepositoryProvider = Provider<AuthRepository?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  if (client == null) return null;
  final KitePreferences prefs = ref.watch(preferencesProvider);
  return AuthRepository(
    client,
    getAppleCredential: appleCredentialGetterFor(
      host: ref.watch(hostPlatformProvider),
      config: ref.watch(appleAuthConfigProvider),
    ),
    onProviderFullName: (String fullName) =>
        storeProviderDisplayName(prefs, fullName),
  );
});
```

`lib/ui/foundation/widgets/login_sheet.dart` — nel `build`, sostituisci il blocco `if (!offline) ...[` con:

```dart
    final bool appleAvailable = ref.watch(appleSignInAvailableProvider);
```

```dart
            if (!offline && appleAvailable) ...[
              const SizedBox(height: KiteSpacing.s5),
              // (blocco SignInWithAppleButton invariato)
              …
            ],
            // Nessun provider utilizzabile su questa piattaforma: si dice
            // perché, invece di mostrare un bottone che lancerebbe sempre.
            if (!offline && !appleAvailable) ...[
              const SizedBox(height: KiteSpacing.s4),
              Text(
                l10n.loginAppleUnavailable,
                style: KiteText.note(color: colors.textTertiary),
              ),
            ],
```

e nel `catch` di `_signInWithApple`, prima del `_showRetry` generico:

```dart
    } on AppleSignInUnavailableException catch (e, st) {
      // Non è un errore transitorio: RIPROVA non servirebbe a niente.
      KiteLog.w('auth', 'Sign in with Apple non disponibile', error: e, stackTrace: st);
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context).loginAppleUnavailable,
                style: KiteText.note(color: context.kiteColors.textPrimary),
              ),
              backgroundColor: context.kiteColors.bgRaised,
            ),
          );
      }
    }
```

`lib/l10n/app_en.arb`:

```json
  "loginAppleUnavailable": "Sign in with Apple isn't available on this device. Sign in from your iPhone, or use another provider.",
  "@loginAppleUnavailable": {
    "description": "Shown instead of the Apple button where the Apple flow can't work (Android without a configured Services ID). A92."
  },
```

`lib/l10n/app_it.arb`:

```json
  "loginAppleUnavailable": "Su questo dispositivo l'accesso con Apple non è disponibile. Accedi dall'iPhone, oppure usa un altro provider.",
```

`tool/gen_env_app.sh` — il Services ID è pubblico come l'anon key (finisce comunque nel binario), quindi passa dal `.env.app`:

```bash
cat > "$out_file" <<EOF
SUPABASE_URL=${SUPABASE_URL}
SUPABASE_ANON_KEY=${SUPABASE_ANON_KEY}
APPLE_SERVICE_ID=${APPLE_SERVICE_ID:-}
EOF
```

`.env.example` — aggiungi in fondo:

```
# Services ID Apple per il flusso web di Sign in with Apple (Android).
# Vuoto = bottone Apple nascosto fuori da iOS. Non è il bundle id.
APPLE_SERVICE_ID=
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
bash tool/gen_env_app.sh && cat .env.app
flutter analyze
flutter test test/data/apple_auth_config_test.dart test/data/auth_repository_test.dart test/ui/login_sheet_test.dart
flutter test
```

Atteso: `.env.app` con tre righe (la terza vuota finché il prerequisito [UTENTE] non è fatto); i tre file di test verdi; suite completa verde; `flutter analyze` 0 issue. Verifica manuale del gating, senza device Android:

```bash
grep -n "appleSignInAvailableProvider" lib/ui/foundation/widgets/login_sheet.dart
```

- [ ] **Step 5: Commit**

```bash
git add lib/data/remote/apple_auth_config.dart \
        lib/data/remote/auth_repository.dart \
        lib/data/remote/supabase_providers.dart \
        lib/ui/foundation/widgets/login_sheet.dart \
        lib/l10n/app_en.arb lib/l10n/app_it.arb \
        tool/gen_env_app.sh .env.example DEPLOY.md \
        test/data/apple_auth_config_test.dart \
        test/data/auth_repository_test.dart \
        test/ui/login_sheet_test.dart
git commit -m "$(cat <<'EOF'
fix(auth): Sign in with Apple utilizzabile fuori da iOS, o nessun bottone

Su Android il plugin esige webAuthenticationOptions e senza lancia una
Exception generica: il login sheet la mostrava come errore con RIPROVA, e
ogni retry rilanciava la stessa cosa. Il flusso web è ora supportato
(Services ID via --dart-define APPLE_SERVICE_ID, redirect derivato da
SUPABASE_URL) e, dove non è configurato, il bottone Apple non viene mostrato
affatto: al suo posto c'è la ragione.

Chiude A92.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E12.4: Google Sign-In (spec §4.3) come secondo provider

**Chiude:** N46

La spec §4.3 (`docs/superpowers/specs/2026-08-03-kite-app-design.md:89`) dice «Auth: Sign in with Apple + Google», ma `AuthRepository` espone il solo `signInWithApple()` (`lib/data/remote/auth_repository.dart:137-162`), `pubspec.yaml:30-50` non ha `google_sign_in` e `login_sheet.dart:146` renderizza il solo `SignInWithAppleButton`. Non blocca il lancio iOS (Apple non pretende Google, e SIWA basta), ma è il provider che rende Android usabile senza dipendere dal Services ID Apple di E12.3. Questo task chiude il gap di spec.

**Files:**
- Modify: `pubspec.yaml:47` (dopo `sign_in_with_apple: ^8.1.0` → aggiunta `google_sign_in: ^7.2.0`; versione verificata su pub.dev il 2026-09-05: 7.2.0, `sdk: ^3.7.0`, `flutter: >=3.29.0`, compatibile con Dart ^3.11.5 / Flutter 3.41.7)
- Create: `lib/data/remote/google_auth_config.dart`
- Create: `test/data/google_auth_config_test.dart`
- Modify: `lib/data/remote/auth_repository.dart` (`AuthClient.signInWithIdToken` con `accessToken`, `GoogleCredential`, `GoogleCredentialGetter`, `signInWithGoogle()`)
- Modify: `lib/data/remote/supabase_providers.dart` (`googleAuthConfigProvider`, `googleSignInAvailableProvider`, cablaggio in `authRepositoryProvider`)
- Modify: `lib/ui/foundation/widgets/login_sheet.dart` (bottone Google + `_signInWithGoogle`)
- Modify: `lib/l10n/app_en.arb`, `lib/l10n/app_it.arb` (2 chiavi)
- Modify: `tool/gen_env_app.sh`, `.env.example`, `DEPLOY.md`
- Modify: `android/app/src/main/AndroidManifest.xml` — **nessuna modifica necessaria**: `google_sign_in_android` 7.x usa Credential Manager e non richiede né activity né intent-filter dichiarati a mano (verificare con `flutter build apk --debug` che il merge del manifest non aggiunga richieste inattese)
- Test: `test/data/google_auth_config_test.dart`, `test/data/auth_repository_test.dart`, `test/ui/login_sheet_test.dart`

**Interfaces:**
- Consumes: `KiteHostPlatform` / `hostPlatformProvider` (E12.1); `ProviderNameSink` / `onProviderFullName` / `storeProviderDisplayName` (E12.2); `appleSignInAvailableProvider` (E12.3); `generateRawNonce()` / `hashNonce(String)` (già in `auth_repository.dart:91,104`); `AppLocalizations` (E7.1); `KiteLog` (E0.7); `KiteOutlineButton({required colors, required label, required onPressed})` (`lib/ui/foundation/widgets/kite_buttons.dart:69-75`).
- Produces:
  - `AuthClient.signInWithIdToken({required OAuthProvider provider, required String idToken, String? accessToken, String? nonce})` — **firma estesa**: ogni fake di `AuthClient` nei test (`test/data/auth_repository_test.dart`, `test/ui/login_sheet_test.dart`) va aggiornata;
  - `class GoogleCredential { const GoogleCredential({required this.idToken, required this.accessToken, required this.displayName}); final String? idToken; final String? accessToken; final String? displayName; }`;
  - `typedef GoogleCredentialGetter = Future<GoogleCredential> Function({required String hashedNonce})`;
  - `GoogleCredentialGetter googleCredentialGetterFor({required KiteHostPlatform host, required GoogleAuthConfig config})`;
  - `class GoogleSignInUnavailableException implements Exception`;
  - `Future<void> AuthRepository.signInWithGoogle()`;
  - `class GoogleAuthConfig { const GoogleAuthConfig({required this.iosClientId, required this.serverClientId}); bool configuredFor(KiteHostPlatform host); static const GoogleAuthConfig fromDefines; }`;
  - `final googleAuthConfigProvider = Provider<GoogleAuthConfig>`, `final googleSignInAvailableProvider = Provider<bool>`;
  - chiavi ARB `loginGoogleButton`, `loginNoProviderAvailable`;
  - define `GOOGLE_IOS_CLIENT_ID`, `GOOGLE_SERVER_CLIENT_ID`.

**Prerequisito [UTENTE]:** senza questi passi il bottone Google non compare (i test passano lo stesso, `googleSignInAvailableProvider` è `false`):
1. Google Cloud Console → nuovo progetto (o riuso) → **OAuth consent screen** (External, dati minimi: nome app, email supporto, dominio privacy policy di E9).
2. Credentials → OAuth client ID **Web application**: è il `serverClientId`, ed è l'`aud` degli id token che Supabase verifica.
3. Credentials → OAuth client ID **iOS** (bundle id `com.enzocorsiero.kite`): è il `clientId` iOS.
4. Credentials → OAuth client ID **Android** (package `com.enzocorsiero.kite` + SHA-1 della keystore di release di E11 **e** di quella di debug per il test locale).
5. Supabase Dashboard → Authentication → Providers → **Google**: abilitare, `Client ID` = web client id, `Client Secret` = suo secret, e in **Authorized Client IDs** aggiungere web + iOS + Android client id (senza, `signInWithIdToken` risponde `invalid audience`).
6. In `.env`: `GOOGLE_SERVER_CLIENT_ID=<web client id>` e `GOOGLE_IOS_CLIENT_ID=<ios client id>`.
7. iOS: `ios/Runner/Info.plist` → `CFBundleURLTypes` con lo **schema inverso** dell'iOS client id (`com.googleusercontent.apps.<numero>`). Da fare insieme al punto 3, altrimenti il flusso iOS non torna indietro.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/data/google_auth_config_test.dart` (nuovo):

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/data/remote/google_auth_config.dart';
import 'package:kite/platform/host_platform.dart';

void main() {
  test('Android: basta il server client id (il web client è l\'audience)', () {
    const GoogleAuthConfig config = GoogleAuthConfig(iosClientId: '', serverClientId: 'web-id');
    expect(config.configuredFor(KiteHostPlatform.android), isTrue);
    expect(config.configuredFor(KiteHostPlatform.ios), isFalse);
  });

  test('iOS: servono entrambi (client id iOS per il flusso, server client id per l\'audience)', () {
    const GoogleAuthConfig config = GoogleAuthConfig(iosClientId: 'ios-id', serverClientId: 'web-id');
    expect(config.configuredFor(KiteHostPlatform.ios), isTrue);
    expect(config.configuredFor(KiteHostPlatform.android), isTrue);
  });

  test('senza server client id non è mai configurata', () {
    const GoogleAuthConfig config = GoogleAuthConfig(iosClientId: 'ios-id', serverClientId: '');
    expect(config.configuredFor(KiteHostPlatform.ios), isFalse);
    expect(config.configuredFor(KiteHostPlatform.android), isFalse);
    expect(config.configuredFor(KiteHostPlatform.other), isFalse);
  });

  test('fromDefines senza --dart-define non è configurata', () {
    expect(GoogleAuthConfig.fromDefines.configuredFor(KiteHostPlatform.android), isFalse);
  });
}
```

`test/data/auth_repository_test.dart` — nuovo gruppo (e `_OrderingAuthClient` va esteso con `accessToken`, vedi Step 3):

```dart
  group('Google Sign-In (N46)', () {
    test('idToken e accessToken vanno a Supabase, il nonce grezzo con loro e quello hashato a Google', () async {
      final List<String> order = [];
      final _OrderingAuthClient client = _OrderingAuthClient(order);
      String? hashedSeenByGoogle;
      final AuthRepository repo = AuthRepository.withAuthClient(
        client,
        getGoogleCredential: ({required String hashedNonce}) async {
          hashedSeenByGoogle = hashedNonce;
          return const GoogleCredential(
            idToken: 'g-id-token',
            accessToken: 'g-access-token',
            displayName: 'Enzo Corsiero',
          );
        },
        onProviderFullName: (String name) async => order.add('sink:$name'),
      );

      await repo.signInWithGoogle();

      expect(client.providers, [OAuthProvider.google]);
      expect(client.idTokens, ['g-id-token']);
      expect(client.accessTokens, ['g-access-token']);
      expect(client.nonces.single, isNotNull);
      expect(hashNonce(client.nonces.single!), hashedSeenByGoogle);
      // Stesso ordine di A91: il nome è in prefs prima che authUserProvider emetta.
      expect(order, ['sink:Enzo Corsiero', 'signInWithIdToken']);
    });

    test('nessun idToken da Google → AuthRepositoryException, nessuna chiamata a Supabase', () async {
      final _OrderingAuthClient client = _OrderingAuthClient([]);
      final AuthRepository repo = AuthRepository.withAuthClient(
        client,
        getGoogleCredential: ({required String hashedNonce}) async =>
            const GoogleCredential(idToken: null, accessToken: 'a', displayName: null),
      );

      await expectLater(repo.signInWithGoogle(), throwsA(isA<AuthRepositoryException>()));
      expect(client.idTokens, isEmpty);
    });

    test('senza configurazione il getter rifiuta con GoogleSignInUnavailableException', () async {
      final GoogleCredentialGetter getter = googleCredentialGetterFor(
        host: KiteHostPlatform.android,
        config: const GoogleAuthConfig(iosClientId: '', serverClientId: ''),
      );
      await expectLater(getter(hashedNonce: 'abc'), throwsA(isA<GoogleSignInUnavailableException>()));
    });
  });
```

`test/ui/login_sheet_test.dart` — nuovo gruppo:

```dart
  group('Bottone Google (N46)', () {
    testWidgets('Android con Google configurato e Apple no: un solo bottone, quello Google', (tester) async {
      await pumpLocalized(
        tester,
        home: const LoginSheet(),
        overrides: [
          authRepositoryProvider.overrideWithValue(
            AuthRepository.withAuthClient(_FakeAuthClient()),
          ),
          hostPlatformProvider.overrideWithValue(KiteHostPlatform.android),
          appleSignInAvailableProvider.overrideWithValue(false),
          googleSignInAvailableProvider.overrideWithValue(true),
        ],
      );
      await tester.pumpAndSettle();

      final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.byType(SignInWithAppleButton), findsNothing);
      expect(find.text(KiteText.uppercase(l10n.loginGoogleButton)), findsOneWidget);
      expect(find.text(l10n.loginNoProviderAvailable), findsNothing);
    });

    testWidgets('nessun provider disponibile: nessun bottone, una riga che lo dice', (tester) async {
      await pumpLocalized(
        tester,
        home: const LoginSheet(),
        overrides: [
          authRepositoryProvider.overrideWithValue(
            AuthRepository.withAuthClient(_FakeAuthClient()),
          ),
          hostPlatformProvider.overrideWithValue(KiteHostPlatform.android),
          appleSignInAvailableProvider.overrideWithValue(false),
          googleSignInAvailableProvider.overrideWithValue(false),
        ],
      );
      await tester.pumpAndSettle();

      final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.byType(SignInWithAppleButton), findsNothing);
      expect(find.byType(KiteOutlineButton), findsNothing);
      expect(find.text(l10n.loginNoProviderAvailable), findsOneWidget);
    });

    testWidgets('iOS con entrambi: Apple sopra, Google sotto', (tester) async {
      await pumpLocalized(
        tester,
        home: const LoginSheet(),
        overrides: [
          authRepositoryProvider.overrideWithValue(
            AuthRepository.withAuthClient(_FakeAuthClient()),
          ),
          hostPlatformProvider.overrideWithValue(KiteHostPlatform.ios),
          appleSignInAvailableProvider.overrideWithValue(true),
          googleSignInAvailableProvider.overrideWithValue(true),
        ],
      );
      await tester.pumpAndSettle();

      final Offset apple = tester.getTopLeft(find.byType(SignInWithAppleButton));
      final Offset google = tester.getTopLeft(find.byType(KiteOutlineButton));
      expect(apple.dy, lessThan(google.dy));
    });
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter pub get
flutter test test/data/google_auth_config_test.dart test/data/auth_repository_test.dart test/ui/login_sheet_test.dart
```

Atteso: `Target of URI doesn't exist: 'package:kite/data/remote/google_auth_config.dart'`, poi `The method 'signInWithGoogle' isn't defined for the class 'AuthRepository'` e `Undefined name 'googleSignInAvailableProvider'`.

- [ ] **Step 3: Implementazione minima**

`pubspec.yaml`, sotto `sign_in_with_apple: ^8.1.0`:

```yaml
  google_sign_in: ^7.2.0
```

`lib/data/remote/google_auth_config.dart` (nuovo):

```dart
/// Client id OAuth di Google, iniettati a compile-time (N46).
///
/// Due valori distinti e non intercambiabili:
/// - `serverClientId` è il client **Web**: è l'`aud` degli id token che
///   Google emette e che Supabase verifica. Serve su **entrambe** le
///   piattaforme, altrimenti `signInWithIdToken` risponde
///   `invalid audience`.
/// - `iosClientId` è il client **iOS**: serve al flusso nativo su iPhone.
///   Su Android l'equivalente (client Android + SHA-1) non si passa al
///   plugin, si registra solo in Google Cloud Console.
///
/// Come URL e anon key di Supabase, sono valori pubblici che finiscono
/// comunque nel binario: stanno in `.env.app`, non nei secret.
library;

import '../../platform/host_platform.dart';

class GoogleAuthConfig {
  const GoogleAuthConfig({
    required this.iosClientId,
    required this.serverClientId,
  });

  static const GoogleAuthConfig fromDefines = GoogleAuthConfig(
    iosClientId: String.fromEnvironment('GOOGLE_IOS_CLIENT_ID'),
    serverClientId: String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID'),
  );

  final String iosClientId;
  final String serverClientId;

  bool configuredFor(KiteHostPlatform host) {
    if (serverClientId.isEmpty) return false;
    return switch (host) {
      KiteHostPlatform.ios => iosClientId.isNotEmpty,
      KiteHostPlatform.android => true,
      KiteHostPlatform.other => false,
    };
  }
}
```

`lib/data/remote/auth_repository.dart` — interfaccia estesa, DTO, getter e metodo:

```dart
abstract interface class AuthClient {
  User? get currentUser;

  Stream<AuthState> get onAuthStateChange;

  /// [accessToken] serve solo a Google (Supabase lo usa per arricchire lo
  /// user metadata); resta `null` per Apple.
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? accessToken,
    String? nonce,
  });

  Future<void> signOut();
}
```

(e l'adapter `_GoTrueAuthClient` inoltra `accessToken: accessToken`).

```dart
/// Ciò che serve a Supabase da un login Google, senza trascinare i tipi del
/// plugin (non costruibili in un unit test).
class GoogleCredential {
  const GoogleCredential({
    required this.idToken,
    required this.accessToken,
    required this.displayName,
  });

  final String? idToken;
  final String? accessToken;
  final String? displayName;
}

typedef GoogleCredentialGetter =
    Future<GoogleCredential> Function({required String hashedNonce});

/// Google Sign-In non utilizzabile qui: client id non configurati, o
/// piattaforma senza `authenticate()` (web). Come
/// [AppleSignInUnavailableException]: un tipo riconoscibile, così la UI non
/// propone un RIPROVA che non può riuscire.
class GoogleSignInUnavailableException implements Exception {
  const GoogleSignInUnavailableException(this.reason);

  final String reason;

  @override
  String toString() => 'GoogleSignInUnavailableException: $reason';
}

/// Il nonce passato a `initialize` è quello **hashato** (Google incorpora
/// quel valore nell'id token); il raw va a Supabase, esattamente come per
/// Apple. `initialize` viene richiamata a ogni tentativo perché il nonce
/// cambia a ogni login.
GoogleCredentialGetter googleCredentialGetterFor({
  required KiteHostPlatform host,
  required GoogleAuthConfig config,
}) {
  return ({required String hashedNonce}) async {
    if (!config.configuredFor(host)) {
      throw const GoogleSignInUnavailableException(
        'GOOGLE_SERVER_CLIENT_ID (e su iOS GOOGLE_IOS_CLIENT_ID) non '
        'configurati.',
      );
    }
    final GoogleSignIn google = GoogleSignIn.instance;
    if (!google.supportsAuthenticate()) {
      throw const GoogleSignInUnavailableException(
        'authenticate() non supportata su questa piattaforma.',
      );
    }
    await google.initialize(
      clientId: config.iosClientId.isEmpty ? null : config.iosClientId,
      serverClientId: config.serverClientId,
      nonce: hashedNonce,
    );
    final GoogleSignInAccount account = await google.authenticate(
      scopeHint: const <String>['email', 'profile'],
    );
    final GoogleSignInClientAuthorization? authorization = await account
        .authorizationClient
        .authorizationForScopes(const <String>['email', 'profile']);
    return GoogleCredential(
      idToken: account.authentication.idToken,
      accessToken: authorization?.accessToken,
      displayName: account.displayName,
    );
  };
}
```

Nella classe, campo e metodo:

```dart
  final GoogleCredentialGetter? _getGoogleCredential;
```

```dart
  /// Google Sign-In → Supabase. Stessa coreografia di [signInWithApple]:
  /// nonce grezzo generato qui, hash a Google, raw a Supabase insieme
  /// all'id token; il nome del provider finisce in prefs **prima** della
  /// chiamata che fa emettere `authUserProvider`.
  ///
  /// Propaga `GoogleSignInException` (con `code ==
  /// GoogleSignInExceptionCode.canceled` quando l'utente annulla),
  /// [GoogleSignInUnavailableException] e [AuthRepositoryException].
  Future<void> signInWithGoogle() async {
    final GoogleCredentialGetter? getter = _getGoogleCredential;
    if (getter == null) {
      throw const GoogleSignInUnavailableException(
        'Nessun getter Google configurato.',
      );
    }
    final String rawNonce = generateRawNonce();
    final GoogleCredential credential = await getter(
      hashedNonce: hashNonce(rawNonce),
    );

    final String? idToken = credential.idToken;
    if (idToken == null) {
      throw const AuthRepositoryException(
        'Google non ha restituito un identity token.',
      );
    }

    final String? fullName = credential.displayName?.trim();
    final ProviderNameSink? sink = _onProviderFullName;
    if (fullName != null && fullName.isNotEmpty && sink != null) {
      try {
        await sink(fullName);
      } catch (e, st) {
        KiteLog.w(
          'auth',
          'Nome Google non salvato nelle preferenze',
          error: e,
          stackTrace: st,
        );
      }
    }

    await _auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
      accessToken: credential.accessToken,
      nonce: rawNonce,
    );
  }
```

e i due costruttori accettano `GoogleCredentialGetter? getGoogleCredential`.

`lib/data/remote/supabase_providers.dart`:

```dart
final googleAuthConfigProvider = Provider<GoogleAuthConfig>(
  (ref) => GoogleAuthConfig.fromDefines,
);

/// `true` solo dove il flusso può davvero completarsi. Stessa regola del
/// gemello Apple: nessun bottone che non può funzionare.
final googleSignInAvailableProvider = Provider<bool>((ref) {
  final KiteHostPlatform host = ref.watch(hostPlatformProvider);
  return ref.watch(googleAuthConfigProvider).configuredFor(host);
});
```

e in `authRepositoryProvider` si aggiunge:

```dart
    getGoogleCredential: googleCredentialGetterFor(
      host: ref.watch(hostPlatformProvider),
      config: ref.watch(googleAuthConfigProvider),
    ),
```

`lib/ui/foundation/widgets/login_sheet.dart` — handler gemello e bottone:

```dart
  Future<void> _signInWithGoogle(AuthRepository repo) async {
    setState(() => _submitting = true);
    try {
      await repo.signInWithGoogle();
      if (!mounted) return;
      Navigator.of(context).pop(true);
      return;
    } on GoogleSignInException catch (error, st) {
      // Annullato dall'utente = silenzio, come per Apple.
      if (error.code != GoogleSignInExceptionCode.canceled) {
        KiteLog.w('auth', 'Google Sign-In fallito', error: error, stackTrace: st);
        _showRetry(() => _signInWithGoogle(repo));
      }
    } catch (e, st) {
      KiteLog.w('auth', 'Google Sign-In fallito', error: e, stackTrace: st);
      _showRetry(() => _signInWithGoogle(repo));
    }
    if (mounted) setState(() => _submitting = false);
  }
```

`_showRetry` passa da `AuthRepository repo` a `VoidCallback onRetry` (il call site Apple diventa `_showRetry(() => _signInWithApple(repo))`), così il RIPROVA riprova **lo stesso** provider.

Nel `build`, dopo il blocco Apple:

```dart
            if (!offline && googleAvailable) ...[
              const SizedBox(height: KiteSpacing.s3),
              // Bottone custom con i token dell'app invece dell'asset
              // ufficiale Google: le Google Identity brand guidelines lo
              // consentono se il testo resta "Sign in with Google". Se la
              // review Play dovesse contestarlo, si sostituisce con
              // l'asset ufficiale senza toccare il resto del flusso.
              KiteOutlineButton(
                colors: colors,
                label: l10n.loginGoogleButton,
                onPressed: _submitting ? null : () => _signInWithGoogle(repo),
              ),
            ],
            if (!offline && !appleAvailable && !googleAvailable) ...[
              const SizedBox(height: KiteSpacing.s4),
              Text(
                l10n.loginNoProviderAvailable,
                style: KiteText.note(color: colors.textTertiary),
              ),
            ],
```

sostituendo il ramo `if (!offline && !appleAvailable)` introdotto in E12.3 (la riga "Apple non disponibile" resta solo quando Google c'è ma Apple no? no: con Google disponibile non serve spiegare nulla, il percorso esiste — la spiegazione compare solo quando **nessun** provider è utilizzabile).

`lib/l10n/app_en.arb`:

```json
  "loginGoogleButton": "Sign in with Google",
  "@loginGoogleButton": {
    "description": "Google sign-in button label. Wording fixed by Google Identity brand guidelines. N46."
  },
  "loginNoProviderAvailable": "No sign-in provider is available on this device. Sign in from your iPhone to publish and follow.",
  "@loginNoProviderAvailable": {
    "description": "Shown when neither Apple nor Google sign-in can work here. N46/A92."
  },
```

`lib/l10n/app_it.arb`:

```json
  "loginGoogleButton": "Accedi con Google",
  "loginNoProviderAvailable": "Su questo dispositivo non c'è nessun modo di accedere. Accedi dall'iPhone per pubblicare e seguire.",
```

`tool/gen_env_app.sh` — due righe in più nell'heredoc:

```bash
GOOGLE_IOS_CLIENT_ID=${GOOGLE_IOS_CLIENT_ID:-}
GOOGLE_SERVER_CLIENT_ID=${GOOGLE_SERVER_CLIENT_ID:-}
```

`.env.example` — due righe con lo stesso commento del punto 2/3 del prerequisito.

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter pub get
flutter analyze
flutter test test/data/google_auth_config_test.dart test/data/auth_repository_test.dart test/ui/login_sheet_test.dart
flutter test
flutter build apk --debug
```

Atteso: analyze 0 issue, suite verde, APK debug che compila (verifica che `google_sign_in_android` non rompa il merge del manifest né il minSdk). Per il flusso reale servono i prerequisiti [UTENTE] e il field test di E13.

- [ ] **Step 5: Commit**

```bash
git add pubspec.yaml pubspec.lock \
        lib/data/remote/google_auth_config.dart \
        lib/data/remote/auth_repository.dart \
        lib/data/remote/supabase_providers.dart \
        lib/ui/foundation/widgets/login_sheet.dart \
        lib/l10n/app_en.arb lib/l10n/app_it.arb \
        tool/gen_env_app.sh .env.example DEPLOY.md \
        test/data/google_auth_config_test.dart \
        test/data/auth_repository_test.dart \
        test/ui/login_sheet_test.dart
git commit -m "$(cat <<'EOF'
feat(auth): Google Sign-In come secondo provider (spec §4.3)

La spec chiede "Apple + Google" ma esisteva solo Apple, che su Android non
funziona senza Services ID: un utente Android non aveva alcun modo di
accedere alla community. Aggiunge google_sign_in 7.2.0 dietro un seam
iniettabile (GoogleCredentialGetter), signInWithGoogle() con nonce hashato a
Google e grezzo a Supabase, id token + access token, riuso del sink per il
nome, e un bottone che compare solo dove i client id sono configurati.

Chiude N46.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E12.5: Nome dell'app Android e Auto Backup che oggi manda il refresh token su Google Drive

**Chiude:** N213, N215

Due difetti di configurazione di piattaforma, entrambi nello stesso file di 40 righe.

Il primo è cosmetico: `android/app/src/main/AndroidManifest.xml:4` dichiara `android:label="kite"` — il launcher, i Recenti e la schermata "App" mostrano il nome in minuscolo, mentre iOS mostra `Kite` (`ios/Runner/Info.plist` `CFBundleDisplayName`) e `lib/main.dart:106` passa `title: 'Kite'`. Non esiste alcun `res/values/strings.xml` nel progetto (`res/values/` contiene solo `styles.xml`), quindi il nome è un letterale nel manifest.

Il secondo non è cosmetico. `<application>` (`AndroidManifest.xml:3-6`) non dichiara né `android:allowBackup`, né `android:fullBackupContent`, né `android:dataExtractionRules`, e non esiste una directory `res/xml/`. Il default di Android è `allowBackup="true"`: Auto Backup copia su Google Drive, senza che l'utente lo sappia, tutto ciò che sta in `shared_prefs/`, `files/`, `databases/` e nelle directory di `getDir()`. Concretamente, in questa app:

- `lib/main.dart:24-29` chiama `Supabase.initialize` senza `authOptions`, quindi `supabase_flutter` installa il suo default (`~/.pub-cache/hosted/pub.dev/supabase_flutter-2.16.0/lib/src/supabase.dart:126-131`): `SharedPreferencesLocalStorage(persistSessionKey: "sb-<host>-auth-token")`, che scrive via `SharedPreferences.getInstance()` (`local_storage.dart:79`). Su Android quel backend è `LegacySharedPreferencesPlugin` (`~/.pub-cache/hosted/pub.dev/shared_preferences_android-2.4.23/android/src/main/java/io/flutter/plugins/sharedpreferences/LegacySharedPreferencesPlugin.java:34,55`), cioè il file `shared_prefs/FlutterSharedPreferences.xml`. **Il refresh token finisce lì, in chiaro, e da lì su Drive.** (Il ramo `SharedPreferencesAsync` dello stesso plugin usa DataStore in `files/datastore/FlutterSharedPreferences.preferences_pb`: oggi non è usato, ma va escluso lo stesso perché una futura migrazione del plugin lo attiverebbe in silenzio.)
- `lib/main.dart:31` apre `driftDatabase(name: 'kite')`; `drift_flutter-0.3.1/lib/drift_flutter.dart` documenta «a file called `$name.sqlite` in `getApplicationDocumentsDirectory()`», e su Android `path_provider_android-2.3.1/lib/src/path_provider_android_real.dart:36-45` risolve quella directory con `context.getDir("flutter", MODE_PRIVATE)` → `/data/user/0/com.enzocorsiero.kite/app_flutter/kite.sqlite`. **L'intero archivio sessioni, `trackJson` compresi, è nel backup**, e la quota Auto Backup è 25 MB per app: superata, Android smette di fare il backup dell'app senza dirlo a nessuno.

Le due conseguenze: chi ripristina il telefono si ritrova loggato su un device diverso senza aver rifatto login (una sessione auth clonata, non revocata da nessuna parte), e chi ha molte sessioni perde il backup senza accorgersene.

La decisione presa qui: **niente copia cloud, trasferimento diretto sì ma senza credenziali**. `allowBackup="false"` spegne il backup su Drive a ogni livello di API; `dataExtractionRules` — che su Android 12+ governa il trasferimento device-to-device *indipendentemente* da `allowBackup` — lascia passare il database (le sessioni seguono l'utente sul telefono nuovo, senza mai transitare da un server) ed esclude prefs e DataStore, così il nuovo telefono chiede di nuovo l'accesso. La sezione `<cloud-backup>` è scritta comunque, con gli stessi esclusi: serve a rendere il file corretto anche se un domani si riaccende `allowBackup`.

Non è compreso qui il passaggio del token a `flutter_secure_storage`: è un cambio di storage che tocca il ramo iOS insieme a quello Android, ha una migrazione da scrivere (le sessioni già persistite) e non è ciò che questo difetto chiede. Resta scritto come voce nel documento di E12.1.

**Files:**
- Modify: `android/app/src/main/AndroidManifest.xml:3-6` (blocco `<application>`: `android:label`, `android:allowBackup`, `android:dataExtractionRules`)
- Create: `android/app/src/main/res/values/strings.xml`
- Create: `android/app/src/main/res/xml/data_extraction_rules.xml`
- Modify: `test/tool/release_config_test.dart` (nuovo gruppo in coda a `main()`)
- Modify: `docs/notes/2026-09-05-android-fase-successiva.md` (sezione "Dati locali e backup", scritta da E12.1)
- Test: `test/tool/release_config_test.dart`

**Interfaces:**
- Consumes: `test/tool/release_config_test.dart` con i gruppi di E11.1/E11.3/E11.4/E11.5 già dentro (E11.1 crea il file, gli altri task di E11 gli aggiungono gruppi: qui si aggiunge il proprio in coda, non si riscrive `main()`); `android/app/src/main/res/values/colors.xml` creato da E11.2 (accanto a cui nasce `strings.xml`); `docs/notes/2026-09-05-android-fase-successiva.md` (E12.1).
- Produces: risorsa `@string/app_name` = `Kite` (usata dal manifest e disponibile a qualunque widget/shortcut Android futuro); `@xml/data_extraction_rules`; l'invariante, verificata dal test, che il manifest non contenga mai più un `android:label` letterale né un `<application>` senza policy di backup. E13 (field test) esegue la verifica su device descritta nello Step 4.

- [ ] **Step 1: Scrivi il test che fallisce**

In coda a `main()` di `test/tool/release_config_test.dart` (il file esiste già da E11.1 con `import 'dart:io';` e `import 'package:flutter_test/flutter_test.dart';` in testa — non riaggiungerli):

```dart
  group('Nome app Android (N213)', () {
    final String manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

    test('il manifest non dichiara più un label letterale', () {
      expect(manifest.contains('android:label="kite"'), isFalse,
          reason: 'launcher e Recenti mostravano "kite" minuscolo contro '
              'il "Kite" di CFBundleDisplayName su iOS');
      expect(RegExp(r'android:label="(?!@string/)').hasMatch(manifest), isFalse,
          reason: 'il nome dell\'app vive in res/values/strings.xml');
    });

    test('il manifest punta a @string/app_name', () {
      expect(manifest, contains('android:label="@string/app_name"'));
    });

    test('app_name è "Kite", identico al display name iOS', () {
      final String strings =
          File('android/app/src/main/res/values/strings.xml').readAsStringSync();
      final RegExpMatch? match =
          RegExp(r'<string name="app_name">([^<]*)</string>').firstMatch(strings);
      expect(match, isNotNull, reason: 'manca la risorsa app_name');
      expect(match!.group(1), 'Kite');

      // Stesso nome su entrambe le piattaforme: un marchio non si traduce,
      // quindi nessun values-it/strings.xml (IT ed EN direbbero "Kite").
      final String infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(
        RegExp(r'<key>CFBundleDisplayName</key>\s*<string>Kite</string>')
            .hasMatch(infoPlist),
        isTrue,
      );
    });
  });

  group('Auto Backup Android (N215)', () {
    final String manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    const String rulesPath =
        'android/app/src/main/res/xml/data_extraction_rules.xml';

    test('il backup su Google Drive è spento esplicitamente', () {
      expect(manifest, contains('android:allowBackup="false"'),
          reason: 'il default è true: senza questa riga il refresh token '
              'Supabase in shared_prefs e kite.sqlite finiscono su Drive');
    });

    test('il manifest dichiara le regole di estrazione dati', () {
      expect(manifest,
          contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
          reason: 'su Android 12+ il trasferimento device-to-device avviene '
              'anche con allowBackup="false": va governato qui');
      expect(File(rulesPath).existsSync(), isTrue);
    });

    test('cloud-backup e device-transfer escludono le credenziali', () {
      final String rules = File(rulesPath).readAsStringSync();
      for (final String section in <String>['cloud-backup', 'device-transfer']) {
        final String body = RegExp('<$section>(.*?)</$section>', dotAll: true)
            .firstMatch(rules)
            ?.group(1);
        expect(body, isNotNull, reason: 'manca la sezione <$section>');
        // shared_prefs/FlutterSharedPreferences.xml — dove
        // SharedPreferencesLocalStorage scrive "sb-<host>-auth-token"
        // (supabase_flutter 2.16, supabase.dart:126-131).
        expect(body, contains('domain="sharedpref" path="FlutterSharedPreferences.xml"'),
            reason: '$section deve escludere il refresh token');
        // files/datastore/ — backend DataStore dello stesso plugin, usato
        // dal ramo SharedPreferencesAsync.
        expect(body, contains('domain="file" path="datastore"'),
            reason: '$section deve escludere anche il backend DataStore');
      }
    });

    test('il DB Drift non va nel cloud ma segue un trasferimento diretto', () {
      final String rules = File(rulesPath).readAsStringSync();
      final String cloud = RegExp('<cloud-backup>(.*?)</cloud-backup>', dotAll: true)
          .firstMatch(rules)!
          .group(1)!;
      final String transfer =
          RegExp('<device-transfer>(.*?)</device-transfer>', dotAll: true)
              .firstMatch(rules)!
              .group(1)!;
      // getApplicationDocumentsDirectory() su Android è
      // context.getDir("flutter", MODE_PRIVATE) -> app_flutter/, dove
      // drift_flutter mette kite.sqlite (trackJson compresi: quota 25 MB).
      expect(cloud, contains('domain="root" path="app_flutter"'));
      expect(transfer.contains('app_flutter'), isFalse,
          reason: 'le sessioni devono poter seguire l\'utente sul telefono '
              'nuovo: il trasferimento diretto non passa da un server');
    });

    test('nessuna variante di build riaccende il backup', () {
      for (final String path in <String>[
        'android/app/src/debug/AndroidManifest.xml',
        'android/app/src/profile/AndroidManifest.xml',
      ]) {
        expect(File(path).readAsStringSync().contains('allowBackup'), isFalse,
            reason: '$path non deve sovrascrivere la policy di main/');
      }
    });
  });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/tool/release_config_test.dart
```

Atteso, nell'ordine: `Expected: false / Actual: <true>` sul primo test (`android:label="kite"` c'è ancora), poi `PathNotFoundException: Cannot open file, path = 'android/app/src/main/res/values/strings.xml'`, poi `Expected: contains 'android:allowBackup="false"'` e `PathNotFoundException: … res/xml/data_extraction_rules.xml`.

- [ ] **Step 3: Implementazione minima**

`android/app/src/main/res/values/strings.xml` (nuovo):

```xml
<?xml version="1.0" encoding="utf-8"?>
<!--
  N213 — il nome mostrato da launcher, Recenti e impostazioni di sistema.
  "Kite" con la maiuscola, identico a CFBundleDisplayName su iOS e al nome
  di listing sugli store. Nessun values-it/: un marchio non si traduce, e
  duplicare la stringa per locale significherebbe solo poterla sbagliare in
  una delle due.
-->
<resources>
    <string name="app_name">Kite</string>
</resources>
```

`android/app/src/main/res/xml/data_extraction_rules.xml` (nuovo):

```xml
<?xml version="1.0" encoding="utf-8"?>
<!--
  N215 — cosa può uscire dal dispositivo.

  Cloud backup (Auto Backup su Google Drive): spento del tutto dal
  android:allowBackup="false" del manifest. Le esclusioni qui sotto valgono
  comunque, perché descrivono l'intenzione e restano corrette se un domani
  qualcuno riaccende il backup.

  Trasferimento device-to-device (Android 12+): resta attivo anche con
  allowBackup="false", quindi è qui che si decide davvero. Le sessioni
  (app_flutter/kite.sqlite, drift_flutter) passano al telefono nuovo — è un
  trasferimento locale, iniziato dall'utente, che non tocca alcun server.
  Le credenziali no: shared_prefs/FlutterSharedPreferences.xml contiene
  "sb-<host>-auth-token", cioè il refresh token Supabase in chiaro
  (supabase_flutter 2.16 -> SharedPreferencesLocalStorage), e
  files/datastore/ è lo stesso archivio nel backend DataStore del plugin.
  Sul telefono nuovo si rifà l'accesso: una sessione auth non si clona.

  Nota: FlutterSharedPreferences.xml contiene anche le KitePreferences
  (onboarding fatto, sport, unità, home spot, nome). Escluderlo significa
  rifare l'onboarding dopo un trasferimento; è il prezzo dell'unica
  granularità che Auto Backup offre, che è il file.
-->
<data-extraction-rules>
    <cloud-backup>
        <exclude domain="sharedpref" path="FlutterSharedPreferences.xml"/>
        <exclude domain="file" path="datastore"/>
        <exclude domain="root" path="app_flutter"/>
    </cloud-backup>
    <device-transfer>
        <exclude domain="sharedpref" path="FlutterSharedPreferences.xml"/>
        <exclude domain="file" path="datastore"/>
    </device-transfer>
</data-extraction-rules>
```

`android/app/src/main/AndroidManifest.xml` — il blocco `<application>` (righe 3-6) diventa:

```xml
    <application
        android:label="@string/app_name"
        android:name="${applicationName}"
        android:icon="@mipmap/ic_launcher"
        android:allowBackup="false"
        android:dataExtractionRules="@xml/data_extraction_rules">
```

(`android:fullBackupContent` non serve: è la risorsa che Auto Backup legge quando `allowBackup` è `true`, e qui è `false` su ogni livello di API. Aggiungerla sarebbe configurazione morta che il prossimo lettore dovrebbe verificare.)

`docs/notes/2026-09-05-android-fase-successiva.md` — nella sezione "Dati locali e backup" scritta da E12.1, sostituisci il paragrafo aperto con:

```markdown
## Dati locali e backup — deciso (N215)

- Auto Backup su Google Drive: **disattivato** (`android:allowBackup="false"`).
  Motivo doppio: il refresh token Supabase vive in chiaro in
  `shared_prefs/FlutterSharedPreferences.xml` e un ripristino lo clonerebbe su
  un dispositivo diverso senza login; e `app_flutter/kite.sqlite` contiene i
  `trackJson` di ogni sessione, che superata la quota di 25 MB per app farebbe
  smettere ad Android di fare backup, in silenzio.
- Trasferimento device-to-device: **attivo per il database, non per le
  credenziali** (`res/xml/data_extraction_rules.xml`). Sul telefono nuovo le
  sessioni ci sono, l'accesso va rifatto.
- Da valutare nella fase Android, non prima: spostare la sessione auth su
  `flutter_secure_storage` come `localStorage` in `FlutterAuthClientOptions`.
  Tocca anche iOS e richiede una migrazione delle sessioni già persistite:
  è un task suo, non una riga di manifest.
```

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/tool/release_config_test.dart
flutter analyze
flutter build apk --debug
AAPT2=~/Library/Android/sdk/build-tools/36.0.0/aapt2
"$AAPT2" dump badging build/app/outputs/flutter-apk/app-debug.apk | grep "application-label"
"$AAPT2" dump xmltree --file AndroidManifest.xml build/app/outputs/flutter-apk/app-debug.apk \
  | grep -E "allowBackup|dataExtractionRules"
```

Attesi: suite verde; `flutter analyze` 0 issue; APK che compila; `application-label:'Kite'` (era `application-label:'kite'`); nel manifest **fuso** (quello che conta: i plugin possono aggiungere attributi al proprio `<application>`) `android:allowBackup(0x01010280)=(type 0x12)0x0` e una riga `android:dataExtractionRules` con un riferimento a risorsa. Se `allowBackup` risultasse `0xffffffff` (true), un plugin ha vinto il merge e serve `tools:replace="android:allowBackup"`.

Verifica su device, da eseguire in E13 con un telefono Android collegato (non blocca il task: qui non c'è ancora hardware Android nel field test):

```bash
adb shell bmgr enabled
adb shell bmgr backupnow com.enzocorsiero.kite
```

Atteso: `Package com.enzocorsiero.kite with result: Backup is not allowed`.

- [ ] **Step 5: Commit**

```bash
git add android/app/src/main/AndroidManifest.xml \
        android/app/src/main/res/values/strings.xml \
        android/app/src/main/res/xml/data_extraction_rules.xml \
        test/tool/release_config_test.dart \
        docs/notes/2026-09-05-android-fase-successiva.md
git commit -m "$(cat <<'EOF'
fix(android): nome app "Kite" e stop al backup di token e database su Drive

Il launcher mostrava "kite" minuscolo mentre iOS mostra "Kite": il nome
passa da un letterale nel manifest a @string/app_name.

<application> non dichiarava alcuna policy di backup, quindi valeva il
default allowBackup="true": Auto Backup copiava su Google Drive
shared_prefs/FlutterSharedPreferences.xml — dove supabase_flutter tiene
"sb-<host>-auth-token" in chiaro — e app_flutter/kite.sqlite con i
trackJson di ogni sessione, che oltre i 25 MB di quota fa smettere Android
di fare backup senza avvisare. Ora il backup cloud è spento e
data_extraction_rules lascia passare il database in un trasferimento
device-to-device, mai le credenziali.

Chiude N213, N215.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

### Task E12.6: La build Android non promette Apple Health, un Apple Watch e un tracking che non ha

**Chiude:** N214

Tutta la copy dell'app è scritta per un utente iPhone+Watch, e nessuna riga di `lib/` guarda la piattaforma (l'unico `TargetPlatform` in tutto il progetto è `lib/ui/foundation/theme.dart:137`, per le transizioni di pagina). Su Android, oggi, un utente:

- allo step 1 legge `'PICK PER SESSION ON THE WATCH'` (`step1_sport.dart:107`) e, sotto il bottone, `'Works with Apple Watch alone.\nNo extra sensor to buy.'` (`:121`);
- allo step 4 gli si spiegano due autorizzazioni che nessuno gli chiederà — `Location` e `Apple Health` (`step4_permissions.dart:70-73`, `:94-97`, come riscritte da E4.16) — sopra la nota "Sessions record on-device and sync later" (`onboarding_common.dart:301-303`), che su un dispositivo senza sorgente di sessioni è falsa;
- nel profilo trova la riga `Watch app` (`profile_screen.dart:812`, che dopo E5.4 mostrerebbe onestamente `—`: una riga che esiste solo per dire "non lo so" è comunque rumore su una piattaforma dove il Watch non c'entra) e, da loggato senza email, l'etichetta `'Account Apple collegato'` (`:344`) anche quando ha usato Google (E12.4).

La parte di N214 su `session_detail_screen.dart:562` (`'WATCH ULTRA'` etichetta hardcoded di **ogni** sessione, anche su iOS) **non si tocca qui**: la chiude E5.8, che porta `deviceModel` dal payload del Watch fino a `_Header`. Questo task ci aggiunge solo un test di non-regressione, perché è l'unico punto di N214 che riguarda anche iOS e nessuno vuole vederlo tornare.

Il gate non è `Platform.isAndroid`: è `hostPlatformProvider` (E12.1), letto una volta sola in `OnboardingFlow` (che è già un `ConsumerStatefulWidget`) e passato ai due step come `bool hasWatch`, così gli step restano `StatelessWidget` puri e un test li pompa direttamente nelle due varianti.

**Files:**
- Modify: `lib/ui/screens/onboarding/onboarding_flow.dart:22-32` (import), `:96-99` (`build`/`case 1`), `:123-125` (`case 4`)
- Modify: `lib/ui/screens/onboarding/step1_sport.dart:16-28` (costruttore e campi), `:106-107` (caption "Both"), `:112-131` (footer)
- Modify: `lib/ui/screens/onboarding/step4_permissions.dart` (costruttore e `build`, come lasciati da E4.16)
- Modify: `lib/ui/screens/profile/profile_screen.dart:344` (etichetta account), `:780-786` (`_SettingsCard` → `ConsumerWidget`), `:812` (riga `Watch app` → `_WatchRow` di E5.4, condizionale)
- Modify: `lib/l10n/app_en.arb`, `lib/l10n/app_it.arb` (5 chiavi nuove + 1 valore corretto)
- Create: `test/ui/platform_copy_test.dart`
- Modify: `test/ui/onboarding_test.dart` (`_appWith`: default esplicito iOS), `test/ui/profile_paywall_test.dart` (`_profileApp`: idem + un test nuovo)
- Test: `test/ui/platform_copy_test.dart`, `test/ui/onboarding_test.dart`, `test/ui/profile_paywall_test.dart`

**Interfaces:**
- Consumes: `KiteHostPlatform` / `KiteHostPlatformX.isIos` / `hostPlatformProvider` (E12.1); `PermissionsStep({required colors, required displayName, required onDisplayNameChanged, required onFinish, required onBack})` con due info card e nessun toggle (E4.16); `OnboardingReliabilityNote({required colors})` e `OnboardingIcons` (`onboarding_common.dart`); `KiteIcon.community/gpsLock` (`lib/ui/foundation/icons.dart:70-120`); `_WatchRow({required colors})` + `watchStatusProvider` (E5.4); `_AccountRow` e `signOutAction` (E4.1); `AppLocalizations.of(context)` non nullable, `lookupAppLocalizations(Locale)`, `pumpLocalized(...)`, `localizedApp(...)` (E7.1); `KiteColors.dark` (`lib/ui/foundation/tokens.dart:124`).
- Produces:
  - `SportStep({required colors, required hasWatch, required selectedSport, required onSelect, required onContinue})` e `PermissionsStep({required colors, required hasWatch, required displayName, required onDisplayNameChanged, required onFinish, required onBack})` — **due firme estese**: chi le costruisce (`onboarding_flow.dart` e i test) deve passare `hasWatch`;
  - `_SettingsCard` come `ConsumerWidget`;
  - chiavi ARB `onboardingSportBothCaptionNoWatch`, `onboardingSportFootnoteNoWatch`, `onboardingPermissionsTitleNoWatch`, `onboardingPermissionsNoWatchCardTitle`, `onboardingPermissionsNoWatchCardBody`;
  - l'invariante, verificata da `test/ui/platform_copy_test.dart`, che nessuna schermata nomini Apple Watch o Apple Health quando `hostPlatformProvider` non è `ios`.

**Attenzione al default di piattaforma nei test.** `defaultTargetPlatform` in ambiente di test vale **sempre** `TargetPlatform.android`, host reale a parte (`~/Projects/flutter/packages/flutter/lib/src/foundation/platform.dart:25-30`). Quindi `hostPlatformProvider` senza override vale `KiteHostPlatform.android` in ogni widget test, e senza il default esplicito introdotto qui i test esistenti di onboarding e profilo comincerebbero a vedere la copy Android. Le due harness toccate (`_appWith`, `_profileApp`) mettono `hostPlatformProvider.overrideWithValue(KiteHostPlatform.ios)` **prima** di `...extraOverrides`: in `ProviderScope` gli override sono una lista risolta per origine, l'ultima voce vince, quindi un test che vuole Android passa il proprio override in `extraOverrides` e sovrascrive il default.

- [ ] **Step 1: Scrivi il test che fallisce**

`test/ui/platform_copy_test.dart` (nuovo):

```dart
/// N214 — nessuna schermata promette Apple Watch, Apple Health o un
/// tracking che su questa piattaforma non esiste. I due step di onboarding
/// sono `StatelessWidget` puri: si pompano direttamente nelle due varianti
/// di `hasWatch`, senza router né database.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kite/l10n/app_localizations.dart';
import 'package:kite/ui/foundation/tokens.dart';
import 'package:kite/ui/screens/onboarding/onboarding_common.dart';
import 'package:kite/ui/screens/onboarding/step1_sport.dart';
import 'package:kite/ui/screens/onboarding/step4_permissions.dart';

import '../support/pump_localized.dart';

const KiteColors _colors = KiteColors.dark;
final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

Widget _sport({required bool hasWatch}) => SportStep(
  colors: _colors,
  hasWatch: hasWatch,
  selectedSport: 'wing',
  onSelect: (_) {},
  onContinue: () {},
);

Widget _permissions({required bool hasWatch}) => PermissionsStep(
  colors: _colors,
  hasWatch: hasWatch,
  displayName: '',
  onDisplayNameChanged: (_) {},
  onFinish: () {},
  onBack: () {},
);

void main() {
  group('Step 1 — sport (N214)', () {
    testWidgets('con il Watch: caption e nota parlano di Apple Watch', (tester) async {
      await pumpLocalized(tester, home: _sport(hasWatch: true));

      expect(find.text(_en.onboardingSportBothCaption), findsOneWidget);
      expect(find.text(_en.onboardingSportFootnote), findsOneWidget);
      expect(find.text(_en.onboardingSportFootnoteNoWatch), findsNothing);
    });

    testWidgets('senza Watch: niente "ON THE WATCH", niente "no extra sensor to buy"',
        (tester) async {
      await pumpLocalized(tester, home: _sport(hasWatch: false));

      expect(find.text(_en.onboardingSportBothCaptionNoWatch), findsOneWidget);
      expect(find.text(_en.onboardingSportFootnoteNoWatch), findsOneWidget);
      expect(find.textContaining('ON THE WATCH'), findsNothing);
      expect(find.textContaining('No extra sensor to buy'), findsNothing);
    });
  });

  group('Step 4 — permessi (N214)', () {
    testWidgets('con il Watch: le due card reali di E4.16', (tester) async {
      await pumpLocalized(tester, home: _permissions(hasWatch: true));

      expect(find.text(_en.onboardingPermissionsTitle), findsOneWidget);
      expect(find.text(_en.onboardingPermissionsHealthTitle), findsOneWidget);
      expect(find.byType(OnboardingReliabilityNote), findsOneWidget);
    });

    testWidgets('senza Watch: nessun consenso ad Apple Health, nessuna promessa di registrazione',
        (tester) async {
      await pumpLocalized(tester, home: _permissions(hasWatch: false));

      expect(find.text(_en.onboardingPermissionsTitleNoWatch), findsOneWidget);
      expect(find.text(_en.onboardingPermissionsNoWatchCardTitle), findsOneWidget);
      expect(find.textContaining('Apple Health'), findsNothing);
      expect(find.textContaining('Location'), findsNothing);
      // "Sessions record on-device and sync later" è falso dove non si
      // registra nulla.
      expect(find.byType(OnboardingReliabilityNote), findsNothing);
      // Il campo nome resta: serve alla community, che su Android funziona.
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('il bottone finale c\'è in entrambe le varianti', (tester) async {
      for (final bool hasWatch in <bool>[true, false]) {
        await pumpLocalized(tester, home: _permissions(hasWatch: hasWatch));
        expect(find.text(_en.onboardingStartRiding), findsOneWidget,
            reason: 'hasWatch=$hasWatch');
      }
    });
  });

  group('Nessuna sorgente sessione hardcoded (N214, regressione su E5.8)', () {
    test('session_detail_screen non etichetta più ogni sessione "WATCH ULTRA"', () {
      final String source =
          File('lib/ui/screens/session/session_detail_screen.dart').readAsStringSync();
      expect(source.contains("'WATCH ULTRA'"), isFalse,
          reason: 'la sorgente arriva da Sessions.deviceModel (E5.8), non da '
              'un letterale: una sessione registrata da un altro device non '
              'può dichiararsi Watch Ultra');
    });
  });
}
```

`test/ui/onboarding_test.dart` — in `_appWith`, prima di `...extraOverrides`:

```dart
      // In un widget test `defaultTargetPlatform` è sempre
      // TargetPlatform.android (foundation/platform.dart): senza questo
      // default ogni test di questo file leggerebbe la copy Android.
      hostPlatformProvider.overrideWithValue(KiteHostPlatform.ios),
```

(con `import 'package:kite/platform/host_platform.dart';`) e un test nuovo in coda a `main()`. Le chiavi di navigazione usate qui — `onboardingContinue`, `commonSkip`, `onboardingStartRiding` — sono quelle con cui E7 ha localizzato i bottoni del flusso (i letterali `CONTINUE`/`SKIP`/`START RIDING` dei test di E4.16): se E7 le ha chiamate diversamente, usa i suoi nomi, questo task non ne crea per il ramo iOS.

```dart
  testWidgets('su Android il flusso arriva in fondo senza nominare Watch né Health (N214)',
      (tester) async {
    final KitePreferences prefs = await _freshPrefs();
    await tester.pumpWidget(_appWith(prefs, _freshDb(), extraOverrides: [
      hostPlatformProvider.overrideWithValue(KiteHostPlatform.android),
    ]));
    await tester.pumpAndSettle();

    final AppLocalizations l10n = lookupAppLocalizations(const Locale('en'));
    expect(find.textContaining('ON THE WATCH'), findsNothing);

    await tester.tap(find.text(l10n.onboardingContinue.toUpperCase())); // 1 -> 2
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.commonSkip.toUpperCase())); // 2 -> 3
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.commonSkip.toUpperCase())); // 3 -> 4
    await tester.pumpAndSettle();

    expect(find.text(l10n.onboardingPermissionsTitleNoWatch), findsOneWidget);
    expect(find.textContaining('Apple Health'), findsNothing);

    await tester.ensureVisible(find.text(l10n.onboardingStartRiding.toUpperCase()));
    await tester.tap(find.text(l10n.onboardingStartRiding.toUpperCase()));
    await tester.pumpAndSettle();
    expect(prefs.onboardingDone, isTrue);
    await _settle(tester);
  });
```

`test/ui/profile_paywall_test.dart` — stesso default `hostPlatformProvider.overrideWithValue(KiteHostPlatform.ios)` in `_profileApp` prima di `...extraOverrides` (più i due import), e un test nuovo nel `group('ProfileScreen', ...)`:

```dart
    testWidgets('su Android non c\'è la riga Watch app e l\'account non è "Apple" (N214)',
        (tester) async {
      _useTallSurface(tester);
      final KitePreferences prefs = await _prefsWith({});
      await tester.pumpWidget(_profileApp(prefs, db, extraOverrides: [
        hostPlatformProvider.overrideWithValue(KiteHostPlatform.android),
      ]));
      await tester.pumpAndSettle();

      expect(find.text('Watch app'), findsNothing,
          reason: 'una riga che può solo dire "—" è rumore dove il Watch '
              'non c\'entra');
      expect(find.textContaining('Apple'), findsNothing);
      await _settle(tester);
    });
```

- [ ] **Step 2: Esegui e verifica che fallisca**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter test test/ui/platform_copy_test.dart test/ui/onboarding_test.dart test/ui/profile_paywall_test.dart
```

Atteso: errori di compilazione `The named parameter 'hasWatch' isn't defined` su `SportStep`/`PermissionsStep` e `The getter 'onboardingSportFootnoteNoWatch' isn't defined for the class 'AppLocalizations'`; una volta aggiunte firme e chiavi, `Expected: exactly one matching candidate / Actual: _TextFinder:<zero widgets with text "…">` sul titolo senza Watch e `Expected: no matching candidates / Actual: … "Watch app"` nel test del profilo.

- [ ] **Step 3: Implementazione minima**

`lib/l10n/app_en.arb` — cinque chiavi nuove (le tre `onboardingSportBothCaption`, `onboardingSportFootnote`, `onboardingPermissionsTitle`, `onboardingPermissionsHealthTitle`, `onboardingStartRiding` esistono già da E7 con la copy Watch):

```json
  "onboardingSportBothCaptionNoWatch": "PICK PER SESSION",
  "@onboardingSportBothCaptionNoWatch": {
    "description": "Caption of the 'Both' sport card where there is no Apple Watch to pick on. N214."
  },
  "onboardingSportFootnoteNoWatch": "Sessions are recorded by the Kite app on Apple Watch.\nThis phone shows them, with the feed and the forecast.",
  "@onboardingSportFootnoteNoWatch": {
    "description": "Step 1 footnote on platforms with no session source. N214."
  },
  "onboardingPermissionsTitleNoWatch": "Nothing to allow here",
  "@onboardingPermissionsTitleNoWatch": {
    "description": "Step 4 heading on platforms that record nothing. N214."
  },
  "onboardingPermissionsNoWatchCardTitle": "This phone doesn't record",
  "@onboardingPermissionsNoWatchCardTitle": {
    "description": "Step 4 info card title on platforms with no session source. N214."
  },
  "onboardingPermissionsNoWatchCardBody": "No location, no health data, nothing asked. Sessions come from the Kite app on Apple Watch. What works here: the feed, the leaderboards, your spot's forecast and your gear.",
  "@onboardingPermissionsNoWatchCardBody": {
    "description": "Step 4 info card body on platforms with no session source. N214."
  },
```

`lib/l10n/app_it.arb`:

```json
  "onboardingSportBothCaptionNoWatch": "SCEGLI A OGNI SESSIONE",
  "onboardingSportFootnoteNoWatch": "Le sessioni le registra l'app Kite su Apple Watch.\nQui le vedi, insieme al feed e alle previsioni.",
  "onboardingPermissionsTitleNoWatch": "Qui non c'è niente da autorizzare",
  "onboardingPermissionsNoWatchCardTitle": "Questo telefono non registra",
  "onboardingPermissionsNoWatchCardBody": "Niente posizione, niente dati salute, nessuna richiesta. Le sessioni arrivano dall'app Kite su Apple Watch. Qui funzionano feed, classifiche, previsioni del tuo spot e attrezzatura.",
```

Correggi inoltre **il valore** (non il nome) della chiave che E7 ha creato per il fallback `Account Apple collegato` del profilo — trovala con `grep -n "Account Apple collegato" lib/l10n/app_it.arb` e, con lo stesso nome, porta i due valori a `"Account linked"` (en) e `"Account collegato"` (it): dopo E12.4 il provider può essere Google, e l'etichetta non deve mentire su nessuna delle due piattaforme.

`lib/ui/screens/onboarding/step1_sport.dart` — aggiungi `import '../../../l10n/app_localizations.dart';`, il campo e il costruttore:

```dart
class SportStep extends StatelessWidget {
  const SportStep({
    super.key,
    required this.colors,
    required this.hasWatch,
    required this.selectedSport,
    required this.onSelect,
    required this.onContinue,
  });

  final KiteColors colors;

  /// `false` dove non esiste una sorgente di sessioni (N209/N214): la copy
  /// non può promettere un Apple Watch che l'utente non userà.
  final bool hasWatch;
```

nel `build`, in testa: `final AppLocalizations l10n = AppLocalizations.of(context);`; la caption della card "Both" (riga 107) e la nota del footer (righe 120-131) diventano:

```dart
            caption: hasWatch
                ? l10n.onboardingSportBothCaption
                : l10n.onboardingSportBothCaptionNoWatch,
```

```dart
          Text(
            hasWatch
                ? l10n.onboardingSportFootnote
                : l10n.onboardingSportFootnoteNoWatch,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBMPlexMono',
              fontWeight: FontWeight.w400,
              fontSize: 10,
              height: 1.5,
              color: colors.textTertiary,
            ),
          ),
```

`lib/ui/screens/onboarding/step4_permissions.dart` — aggiungi `import '../../../l10n/app_localizations.dart';`, il campo `hasWatch` (stessa forma e stesso doc di `SportStep`) nel costruttore lasciato da E4.16, e sostituisci il `body:` dello `OnboardingScaffold`:

```dart
  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return OnboardingScaffold(
      colors: colors,
      step: 4,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hasWatch
                ? l10n.onboardingPermissionsTitle
                : l10n.onboardingPermissionsTitleNoWatch,
            style: onboardingH1(color: colors.textPrimary),
          ),
          const SizedBox(height: KiteSpacing.s6),
          _NameField(
            colors: colors,
            value: displayName,
            onChanged: onDisplayNameChanged,
          ),
          const SizedBox(height: KiteSpacing.s6),
          if (hasWatch) ...<Widget>[
            _PermissionCard(
              colors: colors,
              icon: KiteIcon.gpsLock(color: colors.ok, size: 22),
              title: l10n.onboardingPermissionsLocationTitle,
              body: l10n.onboardingPermissionsLocationBody,
            ),
            const SizedBox(height: KiteSpacing.s3),
            _PermissionCard(
              colors: colors,
              icon: OnboardingIcons.heart(color: colors.alert, size: 22),
              title: l10n.onboardingPermissionsHealthTitle,
              body: l10n.onboardingPermissionsHealthBody,
            ),
            const SizedBox(height: KiteSpacing.s6 + 2),
            OnboardingReliabilityNote(colors: colors),
          ] else
            _PermissionCard(
              colors: colors,
              icon: KiteIcon.community(color: colors.measure, size: 22),
              title: l10n.onboardingPermissionsNoWatchCardTitle,
              body: l10n.onboardingPermissionsNoWatchCardBody,
            ),
        ],
      ),
      footer: KitePrimaryButton(
        colors: colors,
        label: l10n.onboardingStartRiding,
        onPressed: onFinish,
      ),
    );
  }
```

(I nomi `onboardingPermissionsLocationTitle/Body` e `onboardingPermissionsHealthTitle/Body` sono le chiavi con cui E7 ha localizzato le due card di E4.16: se le ha chiamate diversamente, usa i suoi nomi — questo task non ne crea di nuove per il ramo iOS. Aggiorna il doc di libreria in testa al file: la riga sulle due autorizzazioni vale «su iOS»; dove `hasWatch` è `false` non si chiede nulla.)

`lib/ui/screens/onboarding/onboarding_flow.dart` — `import '../../../platform/host_platform.dart';`, e nel `build`:

```dart
  @override
  Widget build(BuildContext context) {
    final colors = context.kiteColors;
    // Una sola lettura per l'intero flusso: gli step restano StatelessWidget
    // e un test li pompa nelle due varianti senza ProviderScope (N214).
    final bool hasWatch = ref.watch(hostPlatformProvider).isIos;
    switch (_step) {
      case 1:
        return SportStep(
          colors: colors,
          hasWatch: hasWatch,
          selectedSport: _sport,
          onSelect: (String v) => setState(() => _sport = v),
          onContinue: _next,
        );
```

e nel `case 4`, `hasWatch: hasWatch,` subito dopo `colors: colors,`.

`lib/ui/screens/profile/profile_screen.dart`:
- riga 344 — sostituisci il letterale/chiave del fallback con la chiave corretta appena rinominata di valore (nessun cambio di codice se E7 l'ha già portata a `l10n.<chiave>`: cambia solo l'ARB);
- `_SettingsCard` (riga 780) diventa un `ConsumerWidget`:

```dart
class _SettingsCard extends ConsumerWidget {
  const _SettingsCard({required this.colors, required this.prefs});

  final KiteColors colors;
  final KitePreferences prefs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // La riga "Watch app" esiste solo dove un Apple Watch può esserci: su
    // Android `watchStatusProvider` non potrebbe che dire "—" (N214).
    final bool isIos = ref.watch(hostPlatformProvider).isIos;
    final List<Widget> rows = [
```

- la riga `_WatchRow(colors: colors),` lasciata da E5.4 diventa `if (isIos) _WatchRow(colors: colors),` (dentro il list literal, la collection-if è legale);
- import `import '../../../platform/host_platform.dart';`.

- [ ] **Step 4: Esegui e verifica che passi**

```bash
cd /Users/enzocorsiero/Projects/Personal/kite
flutter gen-l10n
flutter analyze
flutter test test/ui/platform_copy_test.dart test/ui/onboarding_test.dart test/ui/profile_paywall_test.dart
flutter test
grep -rn "Apple Watch\|Apple Health\|WATCH ULTRA\|ON THE WATCH" lib/ | grep -v "l10n/app_localizations" | grep -v NoWatch
```

Attesi: `flutter analyze` 0 issue, l'intera suite verde (i test di E7 sulla parità ARB en/it passano: le cinque chiavi ci sono in entrambi), e l'ultimo `grep` che restituisce solo occorrenze dentro rami `hasWatch == true` o commenti — nessuna copy incondizionata. Verifica manuale in E13: `flutter run -d <android>` e i quattro punti (step 1, step 4, profilo, dettaglio sessione) letti a schermo.

- [ ] **Step 5: Commit**

```bash
git add lib/ui/screens/onboarding/onboarding_flow.dart \
        lib/ui/screens/onboarding/step1_sport.dart \
        lib/ui/screens/onboarding/step4_permissions.dart \
        lib/ui/screens/profile/profile_screen.dart \
        lib/l10n/app_en.arb lib/l10n/app_it.arb \
        lib/l10n/app_localizations.dart lib/l10n/app_localizations_en.dart lib/l10n/app_localizations_it.dart \
        test/ui/platform_copy_test.dart \
        test/ui/onboarding_test.dart \
        test/ui/profile_paywall_test.dart
git commit -m "$(cat <<'EOF'
fix(android): niente Apple Health, Apple Watch o tracking promessi dove non ci sono

L'onboarding chiedeva a un utente Android il consenso ad "Apple Health" e
gli prometteva un Apple Watch; il profilo gli mostrava una riga "Watch app"
e un "Account Apple collegato" anche dopo un accesso Google. Ora la copy
passa da hostPlatformProvider: step 1 e step 4 ricevono `hasWatch`, la riga
Watch del profilo esiste solo su iOS, l'etichetta dell'account non nomina
più un provider. L'etichetta sorgente del dettaglio sessione era già stata
risolta da E5.8 (deviceModel dal payload): qui resta solo il test che
impedisce a "WATCH ULTRA" di tornare come letterale.

Chiude N214.

Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>
EOF
)"
```
