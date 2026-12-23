# Islet (placeholder name)

A Mac app that turns the notch into a small panel. Macs without a notch get a black pill at the top of the screen. Point at it, or click it, and it opens.

## Build and run

Needs macOS 14 or later. To build it you need Xcode 16 or later, or its Command Line Tools (`xcode-select --install`). `swift test` needs the full Xcode.

```
cd island
swift test             # core logic; also runs on Linux
scripts/build-app.sh   # makes dist/Islet.app
open dist/Islet.app
```

Settings and Quit are in the menu bar item. The build is signed for your own Mac only, so macOS may ask for permissions again after a rebuild. Giving it to other people needs an Apple Developer ID and notarization.

## What it does

- **17 tabs:** Home, Now Playing, Lyrics, Timer, Battery, Up Next, Shelf, Clipboard, Notes, Terminal, AI Usage, Color Picker, Keep Awake, Mirror, Downloads, Devices and Stats.
- **Live activities** beside the notch: timers, next meeting, downloads, charging, headphones and playback.
- **Signs** that flash briefly: volume, brightness, Caps Lock, microphone, camera, connection, screen recording and Focus.
- Tabs, activities and signs can each be switched off.
- The island takes the keyboard only when you click into Notes, Clipboard search or Terminal.

## Permissions

| Asked for | When |
| --- | --- |
| Automation | Music or Spotify is running |
| Calendar | You press Allow Calendar in Up Next |
| Camera | You start the Mirror |
| Downloads folder | You turn on Downloads |
| Full Disk Access | Never asked. The Focus sign stays quiet without it |

## Privacy

The only internet request is the lyrics lookup, which sends the title, artist and length to lrclib.net while the Lyrics tab is open. It can be switched off. Clipboard history stays in memory; only pinned clips are saved. Copies that password managers mark as private are skipped. Pins, notes, shelf, timers and colors are plain JSON files in `~/Library/Application Support/Islet`.

## Known limits

- Now Playing covers Music and Spotify only. macOS 15.4 blocked the private route to other apps' playback. Spotify artwork is not shown, because it would need a web request.
- macOS still shows its own volume and brightness display as well.
- Brightness and screen recording signs use undocumented system calls and may stop working after a macOS update.
- AI Usage reads Claude Code and Codex logs only.
- Clipboard history keeps text, not images or files.
- Download percentages are shown for Safari; other browsers show the size so far.
- The island appears on one display: the one with the notch, otherwise the main one.

## Layout

`Sources/IslandCore` holds the logic, with tests. `Sources/Islet` holds the app. The Terminal tab uses [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT).
