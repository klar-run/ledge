#!/bin/bash
# Renders Resources/dmg/background.html into Resources/dmg/background.tiff (1x + 2x, 660×400 pt).
set -euo pipefail
cd "$(dirname "$0")/.."
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
WORK="$(mktemp -d)"
"$CHROME" --headless=new --user-data-dir="$WORK/c1" --window-size=660,400 --hide-scrollbars --force-device-scale-factor=1 \
  --screenshot="$WORK/bg.png" "file://$PWD/Resources/dmg/background.html" >/dev/null 2>&1
"$CHROME" --headless=new --user-data-dir="$WORK/c2" --window-size=660,400 --hide-scrollbars --force-device-scale-factor=2 \
  --screenshot="$WORK/bg@2x.png" "file://$PWD/Resources/dmg/background.html" >/dev/null 2>&1
tiffutil -cathidpicheck "$WORK/bg.png" "$WORK/bg@2x.png" -out Resources/dmg/background.tiff >/dev/null
cp "$WORK/bg@2x.png" Resources/dmg/background@2x.png
rm -rf "$WORK"
echo "Wrote Resources/dmg/background.tiff"
