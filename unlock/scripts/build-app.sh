#!/bin/bash
# Builds build/FaceLatch.app. Needs macOS 14 or later and Apple's command line tools.
#   SIGN_IDENTITY="Apple Development: ..."  keeps permissions across rebuilds (default: ad hoc)
#   UNIVERSAL=1                             builds for Apple silicon and Intel (needs Xcode)
set -euo pipefail
cd "$(dirname "$0")/.."

flags=(-c release --product FaceLatch)
if [[ "${UNIVERSAL:-0}" == 1 ]]; then flags+=(--arch arm64 --arch x86_64); fi
swift build "${flags[@]}"
binaries=$(swift build "${flags[@]}" --show-bin-path)

app=build/FaceLatch.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binaries/FaceLatch" "$app/Contents/MacOS/"
cp Support/Info.plist "$app/Contents/"
cp -R Models "$app/Contents/Resources/"
cp THIRD_PARTY.md "$app/Contents/Resources/"

# The hardened runtime stops other apps of the same user from reading this app's memory.
codesign --force --options runtime --entitlements Support/FaceLatch.entitlements \
  --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "Built $PWD/$app"
