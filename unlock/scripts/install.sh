#!/bin/bash
# Replaces the copy in /Applications with the one that was just built, and opens it.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -d build/FaceLatch.app ]] || { echo "Run scripts/build-app.sh first."; exit 1; }

# What macOS remembers an app by. It changes with every build unless a certificate is used.
known_as() { codesign -d -r- "$1" 2>/dev/null || true; }
old=$(known_as /Applications/FaceLatch.app)
new=$(known_as build/FaceLatch.app)

pkill -x FaceLatch || true
sleep 1
rm -rf /Applications/FaceLatch.app
cp -R build/FaceLatch.app /Applications/

# Permissions given to a different build look switched on but do nothing, so clear this app's
# own entries and let it ask again.
if [[ "$old" != "$new" ]]; then
  for permission in Accessibility PostEvent Camera; do
    tccutil reset "$permission" app.facelatch >/dev/null 2>&1 || true
  done
  echo "Allow Camera and Typing again in the app."
fi
open /Applications/FaceLatch.app
