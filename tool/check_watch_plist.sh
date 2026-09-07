#!/usr/bin/env bash
# Guardia sull'Info.plist della watch app.
#
# 1) UIBackgroundModes DEVE contenere `location`: è la chiave che CoreLocation
#    legge (CLClientIsBackgroundable); senza, l'app aborta al primo Start —
#    sul device e solo lì.
# 2) WKBackgroundModes deve contenere SOLO valori documentati da Apple
#    (developer.apple.com/documentation/bundleresources/information-property-list/
#    wkbackgroundmodes): workout-processing, self-care, mindfulness,
#    physical-therapy, alarm, underwater-depth. `location` NON è tra questi:
#    era un residuo ridondante rispetto a UIBackgroundModes e, nel caso
#    peggiore, un "Invalid Info.plist value" alla validazione di App Store
#    Connect al primo upload TestFlight (N118).
#
# Uso: tool/check_watch_plist.sh [percorso Info.plist]   (default: sorgente)
set -euo pipefail

PLIST="${1:-ios/KiteWatch/Info.plist}"
ALLOWED=(workout-processing self-care mindfulness physical-therapy alarm underwater-depth)

die() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

[[ -f "$PLIST" ]] || die "plist non trovato: $PLIST"

/usr/libexec/PlistBuddy -c 'Print :UIBackgroundModes' "$PLIST" 2>/dev/null | grep -q 'location' \
  || die "UIBackgroundModes:location assente da $PLIST (al tap su Start CoreLocation aborta)"

modes=$(/usr/libexec/PlistBuddy -c 'Print :WKBackgroundModes' "$PLIST" 2>/dev/null \
  | sed -e '1d' -e '$d' -e 's/^[[:space:]]*//' -e '/^$/d')

while IFS= read -r mode; do
  [[ -n "$mode" ]] || continue
  found=0
  for allowed in "${ALLOWED[@]}"; do
    [[ "$mode" == "$allowed" ]] && { found=1; break; }
  done
  (( found )) || die "WKBackgroundModes contiene '$mode', non documentato da Apple ($PLIST)"
done <<< "$modes"

printf 'OK: %s (UIBackgroundModes:location presente, WKBackgroundModes solo valori documentati)\n' "$PLIST"
