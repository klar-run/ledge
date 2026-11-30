#!/bin/bash
# Builds a signed, notarized build/Ledge.dmg for a GitHub release.
#   SIGN_IDENTITY and NOTARY_PROFILE override the defaults below.
#   Store notary credentials once with: xcrun notarytool store-credentials <profile> --apple-id … --team-id …
set -euo pipefail
cd "$(dirname "$0")/.."

IDENTITY="${SIGN_IDENTITY:-Developer ID Application: QuattroTech OU (Q7Y7BNH2BT)}"
PROFILE="${NOTARY_PROFILE:-headroom-notary}"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

echo "▸ Testing"
swift test 2>&1 | grep -E "Test run with|✘|error:" || true
swift test >/dev/null 2>&1 || { echo "Tests failed"; exit 1; }

echo "▸ Building"
scripts/build-app.sh
APP="build/Ledge.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="build/Ledge-$VERSION.dmg"

echo "▸ Signing Ledge $VERSION with the hardened runtime"
codesign --force --options runtime --timestamp --entitlements Resources/Ledge.entitlements --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

echo "▸ Making the disk image"
# A writable image first, so Finder can lay out the window: background, icon size and positions.
rm -f "$DMG" build/rw.dmg
[ -f Resources/dmg/background.tiff ] || scripts/make-dmg-background.sh
hdiutil create -size 40m -fs HFS+ -volname "Ledge" -ov build/rw.dmg >/dev/null
MOUNT="$(hdiutil attach build/rw.dmg -readwrite -noverify -noautoopen | awk -F'\t' '/\/Volumes\//{print $NF}')"
cp -R "$APP" "$MOUNT/"
ln -s /Applications "$MOUNT/Applications"
mkdir "$MOUNT/.background"
cp Resources/dmg/background.tiff "$MOUNT/.background/background.tiff"
cp Resources/AppIcon.icns "$MOUNT/.VolumeIcon.icns"
SetFile -a C "$MOUNT" 2>/dev/null || true
osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "Ledge"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 548}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 128
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "Ledge.app" of container window to {170, 214}
    set position of item "Applications" of container window to {490, 214}
    update without registering applications
    delay 1
    close
  end tell
end tell
APPLESCRIPT
chmod -Rf go-w "$MOUNT" 2>/dev/null || true
sync
hdiutil detach "$MOUNT" -quiet || { sleep 2; hdiutil detach "$MOUNT" -force -quiet; }
hdiutil convert build/rw.dmg -format UDZO -imagekey zlib-level=9 -o "$DMG" >/dev/null
rm -f build/rw.dmg
codesign --sign "$IDENTITY" --timestamp "$DMG"

echo "▸ Notarizing (takes a few minutes)"
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"

echo "▸ Checking Gatekeeper accepts it"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"

cp "$DMG" build/Ledge.dmg
echo
echo "Ready: build/Ledge.dmg (Ledge $VERSION)"
shasum -a 256 build/Ledge.dmg
