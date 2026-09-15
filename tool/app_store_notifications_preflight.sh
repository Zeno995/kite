#!/usr/bin/env bash
# Preflight del deploy della Edge Function `app_store_notifications` (E10.13).
#
# Perché esiste: fra questa function e il database c'è una dipendenza d'ordine
# che, sbagliata, non si vede in compilazione e non si vede nei test — si vede
# solo in produzione, come `500` su ogni notifica Apple.
#
#   `app_store_notifications/index.ts` chiama `public.upsert_entitlement` con
#   UNDICI argomenti: i dieci di E10.11 più `p_preserve_revoked`, aggiunto da
#   `20260916090000_entitlement_revocation_sticky.sql`. Quella migration fa
#   `drop` + `create`, quindi sul DB esiste una firma sola. Se la function
#   arriva su un database fermo alla versione a dieci argomenti, PostgREST non
#   risolve l'RPC (PGRST202) e ogni notifica diventa `500 server`. Per Apple è
#   un retry — cinque tentativi in tre giorni — dopodiché la notifica è persa e
#   l'entitlement resta indietro per sempre: rinnovi non registrati, rimborsi
#   che non tolgono il premium.
#
# Lo stesso vincolo vale al contrario: non si torna indietro con la migration
# lasciando su la function. Questo script controlla la direzione che si può
# controllare da qui, cioè che il DB sia pronto per la function.
#
# Uso:
#   tool/app_store_notifications_preflight.sh \
#     && supabase functions deploy app_store_notifications --project-ref "$SUPABASE_PROJECT_REF"
#
# Verifica, in ordine: la tabella di log con RLS attiva, le tre funzioni SQL
# che la function chiama, la firma a undici argomenti di `upsert_entitlement`,
# i due secret del progetto.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
env_file="${KITE_ENV_FILE:-$repo_root/.env}"
failed=0

say_missing() {
  printf '  ✗ %s\n' "$1" >&2
  failed=1
}

echo "app_store_notifications preflight — dipendenze di schema"

# ------------------------------------------------------------------
# 1. Tabella di log: deve esistere e avere RLS abilitata. Non ha né deve avere
#    policy — ci scrive solo il service_role attraverso le funzioni sotto.
# ------------------------------------------------------------------
tables_sql="
select t.name || case when to_regclass('public.' || t.name) is null
                      then ' (tabella assente)'
                      else ' (RLS non abilitata)' end
  from (values ('app_store_notifications'), ('entitlements')) as t(name)
 where to_regclass('public.' || t.name) is null
    or not (select c.relrowsecurity from pg_class c
             where c.oid = to_regclass('public.' || t.name));
"

# ------------------------------------------------------------------
# 2. Funzioni SQL chiamate dalla function, con la firma ESATTA e EXECUTE per
#    service_role. La riga di `upsert_entitlement` è il cuore del preflight:
#    undici argomenti, l'ultimo `boolean`. `to_regprocedure` torna null se
#    quella firma non c'è — che è esattamente il caso "migration non
#    applicata, o rollback fatto sotto i piedi della function".
# ------------------------------------------------------------------
functions_sql="
select f.sig || case when to_regprocedure(f.sig) is null
                     then ' (funzione assente con questa firma)'
                     else ' (EXECUTE non concessa a service_role)' end
  from (values
         ('public.claim_app_store_notification(text,text,text,text,timestamptz)'),
         ('public.mark_app_store_notification_applied(text)'),
         ('public.entitlement_owner(text)'),
         ('public.upsert_entitlement(text,uuid,text,text,timestamptz,timestamptz,timestamptz,boolean,text,timestamptz,boolean)')
       ) as f(sig)
 where to_regprocedure(f.sig) is null
    or not has_function_privilege('service_role', to_regprocedure(f.sig), 'EXECUTE');
"

# La query va eseguita dentro un `if`, non in un'assegnazione nuda: con
# `set -e` un `tool/db.sh` che fallisce (.env assente, DB irraggiungibile,
# password sbagliata) interromperebbe lo script QUI, stampando l'errore grezzo
# di psql e saltando il blocco riassuntivo in fondo. L'esito sarebbe comunque
# fail-closed — exit != 0, quindi il `&& supabase functions deploy` non parte —
# ma chi legge non vedrebbe la riga che conta, «non deployare». Così invece il
# database irraggiungibile è un ✗ come gli altri, con la ragione sotto.
db_stderr="$(mktemp)"
trap 'rm -f "$db_stderr"' EXIT
db_unreachable=0

if ! missing="$("$repo_root/tool/db.sh" psql -X -q -t -A -v ON_ERROR_STOP=1 \
  -c "$tables_sql" -c "$functions_sql" 2>"$db_stderr")"; then
  db_unreachable=1
  missing=""
  say_missing "database non interrogabile: lo schema non è stato verificato"
  while IFS= read -r row; do
    [[ -z "$row" ]] && continue
    printf '      %s\n' "$row" >&2
  done <"$db_stderr"
fi

if [[ -n "$missing" ]]; then
  while IFS= read -r row; do
    [[ -z "$row" ]] && continue
    say_missing "$row"
  done <<<"$missing"
elif [[ "$db_unreachable" -eq 0 ]]; then
  echo "  ✓ tabella di log, funzioni di idempotenza e upsert_entitlement a 11 argomenti"
fi

# ------------------------------------------------------------------
# 3. Secret del progetto. Nessuno dei due è opzionale:
#    - senza `APP_STORE_BUNDLE_ID` la function risponde 500 a tutto;
#    - senza `APP_STORE_APP_APPLE_ID` risponde 500 a tutto ciò che arriva da
#      Production, perché SignedDataVerifier lo pretende in quell'ambiente.
#      L'id numerico si legge su App Store Connect e non esiste finché non è
#      stata creata la scheda dell'app.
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
  failed=1
else
  for name in APP_STORE_BUNDLE_ID APP_STORE_APP_APPLE_ID; do
    if grep -q "\b${name}\b" <<<"$secrets"; then
      echo "  ✓ secret $name presente"
    else
      say_missing "secret $name mancante (supabase secrets set $name=...)"
    fi
  done
fi

if [[ "$failed" -ne 0 ]]; then
  cat >&2 <<'EOF'

app_store_notifications preflight: FALLITO — non deployare.

- Se manca `upsert_entitlement(...,boolean)` a undici argomenti, sul DB non c'è
  `20260916090000_entitlement_revocation_sticky.sql`: `tool/db.sh push` prima,
  poi rilanciare. Deployare adesso significa 500 su ogni notifica Apple.
- Se mancano i secret, servono prima della scheda app su App Store Connect:
  APP_STORE_APP_APPLE_ID è l'id numerico che compare lì.
- Se il database non è interrogabile, il preflight non ha potuto dire NULLA
  sullo schema: controllare `.env` (SUPABASE_PROJECT_REF, SUPABASE_DB_PASSWORD)
  e la raggiungibilità del pooler, poi rilanciare. Un errore di lettura non è
  un via libera.
EOF
  exit 1
fi

echo "app_store_notifications preflight: ok — si può deployare"
