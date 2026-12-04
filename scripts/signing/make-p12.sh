#!/bin/bash
# Step 2: combines the key from new-developer-id.sh with the certificate Apple
# issued into a .p12 for CI, generates its password, and installs the identity
# in the login keychain for local signed builds.
#
# Usage: scripts/signing/make-p12.sh <output folder> <downloaded .cer>
#   Writes developer-id.pem, developer-id.p12 and developer-id.p12-password.txt.
set -euo pipefail

OUT="${1:?Usage: $0 <output folder> <downloaded .cer>}"
CER="${2:?Usage: $0 <output folder> <downloaded .cer>}"
KEY="$OUT/developer-id.key"
PEM="$OUT/developer-id.pem"
P12="$OUT/developer-id.p12"
PASSWORD_FILE="$OUT/developer-id.p12-password.txt"

openssl x509 -inform der -in "$CER" -out "$PEM"

# The certificate must belong to this key (i.e. come from this folder's CSR).
CERT_MOD="$(openssl x509 -in "$PEM" -noout -modulus)"
KEY_MOD="$(openssl rsa -in "$KEY" -noout -modulus)"
if [[ "$CERT_MOD" != "$KEY_MOD" ]]; then
    echo "$CER doesn't match $KEY. Was it issued for a different CSR?" >&2
    exit 1
fi

NAME="$(openssl x509 -in "$PEM" -noout -subject -nameopt multiline | sed -n 's/^ *commonName *= //p')"

openssl rand -base64 -out "$PASSWORD_FILE" 24
chmod 600 "$PASSWORD_FILE"

# Older PKCS#12 algorithms: macOS `security import` can't read OpenSSL 3's defaults.
openssl pkcs12 -export -inkey "$KEY" -in "$PEM" -name "$NAME" \
    -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 \
    -passout "file:$PASSWORD_FILE" -out "$P12"
chmod 600 "$P12"

security import "$P12" -k "$HOME/Library/Keychains/login.keychain-db" -f pkcs12 \
    -T /usr/bin/codesign -P "$(tr -d '\n' < "$PASSWORD_FILE")"

FINGERPRINT="$(openssl x509 -in "$PEM" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')"
echo
echo "Installed \"$NAME\" in the login keychain."
echo "Local signed builds: SIGN_IDENTITY=$FINGERPRINT scripts/build-app.sh"
echo "GitHub secrets: see README, \"Release secrets\"."
