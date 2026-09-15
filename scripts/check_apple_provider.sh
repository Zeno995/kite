#!/usr/bin/env bash
#
# Il provider Apple è attivo sul progetto Supabase LIVE?
#
# supabase/config.toml governa solo lo stack locale di `supabase start`: il
# dashboard è l'unica fonte di verità per il progetto remoto. Finché il
# provider è spento, ogni tentativo di login risponde
#   400 {"error":"Unsupported provider: provider is not enabled"}
# e l'app mostra soltanto «Accesso non riuscito.»
# (lib/ui/foundation/widgets/login_sheet.dart:30): community, publish,
# follow e leaderboard restano inaccessibili senza che nulla dica perché.
#
#   ./scripts/check_apple_provider.sh
#   SUPABASE_URL=… SUPABASE_ANON_KEY=… ./scripts/check_apple_provider.sh
#
# Exit: 0 attivo · 1 spento · 2 verifica non eseguibile (env, rete, formato).
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

ENV_APP="${KITE_ENV_APP:-.env.app}"

if [[ -z "${SUPABASE_URL:-}" || -z "${SUPABASE_ANON_KEY:-}" ]]; then
  [[ -f "$ENV_APP" ]] || {
    echo "✗ $ENV_APP mancante: generalo con tool/gen_env_app.sh" >&2
    exit 2
  }
  set -a
  # shellcheck source=/dev/null
  source "$ENV_APP"
  set +a
fi

[[ -n "${SUPABASE_URL:-}" ]]      || { echo "✗ SUPABASE_URL mancante" >&2; exit 2; }
[[ -n "${SUPABASE_ANON_KEY:-}" ]] || { echo "✗ SUPABASE_ANON_KEY mancante" >&2; exit 2; }

BASE="${SUPABASE_URL%/}"

SETTINGS=$(curl -fsS --max-time 15 "$BASE/auth/v1/settings" \
  -H "apikey: $SUPABASE_ANON_KEY") || {
  echo "✗ GoTrue non raggiungibile: $BASE/auth/v1/settings" >&2
  exit 2
}

if command -v jq >/dev/null 2>&1; then
  APPLE=$(printf '%s' "$SETTINGS" | jq -r '.external.apple // "missing"')
else
  APPLE=$(printf '%s' "$SETTINGS" | python3 -c \
    'import json,sys; print(str(json.load(sys.stdin).get("external",{}).get("apple","missing")).lower())')
fi

case "$APPLE" in
  true)
    echo "✓ provider Apple attivo su $BASE"
    ;;
  false|missing)
    cat >&2 <<'MSG'
✗ Provider Apple NON attivo sul progetto live.
  Dashboard Supabase → Authentication → Sign In / Providers → Apple:
    · Enable Sign in with Apple: ON
    · Authorized Client IDs: com.enzocorsiero.kite
  Passi completi e diagnosi: docs/notes/apple-signin-setup.md
MSG
    exit 1
    ;;
  *)
    echo "✗ Risposta inattesa da /auth/v1/settings: external.apple = $APPLE" >&2
    exit 2
    ;;
esac
