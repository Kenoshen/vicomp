#!/bin/bash
# Builds a universal (arm64 + x86_64) app bundle and DMG installer into build/.
#
# Environment:
#   VERSION             Stamp the bundle version (e.g. 1.2.0).
#   SIGN_IDENTITY       Code signing identity, e.g. "Developer ID Application" or a
#                       certificate's SHA-1 fingerprint. Unset means ad-hoc signing
#                       (runs on this Mac only; no notarization).
#   Notarization (only with SIGN_IDENTITY), either:
#     NOTARY_PROFILE    A keychain profile saved with `xcrun notarytool store-credentials`.
#   or an App Store Connect API key:
#     NOTARY_KEY_PATH, NOTARY_KEY_ID, NOTARY_ISSUER_ID
#
# Requires `brew install create-dmg`.
set -euo pipefail

cd "$(dirname "$0")/.."
source app.env

FLAGS=(-c release --arch arm64 --arch x86_64)

swift build "${FLAGS[@]}"
BIN_DIR="$(swift build "${FLAGS[@]}" --show-bin-path)"

APP="build/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# License notices: ViComp's own, and Sparkle's, whose MIT terms require it to
# ship with the bundled copy.
cp LICENSE "$APP/Contents/Resources/LICENSE.txt"
cp .build/artifacts/sparkle/Sparkle/LICENSE "$APP/Contents/Resources/Sparkle-LICENSE.txt"

# Sparkle (auto-updates) is loaded from the bundle's Frameworks folder.
ditto "$BIN_DIR/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/$APP_NAME"

if [[ -n "${VERSION:-}" ]]; then
    plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
    plutil -replace CFBundleVersion -string "$VERSION" "$APP/Contents/Info.plist"
fi

IDENTITY="${SIGN_IDENTITY:-}"
if [[ -n "$IDENTITY" ]]; then
    SIGN=(codesign --force --options runtime --timestamp --sign "$IDENTITY")
else
    SIGN=(codesign --force --sign -)
fi

# Sign inside out: Sparkle's helpers, then the framework, then the app.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
"${SIGN[@]}" "$SPARKLE/XPCServices/Installer.xpc"
"${SIGN[@]}" --preserve-metadata=entitlements "$SPARKLE/XPCServices/Downloader.xpc"
"${SIGN[@]}" "$SPARKLE/Autoupdate"
"${SIGN[@]}" "$SPARKLE/Updater.app"
"${SIGN[@]}" "$APP/Contents/Frameworks/Sparkle.framework"
"${SIGN[@]}" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

# Disk image: the app and an Applications shortcut on a designed background
# (Resources/dmg-background.tiff; icon positions match scripts/art/make-dmg-background.swift).
# create-dmg lays out the Finder window by scripting Finder. A tiling window
# manager (yabai, Amethyst, …) can resize that window mid-build; exclude Finder
# from it while building locally. CI runners are unaffected.
DMG="build/$APP_NAME.dmg"
STAGE="build/dmg"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/$APP_NAME.app"
create-dmg \
    --volname "$APP_NAME" \
    --volicon Resources/AppIcon.icns \
    --background Resources/dmg-background.tiff \
    --window-pos 200 120 \
    --window-size 640 400 \
    --icon-size 128 \
    --text-size 13 \
    --icon "$APP_NAME.app" 170 180 \
    --hide-extension "$APP_NAME.app" \
    --app-drop-link 470 180 \
    "$DMG" "$STAGE"
rm -rf "$STAGE"

if [[ -z "$IDENTITY" ]]; then
    echo "Built $APP and $DMG (ad-hoc signed, not notarized)"
    exit 0
fi

codesign --force --timestamp --sign "$IDENTITY" "$DMG"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    AUTH=(--keychain-profile "$NOTARY_PROFILE")
elif [[ -n "${NOTARY_KEY_PATH:-}" ]]; then
    AUTH=(--key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")
else
    echo "Built $APP and $DMG (signed, not notarized: no notary credentials set)"
    exit 0
fi

RESULT="$(xcrun notarytool submit "$DMG" "${AUTH[@]}" --wait --output-format json)"
STATUS="$(plutil -extract status raw - <<<"$RESULT")"
if [[ "$STATUS" != "Accepted" ]]; then
    SUBMISSION_ID="$(plutil -extract id raw - <<<"$RESULT")"
    echo "Notarization failed with status: $STATUS" >&2
    xcrun notarytool log "$SUBMISSION_ID" "${AUTH[@]}" >&2
    exit 1
fi

xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"

echo "Built $APP and $DMG (signed and notarized)"
