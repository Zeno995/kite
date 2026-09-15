# Dev setup — backend Supabase

## Credenziali

`.env` in repo root (mai committato, vedi `.env.example` per il template) con
`SUPABASE_URL`, `SUPABASE_PROJECT_REF`, `SUPABASE_ANON_KEY`,
`SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_DB_PASSWORD`.

Rotazione: `docs/notes/secrets-rotation.md`.

## Run dell'app con backend attivo

```sh
tool/gen_env_app.sh && flutter run --dart-define-from-file=.env.app
```

`tool/gen_env_app.sh` genera `.env.app` (gitignored) con **solo** le chiavi
pubbliche `SUPABASE_URL` e `SUPABASE_ANON_KEY`, estratte da `.env` — mai la
service_role key nei define dell'app. Senza `.env.app`, `flutter run` parte
comunque: `SupabaseEnv.configured` è `false` e l'app resta offline-only
(tracking senza login, spec §8).

### Build release

Sempre e solo via script: `./scripts/deploy_adhoc.sh --no-upload` (Ad Hoc) —
il preflight rifiuta di partire senza `.env.app`. Se proprio serve a mano:

```sh
tool/gen_env_app.sh && flutter build ipa --release --dart-define-from-file=.env.app
```

**Mai Product > Archive da Xcode**: `ios/Flutter/Generated.xcconfig` riusa i
`DART_DEFINES` dell'ultima build, che può essere stata un `flutter run` senza
define. Una release compilata così mostra solo la schermata "Build non
configurata" (`lib/ui/screens/misconfigured_build_screen.dart`) invece di
fingere un feed vuoto. Dettagli: `DEPLOY.md`.

## Operazioni DB

`tool/db.sh` legge `.env` (parser chiave=valore, niente `source`) e passa la
password SOLO via `PGPASSWORD`: l'URL di connessione non contiene credenziali,
quindi non finisce in `ps` né nella history.

```sh
tool/db.sh push               # applica supabase/migrations/*.sql
tool/db.sh psql -c 'select 1' # passthrough di argomenti extra a psql
tool/db.sh psql -f file.sql
tool/db.sh dump               # backups/kite_<UTC>.dump — prima di ogni push
tool/db.sh test               # suite pgTAP (supabase/tests/database/*.sql)
```

`tool/db.sh test` esegue ogni file in una transazione chiusa da `rollback`:
gira sul progetto reale senza lasciare righe. La stessa suite gira in CI
(job `db`) su un database vergine in Docker, dopo aver riapplicato tutte le
migration con `supabase db reset` — è quella la verifica che le migration si
applichino da zero, impossibile in locale finché Docker non è avviato.
**Regola: `tool/db.sh push` solo dopo `tool/db.sh test` verde.**

`supabase/tests/database/30_integrity_hardening_test.sql` è la promozione a
pgTAP di `tool/sql/smoke_integrity_hardening.sql` (N102): gli 8 CHECK di
`session_metrics` e il trigger `blocked_users_sever_follows` sono ora
verificati in CI su un database vergine, non solo a mano. Gli altri file di
`tool/sql/` restano smoke manuali, da lanciare con
`tool/db.sh psql -v ON_ERROR_STOP=1 -f tool/sql/<file>.sql`.

Restore e backup settimanale: `DEPLOY.md` § Backup e restore.

### Connessione via connection pooler

Dal 2026-09-14 l'hostname diretto `db.<project-ref>.supabase.co` non risolve
più (record A senza risposta, AAAA in SERVFAIL): Supabase serve le connessioni
Postgres solo attraverso il connection pooler. `tool/db.sh` si collega quindi a

```
postgresql://postgres.<project-ref>@aws-0-<region>.pooler.supabase.com:5432/postgres
```

- **utente `postgres.<project-ref>`**, non `postgres`: sul pooler il tenant fa
  parte del nome utente. La password resta `SUPABASE_DB_PASSWORD`, sempre via
  `PGPASSWORD`.
- **porta 5432 = session mode**, obbligatoria: la transaction mode (6543) non
  regge le migration (DDL multi-statement) né `pg_dump`/`pg_restore`.
- **regione**: `SUPABASE_DB_REGION` in `.env`, default esplicito `eu-west-1`
  (regione del progetto Kite; si verifica con `supabase projects list`). Per un
  pooler con prefisso diverso da `aws-0-` si sovrascrive l'host per intero con
  `SUPABASE_DB_HOST`. Entrambe le variabili sono facoltative.

Da sistemare: `.github/workflows/db-backup.yml` costruisce ancora l'URL sul
vecchio host diretto, quindi il backup settimanale su CI non può connettersi
finché non viene portato anch'esso sul pooler.

## Migrations

`supabase/migrations/<YYYYMMDDHHMMSS>_<nome>.sql`. Mai modificare una
migration già pushata — sempre una nuova. RLS abilitata su ogni tabella,
deny-by-default.

Applicate di recente:

- `20260908180000_account_privacy.sql` — consenso/età su `profiles`, policy
  `reports_select_own`/`reports_delete_own`, `purge_expired_reports()` + job
  pg_cron giornaliero (`purge-expired-reports`, 03:23). `spot_groups.created_by`
  era già nullable con `on delete set null` da `20260908110000` — quella parte
  non si ripete, ma resta verificata dallo smoke.
  Smoke: `tool/sql/smoke_account_privacy.sql`.
- `20260908190000_reports_resolved_at_and_consent_read.sql` — fix della
  precedente. `get_my_profile()` ritorna anche `consent_at`/`age_confirmed_at`
  (via RPC, non con un `grant select` per colonna: `profiles_select` è
  `using (true)`, un grant esporrebbe le date di consenso di tutti a tutti).
  Nuova colonna `reports.resolved_at`, stampigliata dal trigger
  `reports_stamp_resolved_at` al passaggio a `resolved` e azzerata alla
  riapertura: il job `purge-expired-reports` conta ora i 90 giorni **dalla
  risoluzione** — come dice `docs/legal/privacy.html` — e non più dalla
  creazione. Le righe risolte prima di questa migration non hanno una data di
  risoluzione nota e ricadono su `created_at` (sul progetto reale non ce n'è
  nessuna: `reports` era vuota). Stesso smoke, esteso.

## Bucket Storage

Due bucket, entrambi con limiti dichiarati nel DB (migration
`20260906107000_storage_limits.sql`), non solo lato client:

| bucket    | pubblico | dimensione max | mime                              | path                          |
|-----------|----------|----------------|-----------------------------------|-------------------------------|
| `avatars` | sì       | 256 KB         | `image/jpeg`                      | `<uid>/avatar.jpg` (unico)    |
| `tracks`  | no       | 5 MB           | `application/gzip`                | `<uid>/<sessionId>.json.gz`   |

`tracks` è leggibile dal proprietario e da chiunque possa leggere la
sessione a cui la traccia appartiene (`track_ref` in `session_metrics`):
è la RLS di `sessions` a decidere, non una copia della regola. Il legame
traccia↔sessione è il path (`<uid>/<sessionId>.json.gz` costruito con
`user_id` e `id` della sessione, migration `20260906107001`), non il solo
`track_ref`: quest'ultimo lo sceglie il client e da solo lascerebbe
dichiarare come propria la traccia di un altro.
