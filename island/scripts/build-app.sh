#!/bin/bash
# Builds dist/Islet.app. Needs a Mac with Xcode 16 or later, or its Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product Islet
app=dist/Islet.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/Islet" "$app/Contents/MacOS/Islet"
cp Resources/Info.plist "$app/Contents/Info.plist"
# Signs for this Mac only. macOS may ask for permissions again after each rebuild.
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
echo "Built $app"
