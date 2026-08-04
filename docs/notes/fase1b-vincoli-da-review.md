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

## Da pianificare in fase 2 (schema/sync)

4. `PRAGMA foreign_keys = ON` in `beforeOpen` (oggi le FK dichiarate non sono applicate).
5. Version marker dentro i blob `metricsJson`/`trackJson` (oggi solo schemaVersion tabellare).
6. Valutare `textEnum` per la colonna `sport` prima della sync Postgres (index-based è fragile).

## Backlog dalla review finale 1b (2026-08-03, post fix-wave)

- UI live si congela su dropout GPS (onTick solo da campioni location); distanza live sovrastima sui gap (speedMs*dt) — solo display, il motore Dart ricalcola. Da sistemare col redesign UI.
- Poison payload: errore Dart deterministico non tipizzato → nack → ritrasmissione infinita su ogni reachability change. Aggiungere logging tentativi in fase 2.
- Race read-modify-write sull'ack merge cumulativo in AppDelegate (auto-sanante: il watch ritenta). Accettata; serializzare se dà fastidio nei log.
- Recovery workout HealthKit dopo crash mid-session (recoverActiveWorkoutSession) assente: la sessione parziale viene spedita ma la registrazione non riprende e resta un HKWorkoutSession orfano in Salute.
- Deviazione conscia dalla spec §4.1: trasferimento monolitico (un file) invece di "riassunto subito, raw in background". Rivalutare se i tempi di sync su sessioni lunghe risultassero fastidiosi.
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
