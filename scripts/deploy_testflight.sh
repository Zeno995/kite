#!/usr/bin/env bash
#
# Build App Store di Kite (iPhone + watch app) e upload su App Store Connect
# per TestFlight o per la submission.
#
#   ./scripts/deploy_testflight.sh
#   ./scripts/deploy_testflight.sh --validate-only   # valida, non carica
#   ./scripts/deploy_testflight.sh --no-commit       # nessun commit del bump
#
# Differenze rispetto a deploy_adhoc.sh: nessun profilo Ad Hoc da controllare
# (firma automatica), export con ios/ExportOptions-AppStore.plist,
# uploadSymbols = true, e un gate `flutter analyze` + `flutter test` PRIMA
# dell'archive — un build number caricato su App Store Connect non si riusa,
# quindi una build rotta brucia un numero e venti minuti.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT="$PWD"

# shellcheck source=scripts/lib/deploy_lib.sh
source "$ROOT/scripts/lib/deploy_lib.sh"

readonly TEAM_ID="25T7KR6CEZ"
readonly EXPORT_OPTIONS="ios/ExportOptions-AppStore.plist"
readonly ENV_APP=".env.app"
readonly MIN_FREE_GB=8

DO_UPLOAD=true
DO_COMMIT=true

while [[ $# -gt 0 ]]; do
  case "$1" in
    --validate-only) DO_UPLOAD=false; shift ;;
    --no-commit)     DO_COMMIT=false; shift ;;
    -h|--help)
      sed -n '2,14p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0 ;;
    *) echo "✗ Argomento sconosciuto: $1" >&2; exit 1 ;;
  esac
done

say() { printf '\n\033[1m%s\033[0m\n' "$*"; }
ok()  { printf '  ✓ %s\n' "$*"; }
die() { printf '\n✗ %s\n' "$*" >&2; exit 1; }

# ------------------------------------------------------------------- gate
# Prima di tutto, perché è la parte che costa secondi e salva ore.
say "Gate: analyze + test"
flutter analyze || die "flutter analyze ha trovato problemi: si risolvono prima di caricare una build."
flutter test    || die "Test rossi: nessuna build parte da qui."
ok "analyze pulito, test verdi"

# -------------------------------------------------------------- preflight
say "Preflight"

FREE_GB=$(df -g "$ROOT" | awk 'NR==2 {print $4}')
[[ "$FREE_GB" -ge "$MIN_FREE_GB" ]] \
  || die "Solo ${FREE_GB} GB liberi, ne servono ≥ ${MIN_FREE_GB}."
ok "disco: ${FREE_GB} GB liberi"

[[ -f "$ENV_APP" ]] || die "$ENV_APP mancante: genera con tool/gen_env_app.sh"
grep -q '^SUPABASE_URL=' "$ENV_APP" && grep -q '^SUPABASE_ANON_KEY=' "$ENV_APP" \
  || die "$ENV_APP non contiene SUPABASE_URL e SUPABASE_ANON_KEY"
ok "$ENV_APP presente"

[[ -f "$EXPORT_OPTIONS" ]] || die "$EXPORT_OPTIONS mancante"
ok "ExportOptions App Store presente"

security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Distribution.*$TEAM_ID" \
  || die "Nessuna identità 'Apple Distribution' del team $TEAM_ID nel keychain"
ok "certificato di distribuzione presente"

grep -q 'ITSAppUsesNonExemptEncryption' ios/Runner/Info.plist \
  && ok "ITSAppUsesNonExemptEncryption dichiarata" \
  || printf '    ⚠︎ %s\n' "ITSAppUsesNonExemptEncryption assente da ios/Runner/Info.plist: App Store Connect chiederà la conformità crittografica a ogni build"

# La chiave serve anche con --validate-only: altool la richiede per
# entrambe le operazioni.
# Solo le tre chiavi che servono qui: load_deploy_env senza argomenti
# caricherebbe tutto il file credenziali (IPA_STORE_PASSWORD compresa) nella
# shell per i venti minuti della build, e con `set -euo pipefail` e le
# readonly di cui sopra una chiave omonima farebbe abortire lo script o
# sovrascriverebbe DO_UPLOAD/DO_COMMIT.
load_deploy_env ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_PATH \
  || die "Config di deploy non trovata in $(deploy_env_path)"
[[ -n "${ASC_KEY_ID:-}" && -n "${ASC_ISSUER_ID:-}" ]] \
  || die "ASC_KEY_ID / ASC_ISSUER_ID mancanti in $(deploy_env_path).
   Si creano su App Store Connect → Users and Access → Integrations → App Store Connect API."
ASC_KEY_FILE="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8}"
[[ -f "$ASC_KEY_FILE" ]] \
  || die "Chiave API non trovata in $ASC_KEY_FILE.
   Il .p8 è scaricabile una sola volta: se è perduto, revoca la chiave e creane un'altra."
ok "chiave App Store Connect: $ASC_KEY_ID"

# ------------------------------------------------------------------ build
CURRENT_VERSION=$(pubspec_version pubspec.yaml)
VERSION_NAME=$(version_name "$CURRENT_VERSION")
NEW_BUILD=$(next_build_number pubspec.yaml) \
  || die "Versione '$CURRENT_VERSION' senza +<numero> in pubspec.yaml"

say "Build $VERSION_NAME ($(version_build "$CURRENT_VERSION") → $NEW_BUILD)"
flutter build ipa \
  --release \
  --build-number="$NEW_BUILD" \
  --dart-define-from-file="$ENV_APP" \
  --export-options-plist="$EXPORT_OPTIONS"

IPA_PATH=$(find build/ios/ipa -name '*.ipa' -maxdepth 1 2>/dev/null | head -1)
[[ -n "$IPA_PATH" ]] || die "Nessuna IPA prodotta in build/ios/ipa"
ok "IPA: $IPA_PATH ($(du -h "$IPA_PATH" | cut -f1))"

# ------------------------------------------------- verifica del pacchetto
say "Verifica del pacchetto"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
unzip -q "$IPA_PATH" -d "$WORK"
APP="$WORK/Payload/Runner.app"

BUNDLE_V=$(verify_bundle_plists "$APP") || die "Verifica del pacchetto fallita (motivo qui sopra)"
ok "watch app presente, background modes conformi, versioni allineate: $BUNDLE_V"
verify_bundle_entitlements "$APP" || die "Verifica delle entitlements fallita (motivo qui sopra)"
ok "entitlements: applesignin + healthkit (host), healthkit (watch)"

# ------------------------------------------------ validazione e caricamento
# La validazione intercetta prima dell'upload ciò che App Store Connect
# segnalerebbe via mail ore dopo: entitlement mancanti, icona non conforme,
# versione del watch disallineata, conformità crittografica non dichiarata.
say "Validazione su App Store Connect"
xcrun altool --validate-app -f "$IPA_PATH" -t ios \
  --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID" \
  || die "Validazione fallita: leggi l'errore sopra, la build non è caricabile."
ok "archive valido"

if ! $DO_UPLOAD; then
  # Il numero è bruciato comunque: quella IPA esiste ed è stata validata.
  set_pubspec_build pubspec.yaml "$VERSION_NAME" "$NEW_BUILD"
  say "Fatto (validata, nessun upload)"
  echo "  $IPA_PATH"
  echo "  pubspec.yaml → ${VERSION_NAME}+${NEW_BUILD} (non committato)"
  exit 0
fi

say "Upload su App Store Connect"
xcrun altool --upload-app -f "$IPA_PATH" -t ios \
  --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID" \
  || die "Upload fallito: se dice 'No suitable application records were found', manca il record dell'app su App Store Connect."
ok "caricata: la build compare in TestFlight dopo l'elaborazione (10-30 min)"

set_pubspec_build pubspec.yaml "$VERSION_NAME" "$NEW_BUILD"
ok "pubspec.yaml → ${VERSION_NAME}+${NEW_BUILD}"
if $DO_COMMIT; then
  commit_bump "$NEW_BUILD" || die "Commit del bump fallito: pubspec.yaml è a ${VERSION_NAME}+${NEW_BUILD} sul disco, committalo a mano."
  ok "commit $(git rev-parse --short HEAD) su $(git rev-parse --abbrev-ref HEAD)"
fi

say "Fatto"
echo "  App Store Connect → TestFlight → build $NEW_BUILD"
echo "  Ricorda l'export compliance e le note per i tester alla prima build della versione."
