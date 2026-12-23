# Padwork

Hold Right ⌘ and the trackpad becomes a control pad. Let go and it is a trackpad again. "Padwork" is a placeholder name.

- **Edges** are sliders: volume, brightness, zoom, undo and redo, track position, or any two shortcuts.
- **Buttons**, up to eight, sit along the top. They fire when the finger lifts; slide off to cancel.
- **Shapes** drawn in the middle run an action. Each is taught by drawing it three times and runs only on a clear match.
- **Layouts** can differ per app, be exported and imported as `.padlayout` files, or start from 16 templates.

## Build and run

Needs macOS 14 or later and Apple's Command Line Tools (`xcode-select --install`). Running the tests needs Xcode.

```sh
./build-app.sh
open build/Padwork.app
```

Then choose Allow in the window that opens and turn Padwork on in System Settings, under Privacy & Security. The app starts working within two seconds.

After a rebuild, macOS asks for the permission again, because an unsigned build counts as a new app. If Padwork is listed as on but doesn't respond, remove it from the list with −, add it again with + and reopen it. Building with `SIGN_IDENTITY` set to an Apple Development certificate avoids this.

`swift test` runs the tests. The gesture logic in `PadCore` also builds and tests on Linux.

## How it is put together

| Folder | Job |
| --- | --- |
| `Sources/PadCore` | Gesture engine, shape matching, layouts, templates, files. No Mac code. |
| `Sources/CMultitouch` | Loads Apple's private MultitouchSupport framework to read finger positions. |
| `Sources/Padwork` | The app: hold key, pointer lock, overlay, actions, settings. |

## Things to know

- Finger positions and brightness come from private Apple frameworks. A macOS update can break them, and an app that uses them can't go in the Mac App Store.
- Track position works with Music and Spotify only, and macOS asks for permission the first time.
- Brightness works on built-in and Apple displays.
- Nothing is sent over the network, and there is no licensing or update check.
