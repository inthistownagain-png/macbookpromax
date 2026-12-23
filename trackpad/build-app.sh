#!/bin/bash
# Builds Padwork.app into build/. Set UNIVERSAL=1 for Intel and Apple silicon together (needs Xcode).
set -euo pipefail
cd "$(dirname "$0")"

flags=(-c release)
if [[ "${UNIVERSAL:-0}" == 1 ]]; then flags+=(--arch arm64 --arch x86_64); fi
swift build "${flags[@]}" --product Padwork
binary="$(swift build "${flags[@]}" --show-bin-path)/Padwork"

app=build/Padwork.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$binary" "$app/Contents/MacOS/Padwork"
cp Support/Info.plist "$app/Contents/Info.plist"
# Signed for this Mac only. macOS may ask for permission again after each rebuild.
codesign --force --sign - "$app"
echo "Built $app"
