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

: "${SUPABASE_URL:?SUPABASE_URL mancante in .env}"
: "${SUPABASE_ANON_KEY:?SUPABASE_ANON_KEY mancante in .env}"

{
  echo "SUPABASE_URL=${SUPABASE_URL}"
  echo "SUPABASE_ANON_KEY=${SUPABASE_ANON_KEY}"
  # Services ID Apple per il flusso web di Sign in with Apple (A92): pubblico
  # come l'anon key, finisce comunque nel binario. Vuoto = fuori da iOS il
  # bottone Apple non compare affatto.
  echo "APPLE_SERVICE_ID=${APPLE_SERVICE_ID:-}"
  # Client id OAuth di Google (N46): il Web client è l'audience che Supabase
  # verifica, quello iOS serve al flusso nativo su iPhone. Pubblici come
  # l'anon key. Vuoti = il bottone Google non compare.
  echo "GOOGLE_IOS_CLIENT_ID=${GOOGLE_IOS_CLIENT_ID:-}"
  echo "GOOGLE_SERVER_CLIENT_ID=${GOOGLE_SERVER_CLIENT_ID:-}"
  # Opzionale: senza SENTRY_DSN l'app parte con il crash reporting spento.
  [[ -n "${SENTRY_DSN:-}" ]] && echo "SENTRY_DSN=${SENTRY_DSN}"
} > "$out_file"

echo "Generato $out_file"
