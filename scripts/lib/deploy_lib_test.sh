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

echo 'load_env_file'
# Il .env della repo tiene SUPABASE_SERVICE_ROLE_KEY e SUPABASE_DB_PASSWORD
# accanto alle SENTRY_*: leggerlo intero, o esportarlo, metterebbe quelle due
# chiavi nell'ambiente di xcodebuild e di ogni build phase.
REPO_ENV=$(mktemp)
{
  printf 'SUPABASE_SERVICE_ROLE_KEY=chiave-che-bypassa-la-RLS\n'
  printf 'SUPABASE_DB_PASSWORD=password-del-database\n'
  printf 'SENTRY_AUTH_TOKEN=token-sentry\n'
  printf 'SENTRY_ORG=kite\n'
} >"$REPO_ENV"
check 'carica solo le chiavi richieste dal file indicato' 'token-sentry|kite|assente|assente' \
  "$(
    load_env_file "$REPO_ENV" SENTRY_AUTH_TOKEN SENTRY_ORG
    printf '%s|%s|%s|%s' "${SENTRY_AUTH_TOKEN:-assente}" "${SENTRY_ORG:-assente}" \
      "${SUPABASE_SERVICE_ROLE_KEY:-assente}" "${SUPABASE_DB_PASSWORD:-assente}"
  )"
check 'le chiavi non finiscono nell'"'"'ambiente dei processi figli' 'assente' \
  "$(
    load_env_file "$REPO_ENV" SENTRY_AUTH_TOKEN
    bash -c 'printf "%s" "${SENTRY_AUTH_TOKEN:-assente}"'
  )"
printf 'SENTRY_PROJECT=$(touch %s)\n' "$REPO_ENV.eseguito" >>"$REPO_ENV"
(load_env_file "$REPO_ENV" SENTRY_PROJECT >/dev/null 2>&1)
check 'nessun comando eseguito dal file' 'no' \
  "$([[ -e "$REPO_ENV.eseguito" ]] && echo si || echo no)"
rm -f "$REPO_ENV" "$REPO_ENV.eseguito"
load_env_file "/tmp/kite-nessun-file-$$" SENTRY_ORG
check 'file assente: exit 1, nessun crash' '1' "$?"

echo 'deploy_adhoc.sh: segreti fuori dall'"'"'ambiente della build'
# Il difetto che questi due controlli chiudono: il .env della repo veniva letto
# intero e ogni chiave esportata prima di `flutter build ipa`, cioè service role
# key e password del DB nell'ambiente di xcodebuild e delle build phase (due
# delle quali stampano l'ambiente nel .xcactivitylog).
check 'nessuna variabile esportata nello script' '' \
  "$(grep -n '^[[:space:]]*export ' scripts/deploy_adhoc.sh)"
check 'dal .env della repo legge solo le tre SENTRY_*' \
  'SENTRY_AUTH_TOKEN SENTRY_ORG SENTRY_PROJECT' \
  "$(sed -n 's/^load_env_file "\$ROOT\/\.env" //p' scripts/deploy_adhoc.sh | sed 's/ *|| true$//')"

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

echo 'json_login_body'
# Una password realistica generata da un password manager: virgolette,
# backslash, dollaro, backtick e spazio. Nell'heredoc non quotato di prima
# ognuno di questi rompeva il body (il dollaro veniva pure espanso da bash).
BAD_PASS='p"a\s$w`o rd'
BODY=$(json_login_body 'rider+kite@example.test' "$BAD_PASS")
check 'email round-trip' 'rider+kite@example.test' \
  "$(printf '%s' "$BODY" | python3 -c 'import json,sys; print(json.load(sys.stdin)["email"])')"
check 'password round-trip con caratteri speciali' "$BAD_PASS" \
  "$(printf '%s' "$BODY" | python3 -c 'import json,sys; print(json.load(sys.stdin)["password"])')"
check 'body su una riga sola' '1' "$(printf '%s\n' "$BODY" | wc -l | tr -d ' ')"

echo 'next_build_number / set_pubspec_build'
TMP_PUBSPEC=$(mktemp)
printf 'name: kite\nversion: 1.0.0+3\n' >"$TMP_PUBSPEC"
check 'build successivo' '4' "$(next_build_number "$TMP_PUBSPEC")"
check 'nome della versione' '1.0.0' "$(version_name "$(pubspec_version "$TMP_PUBSPEC")")"
set_pubspec_build "$TMP_PUBSPEC" '1.0.0' '4'
check 'pubspec riscritto' 'version: 1.0.0+4' "$(grep '^version:' "$TMP_PUBSPEC")"
printf 'name: kite\nversion: 1.0.0\n' >"$TMP_PUBSPEC"
next_build_number "$TMP_PUBSPEC" >/dev/null
check 'versione senza +N: errore, non build 1' '2' "$?"
rm -f "$TMP_PUBSPEC"

echo 'commit_bump'
REPO=$(mktemp -d)
(
  cd "$REPO" || exit 9
  git init -q .
  git config user.email 'test@example.invalid'
  git config user.name 'Test'
  printf 'version: 1.0.0+3\n' >pubspec.yaml
  printf 'x\n' >altro.txt
  git add pubspec.yaml altro.txt
  git commit -q -m 'initial'
  printf 'version: 1.0.0+4\n' >pubspec.yaml
  printf 'modificato\n' >altro.txt
  git add altro.txt   # file già in stage: lo scenario del difetto
  commit_bump 4
)
check 'commit riuscito' '0' "$?"
check 'messaggio del commit' 'bump: build 4' "$(git -C "$REPO" log -1 --pretty=%s)"
check 'il commit tocca solo pubspec.yaml' 'pubspec.yaml' \
  "$(git -C "$REPO" show --name-only --pretty=format: HEAD | tr -d '\n')"
check 'il file già in stage resta in stage' 'altro.txt' \
  "$(git -C "$REPO" diff --cached --name-only | tr -d '\n')"
rm -rf "$REPO"

echo 'verify_bundle_plists'
fake_bundle() { # $1 = dir, $2 = versione host, $3 = versione watch, $4 = "location"|"nessuno"|"senza-watch"
  local root="$1"
  mkdir -p "$root/Payload/Runner.app"
  /usr/libexec/PlistBuddy -c "Add :CFBundleVersion string $2" \
    "$root/Payload/Runner.app/Info.plist" >/dev/null
  [[ "$4" == 'senza-watch' ]] && return 0
  mkdir -p "$root/Payload/Runner.app/Watch/KiteWatch.app"
  local plist="$root/Payload/Runner.app/Watch/KiteWatch.app/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :CFBundleVersion string $3" "$plist" >/dev/null
  if [[ "$4" == 'location' ]]; then
    /usr/libexec/PlistBuddy -c 'Add :UIBackgroundModes array' \
      -c 'Add :UIBackgroundModes:0 string location' "$plist" >/dev/null
  fi
}

B1=$(mktemp -d); fake_bundle "$B1" 7 7 location
check 'bundle coerente: stampa la versione verificata' '7' \
  "$(verify_bundle_plists "$B1/Payload/Runner.app" 2>/dev/null)"
B2=$(mktemp -d); fake_bundle "$B2" 7 7 senza-watch
verify_bundle_plists "$B2/Payload/Runner.app" >/dev/null 2>&1
check 'watch app assente: fallisce' '1' "$?"
B3=$(mktemp -d); fake_bundle "$B3" 7 7 nessuno
verify_bundle_plists "$B3/Payload/Runner.app" >/dev/null 2>&1
check 'watch senza UIBackgroundModes:location: fallisce' '1' "$?"
B4=$(mktemp -d); fake_bundle "$B4" 8 7 location
verify_bundle_plists "$B4/Payload/Runner.app" >/dev/null 2>&1
check 'versioni disallineate host/watch: fallisce' '1' "$?"

echo 'verify_watch_plist (N118)'
WP=$(mktemp -d); WPL="$WP/Info.plist"
/usr/libexec/PlistBuddy \
  -c 'Add :UIBackgroundModes array' -c 'Add :UIBackgroundModes:0 string location' \
  -c 'Add :WKBackgroundModes array' -c 'Add :WKBackgroundModes:0 string workout-processing' \
  "$WPL" >/dev/null
verify_watch_plist "$WPL" >/dev/null 2>&1
check 'WKBackgroundModes con soli valori documentati: passa' '0' "$?"
/usr/libexec/PlistBuddy -c 'Add :WKBackgroundModes:1 string location' "$WPL" >/dev/null
verify_watch_plist "$WPL" >/dev/null 2>&1
check 'WKBackgroundModes con un valore non documentato: fallisce' '1' "$?"
rm -rf "$WP"

# La stessa guardia deve valere sul pacchetto, cioè su entrambi i percorsi di
# deploy: prima girava solo in deploy_adhoc.sh, dove il difetto non si vede.
B5=$(mktemp -d); fake_bundle "$B5" 7 7 location
/usr/libexec/PlistBuddy -c 'Add :WKBackgroundModes array' \
  -c 'Add :WKBackgroundModes:0 string location' \
  "$B5/Payload/Runner.app/Watch/KiteWatch.app/Info.plist" >/dev/null
verify_bundle_plists "$B5/Payload/Runner.app" >/dev/null 2>&1
check 'WKBackgroundModes non documentato dentro l'"'"'IPA: fallisce' '1' "$?"

echo 'verify_bundle_entitlements'
verify_bundle_entitlements "$B1/Payload/Runner.app" >/dev/null 2>&1
check 'bundle non firmato: fallisce invece di passare in silenzio' '1' "$?"
rm -rf "$B1" "$B2" "$B3" "$B4" "$B5"

printf '\n%s passati, %s falliti\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
