#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
swift build -c release -Xswiftc -Osize
products=$(swift build -c release --show-bin-path)
app="$PWD/.build/AI Shortcuts.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$products/Ditto" "$app/Contents/MacOS/AI Shortcuts"
strip -S -x "$app/Contents/MacOS/AI Shortcuts"
cp -R "$products/Ditto_Ditto.bundle" "$app/Contents/Resources/"
cp Info.plist "$app/Contents/"
xcrun actool AppIcon.icon --compile "$app/Contents/Resources" --platform macosx \
  --target-device mac --minimum-deployment-target 14.0 --app-icon AppIcon \
  --output-partial-info-plist "$PWD/.build/icon-info.plist"
cp AppIcon.icns "$app/Contents/Resources/"
identity=${CODE_SIGN_IDENTITY:-$(git config --local --get ditto.signingIdentity 2>/dev/null || true)}
codesign --force --sign "${identity:--}" "$app"
printf '%s\n' "$app"

