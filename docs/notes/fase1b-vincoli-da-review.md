# Vincoli per il piano 1b (watch app) e fase 2 — dalla review finale fase 1a

Fonte: final whole-branch review del 2026-08-03 (branch feat/fase1a-core).

## Vincolanti per il piano 1b (contratto watch ↔ Dart)

1. **Semantica ack del canale `kite/watch_sync`**: la reply del method call deve
   valere "persistito", non "ricevuto". Lato Dart: rispondere successo solo DOPO
   che `ingestWatchPayload` è completato; lato Swift: il watch conserva il payload
   locale finché non riceve l'ack, poi cancella. Ritrasmissione su mancato ack
   (idempotenza già garantita da `insertOrIgnore`).
   **Implementato**: `lib/platform/watch_sync.dart` (`MethodChannelWatchSync` risponde
   solo dopo l'`await onPayload`) + `ios/Runner/AppDelegate.swift` (`sendAck` chiamato
   solo se la reply è una `String`, cioè un successo) + `ios/KiteWatchCore/Sources/
   KiteWatchCore/TransferOutbox.swift` (`acknowledge` cancella il file solo su ack
   ricevuto).
2. **Gestione errori di parse lato Dart**: `WatchPayload.fromJson` può lanciare
   `TypeError`/`FormatException` su payload malformati oltre a
   `UnsupportedSchemaError` — il handler del canale deve catturarli e rispondere
   nack (senza crash), lasciando il payload sul watch.
   **Implementato**: `lib/platform/watch_sync.dart` (`MethodChannelWatchSync`
   cattura `UnsupportedSchemaError`/`FormatException`/`TypeError` e rilancia come
   `PlatformException`, che Flutter propaga come nack al chiamante Swift).
3. **Lifecycle `MethodChannelWatchSync`**: StreamController e handler mai chiusi —
   il consumer (app shell 1b) ne possiede il ciclo di vita.
   **Implementato**: lato Dart, `MethodChannelWatchSync` è istanziato una sola volta
   in `lib/main.dart` (mai ricreato né chiuso durante il ciclo di vita dell'app);
   lato watch, `ios/KiteWatch/AppModel.swift` possiede `SessionRecorder` e
   `CrashSafeStore` per tutta la sessione (stesso principio "un solo owner di lungo
   periodo", specularmente sui due lati del canale).

## Da pianificare in fase 2 (schema/sync) — FATTO in fase 2 (branch feat/fase2-supabase)

4. ~~`PRAGMA foreign_keys = ON` in `beforeOpen`~~ **Implementato** (Drift schema v2, T2 fase 2).
5. ~~Version marker dentro i blob `metricsJson`/`trackJson`~~ **Implementato** (colonne `metricsVersion`/`trackVersion` locali + marker `{"v":1}` nel jsonb remoto).
6. ~~`textEnum` per la colonna `sport`~~ **Implementato** (migration v1→v2 con conversione dati).

## Backlog dalla review finale fase 2 (2026-08-04, post fix-wave — nessuno bloccante)

- Meteo congelato per la vita del processo: `weatherProvider` family non-autoDispose mai invalidato — il TTL 15min del repository non scatta mai per lo stesso spot. Fix: autoDispose o invalidate su app resume.
- Callback realtime può toccare `ref` dopo dispose (finestra di ms, solo debug) — guard `mounted` nel canale del post aperto.
- `loadMore` del feed senza catch: errore rete su "carica altri" = eccezione non gestita (pattern SnackBar già pronto).
- Outbox senza dead-letter: entry che fallisce per errore permanente (check-violation) ritenta ogni 5min per sempre. Oggi non raggiungibile dai flussi UI.
- Nessun signOut in UI (necessario per App Store 5.1.1 in fase 3, e per cambio account).
- "Pull own sessions" (ripopolare il locale dopo reinstall) citato nell'architettura ma fuori scope fase 2.
- ~~Pattern `catch (_)` bare sistemico~~ — chiuso in E0.7 (`KiteLog`, test `no_silent_catch_test.dart`).
- Race `join_spot_group` su primo join concorrente: il perdente riceve unique-violation non tradotta (SnackBar generica + retry manuale funziona).
- Cache meteo in-memory senza eviction (bounded dagli spot visitati); doppia query spot in `coordinatesFor` (micro-efficienza).
- Euristica 401 in `SupabaseSyncApi._guarded` da esercitare al field test con JWT realmente scaduto.
- Funzioni leaderboard non validano gli enum (0 righe silenzioso); scarto ≤1h sul cambio finestra week/month (dichiarato nel footnote UI).
- Hardening tooling locale: password DB visibile in `ps` durante `tool/db.sh` (PGPASSWORD/pgpass), `source .env` esegue shell.

## Prerequisiti utente per il field test fase 2

- Dashboard Supabase → Authentication → Providers → Apple → ON, con `com.enzocorsiero.kite` tra gli Authorized Client IDs.
- Capability "Sign in with Apple" attiva per l'App ID sul Developer Portal (l'entitlement nel progetto è già committato).
- Da esercitare sul campo: login Apple e2e, publish→feed reale, realtime a due device, sessione scaduta (euristica 401).

## Backlog dalla review finale 1b (2026-08-03, post fix-wave)

- UI live si congela su dropout GPS (onTick solo da campioni location); distanza live sovrastima sui gap (speedMs*dt) — solo display, il motore Dart ricalcola. Da sistemare col redesign UI.
- Poison payload: errore Dart deterministico non tipizzato → nack → ritrasmissione infinita su ogni reachability change. Aggiungere logging tentativi in fase 2.
- Race read-modify-write sull'ack merge cumulativo in AppDelegate (auto-sanante: il watch ritenta). Accettata; serializzare se dà fastidio nei log.
- Recovery workout HealthKit dopo crash mid-session (recoverActiveWorkoutSession) assente: la sessione parziale viene spedita ma la registrazione non riprende e resta un HKWorkoutSession orfano in Salute.
- **Decisione 2026-09-05 (N62) — trasferimento monolitico, non "riassunto subito + raw in background".**
  La spec §4.1 prevede il riassunto immediato; oggi `TransferOutbox.enqueue`
  scrive un solo `<sessionId>.json` con l'intero `WatchPayload` e
  `TransferManager` lo manda con `transferFile`. Resta così per la 1.0: la
  voce non è nel MoSCoW Must, e il costo (schema di ingest a due fasi, riga
  Drift `partial` da promuovere, un secondo canale da ackare) è alto su
  un'app che deve entrare in review. **Riapertura automatica** se il field
  test (E13) misura, su una sessione ≥ 2 h con iPhone in tasca, un tempo fra
  lo stop al polso e la comparsa in History > 5 min con i due device
  raggiungibili. Il numero va annotato in E13 accanto a questa riga.
- **Decisione 2026-09-05 (N57) — Action Button Ultra "marca evento" rinviato.**
  Spec §4.1 lo prevede su Ultra; il piano 1b lo rimanda esplicitamente a dopo
  il primo field test (`plans/2026-08-03-fase1b-watch-app.md:930`) e non è né
  Must né fase 3 approvata. Implementarlo significa un App Intent watchOS 10,
  un nuovo caso `StoreEvent.marker(tMs)`, `schemaVersion 2` con fallback Dart
  e un marker sulla traccia in Session Detail: un incremento di superficie che
  non serve alla pubblicazione. **Riapertura** quando il founder, dopo il
  field test, conferma di volere i marker manuali; in quel caso il lavoro è un
  epic a sé (watch + payload + replay), non una riga.
- Swift 6 strict concurrency: TransferOutbox andrà marcato Sendable (coda seriale interna lo giustifica).
- Field test: esercitare deliberatamente stop con iPhone irraggiungibile, reboot watch mid-session, force-quit app iPhone prima dell'apertura.

## Backlog UI dalla review finale 1c (2026-08-04, post fix — nessuno bloccante)

- Promuovere in foundation gli helper duplicati per convenzione (_msToKt ×4, _BackChevron ×5, banner anteprima ×6, _monthsAgo ×2, _monthAbbrevs ×3, epsilon PB ×3 → usare isAllTimePbProvider ovunque). Task "1d cleanup".
- Griglia mappa Home con alpha bianco fisso (invisibile in light) → hairlineSubtle come in Session Detail.
- Row senza Flexible a rischio overflow con stringhe IT +35% (Home BEST WINDOW, Feed metric row) — rivisitare col pass l10n/ARB.
- Edge "prima sessione in assoluto": S3 mostra "New PB" nudo, S4 nessun trattamento — uniformare.
- Gear "N H TRACKED" usa le ore totali, non quelle gear-linked — semantica da correggere.
- "ALL 0 ›" flash alla prima emissione dello stream in Home.
- KiteIcon.profile e le icone chrome ricostruite: passata di conferma visiva dell'utente.
- Toggle permessi onboarding e displayName non persistiti (mancano campi prefs).
- Golden test pixel-fedeli: dopo il primo giro visivo dell'utente.

## Fase calibrazione (dati reali Watch Ultra)

7. Finestra atterraggio salto senza upper bound dedicato (+2000ms): chop slam o
   salto back-to-back può gonfiare `landingPeakG`.
8. Blind spot delle fixture sintetiche: heading solo cardinali 90/270; cadenza
   1Hz perfetta (finestra IMU mancante mid-burst resetta `inPump` e double-conta
   un pump); nessun dropout GPS. Coprire con fixture aggiuntive prima del tuning.
