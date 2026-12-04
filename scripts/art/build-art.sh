#!/bin/bash
# Regenerates Resources/AppIcon.icns and Resources/dmg-background.tiff from the
# Swift drawing scripts in this folder. Run after changing either drawing or the
# app name (scripts/setup.sh runs it for you).
#
# To use a designed icon instead: put a 1024×1024 PNG at Resources/AppIcon.png;
# it's used in place of make-icon.swift's drawing.
set -euo pipefail

cd "$(dirname "$0")/../.."
source app.env

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# App icon: every size macOS asks for, packed into an .icns.
if [[ -f Resources/AppIcon.png ]]; then
    cp Resources/AppIcon.png "$WORK/icon.png"
else
    swift scripts/art/make-icon.swift "$APP_NAME" "$WORK/icon.png"
fi
ICONSET="$WORK/AppIcon.iconset"
mkdir "$ICONSET"
for SIZE in 16 32 128 256 512; do
    sips -z "$SIZE" "$SIZE" "$WORK/icon.png" --out "$ICONSET/icon_${SIZE}x${SIZE}.png" > /dev/null
    DOUBLE=$((SIZE * 2))
    sips -z "$DOUBLE" "$DOUBLE" "$WORK/icon.png" --out "$ICONSET/icon_${SIZE}x${SIZE}@2x.png" > /dev/null
done
iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns

# DMG background: 1x and 2x in one TIFF so Finder stays sharp on Retina screens.
swift scripts/art/make-dmg-background.swift "$APP_NAME" 1 "$WORK/background.png"
swift scripts/art/make-dmg-background.swift "$APP_NAME" 2 "$WORK/background@2x.png"
tiffutil -cathidpicheck "$WORK/background.png" "$WORK/background@2x.png" -out Resources/dmg-background.tiff > /dev/null

echo "Wrote Resources/AppIcon.icns and Resources/dmg-background.tiff"
