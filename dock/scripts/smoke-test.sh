#!/bin/bash
# Checks on a Mac that the app hides the macOS Dock and always puts it back.
# It changes this Mac's Dock settings while it runs, so it is meant for a throwaway machine.
set -uo pipefail
cd "$(dirname "$0")/.."
BIN=build/Berth.app/Contents/MacOS/Berth
OUT="${1:-build}"
mkdir -p "$OUT"
fail() { echo "FAILED: $1"; exit 1; }
state() { for k in autohide autohide-delay autohide-time-modifier mineffect; do echo "$k=$(defaults read com.apple.dock $k 2>/dev/null || echo unset)"; done; }

defaults write com.apple.dock autohide -bool false
defaults write com.apple.dock autohide-delay -float 0.25
defaults delete com.apple.dock mineffect 2>/dev/null
before=$(state)
echo "Before:"; echo "$before"

echo "1. Normal quit"
"$BIN" & pid=$!
sleep 10
kill -0 $pid || fail "the app did not stay open"
[ "$(defaults read com.apple.dock autohide-delay)" = 100000 ] || fail "the macOS Dock was not hidden"
screencapture -x "$OUT/dock.png" || echo "no screenshot"
ps -o rss=,%cpu= -p $pid
kill $pid; wait $pid
[ "$(state)" = "$before" ] || { state; fail "quitting did not restore the Dock"; }

echo "2. Force quit"
"$BIN" & pid=$!
sleep 6
[ "$(defaults read com.apple.dock autohide-delay)" = 100000 ] || fail "the macOS Dock was not hidden the second time"
kill -9 $pid; wait $pid 2>/dev/null
sleep 4
[ "$(state)" = "$before" ] || { state; fail "a force quit did not restore the Dock"; }
echo "Passed"
