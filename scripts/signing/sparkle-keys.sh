#!/bin/bash
# Creates this app's Sparkle update-signing key pair (once per app), writes the
# public key into Resources/Info.plist and exports the private key for CI.
#
# Usage: scripts/signing/sparkle-keys.sh <output folder>
#   Writes <output folder>/sparkle-ed25519-private.key. The private key also stays
#   in the login keychain under the app's name.
#
# Losing the private key means installed copies can never accept another update
# (each Mac would need a manual reinstall), so back it up.
set -euo pipefail

cd "$(dirname "$0")/../.."
source app.env

OUT="${1:?Usage: $0 <output folder>}"
mkdir -p "$OUT"
chmod 700 "$OUT"
PRIVATE="$OUT/sparkle-ed25519-private.key"

# Sparkle's tools come with the Swift package.
swift package resolve > /dev/null
TOOLS=".build/artifacts/sparkle/Sparkle/bin"

# Reuses the existing key if this app already has one in the keychain.
"$TOOLS/generate_keys" --account "$APP_NAME" > /dev/null
PUBLIC="$("$TOOLS/generate_keys" --account "$APP_NAME" -p)"
"$TOOLS/generate_keys" --account "$APP_NAME" -x "$PRIVATE"
chmod 600 "$PRIVATE"

plutil -replace SUPublicEDKey -string "$PUBLIC" Resources/Info.plist

echo "Public key written to Resources/Info.plist: $PUBLIC"
echo "Private key exported to $PRIVATE (back it up, never commit it)."
