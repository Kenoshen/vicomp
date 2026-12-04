#!/bin/bash
# Step 1 of getting a Developer ID Application certificate without Keychain Access:
# creates a private key and a certificate signing request (CSR) as files.
#
# Usage: scripts/signing/new-developer-id.sh <output folder>
#   Writes developer-id.key (keep private, back it up) and DeveloperID.certSigningRequest.
#
# Then upload the CSR at developer.apple.com → Certificates → + → Developer ID
# Application (G2 Sub-CA), download the .cer and run make-p12.sh.
#
# Why files instead of Keychain Access: Keychain Access can put the private key
# somewhere it won't export from, leaving a certificate that signs locally but
# can't be moved to CI. Files avoid that.
set -euo pipefail

OUT="${1:?Usage: $0 <output folder>}"
mkdir -p "$OUT"
chmod 700 "$OUT"

KEY="$OUT/developer-id.key"
CSR="$OUT/DeveloperID.certSigningRequest"

if [[ -e "$KEY" ]]; then
    echo "$KEY already exists; not overwriting. Delete it first to start over." >&2
    exit 1
fi

openssl genrsa -out "$KEY" 2048
chmod 600 "$KEY"
# Apple replaces the subject with your team's details, so it doesn't matter here.
openssl req -new -key "$KEY" -subj "/CN=Developer ID/C=US" -out "$CSR"

echo "Wrote $KEY (private: back it up, never commit it)"
echo "Wrote $CSR: upload it as a Developer ID Application (G2 Sub-CA) certificate."
