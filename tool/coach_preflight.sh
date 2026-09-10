#!/usr/bin/env bash
# Preflight del deploy della Edge Function `coach`.
#
# Perché esiste: `coach` è committata da E10.2 ma non è deployabile finché lo
# schema che consuma non è sul DB. La dipendenza che manca oggi è
# `public.has_premium_for(uuid)`, creata dalla migration `entitlements` di
# E10.11: senza, PostgREST risponde PGRST202 e la function restituisce
# `500 server misconfigured` a **ogni** richiesta. Il gate è fail-closed
# (nessuno passa il controllo premium per errore), quindi non è un buco di
# sicurezza: è una function inutile finché la migration non c'è.
#
# Fino a questo script il blocco era solo scritto in DEPLOY.md. Qui diventa un
# comando che o dice "ok" o esce diverso da zero con l'elenco di ciò che manca:
#
#   tool/coach_preflight.sh && supabase functions deploy coach --project-ref "$SUPABASE_PROJECT_REF"
#
# Verifica, in ordine: tabelle coach_* con RLS attiva, funzioni SQL consumate
# dalla function con EXECUTE per service_role, secret del progetto.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
env_file="${KITE_ENV_FILE:-$repo_root/.env}"
failed=0

say_missing() {
  printf '  ✗ %s\n' "$1" >&2
  failed=1
}

echo "coach preflight — dipendenze di schema"

# ------------------------------------------------------------------
# 1. Tabelle: devono esistere e avere RLS abilitata (nessuna di queste ha
#    policy per il client: le scrive solo la Edge Function con service_role).
# ------------------------------------------------------------------
tables_sql="
select t.name || case when to_regclass('public.' || t.name) is null
                      then ' (tabella assente)'
                      else ' (RLS non abilitata)' end
  from (values ('coach_consent'), ('coach_insights'), ('coach_quota'),
               ('coach_cache_claims')) as t(name)
 where to_regclass('public.' || t.name) is null
    or not (select c.relrowsecurity from pg_class c
             where c.oid = to_regclass('public.' || t.name));
"

# ------------------------------------------------------------------
# 2. Funzioni: devono esistere con la firma esatta che la function chiama e
#    avere EXECUTE per service_role. `to_regprocedure` torna null se la
#    funzione non c'è, quindi la query non solleva su schema incompleto.
# ------------------------------------------------------------------
functions_sql="
select f.sig || case when to_regprocedure(f.sig) is null
                     then ' (funzione assente)'
                     else ' (EXECUTE non concessa a service_role)' end
  from (values ('public.has_premium_for(uuid)'),
               ('public.coach_consent_active(uuid)'),
               ('public.coach_quota_consume(uuid,integer)'),
               ('public.coach_cache_claim(uuid,text,text,integer)'),
               ('public.coach_cache_release(uuid,text,text)')) as f(sig)
 where to_regprocedure(f.sig) is null
    or not has_function_privilege('service_role', to_regprocedure(f.sig), 'EXECUTE');
"

missing="$("$repo_root/tool/db.sh" psql -X -q -t -A -v ON_ERROR_STOP=1 \
  -c "$tables_sql" -c "$functions_sql")"

if [[ -n "$missing" ]]; then
  while IFS= read -r row; do
    [[ -z "$row" ]] && continue
    say_missing "$row"
  done <<<"$missing"
else
  echo "  ✓ tabelle e funzioni coach_* presenti, EXECUTE a service_role"
fi

# ------------------------------------------------------------------
# 3. Secret del progetto. `COACH_PSEUDO_SALT` non è opzionale in pratica: se
#    manca la function ripiega sulla service role key, che invece va ruotata —
#    e ruotarla invaliderebbe in blocco la cache degli insight.
# ------------------------------------------------------------------
project_ref="${SUPABASE_PROJECT_REF:-}"
if [[ -z "$project_ref" && -f "$env_file" ]]; then
  project_ref="$(sed -n 's/^[[:space:]]*SUPABASE_PROJECT_REF[[:space:]]*=[[:space:]]*//p' "$env_file" \
    | head -1 | tr -d "\"'" )"
fi

if [[ -z "$project_ref" ]]; then
  echo "  ! SUPABASE_PROJECT_REF non trovato: salto il controllo dei secret" >&2
elif ! command -v supabase >/dev/null 2>&1; then
  echo "  ! CLI supabase non installata: salto il controllo dei secret" >&2
elif ! secrets="$(supabase secrets list --project-ref "$project_ref" 2>&1)"; then
  # Tipicamente: `supabase login` non fatto. Non è un motivo per dire "ok".
  echo "  ! impossibile leggere i secret (login?): controllarli a mano" >&2
  printf '%s\n' "$secrets" >&2
else
  for name in DEEPSEEK_API_KEY COACH_PSEUDO_SALT; do
    if grep -q "\b${name}\b" <<<"$secrets"; then
      echo "  ✓ secret $name presente"
    else
      say_missing "secret $name mancante (supabase secrets set $name=...)"
    fi
  done
fi

if [[ "$failed" -ne 0 ]]; then
  cat >&2 <<'EOF'

coach preflight: FALLITO — non deployare `coach`.
Se manca `public.has_premium_for(uuid)`, la migration `entitlements` di E10.11
non è ancora su DB: `tool/db.sh push` prima, poi rilanciare questo script.
EOF
  exit 1
fi

echo "coach preflight: ok — si può deployare"
