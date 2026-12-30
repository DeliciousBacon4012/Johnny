#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
config=${1:-release}
swift build -c "$config"
bin="$(swift build -c "$config" --show-bin-path)"
app=dist/Johnny.app
mkdir -p "$app/Contents/"{MacOS,Resources} .build/Johnny.iconset
cp "$bin/Johnny" "$app/Contents/MacOS/"
cp Scripts/Info.plist "$app/Contents/"
cp Sample/Starfall.exe Diagnostics/GraphicsCheck.exe Sample/*LICENSE.txt LICENSE "$app/Contents/Resources/"
swift Scripts/Icon.swift .build/Johnny.iconset
iconutil -c icns .build/Johnny.iconset -o "$app/Contents/Resources/Johnny.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "Built $app"
