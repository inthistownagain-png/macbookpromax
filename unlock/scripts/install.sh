#!/bin/bash
# Replaces the copy in /Applications with the one that was just built, and opens it.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -d build/FaceLatch.app ]] || { echo "Run scripts/build-app.sh first."; exit 1; }

pkill -x FaceLatch || true
sleep 1
rm -rf /Applications/FaceLatch.app
cp -R build/FaceLatch.app /Applications/

# Without a certificate, macOS ties permissions to one exact build. The old entries would look
# switched on but do nothing, so clear this app's own entries and let it ask again.
if codesign -dv /Applications/FaceLatch.app 2>&1 | grep -q "Signature=adhoc"; then
  tccutil reset Accessibility app.facelatch >/dev/null || true
  tccutil reset Camera app.facelatch >/dev/null || true
  echo "Allow Camera and Typing again in the app."
fi
open /Applications/FaceLatch.app
