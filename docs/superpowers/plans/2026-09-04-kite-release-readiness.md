# Kite — Release Readiness Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. Piano in stile contratto: la fonte di verità di prodotto è `docs/superpowers/specs/2026-08-03-kite-app-design.md`, quella visiva `docs/design/ui-spec.md`, l'inventario dei difetti `docs/notes/2026-09-05-release-audit.md`.

**Goal:** portare Kite (iOS + Apple Watch, backend Supabase) a uno stato pienamente funzionante rispetto alla spec (Must + fase 3 premium) e pubblicabile su App Store, chiudendo i 351 difetti confermati dagli audit del 2026-08-28 e del 2026-09-05; Android a seguire su base sana.

**Architecture:** invariata rispetto alla spec — watch SwiftUI nativa → bridge WatchConnectivity → app Flutter (Riverpod + Drift, offline-first) → Supabase (Postgres con RLS deny-by-default, Storage, Edge Functions `weather`, `coach`, `delete-account`, `verify_purchase`, `push`). Ogni task produce software funzionante e testato da solo; gli epic sono ordinati per rischio decrescente: prima integrità dei dati e affidabilità della registrazione, poi le funzionalità mancanti, poi il premium, infine la release.

**Tech Stack:** Flutter 3.41.7 / Dart 3.11, flutter_riverpod 2.6, drift 2.34, go_router 17, supabase_flutter 2.16, sign_in_with_apple 8, in_app_purchase (StoreKit 2), flutter_localizations + intl, sentry_flutter; SwiftUI watchOS 10+, HealthKit, CoreLocation, CoreMotion, WatchConnectivity; Supabase CLI 2.106 (Postgres 17, Edge Functions Deno), Open-Meteo, DeepSeek.

**Spec:** `docs/superpowers/specs/2026-08-03-kite-app-design.md` (§3 scope, §4 architettura, §7 coach, §8 affidabilità, §9 monetizzazione, §12 rischi).

## Come leggere questo piano

Quattordici epic, da E0 a E13, per un totale di circa 155 task. Ogni task dichiara i difetti che chiude con il loro identificativo: `A<n>` viene dall'audit del 2026-08-28, `N<n>` dalla caccia del 2026-09-05, `C<n>` dal critico di completezza. L'inventario con evidenza, scenario di rottura e fix proposto per ognuno è in `docs/notes/2026-09-05-release-audit.md`.

Gli epic vanno affrontati in ordine, ma le dipendenze vere sono quelle dichiarate task per task nel campo **Interfaces** e nella riga "Ordine e dipendenze" di ogni epic: alcuni task di E6 poggiano su E1 e su E5, E10 poggia su E9 per i testi legali, E13 raccoglie ciò che serve dall'utente. Chi esegue rispetta quelle, non solo la numerazione.

I numeri di riga citati in **Files** sono stati letti sul commit `c54f8ce` più il working tree di agosto. Dopo i primi task slittano: cercare l'ancora di codice citata, non il numero.

## Global Constraints

- **Data honesty:** mai un numero inventato. Senza dato si mostra `—` o un empty state. I mock sono ammessi solo dietro banner ANTEPRIMA finché la feature non è reale.
- **RLS deny-by-default** su ogni tabella; `service_role` solo in Edge Function e tooling locale, mai nel client. Le migration non si modificano dopo il push: sempre un file nuovo `supabase/migrations/<YYYYMMDDHHMMSS>_<nome>.sql`, provato con `tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' -f <file> -c 'rollback'` prima di `tool/db.sh push`, con smoke in `tool/sql/`.
- **Tracking senza login** (spec §8). Sessioni immutabili dopo la pubblicazione: solo metadati via RPC con last-write-wins su `client_updated_at`. Upsert idempotenti, id generati dal client.
- **Free tier Supabase:** tracce gzip su Storage, avatar ≤200 KB, niente video, nessun jsonb illimitato.
- **Coach:** a DeepSeek vanno solo metriche pseudonimizzate, mai dati personali, con opt-in esplicito e disclosure. **IAP nativi** con StoreKit 2 e validazione lato nostro: niente RevenueCat né altri intermediari. Prezzi 34,99 €/anno e 4,99 €/mese. Mai paywall su tracking, storico, community e meteo base.
- **UI:** regole di `docs/design/ui-spec.md` §1.3 e §4 — un solo amber per schermata, tap target ≥48, colori solo da token, numerali tabulari. Da E7 in poi ogni stringa nuova nasce localizzata in ARB `it` ed `en`.
- **Errori:** mai `catch (_)` muto. Sempre `catch (e, st)` con log strutturato e, dove l'utente è coinvolto, uno stato di errore con possibilità di riprovare.
- **Fine di ogni task:** `flutter analyze` senza issue, `flutter test` verde, `swift test` in `ios/KiteWatchCore` se il task tocca la watch, `deno test` se tocca una Edge Function. Commit locale sul branch `feat/release-readiness` con trailer `Co-Authored-By: Claude Opus 5 (1M context) <noreply@anthropic.com>`. Il trailer deve nominare il modello che ha davvero scritto il commit: se l'harness della sessione impone un'attribuzione diversa da quella scritta nei brief, vince l'harness e il brief va aggiornato, non il commit. Nessun push senza richiesta esplicita dell'utente.

## Esecuzione e stato di avanzamento

Il ledger vive in fondo a questo file, nella sezione **Stato di avanzamento**: una riga per task. Chi riprende il lavoro legge il ledger, prende il primo task non spuntato le cui dipendenze sono soddisfatte, lo esegue seguendo i suoi cinque step, verifica, committa e spunta la riga aggiungendo lo sha nello stesso commit.

Modo di lavoro consigliato: un subagente fresco per task, con un revisore avversariale che rilegge il diff prima del commit. I task marcati **[UTENTE]** contengono un passo che solo il titolare degli account può eseguire: il codice compila e i test passano comunque, quindi il task si completa lo stesso e il passo umano resta spuntabile nella sezione dei prerequisiti.

## Note di coordinamento fra epic

Cinque punti in cui due epic toccano la stessa cosa e l'ordine conta:

- **Stato dell'Apple Watch.** Il bridge nativo (canale `kite/watch_status`, `WatchStatus`, `WatchPairing`, `watchStatusProvider`) nasce una volta sola in E3.12. E5.4 e E12.6 lo consumano: se E3.12 è già fatto, E5.4 salta gli step che creerebbero canale e tipi e si limita alla riga del Profilo.
- **Distanza della sessione.** La regola che scarta i segmenti con buchi GPS vale su entrambi i lati: E2 la definisce in Dart, E3.14 la applica alla watch app, e la fixture `test/fixtures/cross/gps_dropout_track.json` è letta da `flutter test` e da `swift test` con lo stesso valore atteso. Chi cambia la soglia da un lato la cambia dall'altro nello stesso commit.
- **Utility condivise fra Edge Function.** `pemToPkcs8` e la firma dei JWT ES256 servono sia a `delete-account` (E9.3, revoca del token Apple) sia a `push` (E10.7, JWT APNs). Le due function hanno moduli `lib.ts` separati: chi esegue il secondo dei due riusa il codice del primo invece di riscriverlo, oppure lo promuove a modulo condiviso sotto `supabase/functions/_shared/`.
- **Altezza dei salti e barometro assente: E3.9 prima di qualsiasi build di release che mostri altezze.** E2.4 è stato eseguito prima di E3.9 (l'ordine dichiarato nell'epic E2 chiedeva il contrario) e ha reso opzionale l'intera catena Dart più `ImuWindow` lato Swift, ma **non** `MotionSample`: in `ios/KiteWatchCore/Sources/KiteWatchCore/SessionRecorder.swift` la quota resta `public let altM: Double` (riga 19) e viene passata non-opzionale a `jumpDetector.add` e a `imuAggregator.add` (righe 203 e 210). La sorgente reale, `ios/KiteWatch/Sensors/MotionProvider.swift`, inizializza `lastAltM = 0` e non distingue "altimetro assente / permesso Movimento negato" da "quota zero": senza barometro ogni campione porta 0,0 m, le finestre portano `baroMinAltM == baroMaxAltM == 0,0` e il refiner fonde uno zero **misurato**. Sullo schermo «barometro assente» diventa indistinguibile da «salto raso terra»: 0,0 m invece di `—`. Il fix è esattamente E3.9 (`MotionSample.altM: Double?`, `SessionSummary.baroAvailable`, `SessionMetrics.jumpsWithoutHeight`), che ha già tutto il lato Dart pronto ad accoglierlo. **Decisione di piano:** nessuna build di release, TestFlight o Ad Hoc che mostri altezze di salto prima che E3.9 sia dentro; E2.5 e E2.6 restano subordinati a E3.9 come già scritto in testa a E2. Finché E3.9 non c'è, lo 0,0 m di un salto senza barometro è un difetto noto e non chiuso, non un numero da fidarsi.
- **Copie letterali di `lib/metrics/error_detector.dart` nei task a valle (E2.7, E2.8, E2.9).** E2.4 ha reso opzionali le quote di finestra: il blocco del touch-down in virata legge ora `w.minAltM` (`double?`) con il filtro sulle finestre senza quota, non `w.baroAltM`. Le copie che E2.7 ed E2.8 portavano erano anteriori e sono state riallineate insieme a questa nota; chi esegue quei task **non** riscrive il blocco a memoria. Due divergenze di E2.4 dal codice letterale del suo brief sono qui **ratificate** e valgono da qui in avanti:
  1. **Stimatore simmetrico del touch-down.** Il brief di E2.4 prescriveva `entryAlt = windows.first.maxAltM ?? windows.first.minAltM!` contro un fondo preso col minimo. Vale invece `minAltM` su entrambi i lati. Motivo: per costruzione `maxAltM >= baroAltM >= minAltM` dentro lo stesso secondo, quindi max in entrata contro min sul fondo somma le due code dell'oscillazione barometrica intra-secondo; con `kTurnTouchdownDropM` = 0,5 m e letture a ~1 Hz basta il rumore per mostrare un touch-down mai avvenuto — un numero inventato, contro il vincolo di data honesty. Min contro min è conservativo: al più perde un touch-down già iniziato nella finestra d'entrata (falso negativo).
  2. **Fixture del salto in `test/fixtures/synth.dart`.** Nel secondo dello stacco la quota di fine secondo è `baroAltM: jumpHeightM`, non `1.5`. `CMAltimeter` consegna a ~1 Hz e il sample-and-hold a 50 Hz tiene l'ultima lettura: dentro quel secondo esistono al più due letture distinte (0,0 a terra e l'apice), e l'ultima è l'apice. Un `1.5` intermedio avrebbe richiesto una terza lettura che l'hardware non produce, e avrebbe fatto passare il test per il motivo sbagliato. `baroMinAltM`/`baroMaxAltM` restano `0.0`/`jumpHeightM`: le attese numeriche dei test a valle non cambiano.

- **Altezze del dev seed e campioni di ui-spec: divergenza ratificata (E2.5).** Da E2.5 l'altezza di un salto non è più la sola stima barometrica: `jump_refiner.dart` la fonde con la stima balistica dell'airtime (`kJumpBallisticWeight` = 0,25) e la limita col tetto di plausibilità. Il dev seed continua a **seminare** i valori campione di ui-spec §3 (8,42 m / 2940 ms, 7,82 m, 6,10 m), come chiede la nota di E5.9, ma il motore ne mostra la versione fusa: **8,42 → 8,96**, **7,82 → 7,94**, **6,10 → 6,06**, e l'etichetta calcolata `NEW PB +0.60 M` diventa `NEW PB +1.03 M`. Aritmetica: `0,25 · ballisticHeightM(2940) + 0,75 · 8,42 = 8,9639`. **Decisione di piano:** vincono gli input (il seed resta fedele a ui-spec), non gli output; le schermate Home §3 2.1, Dettaglio §3 3.1 e Jump replay §3 3.2 in build di debug mostrano quindi numeri diversi dai mockup, e i test a valle (`test/data/session_providers_test.dart`, `test/ui/home_test.dart`, `test/ui/session_detail_test.dart`, `test/ui/jump_replay_test.dart`) asseriscono i valori fusi. L'alternativa scartata era ritarare il seme (`jumpHeightM: 7.6948` perché il motore restituisse 8,42): fedele ai mockup, ma avrebbe seminato un numero che non è quello della spec e reso il seed dipendente dai pesi della fusione. Chi tocca i pesi o il tetto ricalcola quei quattro file; E5.9 rimuove comunque il seed dalla release, quindi la divergenza non arriva mai a un utente.
- **Tetto di plausibilità dell'altezza: base sul volo massimo, non sull'airtime (E2.5, round di review 1).** Il brief di E2.5 prescriveva `kJumpMaxBallisticRatio = 2.0` applicato a `ballisticHeightM(airtimeMs)`. Vale invece **1,5 applicato a `ballisticHeightM(airtimeMs + kJumpFreefallLatencyMaxMs)`** (`kJumpFreefallLatencyMaxMs` = 500, speculare a `WatchThresholds.jumpFreefallWindowMs`). Motivo: `airtimeMs` è il solo tempo di caduta libera (N227) e la latenza spike→freefall, non misurata, vale fino a 500 ms; poiché l'altezza cresce col quadrato del tempo, un tetto sul solo airtime **tronca i salti corti veri** — con `kJumpMinAirtimeMs` = 300 ms e 300 ms di latenza il volo vero dura 600 ms e vale 0,44 m, ma il tetto si fermava a 0,22 m: un numero sotto-riportato, l'errore speculare alla deriva che il tetto deve fermare. Il fattore scende da 2,0 a 1,5 perché l'asimmetria del volo non è più tutta dentro il fattore: la base è già il volo massimo compatibile con la misura, e 1,5 copre l'atterraggio a quota più alta dello stacco (T = 1,3 s con 1,5 m di dislivello → apice 2,89 m contro 2,07 m, fattore 1,39) più il rumore barometrico. Con 800 ms di caduta libera il tetto resta 3,11 m, quindi continua a escludere i 5 m che la fisica non consente. Il tetto (e la fusione) si applicano **anche quando `imu` è vuota**: il ritorno anticipato che restituiva i salti on-device intatti è stato rimosso, perché l'aggregazione IMU fallita è proprio il caso in cui il barometro è meno controllabile.

## Punto di partenza

Branch `feat/release-readiness`, creato da `develop` al commit `c54f8ce`. Il working tree contiene modifiche non committate di agosto: i sette fix dell'audit precedente (background mode e `NSMotionUsageDescription` sul target watch, migrazione Drift v1→v2 resa atomica e idempotente con la sua regressione, permesso `INTERNET` Android, `NSPhotoLibraryUsageDescription`, versione del watch allineata all'host, Home senza fascia spot fittizia) e il tooling di deploy Ad Hoc. Il primo task del piano, E0.1, li rivede e li committa: non ripartire da zero su quei file.

Stato verificato il 2026-09-05: `flutter analyze` senza issue, 360 test verdi, backend Supabase attivo sul progetto `xwjmljzunlhhexthtsuf` con otto migration applicate (la nona, `20260828090000_integrity_hardening.sql`, esiste nel repo ma non è ancora sul database: la applica E0.2).

---

## Gli epic

| Epic | Titolo | Task | Difetti | Sezione |
|---|---|---:|---:|---|
| E0 | Baseline, CI e osservabilità | 9 | 11 | [`E0-baseline.md`](2026-09-04-kite-release-readiness/E0-baseline.md) |
| E1 | Sync, auth e strato dati: correttezza e recupero | 17 | 64 | [`E1-sync-data.md`](2026-09-04-kite-release-readiness/E1-sync-data.md) |
| E2 | Motore metriche: correttezza e onestà delle misure | 9 | 24 | [`E2-metrics.md`](2026-09-04-kite-release-readiness/E2-metrics.md) |
| E3 | Watch app: affidabilità della registrazione | 14 | 39 | [`E3-watch.md`](2026-09-04-kite-release-readiness/E3-watch.md) |
| E4 | Funzionalità Must mancanti (MVP) | 16 | 19 | [`E4-mvp-gaps.md`](2026-09-04-kite-release-readiness/E4-mvp-gaps.md) |
| E5 | Dati finti fuori dalle schermate reali | 10 | 22 | [`E5-data-honesty.md`](2026-09-04-kite-release-readiness/E5-data-honesty.md) |
| E6 | Bug UI, navigazione, accessibilità | 17 | 76 | [`E6-ui-bugs.md`](2026-09-04-kite-release-readiness/E6-ui-bugs.md) |
| E7 | Localizzazione IT + EN | 7 | 12 | [`E7-l10n.md`](2026-09-04-kite-release-readiness/E7-l10n.md) |
| E8 | Backend Postgres, RLS ed edge function meteo | 14 | 37 | [`E8-backend.md`](2026-09-04-kite-release-readiness/E8-backend.md) |
| E9 | Ciclo di vita account, privacy e requisiti legali | 8 | 13 | [`E9-account-privacy.md`](2026-09-04-kite-release-readiness/E9-account-privacy.md) |
| E10 | Fase 3 premium: Coach AI, paywall StoreKit, trend, spot intelligence, alert vento | 15 | 11 | [`E10-premium.md`](2026-09-04-kite-release-readiness/E10-premium.md) |
| E11 | Release engineering e preparazione App Store | 10 | 16 | [`E11-release.md`](2026-09-04-kite-release-readiness/E11-release.md) |
| E12 | Android: base sana per la fase successiva | 6 | 7 | [`E12-android.md`](2026-09-04-kite-release-readiness/E12-android.md) |
| E13 | Protocollo di field test (Watch Ultra) e prerequisiti utente | 3 | 0 | [`E13-field-test.md`](2026-09-04-kite-release-readiness/E13-field-test.md) |

L'obiettivo di ciascun epic, l'ordine interno dei task e le dipendenze verso gli altri epic stanno in testa alla rispettiva sezione.


---

## Prerequisiti [UTENTE]

Azioni che solo il titolare degli account può eseguire. Il codice dei task compila e i test passano anche senza: questi passi sbloccano la verifica sul campo o la pubblicazione. Il dettaglio operativo, con tempi e ordine, è nella sezione E13.

- [ ] **E0.3** (`tool/db.sh` — credenziali fuori da argv, parser `.env`, dump/restore e backup settimanale): per il workflow settimanale di backup: su GitHub → Settings → Secrets and variables → Actions creare i secret `SUPABASE_DB_PASSWORD`, `SUPABASE_ACCESS_TOKEN` (da https://supabase.com/dashboard/account/tokens), `BACKUP_PASSPHRASE` (frase lunga, conservata nel password manager) e le variabili `SUPABASE_PROJECT_REF=xwjmljzunlhhexthtsuf`, `DB_BACKUP_ENABLED=true`. Senza `DB_BACKUP_ENABLED` il job resta saltato (verde), il codice compila e i test passano comunque.
- [ ] **E0.5** (CI (Dart, Swift, Deno, shellcheck), Flutter pinnato, dependabot, upgrade patch): dopo il push del branch, su GitHub → Settings → Branches → aggiungere `CI / flutter`, `CI / swift`, `CI / deno` come required status check per `develop` (facoltativo ma è ciò che rende la CI un gate). Il codice e i test passano anche senza.
- [ ] **E0.8** (Crash reporting Sentry, handler globali, simboli): creare il progetto Flutter su https://sentry.io (free tier), copiare il DSN in `.env` come `SENTRY_DSN=…` e rigenerare `.env.app` (`tool/gen_env_app.sh`). Facoltativo, per gli stack simbolicati nativi: `SENTRY_AUTH_TOKEN`, `SENTRY_ORG`, `SENTRY_PROJECT` in `.env` e `brew install getsentry/tools/sentry-cli`.
- [ ] **E0.9** (Keep-alive Supabase resiliente e runbook di rotazione dei segreti): (a) rotazione: dal dashboard Supabase → Settings → Database → "Reset database password" e aggiornare `SUPABASE_DB_PASSWORD` in `.env`; Settings → API Keys → creare `sb_publishable_…` e `sb_secret_…`, sostituirli in `.env` (`SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`), `tool/gen_env_app.sh`, rebuild, aggiornare la chiave in `supabase-keepalive.yml` e nel workflow n8n, infine disabilitare le legacy JWT keys; (b) keep-alive fuori da GitHub: importare `docs/ops/n8n-supabase-keepalive.json` su l'istanza n8n self-hosted (URL nel file credenziali), attivarlo e impostare un Error Workflow con notifica mail — oppure rendere privato il repo (i workflow schedulati dei repo privati non vengono disabilitati dopo 60 giorni); (c) dopo il push: `gh workflow run supabase-keepalive.yml` e verificare che il run sia verde.
- [ ] **E1.7** (Auth — seam per Apple, sessione in Keychain, env iniettabile, owner dell'onboarding): nessuno per compilare; l'unico test end-to-end di Sign in with Apple resta il field test (E13).
- [ ] **E1.8** (Meteo — fuso dello spot, parsing tollerante, best window rispetto ad "ora", cache viva): dopo il commit, `supabase login` e `supabase functions deploy weather --project-ref <SUPABASE_PROJECT_REF>` per pubblicare il payload nuovo. Nulla in questo task dipende dal deploy per compilare o per passare i test: il client tratta `localTime`/`utcOffsetSeconds`/`tempC` come opzionali e, se il server è ancora quello vecchio, ricade sull'orario UTC + offset assente (comportamento odierno) senza rompersi.
- [ ] **E1.16** (Pull own sessions — lo storico si ripopola dopo reinstall): nessuno per compilare e testare; il `tool/db.sh push` di questa migration richiede le credenziali del progetto Supabase già configurate in locale (le stesse usate da E0.2/E1.4).
- [ ] **E2.1** (Fixture difficili e golden dataset condiviso Dart/Swift): i file `test/fixtures/golden/*.json` sono registrazioni reali di Watch Ultra e nascono solo dal field test (E13). Questo task consegna il formato, i due loader e i test che li consumano; finché la cartella contiene solo `README.md` e `.gitkeep`, i due test golden si dichiarano `skipped` con il motivo, non verdi per finta.
- [ ] **E2.3** (`JumpDetector` — airtime = tempo di volo vero, atterraggi morbidi che chiudono il salto, cap non più a 5 s): i valori numerici nuovi (`jumpMaxAirtimeMs = 10_000`, `jumpSettledBandG = 0.35`, `jumpSettledMs = 300`, `jumpLandingPeakWindowMs = 200`) sono euristiche: la taratura definitiva richiede il golden dataset del field test (E13, task E2.1). Il codice e i test di questo task non dipendono da quella taratura.
- [ ] **E3.13** (`WKBackgroundModes` ripulito e guardia sul plist; Action Button e "riassunto subito" come decisioni datate): validazione dell'archive con Transporter o `xcrun altool --validate-app` prima del primo upload TestFlight (richiede l'account App Store Connect). Il resto del task non dipende da questo passo.
- [ ] **E7.6** (iOS — `InfoPlist.strings` IT/EN, `knownRegions`, `CFBundleLocalizations`): nessuno per compilare; la verifica "App Store elenca Inglese, Italiano" si vede solo dopo l'upload in App Store Connect (E11).
- [ ] **E8.10** (Edge Function `weather` — handler estratto, CORS/metodo, log strutturato): dopo il commit, per portare il nuovo handler in produzione: `supabase login` e `supabase functions deploy weather --project-ref <SUPABASE_PROJECT_REF>`. Nulla in questo task dipende dal deploy per compilare o per passare `deno test`: il comportamento della function per il client resta identico (stesse rotte, stesso payload), cambiano solo struttura, header CORS e log.
- [ ] **E8.13** (Timeout upstream/client e fallback sulla cache stantia invece del 502): `supabase functions deploy weather --project-ref "$SUPABASE_PROJECT_REF"` per attivare timeout e fallback lato server. Il client non dipende dal deploy: `stale`/`fetchedAt` assenti nel payload significano semplicemente `staleMinutes == null`, cioè il comportamento odierno.
- [ ] **E8.14** (Rate limit per utente/IP e pulizia fisica di `weather_cache`): nessuno per il DB (`tool/db.sh` usa il `.env` della repo). Per attivare il limite in produzione serve però il deploy della function: `supabase functions deploy weather --project-ref "$SUPABASE_PROJECT_REF"`, **dopo** `tool/db.sh push` (la function nuova chiama una RPC che deve già esistere; quella vecchia non conosce la RPC, quindi l'ordine inverso romperebbe).
- [ ] **E8.9** (Raggio, indici e FK degli spot + suite pgTAP eseguita in CI su un database vergine): su GitHub → Settings → Branches, aggiungere `CI / db` ai required status check di `develop` (facoltativo: senza, il job gira comunque e si vede rosso nella PR). Nessun segreto nuovo: il job `db` usa solo Docker sul runner, mai il progetto Supabase reale.
- [ ] **E9.1** (Testi legali, pagina statica pubblicabile e costanti URL in app): (a) pubblicare `docs/legal/` — su GitHub Pages basta *Settings → Pages → Source: branch `main`, folder `/docs`*, che espone i file a `https://<utente>.github.io/kite/legal/<file>.html` (è il default scritto in `LegalUrls.baseUrl`); con un dominio proprio, ricompilare con `--dart-define=KITE_LEGAL_BASE_URL=https://…` e aggiornare `DEPLOY.md`. (b) decidere l'indirizzo di contatto: il default nelle pagine e in `LegalUrls.supportEmail` è l'indirizzo del titolare (`corsiero.enzo@gmail.com`); se si preferisce un indirizzo dedicato va sostituito **in entrambi i posti** — il test di questo task fallisce se divergono. Nessuno dei due punti serve per compilare o far passare i test.
- [ ] **E9.3** (Edge Function `delete-account` — Storage, `auth.users` e revoca del token Apple): per la revoca del token Sign in with Apple servono una **chiave privata** e tre identificatori dal Developer Portal (una sola volta):
- [ ] **E10.2** (Edge Function `coach` — proxy DeepSeek con prompt pseudonimizzato, cache e quota): dopo il commit, `supabase functions deploy coach --project-ref <SUPABASE_PROJECT_REF>` (la chiave `DEEPSEEK_API_KEY` è già nei secret del progetto; verificarla con `supabase secrets list`). Nulla in questo task dipende dal deploy per compilare o per passare i test: `deno test` gira solo su `lib.ts`.
- [ ] **E10.11** (schema `entitlements` — fonte di verità server del premium): nessuno per applicare la migration. Perché la catena serva a qualcosa serve poi (E10.15) l'accordo Paid Apps firmato e i prodotti creati in App Store Connect.
- [ ] **E10.12** (Edge Function `verify_purchase` — verifica della firma JWS StoreKit 2): nessuno per il codice e i test. Per il deploy servono i secret del progetto: `supabase secrets set APP_STORE_BUNDLE_ID=com.enzocorsiero.kite APP_STORE_ENVIRONMENT=Sandbox --project-ref $SUPABASE_PROJECT_REF` (in produzione `Production` + `APP_STORE_APP_APPLE_ID=<id numerico dell'app in App Store Connect>`, disponibile solo dopo aver creato la scheda app).
- [ ] **E10.7** (Infrastruttura notifiche — capability APNs, token dispositivo, outbox e Edge Function `push`): 1. Apple Developer portal → Identifiers → `com.enzocorsiero.kite` → abilitare **Push Notifications** e rigenerare i profili (con signing automatico basta aprire una volta Xcode dopo il passo 3).
- [ ] **E10.8** (Alert vento — soglia per spot, job orario e consegna push): dopo il commit:
- [ ] **E10.13** (App Store Server Notifications V2 — rinnovi, scadenze, rimborsi e grace period sull'entitlement): in App Store Connect → *App → General → App Information → App Store Server Notifications*, impostare **Version 2** e incollare in **Production Server URL** e **Sandbox Server URL** lo stesso indirizzo `https://<SUPABASE_PROJECT_REF>.supabase.co/functions/v1/app_store_notifications`. Poi *Request a Test Notification*: il log della function deve mostrare `notificationType=TEST` e la risposta `200 {"status":"ignored"}`. Nulla di questo serve per compilare o far passare i test.
- [ ] **E10.14** (client IAP — acquisto, ripristino acquisti, verifica server e `premiumEntitlementProvider`): nessuno per compilare e far passare i test. Per provare l'acquisto vero servono l'accordo *Paid Applications* firmato in App Store Connect e un *Sandbox Apple Account* (Users and Access → Sandbox → Test Accounts) da usare in *Impostazioni → App Store → Sandbox Account* sul device; è lo stesso prerequisito elencato in E10.15.
- [ ] **E10.15** (paywall reale — prezzi dallo store, ripristino acquisti, link legali, niente ANTEPRIMA): in App Store Connect: (a) firmare l'accordo **Paid Applications** (*Business → Agreements*), senza il quale StoreKit non restituisce alcun prodotto e il paywall mostrerà per sempre "prezzi non disponibili"; (b) creare il gruppo di abbonamento `kite_pro` e i due prodotti auto-renewable `com.enzocorsiero.kite.pro.monthly` (4,99 €, 1 mese) e `com.enzocorsiero.kite.pro.yearly` (34,99 €, 1 anno) con nome, descrizione e screenshot di revisione, **senza alcuna introductory offer** (nessun trial è promesso da nessuna parte nella UI); (c) creare un *Sandbox Apple Account* (*Users and Access → Sandbox*) e usarlo in *Impostazioni → App Store → Account sandbox* sul device di prova. Nulla di questo serve per compilare o far passare i test: sul simulatore i prezzi arrivano da `ios/Kite.storekit` (E10.10).
- [ ] **E11.4** (Firma di release Android con keystore reale (script + istruzioni, keystore fuori dal repo)): eseguire `scripts/android_release_keystore.sh` una volta e **conservare il keystore e le password fuori dal repo, con backup** (password manager + copia offline). Un upload keystore perduto significa non poter più aggiornare l'app su Play Console senza passare dal supporto Google; nessuno script può recuperarlo. La registrazione dell'app su Play Console e l'eventuale adesione a Play App Signing restano azioni sul dashboard.
- [ ] **E11.5** (Provider Apple — `config.toml` allineato, verifica scriptata sul progetto live, procedura dashboard): dashboard Supabase del progetto `xwjmljzunlhhexthtsuf` → *Authentication → Sign In / Providers → Apple* → **Enable Sign in with Apple: ON**, campo *Authorized Client IDs* = `com.enzocorsiero.kite` (il flusso nativo `signInWithIdToken` valida l'`aud` del token contro questa lista; Secret Key / Services ID servono solo al flusso web OAuth, che Kite non usa). È la voce U2 di E13. Nessun file del repo può farlo al posto dell'utente: `supabase/config.toml` configura solo lo stack locale di `supabase start`. Il task resta verde senza: il test è offline e lo script è il modo di verificare quando l'utente avrà agito.
- [ ] **E11.6** (`scripts/lib/deploy_lib.sh` — preflight che guarda scadenza e device dei profili, host privato fuori dal repo): aggiungere al file credenziali (`~/Projects/Personal/ipa-store/credentials/.env`, o quello puntato da `KITE_DEPLOY_ENV`) due righe: `IPA_STORE_URL=…` (l'URL dello store OTA, che esce dal repo con questo task) e `KITE_WATCH_UDID=…` (l'UDID dell'Apple Watch, da Xcode → Window → Devices and Simulators con l'orologio abbinato all'iPhone collegato). Senza `KITE_WATCH_UDID` il preflight si ferma con le istruzioni; niente di ciò che segue dipende da questi valori per compilare o passare i test.
- [ ] **E11.8** (Pipeline TestFlight/App Store — `ExportOptions-AppStore.plist`, gate `analyze`+`test`, simboli caricati): chiave App Store Connect API (App Store Connect → Users and Access → Integrations → App Store Connect API → **+**, ruolo *App Manager*): scaricare il `.p8` (**una sola volta**) in `~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8` e aggiungere `ASC_KEY_ID=…` e `ASC_ISSUER_ID=…` al file credenziali di E11.6. Serve inoltre il record dell'app su App Store Connect (E13, U4): senza, l'upload viene rifiutato con `No suitable application records were found`. Il task compila e passa i test senza nulla di tutto ciò.
- [ ] **E11.10** (`docs/store` — scheda IT/EN, review notes, piano screenshot, checklist pre-submit): (a) creare l'account Apple di prova che le review notes descrivono e conservarne le credenziali nel password manager — **non** nel repo, che è pubblico: in App Store Connect si incollano nei campi *Sign-in required → User name / Password*; (b) registrare il video demo di una sessione watch→iPhone (E13, U10) e caricarlo dove le note lo linkano; (c) compilare App Privacy e la dichiarazione crittografica (E13, U22). Il task compila e passa i test senza nulla di tutto ciò.
- [ ] **E12.1** (Decisione di prodotto sulla sorgente sessioni Android + build onesta): scegliere fra le opzioni A/B/C del documento (una riga in fondo al file: "Decisione: <A|B|C>, <data>"). Il lavoro autonomo **non** attende la scelta: la parte (b) del task vale per tutte e tre le opzioni, perché in nessuna delle tre Android registra sessioni *oggi*.
- [ ] **E12.3** (Sign in with Apple fuori da iOS — `webAuthenticationOptions` o niente bottone): serve solo per far *funzionare* Sign in with Apple su Android (senza, il bottone semplicemente non compare e i test passano lo stesso):
- [ ] **E12.4** (Google Sign-In (spec §4.3) come secondo provider): senza questi passi il bottone Google non compare (i test passano lo stesso, `googleSignInAvailableProvider` è `false`):

---

## Stato di avanzamento

Ledger di esecuzione: chi lavora prende il primo task non spuntato le cui dipendenze sono soddisfatte, lo esegue, verifica, committa e spunta la riga aggiungendo lo sha nello stesso commit.


### E0 — Baseline, CI e osservabilità  ·  [`E0-baseline.md`](2026-09-04-kite-release-readiness/E0-baseline.md)

- [x] E0.1 — Commit del lavoro pendente (fix audit agosto + tooling deploy Ad Hoc) (chiude: A1, A2, A3, A4, A7, A31, A101) · a40c6bc
- [x] E0.2 — Migration di integrità sul DB live + promozione dei CHECK (chiude: N111) · f5053d1
- [x] E0.3 — `tool/db.sh` — credenziali fuori da argv, parser `.env`, dump/restore e backup settimanale **[UTENTE]** (chiude: N110, N195) · 5e38fa8
- [x] E0.4 — Analyzer stretto (strict-casts/inference/raw-types, unawaited/discarded futures) (chiude: N17) · 9822f20
- [x] E0.5 — CI (Dart, Swift, Deno, shellcheck), Flutter pinnato, dependabot, upgrade patch **[UTENTE]** (chiude: A85, N202, N203) · 8f23804
- [x] E0.6 — Guard sulle build release senza backend e copy onesta nel login sheet (chiude: A46) · f7a6143
- [x] E0.7 — `KiteLog` e fine dei `catch (_)` muti (chiude: N191) · 410064e
- [x] E0.8 — Crash reporting Sentry, handler globali, simboli **[UTENTE]** (chiude: —) · 5f0fd46
- [x] E0.9 — Keep-alive Supabase resiliente e runbook di rotazione dei segreti **[UTENTE]** (chiude: N196, N192) · 9394668

### E1 — Sync, auth e strato dati: correttezza e recupero  ·  [`E1-sync-data.md`](2026-09-04-kite-release-readiness/E1-sync-data.md)

- [x] E1.1 — Schema Drift v3 e igiene delle migrazioni (chiude: N115, N116, N8) · d577896
- [x] E1.2 — SessionDao proiettato, parser metriche versionato, clock dell'app (chiude: A39, N261, N267, A40, A41, C4) · e96cba3
- [x] E1.3 — Ingest fuori dall'isolate UI e traccia compatta (chiude: A42, N262) · eded0fa
- [x] E1.4 — SupabaseSyncApi — classificazione errori, RPC `publish_session` atomica, limiti metriche (chiude: A43, N143, N100, N114, N149, N150) · d31a066
- [x] E1.5 — SyncService — ripresa dopo 401, dead-letter, owner, scheduler dei retry, gzip fuori isolate (chiude: A12, A44, N142, N144, A93, N13, N14) · df5df88
- [x] E1.6 — Session Detail — stato sync `failed` con Riprova e widget test del flusso di pubblicazione (chiude: N3) · 2b3707c
- [x] E1.7 — Auth — seam per Apple, sessione in Keychain, env iniettabile, owner dell'onboarding **[UTENTE]** (chiude: N10, N147, N18, N146) · 39124a0
- [x] E1.8 — Meteo — fuso dello spot, parsing tollerante, best window rispetto ad "ora", cache viva **[UTENTE]** (chiude: A10, A11, A90, A38, A45, N305) · 01a029b
- [x] E1.9 — Spot — provider `autoDispose`, errori veri in UI, una sola lettura della riga (chiude: A9, A89, N265) · ad757ec
- [x] E1.10 — Spot risolto all'ingest, condizioni meteo per sessione, `SessionDao.updateAnnotations` (chiude: A13, N45, N88) · ddc5a5e
- [x] E1.11 — Feed — refresh non distruttivo, recupero dagli errori, contatori allineati, sessioni private fuori dal feed (chiude: A8, A35, A88, A34, N2, N325, C0) · 383637b
- [x] E1.12 — Post aperto — realtime testabile e in-place, `invalidate` sicure, blocco coerente (chiude: A33, N11, N297, N258, N121) · 93a93b8
- [x] E1.13 — Profilo — errori onesti, contatore FOLLOWING del follower, round trip paralleli, family autoDispose (chiude: N310, A37, N264, N260) · 4af8070
- [x] E1.14 — Leaderboard — selettore sport reale, scope spot cablato, invalidazione (chiude: A36, N259) · 8baa29d
- [x] E1.15 — Commenti paginati e avatar reali in feed, post, commenti e classifica (chiude: N257, N67, N270) · eadbfb6
- [x] E1.16 — Pull own sessions — lo storico si ripopola dopo reinstall **[UTENTE]** (chiude: N141) · 4074383
- [x] E1.17 — Contract test delle Supabase*Api — le stringhe PostgREST finalmente verificate (chiude: N0) · 9c21f7f

### E2 — Motore metriche: correttezza e onestà delle misure  ·  [`E2-metrics.md`](2026-09-04-kite-release-readiness/E2-metrics.md)

- [x] E2.1 — Fixture difficili e golden dataset condiviso Dart/Swift **[UTENTE]** (chiude: N233) · c24bade
- [x] E2.2 — Traccia pulita — accuratezza ignota, spike ai bordi, distanza e tempo solo dove il rider si è mosso davvero (chiude: A48, A49, A53, A54) · a7fcd3c
- [x] E2.3 — `JumpDetector` — airtime = tempo di volo vero, atterraggi morbidi che chiudono il salto, cap non più a 5 s **[UTENTE]** (chiude: N227, N228, N229) · 3a39019
- [x] E2.4 — Quota per finestra con min e max, baseline pre-stacco e finestra di atterraggio calcolate per sovrapposizione (chiude: N219, N315, N218, A51) · 6f5a81d
- [x] E2.5 — Altezza salto fusa con un termine indipendente dal barometro e limitata dalla fisica, con sanity check GPS (chiude: N220) · bc48cb4
- [x] E2.6 — Manovre solo dove il rider si muove; foil solo dove l'IMU ha misurato (chiude: A14, A52, N224, A50, N319) · 3c006e1
- [x] E2.7 — Vento reale come sorgente di tack/gybe, con fallback onesto (chiude: N222) · a16e9fa
- [x] E2.8 — VMG/angolo al vento come metrica persistita e mostrata; issue di bolina e touch-down oneste (chiude: N223, N225, N226) · fb50463
- [x] E2.9 — Nota di tolleranza derivata dai parametri reali; motore metriche in una passata sola (chiude: N221, N266) · 83e9b6d

### E3 — Watch app: affidabilità della registrazione  ·  [`E3-watch.md`](2026-09-04-kite-release-readiness/E3-watch.md)

- [x] E3.1 — LocationSampleMapper — fix GPS scartati, batch completo, speed invalida derivata (chiude: A5, A30, N232) · c129250
- [x] E3.2 — WorkoutController — errore HealthKit propagato, recovery post-crash, builder catturato (chiude: A6, N151, N169) · ac33222
- [x] E3.3 — Permessi Posizione/HealthKit prima di registrare, errori di avvio visibili (chiude: N55, N156, N307) · a44fb4f
- [x] E3.4 — SessionRecovery nel package — sweep esclusiva dalla sessione viva, flush con rollback (chiude: A29, N230) · a61e199
- [x] E3.5 — IdleDetector — auto-stop con conferma al polso, Stop manuale a due passi (chiude: N36, N168) · ce8d472
- [x] E3.6 — Scarta sessioni vuote/brevi, stop asincrono con stato "salvataggio" (chiude: N167, N231, N268) · 9e04047
- [x] E3.7 — LiveSnapshot — timer indipendente dal GPS, stato GPS/water lock, haptic al salto, durata con ore (chiude: N157, N158, N59, N164) · 16b6b85
- [x] E3.8 — Tap target 56 pt, sport ricordato, altezze etichettate come stima, stato di sync visibile (chiude: N163, N172, N236, N166) · 2c50d92
- [x] E3.9 — Campionamento adattivo sotto soglia di velocità e altimetro assente senza altezze inventate (chiude: N152, N317) · eb4e850
- [x] E3.10 — WatchInbox — quarantena dei payload irrecuperabili, ack serializzato, drain su scene e handshake `ready` (chiude: A32, A87, N4, N154, N155) · d3ac755
- [x] E3.11 — Backoff dei trasferimenti, esito del transfer loggato, target `KiteWatchTests` (chiude: N160, N161, N5) · e0a68ea
- [x] E3.12 — Stato reale dell'Apple Watch — canale `kite/watch_status`, provider Dart, Home a tre rami (chiude: C1) · 5e4fdc4
- [x] E3.13 — `WKBackgroundModes` ripulito e guardia sul plist; Action Button e "riassunto subito" come decisioni datate **[UTENTE]** (chiude: N118, N57, N62) · 1415124
- [x] E3.14 — DistanceAccumulator — distanza del watch uguale a quella dell'iPhone, gap GPS scartati (chiude: N165) · 5eb6c60

### E4 — Funzionalità Must mancanti (MVP)  ·  [`E4-mvp-gaps.md`](2026-09-04-kite-release-readiness/E4-mvp-gaps.md)

- [x] E4.1 — Logout dal profilo (`signOutAction` + sheet account) (chiude: A18) · 4852e9b
- [x] E4.2 — Impostazioni identità modificabili (sport, livello, home spot, privacy default) + CTA home spot in Home (chiude: A17, A75, N84) · 6a3b3c9
- [x] E4.3 — Righe settings oneste + unità di misura reali (chiude: A73) · 41b3991
- [x] E4.4 — Quiver — editor gear (crea/modifica/elimina) dietro `+` e `+ ADD GEAR` (chiude: A64) · f60aa7d
- [x] E4.5 — Diario sessione — note, feeling, gear collegato (`SessionDao.updateMeta`, `saveSessionMeta`) (chiude: A16) · 956a089
- [x] E4.6 — Visibilità modificabile dopo la pubblicazione + dedup outbox (chiude: A20) · 7d45f20
- [x] E4.7 — "Rimuovi dalla community" — kind outbox `delete_session_remote` · 455ed74 (chiude: A22)
- [x] E4.8 — Cancellazione sessione locale (dettaglio + swipe in History) (chiude: N65) · c0f5aba
- [x] E4.9 — Payload grezzo persistito (schema Drift v3) + `SessionRepository.reanalyze` (chiude: N235) · 2d26a04
- [x] E4.10 — Sheet "Modifica traccia" (crop con anteprima e ricalcolo) (chiude: N37) · 19a37a0
- [x] E4.11 — Export GPX + JSON (share sheet) da Profilo e da singola sessione (chiude: N240) · f20915c
- [x] E4.12 — Filtri feed reali — ALL / SPOT / FOLLOWING (chiude: A60) · d150f06
- [x] E4.13 — Leaderboard — selettore spot reale (`CHANGE ›`) (chiude: A102) · 2e478a9
- [x] E4.14 — Utenti bloccati — lista e sblocco (chiude: A56) · 6640f90
- [x] E4.15 — Ricerca rider + liste follower/following (chiude: N53) · 8a0c520
- [x] E4.16 — Onboarding step 4 onesto — permessi richiesti dal Watch, niente toggle decorativi (chiude: A70, N242) · 6ec8444
- [x] E4.17 — Debito (da E4.2): onboarding step 3 e `SpotPickerSheet` con una sola UI di ricerca spot (dopo E4.13) · d745025
- [x] E4.18 — Debito (da E4.4): superficie utente per una scrittura di sync che non passa — tre kind parcheggiati (`delete_gear`, `delete_session_remote`, `update_session_meta` da E8.1) e sessioni `failed` fuori dal Session Detail (chiude: nessun difetto numerato) · 7b69064

### E5 — Dati finti fuori dalle schermate reali  ·  [`E5-data-honesty.md`](2026-09-04-kite-release-readiness/E5-data-honesty.md)

- [x] E5.1 — Abbonamento e paywall — mock onesti dietro ANTEPRIMA (chiude: A19, C3) · 96a3e59
- [x] E5.2 — Home — saluto, nome rider, card ultima sessione onesta, loading state (Home e History) (chiude: A66, A67, A100, N182) · 111d407
- [x] E5.3 — Profilo — home spot reale, riga account, footer versione (chiude: A74, N85, N173) · 348eda5
- [x] E5.4 — Stato reale dell'Apple Watch nel Profilo (chiude: A103) · 098948b
- [x] E5.5 — Spot e meteo — tab giorno reali, "forecast" non "now" (chiude: A24, N183) · 9c0076b
- [x] E5.6 — Feed e post detail — via i disegni trascritti dal mockup (chiude: A58, A61, N179) · 45d056f
- [x] E5.7 — Sessione, replay e History — glifi e toggle coerenti con il dato (chiude: N87, N178, N180) · 0cec197
- [x] E5.8 — Modello del Watch nel payload e nell'header sessione (chiude: N181) · e7f478d
- [x] E5.9 — Seed di sviluppo isolato dalla release (chiude: N177) · 7cec1fd
- [x] E5.10 — Copy onesta — livello in onboarding e insight Gear (chiude: N74, N187) · efbe75f

### E6 — Bug UI, navigazione, accessibilità  ·  [`E6-ui-bugs.md`](2026-09-04-kite-release-readiness/E6-ui-bugs.md)

- [x] E6.1 — Harness di test telefono/a11y + `clockProvider` (chiude: N7, N295, N12) · f9bdcec
- [x] E6.2 — Token di contrasto WCAG (light e dark) + `onSignal` (chiude: A94, N273, N274, N292) · 270b180
- [x] E6.3 — Text scaling — clamp globale, header flessibili, floor 9px (chiude: N278, N275, N280) · ef8e1ce
- [x] E6.4 — Router — parsing sicuro, error screen, `go` dal Feed, PopScope onboarding, lock portrait (chiude: A15, A108, N16, N75, N132, N216) · 7fedc34
- [x] E6.5 — LoginSheet — richiesta in volo non scartabile, riconciliazione auth, guard mounted (chiude: A55, A95, A96) · 1f0c9a4
- [x] E6.6 — Feed — pagine bloccate, errore "Carica altri", send-it reale, lista lazy (chiude: A57, A59, A98, N256) · 352dffb
- [x] E6.7 — Post detail — composer sopra la tastiera, errori e stati dei commenti, reacted; auto-scroll chat Coach (chiude: N320, A62, A63, N82, N322, A97) · 068f8c0
- [x] E6.8 — Post detail — header/commenti robusti, affordance oneste, mini profilo dai commenti (chiude: N66, N80, N81, N79, N277, N293) · 12d63c1
- [x] E6.9 — Leaderboard — stati loading/errore/vuoto, "non sei in classifica", righe tappabili, valori con unità (chiude: A68, N77, N78, N314) · 6449f34
- [x] E6.10 — Session detail — sheet salti scrollabile, publish onesto, righe senza overflow, mappa che non si ridipinge (chiude: A21, A23, N89, A77, A107, N254) · 5c460e4
- [x] E6.11 — Jump replay — trasporto onesto (play/pausa, rate, share), stati con uscita, numerale e slider accessibili, Reduce Motion, tick senza rebuild globale (chiude: A104, A105, A106, N70, N279, N289, N283, N255) · dcb959b
- [x] E6.12 — History — lista pigra a slivers, finestra SEASON senza overflow di mese, righe senza salti leggibili (chiude: A65, A99, N288) · 6c756fc
- [x] E6.13 — Home, Spot e Gear — meteo in caricamento, ore oneste, affordance morte rimosse, quiver senza empty state prematuro (chiude: N71, N189, N312, N294, N311) · 758738c
- [x] E6.14 — Profilo — identità con stati reali, foglio Modifica che si aggiorna, avatar limitato e compresso fuori dalla UI, campi etichettati (chiude: A71, A72, N301, N285) · 5888f10
- [x] E6.15 — · ce97648 Onboarding step 3 — la selezione muore con la query, SKIP scarta davvero, ricerca in corso visibile (chiude: A69, N113, N306)
- [x] E6.16 — Controlli condivisi — toggle, chip, segmenti, card e step indicator parlanti e toccabili (chiude: N271, N276, N284, N286) · 361257b
- [x] E6.17 — A11y trasversale — intestazioni navigabili, glifi parlanti, grafici con riassunto, label non duplicate (chiude: N272, N281, N282, N287) · 7c035da

### E7 — Localizzazione IT + EN  ·  [`E7-l10n.md`](2026-09-04-kite-release-readiness/E7-l10n.md)

- [x] E7.1 — Fondazione l10n — flutter_localizations, ARB it/en, `localeProvider`, selettore Lingua, harness di test (chiude: N19) · 6d243ce
- [x] E7.2 — Formati data/ora/numero via intl (`KiteFormat`) (chiude: N26, N27; N20 solo per mesi e date — il residuo "giorni della settimana" (`kWeekdayAbbrevs`/`dayTabLabels`) è in E7.4, N20 si spunta lì) · 17259bc
- [x] E7.3 — Data layer senza copy — codici errore tipizzati e timestamp nei modelli community (chiude: N23, N21) · 40671ce
- [x] E7.4 — Plurali ICU, label enum, Semantics e tab giorno localizzate (chiude: N22, N28, N29, N20 residuo) · 5a148d7
- [x] E7.5 — Estrazione delle stringhe restanti in ARB e guardia anti-hardcoded (chiude: A47) · f19da33
- [x] E7.6 — iOS — `InfoPlist.strings` IT/EN, `knownRegions`, `CFBundleLocalizations` **[UTENTE]** (chiude: N24) · 084c0fd
- [x] E7.7 — Watch app — `Localizable.xcstrings` IT/EN nelle tre view SwiftUI (chiude: N25) · 0281dcf

### E8 — Backend Postgres, RLS ed edge function meteo  ·  [`E8-backend.md`](2026-09-04-kite-release-readiness/E8-backend.md)

- [x] E8.1 — `sessions` — plausibilità temporale, limiti jsonb, condizioni reali e LWW con esito (chiude: N96, A112, N108, N148) · 913bf8b
- [x] E8.2 — `spot_groups` — un solo gruppo per spot e creatore cancellabile (chiude: A27, A82) · 3a5d7d5
- [x] E8.10 — Edge Function `weather` — handler estratto, CORS/metodo, log strutturato **[UTENTE]** (chiude: N6, N105, N207) · 5671d57
- [x] E8.11 — `mapOpenMeteoResponse` — validazione strutturale del payload upstream e coordinate arrotondate (chiude: A81, N251) · 9f7b77a
- [x] E8.12 — Fuso dello spot DST-aware — offset ricalcolato per ogni riga, non uno scalare per 72 ore (chiude: A109) · 099461d
- [x] E8.13 — Timeout upstream/client e fallback sulla cache stantia invece del 502 **[UTENTE]** (chiude: A79, A80) · b9508de
- [x] E8.14 — Rate limit per utente/IP e pulizia fisica di `weather_cache` **[UTENTE]** (chiude: A78, N104) · 07643f0
- [x] E8.3 — `integrity_hardening` ri-applicabile e smoke che copre davvero i suoi vincoli (chiude: N122, N102) · 1709772
- [x] E8.4 — Classifica — valori non finiti scartati, enum validati, blocchi rispettati (chiude: A25, N330) · 2ca5b73
- [x] E8.5 — Follow e commenti — grafo non più esportabile, follower rimovibile, DELETE consegnate in realtime (chiude: N249, A26, N109) · f16f981
- [x] E8.5b — RPC follow_followers e follow_following — paginate, bloccati esclusi (chiude: —) · 74bf555
- [x] E8.6 — `profiles` — home spot fuori dalla portata di anon, domini validati, avatar rimovibile (chiude: N239, N97, N252) · 47454b4
- [x] E8.7 — Follower visibili al guest, moderazione a parola intera (IT+EN), report deduplicati e leaderboard che rispetta la visibilità corrente (chiude: A83, A84, N30, A113, N329) · 8f38d92
- [x] E8.8 — Bucket Storage con limiti veri (dimensione, mime, nome) e traccia leggibile da chi può vedere la sessione (chiude: N98, N44) · 36a2926
- [x] E8.9 — Raggio, indici e FK degli spot + suite pgTAP eseguita in CI su un database vergine **[UTENTE]** (chiude: A110, A111, N103, N1) · fd16f0f

### E9 — Ciclo di vita account, privacy e requisiti legali  ·  [`E9-account-privacy.md`](2026-09-04-kite-release-readiness/E9-account-privacy.md)

- [x] E9.1 — Testi legali, pagina statica pubblicabile e costanti URL in app **[UTENTE]** (chiude: C2) · df6f432
- [x] E9.2 — Migration `account_privacy` — retention e accesso alle segnalazioni, FK che bloccava la cancellazione, colonne di consenso (chiude: N248) · 08237ef
- [x] E9.3 — Edge Function `delete-account` — Storage, `auth.users` e revoca del token Apple **[UTENTE]** (chiude: N93) · 4721d56
- [x] E9.4 — "Elimina account" nel Profilo — conferma digitata, stato in volo, pulizia locale, comportamento offline (chiude: N140, N237) · 45a0edd
- [x] E9.5 — Privacy, termini e supporto raggiungibili dall'app (chiude: A76, N63) · 8756ba8
- [x] E9.6 — Consenso, età minima e trasparenza su ciò che l'onboarding rende pubblico (chiude: N243, N247) · dcbaa5d
- [x] E9.7 — L'avatar pubblico non porta più con sé EXIF e GPS della foto originale (chiude: N238) · 69acb5b
- [x] E9.8 — Il bundle iOS dichiara il vero — `PrivacyInfo.xcprivacy`, export compliance, purpose string HealthKit (chiude: N134, N60, N241) · 07ee0f2

### E10 — Fase 3 premium: Coach AI, paywall StoreKit, trend, spot intelligence, alert vento  ·  [`E10-premium.md`](2026-09-04-kite-release-readiness/E10-premium.md)

- [x] E10.1 — Schema Coach — cache insight, quota giornaliera, consenso esplicito (chiude: N94) · d8237e7
- [x] E10.2 — Edge Function `coach` — proxy DeepSeek con prompt pseudonimizzato, cache e quota **[UTENTE]** (chiude: N40) · 40d12d2
- [x] E10.3 — Consenso esplicito al Coach + strato dati client (disclosure DeepSeek/Cina) (chiude: N253) · cde5bff
- [x] E10.10 — `in_app_purchase` (StoreKit 2), contratto `IapStore` e catalogo prodotti (chiude: —) · 30e72b2
- [x] E10.11 — schema `entitlements` — fonte di verità server del premium **[UTENTE]** (chiude: N95) · 7fea327
- [x] E10.12 — Edge Function `verify_purchase` — verifica della firma JWS StoreKit 2 **[UTENTE]** (chiude: —) · 64002cd
- [x] E10.4 — · 439e58f Coach reale — insight dal backend, stati onesti, badge PRO solo con entitlement (chiude: N175)
- [x] E10.5 — Trend avanzati dentro History — metriche, medie mobili, breakdown per spot, timeline dei PB (chiude: N50) · 122f956
- [x] E10.6 — Spot intelligence — RPC `spot_stats`/`spot_sessions_today` con soglia di privacy, sezione premium su Spot (chiude: N51) · ea2a199
- [x] E10.7 — Infrastruttura notifiche — capability APNs, token dispositivo, outbox e Edge Function `push` **[UTENTE]** (chiude: N47) · 46a724f
- [x] E10.8 — Alert vento — soglia per spot, job orario e consegna push **[UTENTE]** (chiude: N49) · 8b91070
- [x] E10.9 — Gruppi spot — decisione di rinvio documentata e UI allineata a ciò che esiste (chiude: N52) · 1d0c8e9
- [x] E10.0-infra — · f3a9da1
- [x] E10.13 — App Store Server Notifications V2 — rinnovi, scadenze, rimborzi e grace period sull'entitlement **[UTENTE]** (chiude: —) · 9c0df61
- [x] E10.14 — client IAP — acquisto, ripristino acquisti, verifica server e `premiumEntitlementProvider` **[UTENTE]** (chiude: —) · 07706f2
- [x] E10.15 — paywall reale — prezzi dallo store, ripristino acquisti, link legali, niente ANTEPRIMA **[UTENTE]** (chiude: N128) · 2146e64

### E11 — Release engineering e preparazione App Store  ·  [`E11-release.md`](2026-09-04-kite-release-readiness/E11-release.md)

- [x] E11.1 — iPhone-only — `TARGETED_DEVICE_FAMILY = 1` e orientazioni iPad rimosse (chiude: N131) · b6d7d2f
- [x] E11.2 — Marchio Kite vettoriale e generatore delle icone (iOS, watchOS, Android) (chiude: N33, N212) · 9b3e697
- [x] E11.3 — Launch screen e splash coerenti col tema (iOS + Android 12+) (chiude: N135) · 2fdcca5
- [x] E11.4 — Firma di release Android con keystore reale (script + istruzioni, keystore fuori dal repo) **[UTENTE]** (chiude: A28, A86) · bb001c8
- [x] E11.5 — Provider Apple — `config.toml` allineato, verifica scriptata sul progetto live, procedura dashboard **[UTENTE]** (chiude: N130) · bfb5ec5
- [x] E11.6 — `scripts/lib/deploy_lib.sh` — preflight che guarda scadenza e device dei profili, host privato fuori dal repo **[UTENTE]** (chiude: N123, N205, N206) · ff4a3e3
- [x] E11.7 — Credenziali senza heredoc, bump del build number onesto, commit del bump path-limited (chiude: N119, N120, N204) · 30cccbb
- [x] E11.8 — Pipeline TestFlight/App Store — `ExportOptions-AppStore.plist`, gate `analyze`+`test`, simboli caricati **[UTENTE]** (chiude: N197) · 57cf935
- [x] E11.9 — `tool/add_watch_target.rb` riallineato al pbxproj (sorgenti ricorsive, Assets, team, motion) (chiude: N117) · 3f41be0
- [x] E11.10 — `docs/store` — scheda IT/EN, review notes, piano screenshot, checklist pre-submit **[UTENTE]** (chiude: N136) · 67ca4c8

### E12 — Android: base sana per la fase successiva  ·  [`E12-android.md`](2026-09-04-kite-release-readiness/E12-android.md)

- [x] E12.1 — Decisione di prodotto sulla sorgente sessioni Android + build onesta **[UTENTE]** (chiude: N209) · 2263be0
- [x] E12.2 · 6abc1e4 — Il nome che Apple restituisce una volta sola viene davvero usato (chiude: A91)
- [x] E12.3 — Sign in with Apple fuori da iOS — `webAuthenticationOptions` o niente bottone **[UTENTE]** (chiude: A92) · 721b5d4
- [x] E12.4 — Google Sign-In (spec §4.3) come secondo provider **[UTENTE]** (chiude: N46) · 6938e52
- [x] E12.5 — Nome dell'app Android e Auto Backup che oggi manda il refresh token su Google Drive (chiude: N213, N215) · 2d0fef5
- [x] E12.6 — La build Android non promette Apple Health, un Apple Watch e un tracking che non ha (chiude: N214) · 27d7449

### E13 — Protocollo di field test (Watch Ultra) e prerequisiti utente  ·  [`E13-field-test.md`](2026-09-04-kite-release-readiness/E13-field-test.md)

- [x] E13.1 — Elenco dei prerequisiti utente (`docs/notes/prerequisiti-utente.md`) + checker di copertura (chiude: N130, C2, A76, N33, N212, N136, N93, N140, N237, N128) · aa254e4
- [x] E13.2 — Protocollo di field test — scenari watch F1-F8 + checker della struttura (chiude: A5, A6, A29, A30, A32, A87, N36, N151, N152, N154, N155, N156, N157, N167, N168, N169, N177, N230, N231, N232, N268, N317) · 86241f6
- [x] E13.3 — Scenari account, backend e premium F9-F14 (chiude: N130, N143, A12, N141, N142, N100, N93, N140, N237, A82, A18, A33, N128, C0) · 9337301
