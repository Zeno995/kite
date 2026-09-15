#!/usr/bin/env bash
# Scarica le root CA pubbliche Apple e genera
# supabase/functions/verify_purchase/apple_root_certs.ts (base64 del DER),
# usato da SignedDataVerifier per validare la catena dei JWS StoreKit.
# Rieseguirlo è idempotente: se Apple non cambia i certificati, il file
# generato è identico (git diff vuoto).
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="$repo_root/supabase/functions/verify_purchase/apple_root_certs.ts"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

urls=(
  "https://www.apple.com/certificateauthority/AppleRootCA-G3.cer"
  "https://www.apple.com/certificateauthority/AppleRootCA-G2.cer"
)

{
  echo "// GENERATO da tool/fetch_apple_root_certs.sh — non modificare a mano."
  echo "// Root CA pubbliche Apple (DER in base64) usate da SignedDataVerifier"
  echo "// per verificare la catena dei JWS StoreKit 2 / App Store Server."
  echo "export const APPLE_ROOT_CERTS_B64: readonly string[] = ["
  for url in "${urls[@]}"; do
    file="$tmp/$(basename "$url")"
    curl -fsSL "$url" -o "$file"
    # Un DER X.509 inizia sempre con SEQUENCE lungo: 0x30 0x82.
    if [[ "$(head -c 2 "$file" | xxd -p)" != 3082* ]]; then
      echo "tool/fetch_apple_root_certs.sh: $url non è un certificato DER" >&2
      exit 1
    fi
    echo "  // $url"
    echo "  // sha256: $(shasum -a 256 "$file" | cut -d' ' -f1)"
    echo "  '$(base64 < "$file" | tr -d '\n')',"
  done
  echo "];"
} > "$out"

echo "scritto $out"
