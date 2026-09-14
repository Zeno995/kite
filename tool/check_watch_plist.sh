#!/usr/bin/env bash
# Guardia sull'Info.plist della watch app, sul sorgente o su quello dentro
# un'IPA già esportata.
#
# La logica è una sola e sta in scripts/lib/deploy_lib.sh (verify_watch_plist),
# perché le stesse due guardie servono anche dentro verify_bundle_plists, cioè
# alla verifica del pacchetto dei due script di deploy:
#
# 1) UIBackgroundModes DEVE contenere `location`: è la chiave che CoreLocation
#    legge (CLClientIsBackgroundable); senza, l'app aborta al primo Start —
#    sul device e solo lì.
# 2) WKBackgroundModes deve contenere SOLO valori documentati da Apple:
#    workout-processing, self-care, mindfulness, physical-therapy, alarm,
#    underwater-depth. `location` NON è tra questi: era un residuo ridondante
#    rispetto a UIBackgroundModes e, nel caso peggiore, un "Invalid Info.plist
#    value" alla validazione di App Store Connect al primo upload TestFlight
#    (N118).
#
# Uso: tool/check_watch_plist.sh [percorso Info.plist]   (default: sorgente)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/lib/deploy_lib.sh
source "$ROOT/scripts/lib/deploy_lib.sh"

PLIST="${1:-$ROOT/ios/KiteWatch/Info.plist}"

verify_watch_plist "$PLIST" || exit 1

printf 'OK: %s (UIBackgroundModes:location presente, WKBackgroundModes solo valori documentati)\n' "$PLIST"
