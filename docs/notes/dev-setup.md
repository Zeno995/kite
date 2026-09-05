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
```

Restore e backup settimanale: `DEPLOY.md` § Backup e restore.

## Migrations

`supabase/migrations/<YYYYMMDDHHMMSS>_<nome>.sql`. Mai modificare una
migration già pushata — sempre una nuova. RLS abilitata su ogni tabella,
deny-by-default.
