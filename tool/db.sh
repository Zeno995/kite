#!/usr/bin/env bash
# Wrapper per operazioni DB su Supabase remoto (progetto reale, niente stack
# locale). Legge .env dalla repo root (o da $KITE_ENV_FILE) SENZA `source`,
# mette la password in PGPASSWORD e delega a `supabase db push` / `psql` /
# `pg_dump` / `pg_restore`. Uso:
#   tool/db.sh push                     # applica supabase/migrations/*.sql
#   tool/db.sh psql -c 'select 1'       # passthrough argomenti extra a psql
#   tool/db.sh test                     # supabase/tests/database/*.sql (pgTAP, in rollback)
#   tool/db.sh dump                     # backups/kite_<UTC>.dump (pg_dump -Fc, public+auth)
#   KITE_CONFIRM_RESTORE=yes tool/db.sh restore backups/kite_<UTC>.dump
#
# Perché niente URL con password (N110): l'argv di psql/supabase è leggibile
# in `ps aux` e finisce nella history della shell. PGPASSWORD è letta da
# psql, pg_dump, pg_restore e dal driver pgx della CLI Supabase.
# Perché niente `source .env`: un .env manomesso eseguirebbe comandi
# arbitrari. Il parser sotto è lo stesso contratto di `_loadEnv` in
# tool/import_spots.dart (chiave=valore, commenti #, virgolette opzionali).
#
# Perché il pooler e non `db.<ref>.supabase.co` (E10.0-infra): quell'hostname
# diretto non risolve più (A senza risposta, AAAA SERVFAIL) — Supabase serve
# ormai le connessioni Postgres solo via connection pooler. L'host è
# `aws-0-<region>.pooler.supabase.com`, l'utente diventa `postgres.<ref>` e si
# usa la SESSION mode sulla porta 5432: la transaction mode (6543) non regge
# né le migration (DDL multi-statement) né `pg_dump`/`pg_restore`.
# La regione non si indovina: si legge da SUPABASE_DB_REGION in .env, con
# default esplicito `eu-west-1` (regione del progetto Kite, verificabile con
# `supabase projects list`). Se il progetto finisse su un pooler con prefisso
# diverso da `aws-0-`, SUPABASE_DB_HOST sovrascrive l'host per intero.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
env_file="${KITE_ENV_FILE:-$repo_root/.env}"
backup_dir="${KITE_BACKUP_DIR:-$repo_root/backups}"

if [[ ! -f "$env_file" ]]; then
  echo "tool/db.sh: manca $env_file (copiare da .env.example e compilare)" >&2
  exit 1
fi

load_env() {
  local line key value
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line#"${line%%[![:space:]]*}"}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    [[ "$line" == *=* ]] || continue
    key="${line%%=*}"
    value="${line#*=}"
    key="${key%"${key##*[![:space:]]}"}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    if [[ ${#value} -ge 2 && ( "$value" == \"*\" || "$value" == \'*\' ) ]]; then
      value="${value:1:${#value}-2}"
    fi
    [[ "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    printf -v "$key" '%s' "$value"
    # shellcheck disable=SC2163  # $key contiene il NOME della variabile da esportare, non un valore letterale: è voluto.
    export "$key"
  done < "$env_file"
}
load_env

: "${SUPABASE_PROJECT_REF:?SUPABASE_PROJECT_REF mancante in $env_file}"
: "${SUPABASE_DB_PASSWORD:?SUPABASE_DB_PASSWORD mancante in $env_file}"

export PGPASSWORD="$SUPABASE_DB_PASSWORD"
db_region="${SUPABASE_DB_REGION:-eu-west-1}"
db_host="${SUPABASE_DB_HOST:-aws-0-${db_region}.pooler.supabase.com}"
# Porta 5432 = session mode: obbligatoria per DDL, migration, dump e restore.
DB_URL="postgresql://postgres.${SUPABASE_PROJECT_REF}@${db_host}:5432/postgres"

cmd="${1:-}"
shift || true

case "$cmd" in
  push)
    supabase db push --db-url "$DB_URL" "$@"
    ;;
  psql)
    psql "$DB_URL" "$@"
    ;;
  test)
    shopt -s nullglob
    tests=("$repo_root"/supabase/tests/database/*.sql)
    if [[ ${#tests[@]} -eq 0 ]]; then
      echo "tool/db.sh test: nessun file in supabase/tests/database" >&2
      exit 1
    fi
    failed=0
    for t in "${tests[@]}"; do
      echo "── $(basename "$t")"
      if out="$(psql "$DB_URL" -X -q -v ON_ERROR_STOP=1 -f "$t" 2>&1)"; then
        printf '%s\n' "$out"
        # `not ok` è il fallimento di una singola asserzione; la riga
        # "# Looks like you planned N tests but ran M" di finish() è un
        # plan sbagliato — pg_prove la considera rossa, e anche noi.
        grep -qE '^not ok|# Looks like' <<<"$out" && failed=1
      else
        printf '%s\n' "$out" >&2
        failed=1
      fi
    done
    if [[ "$failed" -ne 0 ]]; then
      echo "tool/db.sh test: FALLITO (nessuna modifica applicata: ogni file finisce con rollback)" >&2
      exit 1
    fi
    echo "tool/db.sh test: suite pgTAP verde"
    ;;
  dump)
    mkdir -p "$backup_dir"
    out="$backup_dir/kite_$(date -u +%Y%m%dT%H%M%SZ).dump"
    pg_dump "$DB_URL" -Fc --no-owner --no-privileges -n public -n auth -f "$out" "$@"
    echo "tool/db.sh: dump scritto in $out"
    ;;
  restore)
    file="${1:-}"
    if [[ -z "$file" ]]; then
      echo "tool/db.sh: uso: KITE_CONFIRM_RESTORE=yes tool/db.sh restore <file.dump>" >&2
      exit 1
    fi
    if [[ "${KITE_CONFIRM_RESTORE:-}" != "yes" ]]; then
      echo "tool/db.sh: restore DISTRUTTIVO sul DB live ($SUPABASE_PROJECT_REF). Rilanciare con KITE_CONFIRM_RESTORE=yes" >&2
      exit 1
    fi
    pg_restore --no-owner --no-privileges -n public --clean --if-exists -d "$DB_URL" "$file"
    ;;
  *)
    echo "tool/db.sh: comando sconosciuto '$cmd' (usare: push | psql | test | dump | restore <file>)" >&2
    exit 1
    ;;
esac
