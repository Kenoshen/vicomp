#!/bin/bash
# Uploads the six release secrets to this app's GitHub repository (GITHUB_REPO in
# app.env). Values go straight from files to `gh`; nothing is printed.
#
# Usage: scripts/signing/set-github-secrets.sh <certificate folder> <AuthKey_XXXX.p8> <key id> <issuer id> <sparkle key>
#   <certificate folder> holds developer-id.p12 and developer-id.p12-password.txt (from make-p12.sh).
#   <sparkle key> is sparkle-ed25519-private.key (from sparkle-keys.sh).
set -euo pipefail

cd "$(dirname "$0")/../.."
source app.env

USAGE="Usage: $0 <certificate folder> <AuthKey_XXXX.p8> <key id> <issuer id> <sparkle key>"
DIR="${1:?$USAGE}"
P8="${2:?$USAGE}"
KEY_ID="${3:?$USAGE}"
ISSUER_ID="${4:?$USAGE}"
SPARKLE_KEY="${5:?$USAGE}"

set_secret() { gh secret set "$1" --repo "$GITHUB_REPO"; }

base64 -i "$DIR/developer-id.p12" | set_secret DEVELOPER_ID_P12_BASE64
tr -d '\n' < "$DIR/developer-id.p12-password.txt" | set_secret DEVELOPER_ID_P12_PASSWORD
base64 -i "$P8" | set_secret NOTARY_KEY_P8_BASE64
printf '%s' "$KEY_ID" | set_secret NOTARY_KEY_ID
printf '%s' "$ISSUER_ID" | set_secret NOTARY_ISSUER_ID
set_secret SPARKLE_ED_PRIVATE_KEY < "$SPARKLE_KEY"

gh secret list --repo "$GITHUB_REPO"
