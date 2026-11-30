#!/bin/bash
# Builds Ledge.app (an agent app: no Dock icon) into ./build
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="0.3.2"
# Prefer full Xcode (needed for SwiftUI macros such as @State) without changing xcode-select.
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app ]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
swift build -c release
APP=build/Ledge.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp .build/release/Ledge "$APP/Contents/MacOS/Ledge"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>Ledge</string>
  <key>CFBundleIdentifier</key><string>ee.qtech.ledge</string>
  <key>CFBundleName</key><string>Ledge</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>NSHumanReadableCopyright</key><string>© 2026 Qtech.ee · MIT License</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCalendarsFullAccessUsageDescription</key><string>Ledge shows your next events in the notch and gives you a heads-up before they start.</string>
  <key>NSAppleEventsUsageDescription</key><string>Ledge controls playback in Music and Spotify.</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP" >/dev/null 2>&1
echo "Built $APP  →  open $APP"
