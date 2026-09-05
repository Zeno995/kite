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

readonly TEAM_ID="25T7KR6CEZ"
readonly BUNDLE_ID="com.enzocorsiero.kite"
readonly WATCH_BUNDLE_ID="com.enzocorsiero.kite.watchkitapp"
readonly IPA_STORE_URL="https://n8n.srv1478214.hstgr.cloud/apps"
readonly CREDENTIALS_ENV="$HOME/Projects/Personal/ipa-store/credentials/.env"
readonly EXPORT_OPTIONS="ios/ExportOptions-AdHoc.plist"
readonly ENV_APP=".env.app"
readonly MIN_FREE_GB=8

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

# Cerca un profilo ad hoc valido per ciascun bundle id: application-identifier
# corrispondente, con device elencati e get-task-allow disattivato (è ciò che
# distingue un Ad Hoc da un profilo di development).
find_adhoc_profile() {
  local target_bundle="$1" found=""
  for dir in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" \
             "$HOME/Library/MobileDevice/Provisioning Profiles"; do
    [[ -d "$dir" ]] || continue
    while IFS= read -r -d '' profile; do
      local plist appid gta name
      plist=$(security cms -D -i "$profile" 2>/dev/null) || continue
      appid=$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:application-identifier' /dev/stdin <<<"$plist" 2>/dev/null) || continue
      [[ "$appid" == "$TEAM_ID.$target_bundle" ]] || continue
      /usr/libexec/PlistBuddy -c 'Print :ProvisionedDevices' /dev/stdin <<<"$plist" >/dev/null 2>&1 || continue
      gta=$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:get-task-allow' /dev/stdin <<<"$plist" 2>/dev/null) || continue
      [[ "$gta" == "false" ]] || continue
      name=$(/usr/libexec/PlistBuddy -c 'Print :Name' /dev/stdin <<<"$plist" 2>/dev/null) || continue
      found="$name"
      break
    done < <(find "$dir" -name '*.mobileprovision' -print0 2>/dev/null)
    [[ -n "$found" ]] && break
  done
  printf '%s' "$found"
}

for b in "$BUNDLE_ID" "$WATCH_BUNDLE_ID"; do
  name=$(find_adhoc_profile "$b")
  [[ -n "$name" ]] || die "Nessun profilo Ad Hoc installato per $b.
   Scaricalo dal portale Apple e aprilo con doppio click."
  ok "profilo Ad Hoc per $b: $name"
done

# ------------------------------------------------------------------- build
# Il build number sale in memoria: pubspec.yaml viene toccato solo a fine
# corsa, dopo un upload riuscito. Così un tentativo fallito non lascia né un
# file sporco né un commit "bump" per una build che non esiste.
CURRENT_VERSION=$(grep '^version:' pubspec.yaml | sed 's/version: *//')
VERSION_NAME="${CURRENT_VERSION%%+*}"
CURRENT_BUILD="${CURRENT_VERSION##*+}"
NEW_BUILD=$((CURRENT_BUILD + 1))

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
/usr/libexec/PlistBuddy -c 'Print :UIBackgroundModes' "$WATCH_APP/Info.plist" 2>/dev/null | grep -q 'location' \
  || die "UIBackgroundModes:location assente dall'Info.plist del watch: al tap su Start l'app crasha
   (assert CoreLocation: \"Application must support the location background mode\")."
ok "UIBackgroundModes:location presente"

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
  say "Fatto (nessun upload richiesto)"
  echo "  $IPA_PATH"
  exit 0
fi

# ------------------------------------------------------------------ upload
say "Upload su IPA Store (app id $APP_ID)"
[[ -f "$CREDENTIALS_ENV" ]] || die "Credenziali non trovate in $CREDENTIALS_ENV"
set -a
# shellcheck source=/dev/null
source "$CREDENTIALS_ENV"
set +a
[[ -n "${IPA_STORE_EMAIL:-}" && -n "${IPA_STORE_PASSWORD:-}" ]] \
  || die "IPA_STORE_EMAIL o IPA_STORE_PASSWORD mancanti in $CREDENTIALS_ENV"

COOKIE=$(mktemp)
trap 'rm -rf "$WORK" "$COOKIE"' EXIT

# Le credenziali viaggiano su stdin, mai in argv: la riga di comando di curl
# è leggibile da qualunque processo della macchina.
CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$IPA_STORE_URL/api/auth/login" \
  -H 'Content-Type: application/json' \
  --data-binary @- -c "$COOKIE" <<JSON
{"email":"$IPA_STORE_EMAIL","password":"$IPA_STORE_PASSWORD"}
JSON
)
[[ "$CODE" == "200" ]] || die "Login all'IPA Store fallito (HTTP $CODE)"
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
sed -i '' "s/^version: .*/version: ${VERSION_NAME}+${NEW_BUILD}/" pubspec.yaml
if $DO_COMMIT; then
  git add pubspec.yaml && git commit -q -m "bump: build $NEW_BUILD" || true
fi
ok "pubspec.yaml → ${VERSION_NAME}+${NEW_BUILD}"

say "Fatto"
echo "  Installa da Safari sull'iPhone: $IPA_STORE_URL"
echo "  La watch app arriva sul polso da sola tramite l'app Watch, entro qualche minuto."
