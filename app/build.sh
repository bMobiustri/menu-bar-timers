#!/bin/bash
# Tests, builds and installs Timers.app into ~/Applications. Quit the running copy first.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
target="$(uname -m)-apple-macos15.0"

swiftc -swift-version 5 -target "$target" Sources/Parser.swift Tests/main.swift -o build/tests
./build/tests

app=build/Timers.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/AppIcon.iconset
swiftc -O -swift-version 5 -target "$target" Sources/*.swift -o "$app/Contents/MacOS/Timers"
cp Info.plist "$app/Contents/Info.plist"
for size in 16 32 128 256 512; do
  sips -z $size $size icon.png --out "build/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) icon.png --out "build/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"

mkdir -p ~/Applications
ditto "$app" ~/Applications/Timers.app
echo "Installed ~/Applications/Timers.app"
