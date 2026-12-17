#!/bin/bash
# Builds the download for a release: build/release/NotchSnip-<version>.zip, and prints its checksum for Homebrew.
set -euo pipefail
cd "$(dirname "$0")/.."

# Every release must be signed with the same certificate, or macOS treats an update as a new app.
identity="NotchSnip"
security find-identity -p codesigning | grep "\"$identity\"" > /dev/null || { echo "The \"$identity\" signing certificate is missing." >&2; exit 1; }

# Its own folder, so the copy in build that may be running is left alone.
./scripts/build-app.sh build/release
app=build/release/NotchSnip.app
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$app/Contents/Info.plist")

# The debug information holds paths from this Mac, with the user's name in them.
strip -S -x "$app/Contents/MacOS/NotchSnip"
codesign --force --sign "$identity" "$app"
codesign --verify --strict "$app"
# Nor should it name the project's folder, unless that is called after the app itself, as a fresh copy from GitHub is.
words=("/Users/" "$HOME")
folder=$(basename "$PWD")
[ "$(echo "$folder" | tr '[:upper:]' '[:lower:]')" != notchsnip ] && words+=("$folder")
for word in "${words[@]}"; do
    if grep -rqF "$word" "$app"; then echo "The app still contains \"$word\"." >&2; exit 1; fi
done

zip="build/release/NotchSnip-$version.zip"
rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"
echo "Made $zip, $(du -h "$zip" | cut -f1)"
echo "Checksum: $(shasum -a 256 "$zip" | cut -d' ' -f1)"
