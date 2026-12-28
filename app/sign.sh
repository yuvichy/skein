#!/usr/bin/env bash
# Signs the app with a certificate of its own, which is made on this Mac at the first call.
#   app/sign.sh "PATH/Notch hub.app"
# An ad hoc signature is a new one with every build, and macOS then forgets the rights the user gave (Accessibility).
# With the same certificate every version is the same app. The key never leaves this Mac and is worth nothing elsewhere.
# Delete when the app is signed with a Developer ID.
set -euo pipefail

APP="$1"
KEYS="$HOME/.local/state/autopilot-app/signing"
SSL=/usr/bin/openssl
umask 077
TMP="$(mktemp -d /tmp/notch-sign.XXXXXX)"
RING="$TMP/ring.keychain-db"
# This takes the keychain off the user's list as well.
trap 'security delete-keychain "$RING" >/dev/null 2>&1 || true; rm -rf "$TMP"' EXIT

if [[ ! -e "$KEYS/cert.pem" ]]; then
  printf '%s\n' '[req]' 'prompt=no' 'distinguished_name=n' 'x509_extensions=e' '[n]' 'CN=Notch hub, this Mac' \
    '[e]' 'basicConstraints=critical,CA:false' 'keyUsage=critical,digitalSignature' 'extendedKeyUsage=critical,codeSigning' > "$TMP/conf"
  "$SSL" req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$TMP/conf" -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
  mkdir -p "$KEYS"
  # The certificate comes last: with it there, both are whole.
  mv "$TMP/key.pem" "$KEYS/key.pem"
  mv "$TMP/cert.pem" "$KEYS/cert.pem"
fi

# codesign reads keys only from a keychain on the user's list. So there is one for a moment, with a password nobody needs again.
word="$("$SSL" rand -hex 24)"
"$SSL" pkcs12 -export -name "Notch hub" -inkey "$KEYS/key.pem" -in "$KEYS/cert.pem" -out "$TMP/both.p12" -passout "pass:$word"
security create-keychain -p "$word" "$RING"
security set-keychain-settings "$RING"
security unlock-keychain -p "$word" "$RING"
security import "$TMP/both.p12" -f pkcs12 -k "$RING" -P "$word" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$word" "$RING" >/dev/null 2>&1
rings=()
while IFS= read -r line; do
  line="${line#*\"}"
  rings+=("${line%\"*}")
done < <(security list-keychains -d user)
security list-keychains -d user -s ${rings[@]+"${rings[@]}"} "$RING"
print="$("$SSL" x509 -in "$KEYS/cert.pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')"
codesign --force --keychain "$RING" --sign "$print" "$APP" 2>"$TMP/said" || { cat "$TMP/said" >&2; exit 1; }
codesign --verify --strict "$APP"
