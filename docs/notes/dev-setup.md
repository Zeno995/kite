# Dev setup — backend Supabase

## Credenziali

`.env` in repo root (mai committato, vedi `.env.example` per il template) con
`SUPABASE_URL`, `SUPABASE_PROJECT_REF`, `SUPABASE_ANON_KEY`,
`SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_DB_PASSWORD`.

## Run dell'app con backend attivo

```sh
tool/gen_env_app.sh && flutter run --dart-define-from-file=.env.app
```

`tool/gen_env_app.sh` genera `.env.app` (gitignored) con **solo** le chiavi
pubbliche `SUPABASE_URL` e `SUPABASE_ANON_KEY`, estratte da `.env` — mai la
service_role key nei define dell'app. Senza `.env.app`, `flutter run` parte
comunque: `SupabaseEnv.configured` è `false` e l'app resta offline-only
(tracking senza login, spec §8).

## Operazioni DB

`tool/db.sh` sorgente `.env` e costruisce l'URL di connessione al progetto
Supabase remoto (nessuno stack locale):

```sh
tool/db.sh push               # applica supabase/migrations/*.sql
tool/db.sh psql -c 'select 1' # passthrough di argomenti extra a psql
tool/db.sh psql -f file.sql
```

## Migrations

`supabase/migrations/<YYYYMMDDHHMMSS>_<nome>.sql`. Mai modificare una
migration già pushata — sempre una nuova. RLS abilitata su ogni tabella,
deny-by-default.
