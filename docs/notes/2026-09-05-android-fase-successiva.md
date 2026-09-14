# Android — decisione di prodotto e prerequisiti Play Store

Stato al 2026-09-05 (verificato sul codice, non a memoria):

- L'unico produttore di sessioni è `MethodChannel('kite/watch_sync')`
  (`lib/platform/watch_sync.dart:17`), registrato in `lib/main.dart:67`.
- L'unico write path è `SessionRepository.ingestWatchPayload`
  (`lib/data/session_repository.dart:169`).
- Il lato nativo esiste solo su iOS (`ios/Runner/AppDelegate.swift:113`).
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

- Pacchetti: `geolocator`, `sensors_plus` (versioni indicative 14.0.3 e
  7.1.0, **non** verificate su pub.dev: da riverificare, insieme alla
  compatibilità con il Dart/Flutter in uso, quando l'opzione viene scelta).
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
      `android/app/build.gradle.kts:61` usa `flutter.targetSdkVersion`, che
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
