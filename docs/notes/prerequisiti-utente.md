# Prerequisiti utente — azioni che solo il founder può fare

Elenco completo e ordinato di tutto ciò che il lavoro autonomo **non** può eseguire: account, portali, chiavi, hosting, dashboard, hardware. Nessun task del piano dipende da queste voci per compilare o per passare i test — ma senza di esse l'app non si autentica, non si pubblica e non si vende.

Ordine: prima ciò che è urgente (segreti compromessi), poi ciò che ha tempi di attesa lunghi e non dipende da noi (accordi Apple, verifiche), poi ciò che serve al field test, poi le integrazioni, infine Android. Il blocco F raccoglie le voci emerse durante l'esecuzione degli epic: sta in fondo perché gli id sono stabili e già citati altrove, non perché sia meno urgente — ogni voce dice dove si colloca davvero.

Convenzioni: ogni voce ha un id stabile `U<n>` citabile dal piano; `Task del piano` elenca i task (o gli epic) che la voce sblocca; `Fatto` si spunta a mano (`[ ]` → `[x]`) man mano. Il checker `test/docs/user_prereqs_test.dart` verifica che ogni riga della sezione `## Prerequisiti [UTENTE]` del piano assemblato abbia qui una voce corrispondente, e che i task citati esistano davvero.

Coordinate ricorrenti: bundle id `com.enzocorsiero.kite`, watch `com.enzocorsiero.kite.watchkitapp`, Apple Team `25T7KR6CEZ`, progetto Supabase `xwjmljzunlhhexthtsuf` (region eu-west-1). Il repo è pubblico: URL dello store OTA, credenziali e chiavi private non entrano in nessun file versionato, vivono nel file credenziali (`~/Projects/Personal/ipa-store/credentials/.env`, o il percorso in `KITE_DEPLOY_ENV`), in `.env` o nei secret del progetto.

---

## Blocco A — Subito (sicurezza)

### U1 — Rotazione dei segreti esposti in chat il 2026-08-04

- **Dove:** dashboard Supabase → Settings → Database → *Reset database password*; Settings → API Keys → nuove chiavi `sb_publishable_…` e `sb_secret_…`, poi *disable legacy JWT keys*; https://platform.deepseek.com → API keys → revoca e ricrea `DEEPSEEK_API_KEY`.
- **Serve prima:** accesso al dashboard Supabase e a DeepSeek, password manager per conservare i nuovi valori, `.env` locale scrivibile, `tool/gen_env_app.sh` funzionante.
- **Tempo:** ~45 min, più ~15 min di rebuild e reinstallazione delle build già distribuite.
- **Sblocca:** nulla tecnicamente — ma finché non è fatta, `SUPABASE_DB_PASSWORD`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY` e `DEEPSEEK_API_KEY` sono da considerare pubbliche: sono transitate in chiaro nella conversazione del piano fase 2 del 2026-08-04. Con la `service_role` in mano, chiunque legge e scrive qualunque riga ignorando RLS.
- **Dettaglio operativo:** la procedura con l'ordine obbligato è in `docs/notes/secrets-rotation.md`, che va aggiornato in fondo con data ed esito. In sintesi: `.env` → `tool/gen_env_app.sh` → rebuild e redistribuzione dell'IPA Ad Hoc (le build vecchie restano con la chiave revocata e smettono di funzionare: è voluto) → secret `SUPABASE_ANON_KEY` nel workflow `supabase-keepalive.yml` → credenziali del workflow n8n → secret Supabase della Edge Function (`supabase secrets set DEEPSEEK_API_KEY=…`). Solo alla fine disabilitare le legacy JWT keys. Subito dopo la nuova password: `tool/db.sh psql -Atc 'select 1'` (vedi U24).
- **Task del piano:** E0.9
- **Fatto:** [ ]

### U2 — Abilitare il provider Apple sul progetto Supabase live

- **Dove:** dashboard Supabase → Authentication → Sign In / Providers → Apple → *Enable*, campo *Authorized Client IDs* = `com.enzocorsiero.kite`.
- **Serve prima:** l'App ID `com.enzocorsiero.kite` con capability *Sign in with Apple* attiva sul Developer Portal (già a posto secondo `DEPLOY.md`).
- **Tempo:** ~20 min.
- **Sblocca:** difetto `N130`. Senza questa voce il login Apple fallisce sul dispositivo reale con `Unsupported provider: provider is not enabled`, e con esso cadono feed, publish, leaderboard, profilo: `supabase/config.toml` è solo la configurazione dello stack locale e non tocca il progetto live. Verifica dopo l'attivazione: `./scripts/check_apple_provider.sh` (E11.5). Scenario di field test **F9**.
- **Task del piano:** E11.5, E1.7, E9
- **Fatto:** [ ]

---

## Blocco B — Da avviare entro la prima settimana (tempi di attesa non nostri)

### U3 — Accordo Paid Applications in App Store Connect (dati bancari e fiscali)

- **Dove:** https://appstoreconnect.apple.com → Business → Agreements, Tax and Banking.
- **Serve prima:** partita IVA o codice fiscale, IBAN, modulistica fiscale USA (W-8BEN) compilata.
- **Tempo:** ~1 h di compilazione, poi **da 1 a 10 giorni lavorativi** di verifica Apple.
- **Sblocca:** la creazione dei prodotti in-app (U12): finché l'accordo non è *Active*, App Store Connect non permette di creare abbonamenti e StoreKit non restituisce alcun prodotto, quindi il paywall di E10 mostrerebbe per sempre "prezzi non disponibili". È la voce con il lead time più lungo dell'intero elenco: va avviata per prima anche se il paywall arriverà per ultimo.
- **Task del piano:** E10
- **Fatto:** [ ]

### U4 — Record dell'app in App Store Connect

- **Dove:** App Store Connect → Apps → **+** → New App: piattaforma iOS, bundle id `com.enzocorsiero.kite`, SKU `kite-ios`, lingua principale Italiano.
- **Serve prima:** l'App ID registrato sul Developer Portal e un nome app disponibile (verificarne la disponibilità prima: il nome viene riservato alla creazione).
- **Tempo:** ~30 min.
- **Sblocca:** upload TestFlight (senza record, `altool` rifiuta con `No suitable application records were found`), App Privacy nutrition labels, prodotti in-app, metadata di E11. Qui nasce anche l'**id numerico** dell'app, che serve a U25. Scenario **F14**.
- **Task del piano:** E11
- **Fatto:** [ ]

### U5 — Pubblicazione di privacy policy, termini e pagina di supporto

- **Dove:** GitHub → Settings → Pages → *Source: branch `main`, folder `/docs`*. Le tre pagine sono già scritte e committate da E9.1 in `docs/legal/` e diventano `https://enzocorsiero.github.io/kite/legal/privacy.html`, `.../terms.html`, `.../support.html` — gli stessi URL che `lib/config/legal_urls.dart` compila nel binario.
- **Serve prima:** che `docs/legal/` sia arrivato su `main` (il branch di lavoro è `develop`). Due vincoli di quella configurazione, verificati da `test/legal/legal_docs_test.dart`: ogni cartella nuova sotto `docs/` che non sia `legal/` va aggiunta all'`exclude` di `docs/_config.yml`, e non va creato `docs/.nojekyll` (disattiverebbe l'`exclude` ripubblicando note interne e piani). Va inoltre deciso l'indirizzo di contatto: il default nelle pagine e in `LegalUrls.supportEmail` è quello del titolare; se se ne vuole uno dedicato va sostituito in entrambi i posti. Con un dominio proprio: ricompilare con `--dart-define=KITE_LEGAL_BASE_URL=https://<dominio>/legal` e aggiornare la tabella di `DEPLOY.md`.
- **Tempo:** ~1 h.
- **Sblocca:** `C2` e `A76`. I tre URL sono campi **obbligatori** in App Store Connect e devono essere raggiungibili al momento della submission; gli stessi URL sono già linkati in app (riga "Privacy e termini" del profilo, link nel paywall richiesti da `N128`).
- **Task del piano:** E9, E11
- **Fatto:** [ ]

### U6 — Approvazione del marchio (o commissione di un'icona diversa) e PNG 512×512

- **Dove:** il marchio vettoriale è `docs/design/brand/kite_mark.svg`; tutte le icone (appiconset iOS, AppIcon watchOS, mipmap e adaptive icon Android) sono generate e committate da `dart run tool/gen_app_icons.dart` (E11.2). L'azione è il giudizio estetico: tenere questo marchio o commissionarne un altro e, in quel caso, sostituire il sorgente e rieseguire il generatore. Serve inoltre un PNG 512×512 esportato dallo stesso marchio per la scheda dello store OTA (U8).
- **Serve prima:** nulla per confermare il marchio attuale; la kite mark di `docs/design/ui-spec.md` §04 come riferimento se si commissiona (nessun testo, nessun canale alpha sulla 1024, angoli non arrotondati a mano).
- **Tempo:** ~15 min per approvare ed esportare il 512×512; qualche giorno se commissionata.
- **Sblocca:** `N33` e `N212` sono chiusi lato codice — l'icona non è più il placeholder Flutter, che sarebbe un rifiuto automatico in App Review (guideline 2.3.8). Resta la scelta definitiva prima della submission, e il 512×512 senza il quale l'installazione OTA mostra un riquadro vuoto.
- **Task del piano:** E11.2, E11
- **Fatto:** [ ]

---

## Blocco C — Field test (hardware e distribuzione)

### U7 — Registrare i due device sul Developer Portal e creare i profili Ad Hoc

- **Dove:** https://developer.apple.com/account/resources/devices/list per gli UDID, poi .../profiles/list per i due profili Ad Hoc (`com.enzocorsiero.kite` e `com.enzocorsiero.kite.watchkitapp`), **entrambi con iPhone e Apple Watch selezionati**.
- **Serve prima:** Apple Watch Ultra abbinato all'iPhone e iPhone collegato al Mac; UDID letti da Xcode → Window → Devices and Simulators (il watch è un device a sé); certificato `Apple Distribution: enzo corsiero (25T7KR6CEZ)` nel keychain. Poi scrivere i **nomi** dei profili in `ios/ExportOptions-AdHoc.plist` e l'UDID dell'orologio come `KITE_WATCH_UDID` nel file credenziali (procedura in `DEPLOY.md`).
- **Tempo:** ~30 min la prima volta; ogni device aggiunto in seguito impone di rigenerare e riscaricare **entrambi** i profili.
- **Sblocca:** l'intero field test. Se il watch non è nel profilo, l'app si installa sul telefono e sul quadrante non compare, senza alcun errore; il preflight di `scripts/deploy_adhoc.sh` è l'unico controllo che lo intercetta prima della build, ma solo se `KITE_WATCH_UDID` c'è.
- **Task del piano:** E13.2, E13.3, E11.6
- **Fatto:** [ ]

### U8 — Creare l'app sull'IPA Store e annotare l'`--app-id`

- **Dove:** pannello admin dello store OTA self-hosted, `$IPA_STORE_URL/admin` (l'URL e le credenziali stanno nel file credenziali, mai nel repo, che è pubblico). Caricare l'icona PNG 512×512 di U6.
- **Serve prima:** U6 per l'icona, U7 per i profili, e nel file credenziali `IPA_STORE_URL`, `IPA_STORE_EMAIL`, `IPA_STORE_PASSWORD`.
- **Tempo:** ~15 min.
- **Sblocca:** `./scripts/deploy_adhoc.sh --app-id <N>`, cioè la distribuzione OTA con cui si installano le build da provare in acqua senza cavo.
- **Task del piano:** E13.2, E13.3, E11.6
- **Fatto:** [ ]

### U9 — Sessione di riferimento per il golden dataset

- **Dove:** in acqua, spot con vento stabile (12–20 kt), sessione di almeno 45 minuti con salti volontari di altezza dichiarata.
- **Serve prima:** il formato e il manifest sono già in repo (`test/fixtures/golden/README.md`, E2.1: finché la cartella contiene solo il README i due test golden si dichiarano `skipped` con il motivo, non verdi per finta); un secondo riferimento indipendente per l'altezza dei salti (secondo orologio/dispositivo che misura i salti, oppure ripresa video da riva con un riferimento di scala noto); watch carico ≥90%.
- **Tempo:** ~2 h fra sessione, scarico dei file e compilazione del manifest.
- **Sblocca:** la calibrazione di E2 — `N221`, `N227`, `N228`, `N229`, `N315`, e la chiusura vera di `N233`. La nota di misura in app non dichiara più tolleranze inventate: dice "Tolleranza non ancora misurata" e `kJumpHeightToleranceM` resta `null` finché questa sessione non produce i residui; appena c'è il numero, la banda del jump replay smette di essere decorazione. Scenario **F8**.
- **Task del piano:** E2.1, E2, E13.2
- **Fatto:** [ ]

### U10 — Video demo e note per la review Apple

- **Dove:** registrazione schermo dell'iPhone + ripresa del polso durante una sessione reale; le review notes sono in `docs/store/review-notes.md` (E11.10) e vanno completate con il link al video e con le credenziali dell'account Apple di prova (che si incollano in App Store Connect, *Sign-in required*, **non** nel repo).
- **Serve prima:** field test superato (F1 e F10 in particolare), account Apple di prova funzionante e con storico popolato.
- **Tempo:** ~1 h.
- **Sblocca:** `N136`. Il tracking esiste **solo** via Apple Watch: senza video e senza spiegazione, il revisore Apple apre l'app su un iPhone senza orologio abbinato, non vede alcuna sessione e rifiuta per "funzionalità incompleta".
- **Task del piano:** E11.10, E11
- **Fatto:** [ ]

---

## Blocco D — Integrazioni, chiavi e dashboard

### U11 — Chiave Sign in with Apple (.p8) per la revoca dei token

- **Dove:** https://developer.apple.com/account/resources/authkeys/list → **+** → *Sign in with Apple* → scaricare il `.p8` (scaricabile **una volta sola**), annotare Key ID; poi `supabase secrets set APPLE_TEAM_ID=25T7KR6CEZ APPLE_CLIENT_ID=com.enzocorsiero.kite APPLE_KEY_ID=<KEY_ID> APPLE_PRIVATE_KEY="$(cat AuthKey_<KEY_ID>.p8)"` e `supabase functions deploy delete-account`.
- **Serve prima:** U2 (provider Apple attivo); accesso CLI Supabase autenticato (U14).
- **Tempo:** ~20 min.
- **Sblocca:** `N93`, `N140`, `N237`: Apple **richiede** che l'app che usa Sign in with Apple revochi il token quando l'utente cancella l'account (`https://appleid.apple.com/auth/revoke`, firmato con questa chiave). Senza i quattro secret la cancellazione funziona comunque — dati e file spariscono — ma la risposta riporta `appleRevoked: false`, l'app lo dice all'utente e la 5.1.1(v) resta violata. Scenario **F13**.
- **Task del piano:** E9.3, E9
- **Fatto:** [ ]

### U12 — Prodotti in-app (abbonamenti auto-rinnovabili)

- **Dove:** App Store Connect → l'app → Monetization → Subscriptions → un solo gruppo `kite_pro` (lo stesso nome del gruppo in `ios/Kite.storekit`), due prodotti:
  - `com.enzocorsiero.kite.pro.monthly` — 1 mese — 4,99 €
  - `com.enzocorsiero.kite.pro.yearly` — 1 anno — 34,99 €
  Nessuna offerta introduttiva: il copy del paywall non promette trial.
- **Serve prima:** U3 *Active* e U4; nome visualizzato e descrizione per ciascun prodotto, screenshot di review del paywall.
- **Tempo:** ~45 min.
- **Sblocca:** E10. I due identificatori sono gli stessi che `in_app_purchase` interroga (`lib/data/iap/iap_store.dart`): qualsiasi differenza produce un paywall vuoto (`ProductDetailsResponse.notFoundIDs`).
- **Task del piano:** E10.15, E10
- **Fatto:** [ ]

### U13 — Sandbox tester Apple ID e chiave App Store Connect API

- **Dove:** App Store Connect → Users and Access → Sandbox → Test Accounts (creare un Apple ID dedicato, mai quello personale); Users and Access → Integrations → App Store Connect API → **+** con ruolo *App Manager*, scaricare il `.p8` (**una sola volta**) in `~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8` e aggiungere `ASC_KEY_ID` e `ASC_ISSUER_ID` al file credenziali di U7.
- **Serve prima:** U12 per l'account sandbox; U4 per la chiave API.
- **Tempo:** ~30 min.
- **Sblocca:** l'acquisto di prova (scenario **F14**; sul device: Impostazioni → App Store → Account sandbox) e l'upload automatico di `scripts/deploy_testflight.sh`, che senza chiave API non può né validare né caricare. La verifica delle transazioni è nostra e locale (`verify_purchase` controlla la firma JWS StoreKit 2 contro le root Apple, nessun RevenueCat e nessuna chiamata all'App Store Server API), quindi questa chiave **non** va caricata come secret Supabase.
- **Task del piano:** E10, E11.8
- **Fatto:** [ ]

### U14 — Supabase CLI autenticata e deploy delle Edge Function

- **Dove:** terminale sul Mac: `supabase login`, poi `supabase functions deploy <nome> --project-ref xwjmljzunlhhexthtsuf`. Le function in repo sono `weather`, `delete-account`, `coach`, `verify_purchase`, `push`, `wind_alerts`, `app_store_notifications`.
- **Serve prima:** `.env` con `SUPABASE_PROJECT_REF` e `SUPABASE_DB_PASSWORD` aggiornati dopo U1 e U24. Ordine obbligato quando un task cambia sia schema sia function: prima `tool/db.sh push` della migration, poi il deploy. Due function hanno un preflight che va verde prima del deploy: `tool/coach_preflight.sh` (tabelle e funzioni SQL del Coach, secret `DEEPSEEK_API_KEY` e `COACH_PSEUDO_SALT` — quest'ultimo si imposta una volta sola con `supabase secrets set COACH_PSEUDO_SALT="$(openssl rand -hex 32)"` e **non** si ruota, perché entra nella chiave di cache degli insight) e `tool/app_store_notifications_preflight.sh` (vedi U25).
- **Tempo:** ~10 min per deploy.
- **Sblocca:** E1.8 e E8 (payload meteo con fuso dello spot, timeout, rate limit: senza deploy il client resta sul comportamento vecchio, degrada ma non si rompe), E9 e E10 per le function nuove, che senza deploy semplicemente non esistono. Le migration si applicano dallo stesso ambiente con `tool/db.sh push`.
- **Task del piano:** E1.8, E1.16, E8, E9, E10
- **Fatto:** [ ]

### U15 — Secret e variabili GitHub per il backup del database

- **Dove:** GitHub → Settings → Secrets and variables → Actions. Secret: `SUPABASE_DB_PASSWORD`, `SUPABASE_ACCESS_TOKEN` (da https://supabase.com/dashboard/account/tokens), `BACKUP_PASSPHRASE` (frase lunga, conservata nel password manager). Variabili: `SUPABASE_PROJECT_REF=xwjmljzunlhhexthtsuf`, `DB_BACKUP_ENABLED=true`.
- **Serve prima:** U1 (usare i valori **ruotati**, non quelli vecchi).
- **Tempo:** ~15 min.
- **Sblocca:** il workflow settimanale di backup. Senza `DB_BACKUP_ENABLED` il job resta saltato e verde: il piano compila e i test passano lo stesso, ma non esiste alcuna copia del database. Nota: `.github/workflows/db-backup.yml` costruisce ancora l'URL sul vecchio host diretto (vedi U24), quindi il primo run abilitato fallirà finché il workflow non viene portato sul pooler; il backup a comando `tool/db.sh dump` funziona già.
- **Task del piano:** E0.3
- **Fatto:** [ ]

### U16 — Required status check sul branch `develop`

- **Dove:** GitHub → Settings → Branches → *Add branch protection rule* per `develop`: richiedere `CI / flutter`, `CI / swift`, `CI / deno`, `CI / db`, `CI / shell`.
- **Serve prima:** il primo push del branch con i workflow di E0.5 e il job `db` di E8.9 (i check compaiono nell'elenco solo dopo essere girati almeno una volta).
- **Tempo:** ~10 min.
- **Sblocca:** è ciò che trasforma la CI da informativa a cancello. Facoltativo per compilare: senza, i job girano comunque e si vedono rossi nella PR.
- **Task del piano:** E0.5, E8.9
- **Fatto:** [ ]

### U17 — Progetto Sentry e DSN

- **Dove:** https://sentry.io → nuovo progetto Flutter (free tier) → copiare il DSN in `.env` come `SENTRY_DSN=…`, poi `tool/gen_env_app.sh`.
- **Serve prima:** nulla. Facoltativo, per gli stack simbolicati nativi: `SENTRY_AUTH_TOKEN`, `SENTRY_ORG`, `SENTRY_PROJECT` in `.env` e `brew install getsentry/tools/sentry-cli`.
- **Tempo:** ~20 min.
- **Sblocca:** E0.8. Senza DSN il codice compila e i test passano: Sentry resta disattivato e i crash del field test si perdono. È l'unico modo per sapere perché l'app è morta in acqua.
- **Task del piano:** E0.8
- **Fatto:** [ ]

### U18 — Keep-alive Supabase fuori da GitHub Actions

- **Dove:** l'istanza n8n self-hosted che ospita anche l'IPA Store (URL nel file credenziali) → importare `docs/ops/n8n-supabase-keepalive.json`, attivarlo, impostare un Error Workflow con notifica via mail. In alternativa rendere privato il repo GitHub (nei repo privati i workflow schedulati non vengono disabilitati dopo 60 giorni senza push).
- **Serve prima:** U1 (la chiave anon nuova) e il push del branch; poi `gh workflow run supabase-keepalive.yml` per verificare che il run sia verde.
- **Tempo:** ~30 min.
- **Sblocca:** il progetto Supabase free tier viene messo in pausa dopo 7 giorni senza attività: al risveglio l'app appare semplicemente rotta a chiunque la stia usando. I due ping sono indipendenti apposta — quello su GitHub scade con i 60 giorni senza push, questo no.
- **Task del piano:** E0.9
- **Fatto:** [ ]

### U19 — Validazione dell'archive prima del primo upload TestFlight

- **Dove:** `./scripts/deploy_testflight.sh --validate-only` (fa gate `analyze`+`test`, archive, export con `ios/ExportOptions-AppStore.plist` e `xcrun altool --validate-app`), oppure Transporter.app sull'IPA già prodotta.
- **Serve prima:** U4 (record dell'app) e U13 (chiave App Store Connect API nel file credenziali).
- **Tempo:** ~20 min.
- **Sblocca:** intercetta prima dell'upload gli errori che App Store Connect segnala solo via mail ore dopo (entitlement mancanti, `ITSAppUsesNonExemptEncryption` assente, icona non conforme, versione watch disallineata). Un build number caricato non si riusa mai: una build rotta ne brucia uno.
- **Task del piano:** E3.13, E11.8, E11
- **Fatto:** [ ]

### U20 — Chiave APNs per gli alert vento

- **Dove:** https://developer.apple.com/account/resources/authkeys/list → **+** → *Apple Push Notifications service (APNs)* → `.p8` + Key ID; capability Push Notifications sull'App ID `com.enzocorsiero.kite` (e profili rigenerati); poi `supabase secrets set APNS_KEY_ID=<KEY_ID> APNS_TEAM_ID=25T7KR6CEZ APNS_BUNDLE_ID=com.enzocorsiero.kite APNS_ENVIRONMENT=sandbox PUSH_CRON_SECRET="$(openssl rand -hex 32)"` e, separatamente, `APNS_PRIVATE_KEY="$(cat AuthKey_<KEY_ID>.p8)"` (in produzione `APNS_ENVIRONMENT=production`).
- **Serve prima:** U11 (stesso portale, chiave diversa: non riusare la chiave SIWA) e U14 per il deploy di `push`.
- **Tempo:** ~20 min.
- **Sblocca:** gli alert vento di E10 (job orario + consegna push). Senza, la feature resta non attivabile e va nascosta anziché mostrata inerte. Il `PUSH_CRON_SECRET` generato qui è lo stesso valore che va in Vault in U26.
- **Task del piano:** E10.7, E10
- **Fatto:** [ ]

### U21 — Credito e quota della chiave DeepSeek

- **Dove:** https://platform.deepseek.com → Billing: verificare credito residuo e impostare un limite di spesa.
- **Serve prima:** U1 (la chiave nuova dopo la rotazione).
- **Tempo:** ~10 min.
- **Sblocca:** la Edge Function `coach` di E10. A credito esaurito la function risponde con un errore e il Coach deve mostrare uno stato onesto con retry, mai un insight inventato.
- **Task del piano:** E10.2, E10
- **Fatto:** [ ]

### U22 — App Privacy nutrition labels e dichiarazione crittografia

- **Dove:** App Store Connect → l'app → App Privacy: dichiarare posizione precisa (uso app), dati salute (workout), identificativo utente, contenuti generati; nessun tracking pubblicitario. Nella scheda della build: `ITSAppUsesNonExemptEncryption = NO` (già in Info.plist).
- **Serve prima:** U4 e la privacy policy di U5 pubblicata (le due devono coincidere: una discrepanza è motivo di rifiuto).
- **Tempo:** ~40 min.
- **Sblocca:** la submission. Da ricompilare a ogni cambio di dati raccolti (l'opt-in DeepSeek del Coach aggiunge una voce).
- **Task del piano:** E9, E11
- **Fatto:** [ ]

---

## Blocco E — Android (dopo iOS)

### U23 — Keystore di release Android e account Play Console

- **Dove:** `scripts/android_release_keystore.sh` genera il keystore e scrive `android/key.properties` (password nel password manager, file **mai** nel repo); account su https://play.google.com/console (25 $ una tantum, verifica identità obbligatoria).
- **Serve prima:** nulla per il keystore; per Play Console un documento d'identità e, per gli account personali, un periodo di test chiuso con 12 tester prima della pubblicazione.
- **Tempo:** ~20 min il keystore; da 2 giorni a qualche settimana la verifica identità Play.
- **Sblocca:** E12. Perdere il keystore significa non poter più aggiornare l'app pubblicata senza passare dal supporto Google: va salvato in due posti distinti (password manager + copia offline).
- **Task del piano:** E11.4, E12
- **Fatto:** [ ]

---

## Blocco F — Emerse durante l'esecuzione degli epic

Voci aggiunte dopo la stesura dell'elenco, perché nate da fatti scoperti mentre gli epic giravano. Stanno in fondo per non rinumerare le prime ventitré, che sono già citate dal piano e da `DEPLOY.md`.

### U24 — Password del database verificata sul connection pooler

- **Dove:** terminale sul Mac, dopo il reset della password di U1: `tool/db.sh psql -Atc 'select 1'`. Se il progetto non fosse su `aws-0-eu-west-1`, aggiungere in `.env` `SUPABASE_DB_REGION=<regione>` (si legge con `supabase projects list`) oppure `SUPABASE_DB_HOST=<host completo>`.
- **Serve prima:** U1 (la password nuova in `.env`), `psql` e la Supabase CLI installate.
- **Tempo:** ~10 min.
- **Sblocca:** ogni `tool/db.sh push`, `dump`, `restore` e ogni smoke di `tool/sql/`. Dal 2026-09-14 l'hostname diretto `db.<project-ref>.supabase.co` non risolve più (nessun record A, AAAA in SERVFAIL): Supabase serve Postgres solo attraverso il pooler, con utente `postgres.<project-ref>` e porta 5432 in session mode. Il tooling è già stato portato lì; quello che resta è verificare che la password ruotata funzioni davvero su quel percorso, prima di scoprirlo durante una migration. Dettagli in `docs/notes/dev-setup.md` § Connessione via connection pooler.
- **Task del piano:** E10.0, E0.3
- **Fatto:** [ ]

### U25 — App Store Server Notifications V2 e id numerico dell'app

- **Dove:** App Store Connect → *App → General → App Information → App Store Server Notifications*: **Version 2**, stesso indirizzo `https://xwjmljzunlhhexthtsuf.supabase.co/functions/v1/app_store_notifications` sia in *Production Server URL* sia in *Sandbox Server URL*, poi *Request a Test Notification*. Prima: `supabase secrets set APP_STORE_BUNDLE_ID=com.enzocorsiero.kite APP_STORE_APP_APPLE_ID=<id numerico>`, `tool/app_store_notifications_preflight.sh` verde, deploy della function. Gli stessi due secret li legge anche `verify_purchase` (E10.12), che vuole in più `APP_STORE_ENVIRONMENT=Sandbox` (`Production` al lancio): senza bundle id o ambiente risponde «server misconfigured» e nessun acquisto viene mai verificato. L'id numerico invece è facoltativo in Sandbox e obbligatorio per entrambe le function appena l'ambiente passa a `Production`.
- **Serve prima:** U4 — l'`APP_STORE_APP_APPLE_ID` è l'id numerico che App Store Connect assegna alla scheda e non esiste finché la scheda non è stata creata; U14 per il deploy. La migration che dà a `upsert_entitlement` la firma a undici argomenti è già applicata sul database live: la function va deployata **dopo** di essa, mai prima.
- **Tempo:** ~30 min.
- **Sblocca:** rinnovi, disdette, scadenze, rimborsi, revoche e grace period sull'entitlement premium: senza, `has_premium()` resta fermo alla prima transazione e un rimborso non toglie mai il premium. Verifica: un POST non firmato deve rispondere **401**, e la Test Notification deve comparire nel log come `notificationType=TEST` con risposta `200 {"status":"ignored"}`. Runbook completo in `DEPLOY.md` § `app_store_notifications`.
- **Task del piano:** E10.13, E10.12
- **Fatto:** [ ]

### U26 — Due segreti in Vault per il job orario degli alert vento

- **Dove:** SQL editor del progetto (o `tool/db.sh psql`), una volta sola: `select vault.create_secret('https://xwjmljzunlhhexthtsuf.supabase.co/functions/v1/wind_alerts', 'wind_alerts_function_url');` e `select vault.create_secret('<lo stesso PUSH_CRON_SECRET di U20>', 'push_cron_secret');`.
- **Serve prima:** U20 (il segreto generato lì) e il deploy di `wind_alerts` (U14).
- **Tempo:** ~10 min.
- **Sblocca:** la consegna vera degli alert vento. Finché i due valori non esistono il job orario gira e fallisce in silenzio — lo si vede solo in `cron.job_run_details`: nessun dato viene perso, semplicemente non parte alcuna notifica.
- **Task del piano:** E10.8, E10
- **Fatto:** [ ]

### U27 — Services ID Apple per il flusso web (Sign in with Apple fuori da iOS)

- **Dove:** Developer Portal → Identifiers → nuovo **Services ID** (es. `com.enzocorsiero.kite.web`) abilitato per Sign in with Apple, con Return URL `https://xwjmljzunlhhexthtsuf.supabase.co/auth/v1/callback` e il domain associato; Supabase → Authentication → Providers → Apple: aggiungere quel Services ID ai *Client IDs* accanto al bundle id e compilare Secret Key con la chiave `.p8`; infine `APPLE_SERVICE_ID=com.enzocorsiero.kite.web` in `.env` e `tool/gen_env_app.sh`.
- **Serve prima:** U2 (provider Apple abilitato) e U11 (la chiave `.p8`).
- **Tempo:** ~30 min.
- **Sblocca:** il bottone "Accedi con Apple" su Android. Senza, il bottone semplicemente non compare fuori da iOS — comportamento voluto e testato (`A92`), non un guasto.
- **Task del piano:** E12.3, E12
- **Fatto:** [ ]

### U28 — Client OAuth Google per il secondo provider di accesso

- **Dove:** Google Cloud Console → OAuth consent screen (External; nome app, email di supporto, dominio della privacy policy di U5) → Credentials: tre OAuth client id (Web, iOS con bundle id `com.enzocorsiero.kite`, Android con package `com.enzocorsiero.kite` e SHA-1 della keystore di release **e** di quella di debug); Supabase → Authentication → Providers → Google: abilitare con il web client id come *Client ID*, il suo secret, e tutti e tre gli id in *Authorized Client IDs*; `GOOGLE_SERVER_CLIENT_ID` e `GOOGLE_IOS_CLIENT_ID` in `.env` più `tool/gen_env_app.sh`; in `ios/Runner/Info.plist` un `CFBundleURLTypes` con lo schema inverso dell'iOS client id.
- **Serve prima:** U5 (dominio della privacy policy per il consent screen) e U23 (SHA-1 della keystore di release).
- **Tempo:** ~1 h.
- **Sblocca:** `N46`. Il bottone Google compare **solo** dove i due client id sono compilati nel binario: senza, resta il solo Sign in with Apple e nessun test fallisce. Se in *Authorized Client IDs* manca uno dei tre, `signInWithIdToken` risponde `invalid audience`. Procedura per esteso in `DEPLOY.md` § Google Sign-In.
- **Task del piano:** E12.4, E12
- **Fatto:** [ ]

### U29 — Decisione di prodotto sulla sorgente delle sessioni Android

- **Dove:** `docs/notes/2026-09-05-android-fase-successiva.md`, ultima riga prima della sezione "Dati locali e backup": sostituire `Decisione: _(da compilare — A | B | C, con data)_` con la scelta e la data. **A** = tracking dal telefono (GPS in foreground service + IMU, nessun barometro garantito, Location Permissions form di Play); **B** = Android companion che legge e non registra, già quello che l'epic E12 ha consegnato; **C** = app Wear OS nativa in Kotlin. La raccomandazione scritta nella nota è **B ora, A dopo il lancio iOS** e solo se i dati d'uso mostrano domanda Android.
- **Serve prima:** nulla di tecnico: le tre opzioni sono già descritte per esteso nella nota, con costi, permessi, ricadute sulle metriche e stima di effort.
- **Tempo:** ~30 min di lettura e decisione.
- **Sblocca:** il perimetro della fase Android e la prima riga della scheda Play. Il lavoro autonomo non aspetta la scelta — la build Android è onesta in tutte e tre le ipotesi (E12.6: nessuna promessa di Apple Watch, HealthKit o tracking dove non ci sono) — ma finché la riga resta vuota nessuno sa se la descrizione Play debba aprire con "companion per chi registra con Apple Watch", che è ciò che evita le recensioni a 1 stella il primo giorno.
- **Task del piano:** E12.1, E12
- **Fatto:** [ ]
