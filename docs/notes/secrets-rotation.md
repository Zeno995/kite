# Rotazione dei segreti — runbook

Perché esiste: il 2026-08-04 service_role key e password DB sono finite in una
trascrizione di chat (N192). Finché non vengono ruotate, chi la legge ha
bypass RLS totale e accesso superuser al DB live `xwjmljzunlhhexthtsuf`.

## Dove vive ogni segreto

| Segreto | Dove | Chi lo usa |
|---|---|---|
| `SUPABASE_DB_PASSWORD` | `.env`, secret GitHub `SUPABASE_DB_PASSWORD` (backup) | `tool/db.sh`, `db-backup.yml` |
| `SUPABASE_SERVICE_ROLE_KEY` → `sb_secret_…` | `.env` | `tool/import_spots.dart`, Edge Function (env automatica) |
| `SUPABASE_ANON_KEY` → `sb_publishable_…` | `.env`, `.env.app`, binario app, `supabase-keepalive.yml`, workflow n8n | app, keep-alive |
| `SUPABASE_ACCESS_TOKEN` | `.env` (opzionale), secret GitHub | `supabase functions deploy`, backup |
| `DEEPSEEK_API_KEY` | `.env`, `supabase secrets` | Edge Function `coach` (E10) |
| `SENTRY_DSN` (pubblico), `SENTRY_AUTH_TOKEN` | `.env` | app, upload dSYM |
| `BACKUP_PASSPHRASE` | secret GitHub + password manager | `db-backup.yml` |

## Procedura (ordine obbligato)

1. **Password DB** — dashboard → Project Settings → Database → Reset database
   password. Aggiornare `.env` e il secret GitHub. Verifica: `tool/db.sh psql -Atc 'select 1'`.
   Indipendente dal JWT: farlo SUBITO.
2. **Nuove API key** — Project Settings → API Keys → "Create new API keys":
   una `sb_publishable_…` e una `sb_secret_…`. In `.env`:
   `SUPABASE_ANON_KEY=sb_publishable_…`, `SUPABASE_SERVICE_ROLE_KEY=sb_secret_…`.
   `supabase_flutter` 2.17 accetta la publishable in `publishableKey` (già il
   parametro usato in `lib/main.dart`).
3. `tool/gen_env_app.sh` → rebuild e nuovo deploy (`scripts/deploy_adhoc.sh`):
   il binario con la vecchia anon key smette di funzionare al passo 5.
4. Aggiornare la chiave in `.github/workflows/supabase-keepalive.yml` e nel
   workflow n8n (`docs/ops/n8n-supabase-keepalive.json` → re-import).
5. Project Settings → API Keys → Legacy → **Disable** JWT-based keys. Da qui
   la service_role esposta è morta. Il JWT secret in sé non serve più ruotarlo.
6. `DEEPSEEK_API_KEY`: rigenerare sul portale DeepSeek, poi
   `supabase secrets set DEEPSEEK_API_KEY=…` e `.env`.
7. Annotare data e chi ha ruotato in fondo a questo file.

## Storico

- 2026-09-05: runbook scritto; rotazione NON ancora eseguita (azione utente).
