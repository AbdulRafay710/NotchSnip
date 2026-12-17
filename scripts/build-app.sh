#!/bin/bash
# Builds build/NotchSnip.app, or NotchSnip.app in the folder given.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
app="${1:-build}/NotchSnip.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/NotchSnip" "$app/Contents/MacOS/"
cp scripts/Info.plist "$app/Contents/"
cp scripts/AppIcon.icns "$app/Contents/Resources/"
# A certificate made on this Mac keeps the app's identity the same between builds, so macOS
# remembers its permissions. Without one, "-" still works, but each build counts as a new app.
identity="NotchSnip"
security find-identity -p codesigning | grep "\"$identity\"" > /dev/null || identity="-"
codesign --force --sign "$identity" "$app"
echo "Built $app"
