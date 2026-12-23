# Berth

A Mac app that replaces the macOS Dock with one that has widgets beside your apps. "Berth" is a placeholder name. Needs macOS 14 or later.

## Build and open

You need a Mac with Xcode 16 or later, or just its Command Line Tools (`xcode-select --install`). Use version 26 to get Liquid Glass on macOS 26; otherwise the Dock uses frosted glass. `swift test` needs the full Xcode.

    cd dock
    ./scripts/bundle.sh
    open build/Berth.app

The app is signed only for local use. macOS will block a copy you downloaded or sent to another Mac until you allow it in System Settings, under Privacy & Security.

## What happens to the macOS Dock

While Berth is open, the macOS Dock is set to hide and stay hidden. Its original settings are saved to `~/Library/Application Support/Berth/original-dock.json` first. They are put back when you quit, and a small helper puts them back if the app crashes or is force-quit. The macOS Dock restarts briefly each time.

If the macOS Dock is ever missing, run:

    build/Berth.app/Contents/MacOS/Berth --restore

If that isn't possible, this returns the hiding settings to the macOS defaults:

    defaults delete com.apple.dock autohide-delay; defaults delete com.apple.dock autohide; killall Dock

## Using it

- Click a widget for its quick action. Press and hold it, or right-click, to open its card.
- Drag to reorder apps, folders and widgets. Drag one up and away to remove it.
- Drop an app or folder on the Dock to keep it there. Drop files on an app, a folder, the Trash or the Shelf widget.
- Right-click the Dock for Settings and Quit. Both are also in the menu bar.

## Permissions

macOS asks the first time a feature needs one: Automation for Music, Spotify, light and dark mode and emptying the Trash; Calendar for Up Next; Accessibility for unread badges; and folder access for folders you put in the Dock.

## Not built yet

- Widgets: Screen Time, Mirror, Mic & Camera, Controls and Spaces.
- AI Usage reads Claude Code and Codex only.
- No sharing with the other apps, licensing or automatic updates.
- The Dock shows on the main display only, and maximized windows can sit behind it.
- The Trash icon always looks empty.

## Code

`Sources/DockCore` holds the logic and builds on any system. `Sources/Berth` is the Mac interface. Run `swift test` for the logic tests. `scripts/smoke-test.sh` changes the Dock settings of the Mac it runs on, so use it only on a throwaway machine.
