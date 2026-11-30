#!/bin/bash
# Renders Resources/Brand/icon.svg into Resources/AppIcon.icns (needs Google Chrome for the SVG render).
set -euo pipefail
cd "$(dirname "$0")/.."
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
WORK="$(mktemp -d)"
cp Resources/Brand/icon.svg "$WORK/icon.svg"
printf '<html><body style="margin:0;background:transparent"><img src="icon.svg" width="1024" height="1024" style="display:block"></body></html>' > "$WORK/index.html"
"$CHROME" --headless=new --user-data-dir="$WORK/chrome" --window-size=1024,1024 --default-background-color=00000000 \
  --hide-scrollbars --screenshot="$WORK/icon-1024.png" "file://$WORK/index.html" >/dev/null 2>&1
SET="$WORK/AppIcon.iconset"; mkdir -p "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$WORK/icon-1024.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2)); sips -z $d $d "$WORK/icon-1024.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o Resources/AppIcon.icns
cp "$WORK/icon-1024.png" Resources/Brand/icon-1024.png
rm -rf "$WORK"
echo "Wrote Resources/AppIcon.icns"
