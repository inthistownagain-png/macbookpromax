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
# An unsigned (ad hoc) build counts as a new app to macOS each time. The old permission entry still
# looks switched on but no longer applies, so clear it and let the app ask again. Setting
# SIGN_IDENTITY="Apple Development: ..." gives every build the same identity and avoids this.
identity="${SIGN_IDENTITY:--}"
codesign --force --sign "$identity" "$app"
pkill -x Padwork || true
if [[ "$identity" == - ]]; then
  tccutil reset Accessibility local.padwork.app >/dev/null 2>&1 || true
fi
echo "Built $app"
