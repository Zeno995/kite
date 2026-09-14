#!/usr/bin/env bash
#
# Build Ad Hoc di Kite (iPhone + watch app) e upload sull'IPA Store per
# installazione OTA.
#
# Perché non ipa-store/scripts/deploy.sh, che pure fa questo per Fuel:
# quello script archivia con --no-codesign e poi ri-firma a mano solo i
# bundle sotto Runner.app/PlugIns. La watch app di Kite vive invece in
# Runner.app/Watch, quindi resterebbe firmata male; in più il suo grep del
# bundle id pesca com.enzocorsiero.kite.watchkitapp invece dell'app host,
# perché nel pbxproj il blocco del target watch viene prima.
# Qui l'archive è firmato normalmente da Xcode e l'export usa
# ios/ExportOptions-AdHoc.plist, che dichiara entrambi i profili.
#
#   ./scripts/deploy_adhoc.sh --app-id 11
#   ./scripts/deploy_adhoc.sh --app-id 11 --no-upload   # solo build locale
#
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT="$PWD"

# shellcheck source=scripts/lib/deploy_lib.sh
source "$ROOT/scripts/lib/deploy_lib.sh"

readonly TEAM_ID="25T7KR6CEZ"
readonly BUNDLE_ID="com.enzocorsiero.kite"
readonly WATCH_BUNDLE_ID="com.enzocorsiero.kite.watchkitapp"
readonly EXPORT_OPTIONS="ios/ExportOptions-AdHoc.plist"
readonly ENV_APP=".env.app"
readonly MIN_FREE_GB=8
# Soglia sotto la quale vale la pena rigenerare i profili prima del prossimo
# giro, invece di scoprirli scaduti alla prima build urgente.
readonly PROFILE_WARN_DAYS=21

APP_ID=""
DO_UPLOAD=true
DO_COMMIT=true

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app-id)    APP_ID="$2"; shift 2 ;;
    --no-upload) DO_UPLOAD=false; shift ;;
    --no-commit) DO_COMMIT=false; shift ;;
    -h|--help)
      sed -n '2,17p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0 ;;
    *) echo "✗ Argomento sconosciuto: $1" >&2; exit 1 ;;
  esac
done

$DO_UPLOAD && [[ -z "$APP_ID" ]] && { echo "✗ Serve --app-id N (o --no-upload)" >&2; exit 1; }

say() { printf '\n\033[1m%s\033[0m\n' "$*"; }
ok()  { printf '  ✓ %s\n' "$*"; }
die() { printf '\n✗ %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------- preflight
# Ogni controllo qui costa un secondo e evita di scoprire il problema dopo
# venti minuti di build, o peggio dopo l'installazione sul device.
say "Preflight"

FREE_GB=$(df -g "$ROOT" | awk 'NR==2 {print $4}')
[[ "$FREE_GB" -ge "$MIN_FREE_GB" ]] \
  || die "Solo ${FREE_GB} GB liberi, ne servono ≥ ${MIN_FREE_GB}. L'archive si interrompe a metà e lascia cache corrotta.
   Candidati: ~/Library/Developer/Xcode/DerivedData, ~/Library/Developer/Xcode/Archives, xcrun simctl delete unavailable"
ok "disco: ${FREE_GB} GB liberi"

EXPECTED_FLUTTER=$(sed -n 's/.*"flutter": *"\([0-9.]*\)".*/\1/p' .fvmrc)
ACTUAL_FLUTTER=$(flutter --version 2>/dev/null | awk 'NR==1 {print $2}')
[[ "$ACTUAL_FLUTTER" == "$EXPECTED_FLUTTER" ]] \
  || die "Flutter $ACTUAL_FLUTTER installato, .fvmrc richiede $EXPECTED_FLUTTER.
   Con un engine diverso Podfile.lock e Generated.xcconfig cambiano e l'IPA non è riproducibile."
ok "flutter $ACTUAL_FLUTTER (= .fvmrc)"

[[ -f "$ENV_APP" ]] \
  || die "$ENV_APP mancante: la build partirebbe senza SUPABASE_URL/SUPABASE_ANON_KEY.
   L'app si installa e si apre lo stesso, ma resta offline-only — niente login, niente feed, niente sync, e nessun errore visibile.
   Generalo con: tool/gen_env_app.sh"
grep -q '^SUPABASE_URL=' "$ENV_APP" && grep -q '^SUPABASE_ANON_KEY=' "$ENV_APP" \
  || die "$ENV_APP non contiene SUPABASE_URL e SUPABASE_ANON_KEY"
ok "$ENV_APP presente"

# Configurazione che non può stare nel repo: URL dello store OTA, credenziali,
# UDID dei device registrati sul portale Apple.
#
# Qui il preflight legge UNA chiave sola, KITE_WATCH_UDID, che è l'unica che
# serve prima della build. Le credenziali dello store restano sul disco fino
# alla sezione di upload: caricarle adesso significherebbe tenere
# IPA_STORE_PASSWORD viva per tutta la durata di `flutter build ipa` — venti
# minuti di xcodebuild, script delle pod e sentry-cli — invece dei pochi
# secondi della POST di login.
if [[ -f "$(deploy_env_path)" ]]; then
  ok "config di deploy: $(deploy_env_path)"
elif $DO_UPLOAD; then
  die "Config di deploy non trovata in $(deploy_env_path).
   Serve un file .env (fuori dal repo) con IPA_STORE_URL, IPA_STORE_EMAIL,
   IPA_STORE_PASSWORD e KITE_WATCH_UDID. Percorso alternativo: KITE_DEPLOY_ENV=/path/.env"
else
  printf '    ⚠︎ %s\n' "config di deploy assente ($(deploy_env_path)): serve comunque KITE_WATCH_UDID"
fi

# Il file vince sull'ambiente, come faceva il `source` di prima; se il file non
# c'è (o non ha la chiave) resta valido un KITE_WATCH_UDID passato a mano.
WATCH_UDID="$(deploy_env_value KITE_WATCH_UDID || true)"
[[ -n "$WATCH_UDID" ]] || WATCH_UDID="${KITE_WATCH_UDID:-}"
[[ -n "$WATCH_UDID" ]] || die "KITE_WATCH_UDID non impostato.
   È l'UDID dell'Apple Watch, il device che il preflight deve cercare nei due profili Ad Hoc:
   se manca dal profilo, l'IPA si installa sull'iPhone e la watch app non compare mai sul
   quadrante, senza alcun errore. Si legge da Xcode → Window → Devices and Simulators
   con l'orologio abbinato all'iPhone collegato. Va in $(deploy_env_path)."
ok "UDID watch atteso nei profili: $WATCH_UDID"

# SENTRY_* (facoltative) per l'upload dei dSYM: stessa load_env di tool/db.sh
# (E0.3), senza `source .env` — le credenziali non finiscono nell'ambiente
# come side-effect di un source qualunque.
env_file="$ROOT/.env"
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
[[ -f "$env_file" ]] && load_env

[[ -f "$EXPORT_OPTIONS" ]] || die "$EXPORT_OPTIONS mancante"
grep -q 'REPLACE_WITH_ADHOC_PROFILE_NAME' "$EXPORT_OPTIONS" \
  && die "$EXPORT_OPTIONS ha ancora i segnaposto dei profili.
   Crea i due profili Ad Hoc (iPhone + watch, entrambi con l'Apple Watch fra i device) su
   https://developer.apple.com/account/resources/profiles/list e scrivi i loro NOMI nel plist."
ok "ExportOptions compilato"

security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Distribution.*$TEAM_ID" \
  || die "Nessuna identità 'Apple Distribution' del team $TEAM_ID nel keychain"
ok "certificato di distribuzione presente"

# Un profilo Ad Hoc è utilizzabile solo se ha tutte e quattro le proprietà:
# application-identifier corrispondente, get-task-allow disattivato (è ciò
# che distingue un Ad Hoc da un profilo di development), non scaduto, e con
# l'UDID dell'Apple Watch fra i device. Le ultime due passavano prima senza
# essere guardate: la scadenza si scopriva all'export dopo venti minuti di
# archive (CODE_SIGN_STYLE = Automatic firma l'archive con il profilo di
# development), il watch mancante non si scopriva affatto.
check_adhoc_profile() {
  local target_bundle="$1" now name plist appid gta iso days
  local best_name="" best_days="" reasons=""
  now=$(date +%s)
  for dir in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" \
             "$HOME/Library/MobileDevice/Provisioning Profiles"; do
    [[ -d "$dir" ]] || continue
    while IFS= read -r -d '' profile; do
      plist=$(security cms -D -i "$profile" 2>/dev/null) || continue
      appid=$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:application-identifier' /dev/stdin <<<"$plist" 2>/dev/null) || continue
      [[ "$appid" == "$TEAM_ID.$target_bundle" ]] || continue
      name=$(/usr/libexec/PlistBuddy -c 'Print :Name' /dev/stdin <<<"$plist" 2>/dev/null) || name="(profilo senza nome)"
      gta=$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:get-task-allow' /dev/stdin <<<"$plist" 2>/dev/null) || gta="?"
      if [[ "$gta" != "false" ]]; then
        reasons+="   · $name: profilo di development (get-task-allow = $gta)"$'\n'
        continue
      fi
      iso=$(profile_expiration_iso <<<"$plist")
      if ! days=$(profile_days_left "$iso" "$now"); then
        reasons+="   · $name: ExpirationDate assente o illeggibile ('$iso')"$'\n'
        continue
      fi
      if (( days < 0 )); then
        reasons+="   · $name: scaduto da $(( -days )) giorni ($iso)"$'\n'
        continue
      fi
      if ! profile_has_device "$WATCH_UDID" <<<"$plist"; then
        reasons+="   · $name: l'UDID del watch non è fra i $(profile_devices <<<"$plist" | wc -l | tr -d ' ') device del profilo"$'\n'
        continue
      fi
      best_name="$name"
      best_days="$days"
      break
    done < <(find "$dir" -name '*.mobileprovision' -print0 2>/dev/null)
    [[ -n "$best_name" ]] && break
  done
  [[ -n "$best_name" ]] || die "Nessun profilo Ad Hoc utilizzabile per $target_bundle.
${reasons:-   (nessun profilo installato con application-identifier $TEAM_ID.$target_bundle)}
   Rigenera il profilo su https://developer.apple.com/account/resources/profiles/list
   con iPhone E Apple Watch selezionati, scaricalo e aprilo con doppio click.
   Aggiungere un device richiede di rigenerare entrambi i profili: non si aggiornano da soli."
  printf '%s|%s' "$best_name" "$best_days"
}

for b in "$BUNDLE_ID" "$WATCH_BUNDLE_ID"; do
  found=$(check_adhoc_profile "$b")
  ok "profilo Ad Hoc per $b: ${found%|*} (scade fra ${found#*|} giorni, watch incluso)"
  if (( ${found#*|} <= PROFILE_WARN_DAYS )); then
    printf '    ⚠︎ meno di %s giorni: rigeneralo prima del prossimo giro\n' "$PROFILE_WARN_DAYS"
  fi
done

# ------------------------------------------------------------------- build
# Il build number sale in memoria; pubspec.yaml viene toccato solo dopo che
# la IPA esiste. Il commit, invece, solo dopo un upload riuscito: un
# tentativo fallito non deve lasciare un commit "bump" per una build che
# nessuno ha mai visto.
CURRENT_VERSION=$(pubspec_version pubspec.yaml)
VERSION_NAME=$(version_name "$CURRENT_VERSION")
CURRENT_BUILD=$(version_build "$CURRENT_VERSION")
NEW_BUILD=$(next_build_number pubspec.yaml) \
  || die "Versione '$CURRENT_VERSION' senza +<numero> in pubspec.yaml: correggila a mano."

say "Build $VERSION_NAME ($CURRENT_BUILD → $NEW_BUILD)"
flutter build ipa \
  --release \
  --build-number="$NEW_BUILD" \
  --dart-define-from-file="$ENV_APP" \
  --export-options-plist="$EXPORT_OPTIONS"

IPA_PATH=$(find build/ios/ipa -name '*.ipa' -maxdepth 1 2>/dev/null | head -1)
[[ -n "$IPA_PATH" ]] || die "Nessuna IPA prodotta in build/ios/ipa"
ok "IPA: $IPA_PATH ($(du -h "$IPA_PATH" | cut -f1))"

# dSYM verso Sentry, solo se configurato: senza simboli gli stack nativi
# (watch bridge, plugin) arrivano come indirizzi.
if command -v sentry-cli >/dev/null && [[ -n "${SENTRY_AUTH_TOKEN:-}" && -n "${SENTRY_ORG:-}" && -n "${SENTRY_PROJECT:-}" ]]; then
  ARCHIVE=$(find build/ios/archive -name '*.xcarchive' -maxdepth 1 2>/dev/null | head -1)
  if [[ -z "$ARCHIVE" ]]; then
    echo "  – dSYM non caricati (nessun .xcarchive in build/ios/archive)"
  elif SENTRY_AUTH_TOKEN="$SENTRY_AUTH_TOKEN" sentry-cli debug-files upload \
      --org "$SENTRY_ORG" --project "$SENTRY_PROJECT" "$ARCHIVE/dSYMs"; then
    ok "dSYM caricati su Sentry"
  else
    die "upload dSYM fallito"
  fi
else
  echo "  – dSYM non caricati (sentry-cli o SENTRY_AUTH_TOKEN/ORG/PROJECT assenti)"
fi

# ------------------------------------------------------- verifica dell'IPA
# Tre difetti passano silenziosamente la build e si manifestano solo sul
# device: watch app assente, entitlements perse, versioni disallineate.
say "Verifica del pacchetto"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
unzip -q "$IPA_PATH" -d "$WORK"
APP="$WORK/Payload/Runner.app"
WATCH_APP="$APP/Watch/KiteWatch.app"

[[ -d "$WATCH_APP" ]] \
  || die "La watch app non è dentro l'IPA: sul polso non arriverebbe nulla e nessun errore lo direbbe"
ok "watch app presente"

# CoreLocation, non WatchKit, decide se l'app può tenere su il GPS: il setter
# di `allowsBackgroundLocationUpdates` fa un assert su CLClientIsBackgroundable,
# che legge UIBackgroundModes — WKBackgroundModes non lo soddisfa. Senza la
# chiave l'app abortisce (SIGABRT, eccezione ObjC non catturabile da Swift) al
# primo Start, sul device e solo lì: build, firma e installazione passano tutte.
# La stessa guardia controlla che WKBackgroundModes non contenga valori non
# documentati (N118), che la validazione di App Store Connect può rifiutare.
"$(dirname "$0")/../tool/check_watch_plist.sh" "$WATCH_APP/Info.plist" \
  || die "Info.plist del watch non conforme (vedi sopra)"
ok "background modes del watch verificati"

host_v=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Info.plist")
watch_v=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$WATCH_APP/Info.plist")
[[ "$host_v" == "$watch_v" ]] \
  || die "Versioni disallineate (host $host_v, watch $watch_v): l'app sul polso non si aggiornerebbe"
ok "versioni allineate: $host_v"

ENT=$(codesign -dv --entitlements :- "$APP" 2>/dev/null || true)
grep -q 'com.apple.developer.applesignin' <<<"$ENT" \
  || die "Sign in with Apple assente dalle entitlements: il login fallirebbe a runtime, non in build"
grep -q 'com.apple.developer.healthkit' <<<"$ENT" \
  || die "HealthKit assente dalle entitlements dell'app host"
ok "entitlements host: applesignin + healthkit"

WATCH_ENT=$(codesign -dv --entitlements :- "$WATCH_APP" 2>/dev/null || true)
grep -q 'com.apple.developer.healthkit' <<<"$WATCH_ENT" \
  || die "HealthKit assente dalle entitlements del watch: niente workout session, niente tracking"
ok "entitlements watch: healthkit"

if ! $DO_UPLOAD; then
  # La IPA appena prodotta porta CFBundleVersion = NEW_BUILD. Se pubspec
  # restasse indietro, il prossimo giro produrrebbe una seconda build con lo
  # stesso numero e codice diverso: iOS e watchOS le trattano come identiche,
  # la watch app non si aggiorna e l'OTA può non reinstallare. Il numero è
  # bruciato, quindi si bumpa subito — ma senza commit, che resta legato a
  # un upload riuscito.
  set_pubspec_build pubspec.yaml "$VERSION_NAME" "$NEW_BUILD"
  say "Fatto (nessun upload richiesto)"
  echo "  $IPA_PATH"
  echo "  pubspec.yaml → ${VERSION_NAME}+${NEW_BUILD} (non committato: il build $NEW_BUILD è ormai bruciato)"
  exit 0
fi

# ------------------------------------------------------------------ upload
say "Upload su IPA Store (app id $APP_ID)"
# Solo ora le credenziali lasciano il disco, e come variabili di shell non
# esportate: non entrano nell'ambiente di curl né di nessun altro figlio.
load_deploy_env IPA_STORE_URL IPA_STORE_EMAIL IPA_STORE_PASSWORD \
  || die "Config di deploy non leggibile: $(deploy_env_path)"
[[ -n "${IPA_STORE_URL:-}" && -n "${IPA_STORE_EMAIL:-}" && -n "${IPA_STORE_PASSWORD:-}" ]] \
  || die "IPA_STORE_URL, IPA_STORE_EMAIL o IPA_STORE_PASSWORD mancanti in $(deploy_env_path)"
IPA_STORE_URL="${IPA_STORE_URL%/}"

COOKIE=$(mktemp)
trap 'rm -rf "$WORK" "$COOKIE"' EXIT

# Le credenziali viaggiano su stdin, mai in argv: la riga di comando di curl
# è leggibile da qualunque processo della macchina. E il body lo costruisce
# jq, non un heredoc: una password con " \ o $ romperebbe il JSON.
CODE=$(json_login_body "$IPA_STORE_EMAIL" "$IPA_STORE_PASSWORD" \
  | curl -s -o /dev/null -w '%{http_code}' -X POST "$IPA_STORE_URL/api/auth/login" \
      -H 'Content-Type: application/json' --data-binary @- -c "$COOKIE")
# La sessione ora vive nel cookie: le credenziali non servono più a nessuno,
# e il resto dello script (upload, bump, git) gira senza averle in memoria.
unset IPA_STORE_EMAIL IPA_STORE_PASSWORD
[[ "$CODE" == "200" ]] || die "Login all'IPA Store fallito (HTTP $CODE).
   Se è 400, controlla le credenziali in $(deploy_env_path): il body è JSON valido per costruzione."
ok "autenticato"

for attempt in 1 2 3; do
  RESPONSE=$(curl -s -w '\n%{http_code}' -X PUT "$IPA_STORE_URL/api/admin/apps/$APP_ID/ipa" \
    -b "$COOKIE" -F "file=@$IPA_PATH" || true)
  CODE=$(tail -1 <<<"$RESPONSE"); CODE=${CODE:-000}
  BODY=$(head -1 <<<"$RESPONSE")
  [[ "$CODE" == "200" ]] && break
  case "$CODE" in
    404) die "App id $APP_ID inesistente sullo store. Creala dal pannello admin e riprova con l'id giusto." ;;
    502|503|504|000)
      [[ "$attempt" -lt 3 ]] || die "Upload fallito dopo 3 tentativi (HTTP $CODE): $BODY"
      sleep $((attempt * 10)) ;;
    *) die "Upload fallito (HTTP $CODE): $BODY" ;;
  esac
done
ok "caricata"

# ------------------------------------------------- bump, solo ora che è andata
set_pubspec_build pubspec.yaml "$VERSION_NAME" "$NEW_BUILD"
ok "pubspec.yaml → ${VERSION_NAME}+${NEW_BUILD}"
if $DO_COMMIT; then
  commit_bump "$NEW_BUILD" || die "Commit del bump fallito (hook? identità git?).
   pubspec.yaml è già a ${VERSION_NAME}+${NEW_BUILD} sul disco e la build $NEW_BUILD è sullo
   store: committalo a mano, altrimenti quella build non è tracciabile a un commit."
  ok "commit $(git rev-parse --short HEAD) su $(git rev-parse --abbrev-ref HEAD)"
fi

say "Fatto"
echo "  Installa da Safari sull'iPhone: $IPA_STORE_URL"
echo "  La watch app arriva sul polso da sola tramite l'app Watch, entro qualche minuto."
