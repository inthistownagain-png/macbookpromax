# FaceLatch (working name)

A menu bar app for macOS 14 and later that unlocks your Mac when it recognizes your face.
Read [SECURITY.md](SECURITY.md) before you use it: it stores your login password.

## How it works

While the Mac is locked and the display is on, the camera watches for someone to arrive. It then looks for up to
5 seconds (3 to 10 in Settings). Waking the display, or pressing Space or another key, also starts it. Each of
the three can be turned off. If it sees a saved, live face, the app types your password and presses Return.
After you lock the Mac by hand, it ignores you for 5 seconds so you can walk away. If you are still in view then,
it looks for your face and unlocks. With "Even if I stay in front after locking" off, it ignores you until you have
been out of view for 2 seconds.

An animation at the notch shows the scan and the result. Showing it over the lock screen needs private macOS
calls that some versions refuse (reported on 27.2.1). There, it plays right after the Mac unlocks. If the
app waits for a blink, blink or turn your head slightly.

## Build and run

Needs a Mac with a Secure Enclave (Apple silicon, or Intel with a T2 chip) and Apple's command line
tools (`xcode-select --install`).

    cd unlock
    scripts/build-app.sh
    cp -R build/FaceLatch.app /Applications/
    open /Applications/FaceLatch.app

Then follow the four steps in the window: camera, typing permission, password, face. Use **Test…** to see
live scores before you rely on it.

Without a certificate, macOS treats every rebuild as a new app: you must allow Camera and Typing again, and
the old entry in System Settings looks switched on but does nothing (remove it with −). To avoid that, run
`scripts/create-signing-identity.sh` once, or set `SIGN_IDENTITY` to an Apple Development certificate.
Giving the app to other people needs a Developer ID certificate and notarization.

The typing permission is called Accessibility up to macOS 26, Device Control and Data Access on 27.0 to 27.2,
and System & App Protection Override from 27.3. On 27.3, choose **Override System Protections**; Choose Apps
doesn't cover the lock screen.

To update an existing copy:

    git pull && scripts/build-app.sh && scripts/install.sh

## First test on a Mac

These need a real Mac with a person in front of it, so no automated test covers them:

- [ ] The camera starts while the Mac is locked
- [ ] The password reaches the lock screen and Return submits it
- [ ] Space at the lock screen starts a scan
- [ ] Staying in front after locking starts a scan after 5 seconds, and walking away doesn't
- [ ] Waking from sleep, and from the screen saver, starts a scan
- [ ] A blink or a small head turn is noticed within 5 seconds
- [ ] A photo of you on a phone is refused, on every strictness
- [ ] Typing the password by hand stops the scan
- [ ] Touch ID appears once after launch, and saving a face afterwards works

For the first tries, keep another way in (Touch ID or your password) ready.

## Layout

| Folder | Contents |
| --- | --- |
| `Sources/LatchCore` | Matching, liveness, lockout rules and encryption. No Mac interface code. |
| `Sources/LatchMac` | Camera, Vision and Core ML, lock screen, keychain, windows |
| `Models` | Three converted open models, see [THIRD_PARTY.md](THIRD_PARTY.md) |
| `scripts` | App build, model conversion, test photo download |

    swift test    # the photo tests are skipped unless scripts/fetch-test-photos.py was run

## Not in this version

Several user accounts, automatic updates, licensing, and a final name and icon.
