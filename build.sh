#!/bin/bash
# Builds Orloj.app.   ./build.sh            → build/Orloj.app
#                     ./build.sh --install  → also copies it to ~/Applications and launches it
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Orloj"
APP=build/Orloj.app

rm -rf "$APP" build/AppIcon.iconset
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/AppIcon.iconset
cp "$BIN" "$APP/Contents/MacOS/Orloj"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# The app icon is the dial itself, rendered at a summer golden hour.
"$BIN" --icon build/icon_1024.png --at "$(date +%Y)-06-21T19:55" >/dev/null
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon_1024.png --out "build/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) build/icon_1024.png --out "build/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Orloj 2>/dev/null || true
  mkdir -p ~/Applications
  rm -rf ~/Applications/Orloj.app
  cp -R "$APP" ~/Applications/
  open ~/Applications/Orloj.app
  echo "Installed to ~/Applications/Orloj.app and launched"
fi
