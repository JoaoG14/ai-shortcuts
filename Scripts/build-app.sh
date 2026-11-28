#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
swift build -c release
products=$(swift build -c release --show-bin-path)
app="$PWD/.build/Ditto.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$products/Ditto" "$app/Contents/MacOS/Ditto"
cp -R "$products/Ditto_Ditto.bundle" "$app/Contents/Resources/"
cp Info.plist "$app/Contents/"
cp AppIcon.icns "$app/Contents/Resources/"
identity=${CODE_SIGN_IDENTITY:-$(git config --local --get ditto.signingIdentity 2>/dev/null || true)}
codesign --force --sign "${identity:--}" "$app"
printf '%s\n' "$app"

