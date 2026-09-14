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

# Esporta nell'ambiente le variabili del file di cui sopra. 1 se non esiste.
load_deploy_env() {
  local file
  file="$(deploy_env_path)"
  [[ -f "$file" ]] || return 1
  set -a
  # shellcheck source=/dev/null
  source "$file"
  set +a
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
