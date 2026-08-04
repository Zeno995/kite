#!/usr/bin/env bash
# Wrapper per operazioni DB su Supabase remoto (progetto reale, niente stack
# locale). Sorgente .env dalla repo root, costruisce DB_URL e delega a
# `supabase db push` / `psql`. Uso:
#   tool/db.sh push               # applica supabase/migrations/*.sql
#   tool/db.sh psql -c 'select 1' # passthrough argomenti extra a psql
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
env_file="$repo_root/.env"

if [[ ! -f "$env_file" ]]; then
  echo "tool/db.sh: manca $env_file (copiare da .env.example e compilare)" >&2
  exit 1
fi

set -a
# shellcheck disable=SC1090
source "$env_file"
set +a

: "${SUPABASE_PROJECT_REF:?SUPABASE_PROJECT_REF mancante in .env}"
: "${SUPABASE_DB_PASSWORD:?SUPABASE_DB_PASSWORD mancante in .env}"

DB_URL="postgresql://postgres:${SUPABASE_DB_PASSWORD}@db.${SUPABASE_PROJECT_REF}.supabase.co:5432/postgres"

cmd="${1:-}"
shift || true

case "$cmd" in
  push)
    supabase db push --db-url "$DB_URL" "$@"
    ;;
  psql)
    psql "$DB_URL" "$@"
    ;;
  *)
    echo "tool/db.sh: comando sconosciuto '$cmd' (usare: push | psql)" >&2
    exit 1
    ;;
esac
