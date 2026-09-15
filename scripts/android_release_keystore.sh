#!/usr/bin/env bash
#
# Genera il keystore di upload per Google Play e scrive android/key.properties.
#
# Il keystore finisce FUORI dal repo (default ~/Keys/kite-upload.jks): il
# repo è pubblico e android/.gitignore protegge solo da una dimenticanza,
# non è un posto dove tenerlo.
#
#   ./scripts/android_release_keystore.sh
#   KEYSTORE_PATH=~/altro/posto/kite.jks ./scripts/android_release_keystore.sh
#
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

KEYSTORE_PATH="${KEYSTORE_PATH:-$HOME/Keys/kite-upload.jks}"
KEY_ALIAS="${KEY_ALIAS:-kite-upload}"
VALIDITY_DAYS="${VALIDITY_DAYS:-10000}"
PROPS="android/key.properties"

die() { printf '\n✗ %s\n' "$*" >&2; exit 1; }
ok()  { printf '  ✓ %s\n' "$*"; }

command -v keytool >/dev/null || die "keytool non trovato (installa un JDK 17)"

# Mai sovrascrivere: un keystore rigenerato è un'identità di firma diversa e
# Play Console rifiuterebbe ogni aggiornamento successivo.
[[ -e "$KEYSTORE_PATH" ]] && die "Esiste già $KEYSTORE_PATH.
   Se è quello giusto, compila $PROPS a mano (vedi android/key.properties.example).
   Non rigenerarlo: sarebbe una firma diversa e gli aggiornamenti verrebbero rifiutati."
[[ -e "$PROPS" ]] && die "Esiste già $PROPS: rimuovilo a mano se vuoi rifarlo."

mkdir -p "$(dirname "$KEYSTORE_PATH")"
chmod 700 "$(dirname "$KEYSTORE_PATH")"

printf 'Password del keystore (non viene mostrata, non finisce in argv): '
read -rs STORE_PASS; printf '\n'
printf 'Ripetila: '
read -rs STORE_PASS2; printf '\n'
[[ "$STORE_PASS" == "$STORE_PASS2" ]] || die "Le due password non coincidono."
[[ ${#STORE_PASS} -ge 12 ]] || die "Almeno 12 caratteri."

# -storepass/-keypass su stdin, mai in riga di comando: argv è leggibile da
# qualunque processo della macchina.
export STORE_PASS
keytool -genkeypair \
  -alias "$KEY_ALIAS" \
  -keyalg RSA -keysize 4096 -validity "$VALIDITY_DAYS" \
  -keystore "$KEYSTORE_PATH" -storetype PKCS12 \
  -dname "CN=Kite, OU=Kite, O=enzo corsiero, C=IT" \
  -storepass:env STORE_PASS -keypass:env STORE_PASS \
  >/dev/null 2>&1 || die "keytool ha fallito"
chmod 600 "$KEYSTORE_PATH"
ok "keystore: $KEYSTORE_PATH"

umask 077
cat > "$PROPS" <<PROPSEOF
# Generato da scripts/android_release_keystore.sh — MAI committare.
storeFile=$KEYSTORE_PATH
storePassword=$STORE_PASS
keyAlias=$KEY_ALIAS
keyPassword=$STORE_PASS
PROPSEOF
chmod 600 "$PROPS"
ok "$PROPS scritto (600, gitignored)"

printf '\nImpronta del certificato (annotala, serve su Play Console):\n'
keytool -list -v -keystore "$KEYSTORE_PATH" -storepass:env STORE_PASS \
  | grep -E 'SHA1:|SHA256:'

cat <<'NOTE'

Adesso, e una volta sola:
  1. copia il keystore e la password in un password manager e su un supporto
     offline. Perso il keystore, gli aggiornamenti dell'app su Play Console
     sono impossibili senza passare dal supporto Google;
  2. verifica con: flutter build appbundle --release --dart-define-from-file=.env.app
NOTE
