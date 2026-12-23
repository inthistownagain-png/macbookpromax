#!/bin/bash
# Builds build/Berth.app. Run on a Mac with Xcode 16 or later (Xcode 26 for Liquid Glass).
set -euo pipefail
cd "$(dirname "$0")/.."
NAME=Berth
BUNDLE_ID=com.example.berth
FLAGS=(-c release)
# UNIVERSAL=1 builds for Apple silicon and Intel together.
if [ -n "${UNIVERSAL:-}" ]; then FLAGS+=(--arch arm64 --arch x86_64); fi
swift build "${FLAGS[@]}" --product "$NAME"
APP="build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build "${FLAGS[@]}" --show-bin-path)/$NAME" "$APP/Contents/MacOS/$NAME"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$NAME</string>
<key>CFBundleExecutable</key><string>$NAME</string>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Controls Music and Spotify, switches light and dark mode, and empties the Trash when you ask.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Shows your next event in the Up Next widget.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Lists your downloads in the Dock.</string>
<key>NSDocumentsFolderUsageDescription</key><string>Lists a folder you put in the Dock.</string>
<key>NSDesktopFolderUsageDescription</key><string>Lists a folder you put in the Dock.</string>
</dict></plist>
PLIST
plutil -lint "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Built $APP"
