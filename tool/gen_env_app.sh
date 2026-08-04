#!/usr/bin/env bash
# Genera .env.app (gitignored) con SOLO le chiavi pubbliche destinate al
# binario Flutter — SUPABASE_URL e SUPABASE_ANON_KEY — a partire da .env.
# MAI includere SUPABASE_SERVICE_ROLE_KEY o SUPABASE_DB_PASSWORD qui: quel
# file finisce nei --dart-define dell'app via
#   flutter run --dart-define-from-file=.env.app
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
env_file="$repo_root/.env"
out_file="$repo_root/.env.app"

if [[ ! -f "$env_file" ]]; then
  echo "tool/gen_env_app.sh: manca $env_file (copiare da .env.example e compilare)" >&2
  exit 1
fi

set -a
# shellcheck disable=SC1090
source "$env_file"
set +a

: "${SUPABASE_URL:?SUPABASE_URL mancante in .env}"
: "${SUPABASE_ANON_KEY:?SUPABASE_ANON_KEY mancante in .env}"

cat > "$out_file" <<EOF
SUPABASE_URL=${SUPABASE_URL}
SUPABASE_ANON_KEY=${SUPABASE_ANON_KEY}
EOF

echo "Generato $out_file"
