#!/bin/sh
# Builds "build/Hue Party.app". Signs with your Apple Development certificate if you have one, so macOS keeps
# the app's permissions between builds; otherwise signs ad hoc.
set -eu
cd "$(dirname "$0")/.."
swift build -c release
app="build/Hue Party.app"
rm -rf "$app" build/AppIcon.iconset
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/HueParty" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/PlusJakartaSans-* "$app/Contents/Resources/"
swift scripts/icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
identity=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}
codesign --force --sign "${identity:--}" "$app"
echo "Built $app"
