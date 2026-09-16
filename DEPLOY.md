# Deploy Kite — Ad Hoc OTA e App Store

Due percorsi, stessa app: `scripts/deploy_adhoc.sh` per l'IPA Store
self-hosted (installazione OTA, fino a 100 device registrati) e
`scripts/deploy_testflight.sh` per App Store Connect (TestFlight e
submission). Entrambi includono la watch app: viaggia dentro l'IPA
dell'iPhone e arriva sul polso da sola.

## Coordinate

| Campo | Valore |
|---|---|
| Bundle ID | `com.enzocorsiero.kite` |
| Bundle ID watch | `com.enzocorsiero.kite.watchkitapp` |
| Apple Team ID | `25T7KR6CEZ` |
| Privacy Policy URL | https://enzocorsiero.github.io/kite/legal/privacy.html |
| Support URL | https://enzocorsiero.github.io/kite/legal/support.html |
| Termini di servizio | https://enzocorsiero.github.io/kite/legal/terms.html |
| IPA Store | URL nel file credenziali (`IPA_STORE_URL`) |
| App ID sullo store | _da assegnare alla creazione_ |
| File credenziali | `~/Projects/Personal/ipa-store/credentials/.env`, oppure il percorso in `KITE_DEPLOY_ENV` |
| Chiavi richieste | `IPA_STORE_URL`, `IPA_STORE_EMAIL`, `IPA_STORE_PASSWORD` (lette solo all'upload), `KITE_WATCH_UDID` (letta nel preflight) |
| Profili Ad Hoc | _da creare, vedi sotto_ |
| Scadenza profili | 12 mesi — la controlla il preflight, non serve annotarla |

Il repo è pubblico: né le credenziali né l'URL dello store vanno scritti qui
o negli script. Vivono tutti nel file credenziali, fuori dall'albero di lavoro.

Le tre pagine vivono in `docs/legal/` e sono servite da GitHub Pages
(*Settings → Pages → branch `main`, folder `/docs`*). Sono i valori da incollare
nei campi obbligatori *Privacy Policy URL* e *Support URL* di App Store Connect.

**Con quella impostazione la cartella `docs/` è la radice del sito: si pubblica
solo `legal/`.** `docs/_config.yml` esclude `design/`, `notes/`, `ops/` e
`superpowers/`, che contengono note operative da non esporre (project ref del
progetto Supabase live, inventario di dove vive ogni segreto, piani interni).
Due regole che vanno con quel file:

- ogni cartella o file nuovo sotto `docs/` che non sia `legal/` va aggiunto a
  `exclude`;
- **niente `docs/.nojekyll`**: disattiva Jekyll e con lui l'`exclude`,
  ripubblicando l'intera cartella.

`test/legal/legal_docs_test.dart` fallisce in entrambi i casi. Alternativa
equivalente se un giorno si preferisce non dipendere da Jekyll: servire Pages da
un branch `gh-pages` che contenga solo il contenuto di `docs/legal/`.

Con un dominio proprio, ricompilare con
`--dart-define=KITE_LEGAL_BASE_URL=https://<dominio>/legal` e aggiornare questa
tabella: `test/legal/legal_docs_test.dart` verifica che i link qui e le costanti
in `lib/config/legal_urls.dart` coincidano.

## Comando

```bash
cd ~/Projects/Personal/kite
./scripts/deploy_adhoc.sh --app-id <N>
```

Solo build locale, senza upload:

```bash
./scripts/deploy_adhoc.sh --no-upload
```

Lo script fa preflight, build, verifica del pacchetto, upload, e **solo a
upload riuscito** committa il bump del build number. Il numero, invece, si
incrementa in `pubspec.yaml` non appena la IPA esiste — anche con
`--no-upload`: quella IPA porta già il numero nuovo, e riusarlo per una
build diversa significa una watch app che non si aggiorna e un OTA che non
reinstalla, senza alcun errore visibile.

## Segreti delle Edge Function

`delete-account` revoca il token Sign in with Apple e per farlo firma un
client secret ES256 con la key `.p8` del Developer Portal. I quattro segreti
si caricano una volta sola e non stanno mai nel repo:

```bash
supabase secrets set APPLE_TEAM_ID=25T7KR6CEZ \
  APPLE_CLIENT_ID=com.enzocorsiero.kite \
  APPLE_KEY_ID=<KEY_ID> \
  APPLE_PRIVATE_KEY="$(cat ~/Downloads/AuthKey_<KEY_ID>.p8)"
supabase functions deploy delete-account
```

Senza di essi la cancellazione funziona comunque (dati e file spariscono) ma
la risposta riporta `appleRevoked: false` e l'app lo dice all'utente.

## Google Sign-In (secondo provider, N46)

Il bottone "Accedi con Google" compare **solo** dove i due client id sono
compilati nel binario: senza, l'app resta con il solo Sign in with Apple e
nessun test fallisce. I passi, una volta sola:

1. **Google Cloud Console** → progetto → *OAuth consent screen* (External;
   nome app, email di supporto, dominio della privacy policy pubblicata).
2. *Credentials* → OAuth client ID **Web application**: è il `serverClientId`,
   cioè l'`aud` degli id token che Supabase verifica.
3. *Credentials* → OAuth client ID **iOS**, bundle id `com.enzocorsiero.kite`:
   è il client id iOS.
4. *Credentials* → OAuth client ID **Android**, package
   `com.enzocorsiero.kite` + SHA-1 della keystore di release **e** di quella
   di debug (per provare in locale).
5. **Supabase Dashboard** → *Authentication → Providers → Google*: abilitare,
   `Client ID` = web client id, `Client Secret` = il suo secret, e in
   *Authorized Client IDs* elencare web + iOS + Android. Senza,
   `signInWithIdToken` risponde `invalid audience`.
6. In `.env`: `GOOGLE_SERVER_CLIENT_ID=<web client id>` e
   `GOOGLE_IOS_CLIENT_ID=<ios client id>`, poi `tool/gen_env_app.sh` per
   riscrivere `.env.app`.
7. **iOS**: in `ios/Runner/Info.plist`, un `CFBundleURLTypes` con lo schema
   inverso dell'iOS client id (`com.googleusercontent.apps.<numero>`). Da
   fare insieme al punto 3: senza, il flusso su iPhone non torna indietro.

Su Android non serve toccare il manifest: `google_sign_in_android` 7.x passa
da Credential Manager, senza activity né intent-filter da dichiarare.

## Prima del field test

La build debug (`flutter run`) usa il DB `kite-dev` con 4 sessioni finte
(`lib/dev/dev_seed.dart`); la build Ad Hoc usa `kite` e all'avvio rimuove
comunque ogni riga `dev-seed-*`. Per un field test pulito: **disinstalla la
build debug dall'iPhone** prima di installare l'Ad Hoc (stesso bundle id),
così anche `SharedPreferences` (onboarding, home spot) ripartono da zero.

## Perché non `ipa-store/scripts/deploy.sh`

Quello script funziona per Fuel ma non per Kite, per tre motivi indipendenti:

1. Archivia con `--no-codesign` e ri-firma a mano solo i bundle sotto
   `Runner.app/PlugIns`. La watch app sta in `Runner.app/Watch`: resterebbe
   firmata male.
2. Ricava il bundle id con un `grep ... | head -1` sul `project.pbxproj`, e
   qui il blocco del target watch precede quello di Runner: pesca
   `...watchkitapp` invece dell'app host.
3. Bumpa e committa `pubspec.yaml` *prima* di costruire, con `|| true`: ogni
   tentativo fallito lascia un commit inutile su `develop`.

`scripts/deploy_adhoc.sh` archivia firmato ed esporta con
`ios/ExportOptions-AdHoc.plist`, che dichiara entrambi i bundle id.

## Prima volta: cosa serve

### 1. Registrare i device

https://developer.apple.com/account/resources/devices/list

Servono **due** UDID: iPhone **e Apple Watch**. Il watch è un device a sé.
Si leggono da Xcode → Window → Devices and Simulators, con l'orologio
abbinato all'iPhone collegato.

Se il watch non è nel profilo, l'app si installa sul telefono e sul
quadrante non compare — senza alcun errore.

### 2. Creare i due profili Ad Hoc

https://developer.apple.com/account/resources/profiles/list → tipo **Ad Hoc**,
certificato `Apple Distribution: enzo corsiero (25T7KR6CEZ)`:

- uno per `com.enzocorsiero.kite`
- uno per `com.enzocorsiero.kite.watchkitapp`

**Entrambi con iPhone e Apple Watch selezionati.** Scaricarli e aprirli con
doppio click.

Le capability sono già a posto sugli App ID: HealthKit su entrambi, Sign in
with Apple sull'host.

### 3. Scrivere i nomi dei profili nell'ExportOptions

In `ios/ExportOptions-AdHoc.plist`, sostituire i due segnaposto
`REPLACE_WITH_ADHOC_PROFILE_NAME_*` con i **nomi** dei profili come appaiono
nel portale (non gli UUID, non i nomi dei file). Il preflight si rifiuta di
partire finché ci sono i segnaposto.

### 4. Creare l'app sullo store

Dal pannello admin dello store (`$IPA_STORE_URL/admin`) oppure via API. L'id
assegnato va poi passato con `--app-id`. Caricare anche un'icona PNG 512×512:
senza, durante l'installazione OTA compare un riquadro vuoto.

### 5. Aggiungere un device in seguito

Richiede di **rigenerare** entrambi i profili e riscaricarli: non si
aggiornano da soli.

## Installazione

Safari sull'iPhone → dashboard dello store → Installa. La watch app arriva
sull'orologio entro qualche minuto, tramite l'app Watch dell'iPhone.

## Cosa controlla il preflight

Prima di ogni build, in ordine:

- **disco ≥ 8 GB** — sotto, l'archive si interrompe a metà e lascia cache
  corrotta
- **`.env.app` con `SUPABASE_URL` e `SUPABASE_ANON_KEY`** — senza, l'app si
  installa e si apre lo stesso ma resta offline-only: niente login, niente
  feed, niente sync, e nessun errore visibile. Il file porta anche i define
  facoltativi `SENTRY_DSN` (crash reporting), `APPLE_SERVICE_ID` (Services ID
  del flusso web di Sign in with Apple, A92) e `GOOGLE_SERVER_CLIENT_ID` /
  `GOOGLE_IOS_CLIENT_ID` (N46): il primo spegne il reporting se manca, il
  secondo serve solo fuori da iOS — senza, il bottone Apple non compare
  affatto su Android invece di lanciare a ogni tap — e gli ultimi due
  decidono se il bottone Google compare (vedi la sezione dedicata sopra)
- **config di deploy** leggibile, e da essa la sola chiave `KITE_WATCH_UDID`:
  le `IPA_STORE_*` si leggono più tardi, nella sezione di upload, e si
  cancellano subito dopo il login. Caricarle qui terrebbe
  `IPA_STORE_PASSWORD` nell'ambiente per tutti i venti minuti di archive,
  a disposizione di xcodebuild, degli script delle pod e di `sentry-cli`
- **certificato di distribuzione** nel keychain
- **entrambi i profili Ad Hoc** installati, con `get-task-allow = false`,
  **non scaduti** (avviso sotto i 21 giorni) e con **l'UDID dell'Apple Watch
  fra i device**: è l'unico controllo che intercetta il caso in cui l'app si
  installa sul telefono e sul quadrante non compare nulla, senza errori

Dopo la build, sull'IPA prodotta:

- la watch app è dentro `Payload/Runner.app/Watch/KiteWatch.app`
- l'Info.plist del watch dichiara `UIBackgroundModes = (location)` — è la chiave
  che CoreLocation legge in `CLClientIsBackgroundable` quando
  `LocationProvider.start()` alza `allowsBackgroundLocationUpdates`;
  `WKBackgroundModes` non basta e senza di essa l'app abortisce al primo Start
  (crash solo sul device: build, firma e installazione passano tutte)
- `CFBundleVersion` di host e watch coincidono
- le entitlements contengono `applesignin` e `healthkit` sull'host,
  `healthkit` sul watch

Sono tutti difetti che passano la build e si manifestano solo sul device.

## Configurazione del progetto: cosa i generatori ricostruiscono

`tool/add_watch_target.rb` e `tool/add_entitlements.rb` ricreano il target
`KiteWatch` **per intero** se un conflitto sul `project.pbxproj` obbliga a
rigenerarlo: tutte le build settings che il progetto ha oggi (icona, team,
`SKIP_INSTALL`, usage description comprese quelle di Motion), i sorgenti
anche nelle sottocartelle `Sensors/`, `Views/`, `Transfer/`, e
`Assets.xcassets` nella Resources phase. Il test
`test/tool/release_config_test.dart` (gruppo *Generatore del target watch*)
fallisce se pbxproj e generatori tornano a divergere.

Due settings meritano comunque una spiegazione, perché non sono ovvie:

**`SUPPORTED_PLATFORMS = "watchos watchsimulator"`.** Le config Profile e
Release di progetto impongono `iphoneos` e il target watch le ereditava:
l'archive non risolveva `WatchKit`. In Debug non si eredita nulla, quindi
`flutter run` non mostrava mai il problema.

**Versione allineata all'host.** `CURRENT_PROJECT_VERSION` e
`MARKETING_VERSION` del watch prendono `$(FLUTTER_BUILD_NUMBER)` e
`$(FLUTTER_BUILD_NAME)` via `ios/Flutter/Watch.xcconfig`, che include
`Generated.xcconfig`. Con i valori fissi di prima, al secondo deploy
l'iPhone saliva di build e il watch restava indietro: sul polso girava
codice vecchio senza dirlo.

## Keep-alive Supabase

Free tier: 7 giorni senza attività → progetto in pausa → login, feed, meteo
e sync morti per tutti. Due ping indipendenti:

1. `.github/workflows/supabase-keepalive.yml` (lun/gio 08:00 UTC). Apre una
   issue se fallisce. **Limite**: repo pubblico → GitHub disabilita lo
   schedule dopo 60 giorni senza push. Ultimo push su origin: 2026-08-04 →
   scadenza ~2026-10-03 se non si pusha prima.
2. Workflow n8n `docs/ops/n8n-supabase-keepalive.json` sull'istanza che ospita
   l'IPA Store. Non dipende da GitHub. Da importare e attivare a mano.

Se il progetto è già in pausa: dashboard → Restore. I dati restano (fino a
90 giorni di pausa sul free tier), ma il ripristino richiede minuti.

## Backup e restore

Il free tier Supabase non fa backup. Due livelli:

- **Locale, a comando**: `tool/db.sh dump` → `backups/kite_<UTC>.dump`
  (pg_dump custom format, schemi `public` + `auth`, senza owner/grant).
  Da lanciare **prima di ogni `tool/db.sh push`** e prima di ogni script in
  `tool/sql/` che scrive. `backups/` è gitignored.
- **Settimanale, GitHub Actions**: `.github/workflows/db-backup.yml`
  (domenica 03:00 UTC) — schema + dati + bucket `tracks`/`avatars`, cifrati
  con `BACKUP_PASSPHRASE`, artifact 90 giorni. Richiede i secret
  `SUPABASE_DB_PASSWORD`, `SUPABASE_ACCESS_TOKEN`, `BACKUP_PASSPHRASE` e le
  variabili `SUPABASE_PROJECT_REF`, `DB_BACKUP_ENABLED=true`. Il dump passa
  dal connection pooler come `tool/db.sh` (`db.<ref>.supabase.co` risponde
  solo in IPv6 e i runner GitHub non ce l'hanno): regione `eu-west-1` di
  default, sovrascrivibile con le variabili `SUPABASE_DB_REGION` o
  `SUPABASE_DB_HOST`. Vale il vincolo dei 60 giorni senza push dei workflow
  schedulati (vedi § Keep-alive).

Restore da dump locale (DISTRUTTIVO, ricrea `public` dal dump):

```bash
KITE_CONFIRM_RESTORE=yes tool/db.sh restore backups/kite_<UTC>.dump
```

Restore da artifact GitHub: scaricare, `gpg -d kite-backup-<data>.tgz.gpg > b.tgz`,
`tar xzf b.tgz`, poi `tool/db.sh psql -v ON_ERROR_STOP=1 -f backup/schema.sql`
su un progetto vuoto e `-f backup/data.sql`; i file storage si ricaricano con
`supabase storage cp -r backup/storage/tracks ss:///tracks --linked`.

## Crash reporting

`SENTRY_DSN` in `.env` → `tool/gen_env_app.sh` lo mette in `.env.app` → il
binario lo legge con `String.fromEnvironment`. Senza DSN l'app parte con il
reporting spento (nessun errore, nessun invio). Gli errori non fatali dei
`catch (e, st)` arrivano come eventi warning/error con tag `kite.tag`; i
crash con le integrazioni native. `uploadSymbols=true` nell'ExportOptions e
`sentry-cli debug-files upload` nello script (se `SENTRY_AUTH_TOKEN`,
`SENTRY_ORG`, `SENTRY_PROJECT` sono in `.env`) simbolicano gli stack nativi.

## Edge Functions

Il deploy delle function è indipendente da quello dell'app: l'IPA non le
contiene, girano su Supabase. Vanno ripubblicate a mano ogni volta che si
tocca qualcosa sotto `supabase/functions/`.

```bash
supabase login                     # una volta per macchina
supabase functions deploy weather --project-ref "$SUPABASE_PROJECT_REF"
```

`SUPABASE_PROJECT_REF` sta nel `.env` della repo (lo stesso che legge
`tool/db.sh`). Prima di pubblicare:

```bash
deno test supabase/functions/weather/
```

Le migration del database sono un passo separato:

```bash
tool/db.sh psql -v ON_ERROR_STOP=1 -c 'begin' -f supabase/migrations/<file>.sql -c 'rollback'
tool/db.sh push
```

Ordine quando un task cambia sia schema sia function: prima `tool/db.sh push`,
poi `supabase functions deploy` — la function nuova può contare su una tabella
nuova, quella vecchia non deve dipendere da una tabella che non c'è ancora.

### `coach` — non pubblicare prima della migration `entitlements` (E10.11)

La function `coach` (Coach AI su DeepSeek) è committata ma **non va deployata
finché non esiste `public.has_premium_for(p_user uuid)`**, la funzione SQL che
E10.11 (schema `entitlements`) crea insieme alla tabella `public.entitlements`
in `supabase/migrations/20260910110000_entitlements.sql`. Senza quella funzione
PostgREST risponde `PGRST202` alla prima RPC e `coach` restituisce
`500 server misconfigured` a **ogni** richiesta. Il gate è fail-closed —
nessuna richiesta passa il controllo premium per errore — quindi non è un buco
di sicurezza, è una function che non serve a nulla finché lo schema non c'è.

Il blocco non è solo scritto qui: è un comando che si può eseguire.

```bash
tool/coach_preflight.sh
```

Controlla in un colpo solo le tabelle `coach_*` (esistenza e RLS attiva), le
cinque funzioni SQL che `coach` chiama — `has_premium_for`,
`coach_consent_active`, `coach_quota_consume`, `coach_cache_claim`,
`coach_cache_release` — con `EXECUTE` concessa a `service_role`, e i due
secret del progetto. Esce diverso da zero elencando ciò che manca. Oggi
fallisce, e dice perché:

```
  ✗ public.has_premium_for(uuid) (funzione assente)
  ✗ secret COACH_PSEUDO_SALT mancante
```

Ordine corretto: `tool/db.sh push` della migration di E10.11, `supabase secrets
set` qui sotto, `tool/coach_preflight.sh` verde, poi il deploy.

```bash
supabase secrets list                       # DEEPSEEK_API_KEY è già presente
supabase secrets set COACH_PSEUDO_SALT="$(openssl rand -hex 32)"
tool/coach_preflight.sh && supabase functions deploy coach --project-ref "$SUPABASE_PROJECT_REF"
```

`COACH_PSEUDO_SALT` si imposta **una volta sola e non si ruota**: entra nello
pseudonimo del rider, quindi nel prompt e quindi nella chiave di cache
(`prompt_hash`). Cambiarlo invalida in blocco `coach_insights` e rifà pagare
ogni insight. Se manca, la function ripiega sulla service role key: funziona,
ma lega i pseudonimi a una chiave che invece va ruotata.

`coach` consuma anche `public.coach_cache_claims` e le due funzioni
`coach_cache_claim` / `coach_cache_release`
(`supabase/migrations/20260910100000_coach_cache_claim.sql`, già pushata): sono
ciò che impedisce a due richieste identiche simultanee di pagare due volte lo
stesso insight. Fanno parte dei controlli del preflight, quindi se una
migration coach venisse dimenticata su un altro ambiente lo script se ne
accorge prima del deploy, non dopo.

### `app_store_notifications` — la migration prima della function, sempre

Endpoint delle App Store Server Notifications V2 (E10.13): è ciò che tiene
aggiornato `public.entitlements` dopo l'acquisto — rinnovo, disdetta, scadenza,
rimborso, revoca, cambio piano, grace period. Senza, `has_premium()` resta
fermo alla prima transazione.

**Vincolo d'ordine, duro, in entrambe le direzioni.** La function chiama
`public.upsert_entitlement` con **undici** argomenti: i dieci di E10.11 più
`p_preserve_revoked`, aggiunto da
`supabase/migrations/20260916090000_entitlement_revocation_sticky.sql`. Quella
migration fa `drop` + `create`, quindi sul database esiste **una sola firma**,
quella a undici.

- **Mai la function prima della migration.** PostgREST non risolverebbe l'RPC
  (`PGRST202`) e **ogni** notifica Apple diventerebbe `500 server`. Per Apple un
  5xx è un retry — cinque tentativi in tre giorni — dopodiché la notifica è
  persa: un rimborso non toglierebbe mai il premium, un rinnovo non
  arriverebbe mai in tabella.
- **Mai un rollback della migration senza il rollback contestuale della
  function.** È lo stesso guasto visto dall'altro lato. Se serve tornare
  indietro sullo schema, si torna indietro anche sulla function (o si
  ripristina l'overload a dieci argomenti *prima* di toccare la migration).

Oggi lo stato è: **migration applicata sul DB live, function non ancora
deployata** — cioè la direzione sicura delle due.

Il vincolo non è solo scritto qui: è un comando.

```bash
tool/app_store_notifications_preflight.sh
```

Controlla la tabella di log `app_store_notifications` e `entitlements` con RLS
attiva, le tre funzioni SQL consumate (`claim_app_store_notification`,
`mark_app_store_notification_applied`, `entitlement_owner`) con `EXECUTE` per
`service_role`, **la firma a undici argomenti di `upsert_entitlement`** e i due
secret del progetto. Esce diverso da zero elencando ciò che manca.

**Prerequisito: i due secret.** `APP_STORE_BUNDLE_ID` è il bundle id dell'app;
`APP_STORE_APP_APPLE_ID` è l'**id numerico** che App Store Connect assegna alla
scheda dell'app — non esiste finché la scheda non è stata creata. Senza il
primo la function risponde 500 a tutto; senza il secondo risponde 500 a tutto
ciò che arriva da Production, perché `SignedDataVerifier` lo pretende in quel
ramo.

Runbook completo, nell'ordine:

```bash
# 1. secret (APP_STORE_APP_APPLE_ID si legge su App Store Connect)
supabase secrets set APP_STORE_BUNDLE_ID=com.enzocorsiero.kite \
  APP_STORE_APP_APPLE_ID=<id numerico> --project-ref "$SUPABASE_PROJECT_REF"

# 2. preflight verde = migration già su DB e secret a posto
tool/app_store_notifications_preflight.sh

# 3. deploy
supabase functions deploy app_store_notifications --project-ref "$SUPABASE_PROJECT_REF"

# 4. il contratto di sicurezza: un POST non firmato da Apple deve fare 401
curl -s -o /dev/null -w '%{http_code}\n' -X POST \
  "$SUPABASE_URL/functions/v1/app_store_notifications" \
  -H 'Content-Type: application/json' \
  -d '{"signedPayload":"aaaa.bbbb.cccc-non-firmato-da-apple"}'
```

Il punto 4 deve stampare **401**. Se stampasse `200`, la firma non verrebbe
verificata e chiunque potrebbe regalarsi il premium con un POST. Se stampasse
`500`, manca un secret (il log della function dice quale) — e in quello stato
non si passa al punto 5. Se stampasse `502 apple_unavailable`, la firma non è
stata smentita ma **non è stato possibile verificarla** (OCSP Apple
irraggiungibile o in errore): non è un guasto nostro, si riprova più tardi —
per Apple qualunque non-2xx è comunque un retry.

5. App Store Connect → *App → General → App Information → App Store Server
   Notifications*: **Version 2**, e lo stesso indirizzo
   `https://<SUPABASE_PROJECT_REF>.supabase.co/functions/v1/app_store_notifications`
   sia in *Production Server URL* sia in *Sandbox Server URL*. Poi *Request a
   Test Notification*: nel log della function deve comparire
   `notificationType=TEST` e la risposta deve essere `200 {"status":"ignored"}`.

Se il test fallisce, la riga di log da leggere è
`app_store_notifications: notifica rifiutata` (oppure
`app_store_notifications: verifica non conclusa, Apple non raggiungibile` per il
ramo 502): il campo `status` è il `VerificationStatus` della libreria Apple —
`1` firma non valida, `3` bundle id o app id sbagliato, `4` ambiente sbagliato,
`6` certificato non riconducibile alle root Apple, `2` verifica non conclusa.

`verify_jwt = false` in `supabase/config.toml` è voluto e non va cambiato: a
chiamare è Apple, che non ha alcun JWT Supabase. L'autenticità viene dalla
firma del payload, verificata contro le root CA Apple.

## TestFlight e App Store

```bash
./scripts/deploy_testflight.sh                 # gate, build, valida, carica
./scripts/deploy_testflight.sh --validate-only # senza upload
```

Cosa fa in più rispetto all'Ad Hoc:

1. **Gate `flutter analyze` + `flutter test` prima dell'archive.** Un build
   number caricato su App Store Connect non si riusa mai: una build rotta
   brucia un numero e venti minuti.
2. **Export con `ios/ExportOptions-AppStore.plist`** (`app-store-connect`,
   firma automatica, `uploadSymbols = true`: senza dSYM i crash di TestFlight
   arrivano come indirizzi esadecimali).
3. **`xcrun altool --validate-app` prima dell'upload**, che intercetta subito
   ciò che altrimenti arriva via mail ore dopo.

In comune con l'Ad Hoc c'è la verifica del pacchetto (`verify_bundle_plists` e
`verify_bundle_entitlements` in `scripts/lib/deploy_lib.sh`): watch app dentro
l'IPA, `UIBackgroundModes:location`, `WKBackgroundModes` con soli valori
documentati da Apple (altrimenti `Invalid Info.plist value` proprio qui, alla
validazione), versioni host/watch allineate, entitlements leggibili. Le stesse
due guardie sull'Info.plist del watch si eseguono sul sorgente con
`tool/check_watch_plist.sh`, che chiama la medesima funzione.

Serve nel file credenziali: `ASC_KEY_ID`, `ASC_ISSUER_ID`, più il `.p8` in
`~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8` (scaricabile una sola
volta). Il record dell'app su App Store Connect deve esistere prima del
primo upload.

Il materiale di submission (scheda IT/EN, review notes, piano screenshot,
checklist) vive in `docs/store/`. La checklist è l'ultima cosa da
percorrere prima di *Add for Review*.

## Spot: import e moderazione

### Ri-eseguire l'import OSM

```bash
dart run tool/import_spots.dart     # dalla repo root, legge .env
```

Idempotente (`on conflict (osm_id)`). Cadenza consigliata: ogni 3-6 mesi —
il mapping kite in OSM cresce di poche decine di elementi all'anno. Se lo
script esce con "risposta PARZIALE da Overpass" non ha scritto nulla:
riprovare più tardi, non forzare.

Il seed curato italiano (`source='curated'`) non viene toccato dall'import:
gli `osm_id` sintetici `seed/it/<slug>` non possono collidere con quelli
reali (`node/<id>`, `way/<id>`).

**L'import può azzerare `country` sulle righe già backfillate**: scrive sempre
quella colonna (da `addr:country`, NULL per quasi tutte le righe italiane) e
l'upsert con `Prefer: resolution=merge-duplicates` la sovrascrive a ogni
riesecuzione. Un trigger (`spots_preserve_country_trg`, da
`20260917094000_spots_country_geo_backfill.sql`) tiene il valore precedente
quando quello in arrivo è NULL, ma **non sostituisce il passo seguente**: va
comunque eseguito dopo ogni import, perché le righe NUOVE (mai viste prima)
nascono comunque con `country=null` in attesa del backfill.

### Backfill del paese su righe italiane

Dopo OGNI import — sempre, non solo la prima volta — eseguire il backfill
per riempire il campo `country='IT'` sulle righe italiane senza paese.
Esegue **solo** l'`UPDATE` (mai l'intero file `..._spots_seed_it.sql`: il suo
primo statement è l'insert del seed curato, che riapplicandolo azzererebbe le
12 coordinate marcate "da rifinire a mano" nella spec — spec §Appendice A).
La query è idempotente (`where country is null`) e usa
`public.spots_looks_italian(lat, lon)`, il predicato geografico installato da
`20260917094000_spots_country_geo_backfill.sql` (multi-riquadro: un bbox
unico marcherebbe italiane anche Svizzera, Slovenia, Croazia, Corsica o
Malta, che stanno dentro il riquadro che contiene l'Italia):

```bash
tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/backfill_country_it.sql
```

Senza questo passo, gli spot importati restano con `country=null` e la UI
mostra un trattino al posto della regione.

### Moderare le proposte

Coda:

```sql
select id, name, lat, lon, admin_area, created_by, proposed_at
  from public.spots where status = 'pending' order by proposed_at;
```

Azioni (solo da SQL editor del dashboard, sono `service_role`):

```sql
select public.spot_approve('<id>');
select public.spot_reject('<id>', 'motivo visibile a chi l''ha proposto');
select public.spot_merge('<id-pending>', '<id-canonico>');
```

`spot_merge` ripunta sessioni, home spot, gruppi e allerte sul canonico e poi
cancella il pending. Fonde i membri se entrambi gli spot hanno un gruppo, e
scarta l'allerta duplicata se l'utente ne aveva una su entrambi.

#### Cosa vede l'utente mentre aspetta

Lo spot proposto è usabile subito dall'autore: compare nella ricerca, si può
attaccare una sessione, lo si può impostare come home spot. Nessun altro lo
vede finché non lo approvi. Se lo rifiuti, vede il motivo che hai scritto.

#### Messaggio d'errore ambiguo: codice 42501

Quando una proposta viene rifiutata dal database con codice `42501`, l'utente
vede "Verifica il nome o il numero di proposte in attesa" — una doppia causa.
Il codice `42501` copre due violazioni di RLS diverse:

- **Limite raggiunto**: già 5 proposte in attesa nello stato `pending` — il
  conteggio nel `WITH CHECK` della policy `spots_propose`
  (`supabase/migrations/20260917091000_spots_rls_search.sql`). Il caso
  dell'insert multi-riga ha una guardia separata, il trigger
  `spots_enforce_pending_limit` nello stesso file: quella alza un codice
  diverso e non ambiguo, `P0001`, che il client distingue già da `42501`.
- **Nome non consentito**: il nome contiene una parola che
  `public.contains_banned_word`, chiamata dentro lo stesso `WITH CHECK`
  (stesso file, `supabase/migrations/20260917091000_spots_rls_search.sql`),
  esclude.

PostgREST non distingue le due cause: dal client, non è possibile sapere quale
sia. Se ricevi una segnalazione "non riesco a proporre", questa informazione è
quello che serve per capire cosa controllare — se il nome ha parole vietate,
oppure se l'utente ha davvero 5 proposte già in attesa.
