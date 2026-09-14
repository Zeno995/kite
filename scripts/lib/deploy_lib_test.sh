#!/usr/bin/env bash
#
# Suite della libreria di deploy. Bash puro, si esegue con:
#   bash scripts/lib/deploy_lib_test.sh
# Nessun accesso di rete, nessun profilo reale: i fixture sono qui sotto.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../.."

# shellcheck source=scripts/lib/deploy_lib.sh
source scripts/lib/deploy_lib.sh

PASS=0
FAIL=0

check() { # descrizione, atteso, ottenuto
  if [[ "$2" == "$3" ]]; then
    PASS=$((PASS + 1))
    printf '  ✓ %s\n' "$1"
  else
    FAIL=$((FAIL + 1))
    printf '  ✗ %s\n      atteso: [%s]\n    ottenuto: [%s]\n' "$1" "$2" "$3"
  fi
}

# UDID inventati ma con la forma reale (iPhone: 8+16 hex; watch: idem).
readonly PHONE_UDID='00008120-000A2D0E1E38C01E'
readonly WATCH_UDID='00008301-001C55D40C21001E'

fixture_profile() { # $1 = ExpirationDate ISO, $2... = UDID provisionati
  local exp="$1"; shift
  printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
    '<plist version="1.0">' '<dict>' \
    '	<key>Name</key>' '	<string>Kite Ad Hoc</string>'
  if [[ $# -gt 0 ]]; then
    printf '%s\n' '	<key>ProvisionedDevices</key>' '	<array>'
    local udid
    for udid in "$@"; do printf '		<string>%s</string>\n' "$udid"; done
    printf '%s\n' '	</array>'
  fi
  printf '%s\n' '	<key>ExpirationDate</key>' "	<date>$exp</date>" \
    '</dict>' '</plist>'
}

echo 'profile_devices'
check 'elenca i device provisionati' \
  "$PHONE_UDID
$WATCH_UDID" \
  "$(fixture_profile '2027-01-01T00:00:00Z' "$PHONE_UDID" "$WATCH_UDID" | profile_devices)"
check 'profilo senza array: nessun device' \
  '' "$(fixture_profile '2027-01-01T00:00:00Z' | profile_devices)"

echo 'profile_has_device'
fixture_profile '2027-01-01T00:00:00Z' "$PHONE_UDID" "$WATCH_UDID" \
  | profile_has_device "$WATCH_UDID"
check 'trova il watch fra i device' '0' "$?"
fixture_profile '2027-01-01T00:00:00Z' "$PHONE_UDID" | profile_has_device "$WATCH_UDID"
check 'profilo col solo iPhone: watch assente' '1' "$?"
fixture_profile '2027-01-01T00:00:00Z' | profile_has_device "$WATCH_UDID"
check 'profilo senza device: watch assente' '1' "$?"

echo 'profile_expiration_iso'
check 'legge ExpirationDate' '2027-01-01T00:00:00Z' \
  "$(fixture_profile '2027-01-01T00:00:00Z' "$PHONE_UDID" | profile_expiration_iso)"

echo 'profile_days_left'
NOW=$(TZ=UTC date -j -f '%Y-%m-%dT%H:%M:%SZ' '2026-12-02T00:00:00Z' +%s)
check 'giorni mancanti alla scadenza' '30' \
  "$(profile_days_left '2027-01-01T00:00:00Z' "$NOW")"
check 'profilo scaduto: giorni negativi' '-31' \
  "$(profile_days_left '2026-11-01T00:00:00Z' "$NOW")"
profile_days_left '' "$NOW" >/dev/null
check 'data assente: errore, non zero silenzioso' '2' "$?"
profile_days_left 'mai' "$NOW" >/dev/null
check 'data illeggibile: errore, non zero silenzioso' '2' "$?"

echo 'deploy_env_path'
check 'default fuori dal repo' "$HOME/Projects/Personal/ipa-store/credentials/.env" \
  "$(deploy_env_path)"
check 'sovrascrivibile con KITE_DEPLOY_ENV' '/tmp/kite-deploy.env' \
  "$(KITE_DEPLOY_ENV=/tmp/kite-deploy.env deploy_env_path)"

echo 'load_deploy_env'
TMP_ENV=$(mktemp)
{
  printf 'IPA_STORE_URL=https://example.invalid/apps\n'
  printf 'IPA_STORE_EMAIL=deploy@example.invalid\n'
  printf 'IPA_STORE_PASSWORD=segreto-che-non-deve-girare\n'
  printf 'KITE_WATCH_UDID=%s\n' "$WATCH_UDID"
} >"$TMP_ENV"
(
  KITE_DEPLOY_ENV="$TMP_ENV"
  load_deploy_env
  [[ "${IPA_STORE_URL:-}" == 'https://example.invalid/apps' && "${KITE_WATCH_UDID:-}" == "$WATCH_UDID" ]]
)
check 'legge le variabili del file credenziali' '0' "$?"

# Il punto del caricamento selettivo: il preflight ha bisogno del solo UDID del
# watch, e la password dello store non deve esistere nell'ambiente durante i
# venti minuti di `flutter build ipa`.
check 'carica solo le chiavi richieste' "$WATCH_UDID|assente" \
  "$(
    KITE_DEPLOY_ENV="$TMP_ENV"
    load_deploy_env KITE_WATCH_UDID
    printf '%s|%s' "${KITE_WATCH_UDID:-assente}" "${IPA_STORE_PASSWORD:-assente}"
  )"

# Non esporta: un processo figlio non vede la password nemmeno dopo il load.
check 'le variabili non sono esportate ai processi figli' 'assente' \
  "$(
    KITE_DEPLOY_ENV="$TMP_ENV"
    load_deploy_env
    bash -c 'printf "%s" "${IPA_STORE_PASSWORD:-assente}"'
  )"

# Un file di credenziali non è uno script: niente `source`, niente esecuzione.
printf 'IPA_STORE_EMAIL=$(touch %s)\n' "$TMP_ENV.eseguito" >>"$TMP_ENV"
(
  KITE_DEPLOY_ENV="$TMP_ENV"
  load_deploy_env IPA_STORE_EMAIL >/dev/null 2>&1
)
check 'nessun comando eseguito dal file credenziali' 'no' \
  "$([[ -e "$TMP_ENV.eseguito" ]] && echo si || echo no)"
rm -f "$TMP_ENV.eseguito"

echo 'deploy_env_value'
check 'stampa il valore della chiave' "$WATCH_UDID" \
  "$(KITE_DEPLOY_ENV="$TMP_ENV" deploy_env_value KITE_WATCH_UDID)"
(
  KITE_DEPLOY_ENV="$TMP_ENV"
  deploy_env_value KITE_WATCH_UDID >/dev/null
  [[ -z "${KITE_WATCH_UDID:-}" ]]
)
check 'non lascia nulla nel chiamante' '0' "$?"
KITE_DEPLOY_ENV="$TMP_ENV" deploy_env_value CHIAVE_ASSENTE >/dev/null
check 'chiave assente: exit 2, distinguibile da valore vuoto' '2' "$?"
KITE_DEPLOY_ENV=/tmp/kite-nessun-file-$$ deploy_env_value KITE_WATCH_UDID >/dev/null
check 'file assente: exit 1' '1' "$?"

rm -f "$TMP_ENV"
KITE_DEPLOY_ENV=/tmp/kite-nessun-file-$$ load_deploy_env
check 'file assente: exit 1, nessun crash' '1' "$?"

printf '\n%s passati, %s falliti\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
