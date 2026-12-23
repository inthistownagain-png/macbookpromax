#!/bin/bash
# Builds build/FaceLatch.app. Needs macOS 14 or later and Apple's command line tools.
#   SIGN_IDENTITY="Apple Development: ..."  keeps permissions across rebuilds. If it is not set, an
#                                           Apple Development certificate is used when there is one.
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
# Shown at the bottom of the settings window, to tell builds apart.
plutil -insert FaceLatchCommit -string "$(git rev-parse --short HEAD 2>/dev/null || echo unknown)" "$app/Contents/Info.plist"
cp -R Models "$app/Contents/Resources/"
cp THIRD_PARTY.md "$app/Contents/Resources/"

identity="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development: .*\)"/\1/p' | head -1)}"
if [[ -z "$identity" ]] && security find-certificate -c "FaceLatch Local Signing" >/dev/null 2>&1; then
  identity="FaceLatch Local Signing" # from scripts/create-signing-identity.sh
fi
[[ -n "$identity" ]] || identity=- # ad hoc: macOS forgets the permissions after each rebuild

# The hardened runtime stops other apps of the same user from reading this app's memory.
sign() {
  codesign --force --options runtime --entitlements Support/FaceLatch.entitlements --sign "$1" "$app"
}
if ! sign "$identity"; then
  [[ -z "${SIGN_IDENTITY:-}" && "$identity" != - ]] || exit 1
  echo "Could not sign with \"$identity\", so this build is unsigned. macOS will ask for the permissions again."
  sign -
fi
codesign --verify --strict "$app"
echo "Built $PWD/$app"
