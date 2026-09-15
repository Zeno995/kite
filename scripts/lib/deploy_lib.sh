#!/usr/bin/env bash
# shellcheck shell=bash
#
# Logica pura e riusabile degli script di deploy (Ad Hoc, TestFlight).
# Nessun side effect al source: solo definizioni di funzione, così la suite
# scripts/lib/deploy_lib_test.sh può sourcarla senza eseguire nulla.
#
# Convenzione: le funzioni che leggono un profilo di provisioning prendono
# su stdin l'XML già decodificato (`security cms -D -i <file>.mobileprovision`).

# ------------------------------------------------- configurazione fuori repo
# URL dello store OTA, credenziali e UDID dei device registrati non stanno
# nel repo (pubblico): vivono in un file .env fuori dall'albero di lavoro.
deploy_env_path() {
  printf '%s' "${KITE_DEPLOY_ENV:-$HOME/Projects/Personal/ipa-store/credentials/.env}"
}

# Carica da un file `chiave=valore` le chiavi richieste (tutte, se non se ne
# passa nessuna) come variabili di shell del chiamante. Ritorna 1 se il file
# manca. `load_deploy_env` è questa stessa funzione sul file di credenziali
# fuori repo; `load_env_file` serve per il .env della repo, dove le SENTRY_*
# stanno accanto a SUPABASE_SERVICE_ROLE_KEY e SUPABASE_DB_PASSWORD.
#
# Due scelte deliberate, entrambe sulla superficie di esposizione dei segreti:
#
#  1. Non `source`: il file viene letto riga per riga. Un `source` eseguirebbe
#     qualunque cosa ci sia dentro (`$(...)`, backtick) con i privilegi di chi
#     lancia il deploy, e un file di credenziali non è uno script.
#  2. Le variabili NON sono esportate. Una password esportata finisce
#     nell'ambiente di ogni processo figlio — xcodebuild, gli script delle pod,
#     sentry-cli — per tutta la durata della build. Qui resta una variabile di
#     shell del solo script chiamante; se un comando ha davvero bisogno di
#     vederla, gliela si passa esplicitamente e solo a lui
#     (`FOO="$FOO" comando`, o su stdin, che è meglio).
#
# Corollario per chi chiama: carica le chiavi nel punto in cui servono, non
# all'inizio, e passa i nomi — `load_deploy_env IPA_STORE_EMAIL IPA_STORE_PASSWORD`.
load_env_file() { # $1 = percorso del file, $... = chiavi da caricare
  local _dev_file="$1" _dev_line _dev_key _dev_val _dev_arg _dev_wanted
  shift
  [[ -f "$_dev_file" ]] || return 1
  while IFS= read -r _dev_line || [[ -n "$_dev_line" ]]; do
    _dev_line="${_dev_line#"${_dev_line%%[![:space:]]*}"}"   # trim a sinistra
    [[ -z "$_dev_line" || "$_dev_line" == \#* ]] && continue
    [[ "$_dev_line" == *=* ]] || continue
    _dev_key="${_dev_line%%=*}"
    _dev_val="${_dev_line#*=}"
    _dev_key="${_dev_key#export }"
    _dev_key="${_dev_key%"${_dev_key##*[![:space:]]}"}"
    [[ "$_dev_key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
    if [[ $# -gt 0 ]]; then
      _dev_wanted=false
      for _dev_arg in "$@"; do
        [[ "$_dev_arg" == "$_dev_key" ]] && { _dev_wanted=true; break; }
      done
      [[ "$_dev_wanted" == true ]] || continue
    fi
    _dev_val="${_dev_val#"${_dev_val%%[![:space:]]*}"}"
    _dev_val="${_dev_val%"${_dev_val##*[![:space:]]}"}"
    if [[ ${#_dev_val} -ge 2 && ( "$_dev_val" == \"*\" || "$_dev_val" == \'*\' ) ]]; then
      _dev_val="${_dev_val:1:${#_dev_val}-2}"
    fi
    printf -v "$_dev_key" '%s' "$_dev_val"
  done < "$_dev_file"
}

load_deploy_env() { # $... = chiavi da caricare (default: tutte)
  load_env_file "$(deploy_env_path)" "$@"
}

# Stampa il valore di una sola chiave, senza lasciare nulla nell'ambiente del
# chiamante (la lettura avviene in una subshell). 1 = file assente,
# 2 = chiave assente: un valore vuoto e una chiave che non c'è sono due cose
# diverse, e il chiamante deve poterle distinguere.
deploy_env_value() { # $1 = KEY
  local _dev_name="$1" _dev_out _dev_rc
  _dev_out=$(
    load_deploy_env "$_dev_name" || exit 1
    _dev_k="$_dev_name"
    [[ -n "${!_dev_k+impostata}" ]] || exit 2
    printf '%s' "${!_dev_k}"
  )
  _dev_rc=$?
  [[ $_dev_rc -eq 0 ]] || return $_dev_rc
  printf '%s' "$_dev_out"
}

# ------------------------------------------------ profili di provisioning
# UDID provisionati, uno per riga. Nessun output se la chiave manca.
profile_devices() {
  /usr/bin/awk '
    /<key>ProvisionedDevices<\/key>/ { want = 1; next }
    want && /<array>/               { inside = 1; want = 0; next }
    inside && /<\/array>/           { exit }
    inside {
      line = $0
      sub(/^[[:space:]]*<string>/, "", line)
      sub(/<\/string>[[:space:]]*$/, "", line)
      if (line != "") print line
    }
  '
}

# 0 se l'UDID è fra i device del profilo, 1 altrimenti.
profile_has_device() { # $1 = UDID
  local udid="$1"
  profile_devices | /usr/bin/grep -qixF "$udid"
}

# Data di scadenza in ISO 8601 (stringa vuota se la chiave manca).
profile_expiration_iso() {
  /usr/bin/awk '
    /<key>ExpirationDate<\/key>/ { want = 1; next }
    want && /<date>/ {
      line = $0
      sub(/^[[:space:]]*<date>/, "", line)
      sub(/<\/date>[[:space:]]*$/, "", line)
      print line
      exit
    }
  '
}

# Giorni mancanti alla scadenza (negativi se già scaduto). Exit 2 se la data
# è vuota o illeggibile: mai zero silenzioso, che il chiamante scambierebbe
# per "scade oggi" e in realtà significa "non lo so".
profile_days_left() { # $1 = ISO 8601 Z, $2 = epoch "adesso" (default: ora)
  local iso="$1" now="${2:-$(date +%s)}" exp
  [[ -n "$iso" ]] || return 2
  exp=$(TZ=UTC date -j -f '%Y-%m-%dT%H:%M:%SZ' "$iso" +%s 2>/dev/null) || return 2
  printf '%s' $(( (exp - now) / 86400 ))
}

# ------------------------------------------------------------------ JSON
# Le credenziali non si interpolano mai a mano in un letterale JSON: una
# password con " \ o $ produce un body invalido e un 400 che sembra un
# problema del server. jq (in /usr/bin su macOS) fa l'escaping corretto;
# python3 è il ripiego.
json_login_body() { # $1 = email, $2 = password
  if command -v jq >/dev/null 2>&1; then
    jq -cn --arg email "$1" --arg password "$2" '{email: $email, password: $password}'
  else
    KITE_JSON_EMAIL="$1" KITE_JSON_PASSWORD="$2" python3 -c \
      'import json, os; print(json.dumps({"email": os.environ["KITE_JSON_EMAIL"], "password": os.environ["KITE_JSON_PASSWORD"]}))'
  fi
}

# -------------------------------------------------------- versione e bump
pubspec_version() { # $1 = percorso di pubspec.yaml
  /usr/bin/grep '^version:' "$1" | head -1 | /usr/bin/sed 's/^version:[[:space:]]*//'
}

version_name()  { printf '%s' "${1%%+*}"; }
version_build() { printf '%s' "${1##*+}"; }

# Build successivo. Exit 2 se la versione non ha la forma <nome>+<numero>:
# meglio fermarsi che partire da un "1" inventato.
next_build_number() { # $1 = percorso di pubspec.yaml
  local version build
  version="$(pubspec_version "$1")"
  build="$(version_build "$version")"
  [[ "$build" =~ ^[0-9]+$ ]] || return 2
  printf '%s' $((build + 1))
}

set_pubspec_build() { # $1 = pubspec, $2 = nome versione, $3 = build
  /usr/bin/sed -i '' "s/^version: .*/version: ${2}+${3}/" "$1"
}

# Commit del solo pubspec.yaml. Il pathspec è la differenza fra "bump: build
# N" e "bump: build N + qualunque cosa fosse in stage": senza, il commit
# porta con sé lavoro non correlato con un messaggio che non lo nomina.
# Nessun `|| true`: un commit fallito (hook, branch protetto, identità git
# assente) deve risalire al chiamante, non finire sotto un "Fatto".
commit_bump() { # $1 = build number
  git commit -q -m "bump: build $1" -- pubspec.yaml
}

# ------------------------------------------------ Info.plist della watch app
# Unica implementazione delle due guardie sull'Info.plist del watch. La usano
# tool/check_watch_plist.sh (sul sorgente, prima ancora di buildare) e
# verify_bundle_plists (sul plist dentro l'IPA), quindi valgono identiche sul
# percorso Ad Hoc e su quello App Store.
#
# 1) UIBackgroundModes DEVE contenere `location`. CoreLocation, non WatchKit,
#    decide se l'app può tenere su il GPS: il setter di
#    allowsBackgroundLocationUpdates fa un assert su CLClientIsBackgroundable,
#    che legge UIBackgroundModes. WKBackgroundModes non lo soddisfa: senza
#    questa chiave l'app abortisce (SIGABRT) al primo Start, sul device e solo
#    lì.
# 2) WKBackgroundModes deve contenere SOLO valori documentati da Apple
#    (developer.apple.com/documentation/bundleresources/information-property-list/
#    wkbackgroundmodes). `location` non è tra questi: nel caso peggiore è un
#    "Invalid Info.plist value" alla validazione di App Store Connect, cioè
#    proprio sul percorso TestFlight (N118).
# Diagnosi su stderr, niente su stdout: il chiamante può catturare il proprio.
verify_watch_plist() { # $1 = percorso dell'Info.plist della watch app
  local plist="$1" modes mode allowed found
  local -a allowed_modes=(workout-processing self-care mindfulness
    physical-therapy alarm underwater-depth)

  [[ -f "$plist" ]] || { echo "✗ Info.plist del watch non trovato: $plist" >&2; return 1; }

  if ! /usr/libexec/PlistBuddy -c 'Print :UIBackgroundModes' "$plist" 2>/dev/null \
       | grep -q 'location'; then
    echo "✗ UIBackgroundModes:location assente da $plist: al tap su Start l'app crasha (assert CoreLocation: \"Application must support the location background mode\")" >&2
    return 1
  fi

  # Chiave assente = nessun valore da validare, non un errore: `|| modes=''`
  # e non `|| true`, così sotto `set -euo pipefail` il caso è esplicito.
  modes=$(/usr/libexec/PlistBuddy -c 'Print :WKBackgroundModes' "$plist" 2>/dev/null \
    | sed -e '1d' -e '$d' -e 's/^[[:space:]]*//' -e '/^$/d') || modes=''

  while IFS= read -r mode; do
    [[ -n "$mode" ]] || continue
    found=0
    for allowed in "${allowed_modes[@]}"; do
      [[ "$mode" == "$allowed" ]] && { found=1; break; }
    done
    (( found )) || {
      echo "✗ WKBackgroundModes contiene '$mode', non documentato da Apple ($plist): App Store Connect può rifiutare l'upload con \"Invalid Info.plist value\"" >&2
      return 1
    }
  done <<< "$modes"
}

# --------------------------------------------------- verifica del pacchetto
# Difetti che passano build e firma e si manifestano solo dopo: watch app
# assente dall'IPA, Info.plist del watch non conforme (verify_watch_plist:
# background mode mancante, WKBackgroundModes non documentati), versioni
# disallineate. Valgono identici per l'IPA Ad Hoc e per quella App Store,
# quindi vivono qui e non in uno dei due script.
# Stampa su stdout il CFBundleVersion verificato; diagnosi su stderr.
verify_bundle_plists() { # $1 = percorso di Payload/Runner.app
  local app="$1" watch="$1/Watch/KiteWatch.app" host_v watch_v
  if [[ ! -d "$watch" ]]; then
    echo "✗ La watch app non è dentro l'IPA ($watch): sul polso non arriverebbe nulla, e nessun errore lo direbbe" >&2
    return 1
  fi
  verify_watch_plist "$watch/Info.plist" || return 1
  host_v=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Info.plist" 2>/dev/null) \
    || { echo "✗ CFBundleVersion illeggibile in $app/Info.plist" >&2; return 1; }
  watch_v=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$watch/Info.plist" 2>/dev/null) \
    || { echo "✗ CFBundleVersion illeggibile in $watch/Info.plist" >&2; return 1; }
  if [[ "$host_v" != "$watch_v" ]]; then
    echo "✗ Versioni disallineate (host $host_v, watch $watch_v): l'app sul polso non si aggiornerebbe" >&2
    return 1
  fi
  printf '%s' "$host_v"
}

# Entitlements che falliscono a runtime, mai in build. Nessun `|| true`:
# se codesign non riesce a leggerle, la risposta è "non lo so", non "ok".
verify_bundle_entitlements() { # $1 = percorso di Payload/Runner.app
  local app="$1" ent watch_ent
  ent=$(codesign -dv --entitlements :- "$app" 2>/dev/null) \
    || { echo "✗ Entitlements dell'app host illeggibili (bundle non firmato?)" >&2; return 1; }
  grep -q 'com.apple.developer.applesignin' <<<"$ent" \
    || { echo "✗ Sign in with Apple assente dalle entitlements: il login fallirebbe a runtime, non in build" >&2; return 1; }
  grep -q 'com.apple.developer.healthkit' <<<"$ent" \
    || { echo "✗ HealthKit assente dalle entitlements dell'app host" >&2; return 1; }
  watch_ent=$(codesign -dv --entitlements :- "$app/Watch/KiteWatch.app" 2>/dev/null) \
    || { echo "✗ Entitlements del watch illeggibili (bundle non firmato?)" >&2; return 1; }
  grep -q 'com.apple.developer.healthkit' <<<"$watch_ent" \
    || { echo "✗ HealthKit assente dalle entitlements del watch: niente workout session, niente tracking" >&2; return 1; }
}
