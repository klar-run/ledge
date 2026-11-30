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
STAGE="build/dmg"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Ledge $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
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
