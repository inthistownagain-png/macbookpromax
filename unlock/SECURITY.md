# Security

FaceLatch is a convenience. It makes a Mac easier to open, for you and for an attacker. If the Mac
holds something that needs strong protection, use Touch ID or an Apple Watch instead.

## Why it needs your password

macOS lets no outside app approve an unlock. The app has to type your real login password at the
lock screen, so it must store that password and be able to read it back.

## Where secrets live

| Secret | At rest | While face unlock is on |
| --- | --- | --- |
| Mac password | Sealed with AES-256-GCM in the login keychain. The key that opens it stays in the Secure Enclave and needs Touch ID or the Mac password. | In the app's memory, locked against swapping, wiped when face unlock is turned off or the app quits normally |
| Face samples (lists of numbers, not pictures) | In the same sealed package | In the app's memory |

- Password and faces are sealed together, so nobody can swap in another face without knowing the password.
- Camera pictures are never saved. The app makes no network requests at all.
- "Recent activity" holds only a time and a result, and is gone when the app quits.
- After each launch the app stays off until you confirm with Touch ID or the Mac password.

## What it checks before typing

1. The face matches a saved one on most frames of one unbroken track.
2. The eyes are about as open as when the face was saved.
3. Two anti-spoofing models rate the face as live.
4. No phone-shaped or print-shaped outline surrounds the face.
5. Standard needs a blink or a head turn in depth. Strict needs both. Relaxed needs neither.
6. The camera is built in or on USB. Virtual cameras and iPhones are refused.
7. The Mac is still locked, checked again before every key press.

It stops after 5 refused faces until the next unlock, and after 2 refused passwords until you enter
a new one. It also stops looking when someone types at the lock screen.

## What can go wrong

- **With "Whenever the Mac is locked" on, nobody has to touch the Mac to unlock it.** If you come back into view
  within reach of the camera, it unlocks even if you didn't mean to. The camera and its light stay on while the
  Mac is locked and the display is awake. Turn it off to require a key press instead.
- **With "Even if I stay in front after locking" on, a lock only holds if you leave.** If you lock the Mac and are
  still facing it 5 seconds later, it unlocks again. Turn it off if you lock the Mac while staying at your desk.
- **A good video, a 3D mask, a twin or a close lookalike may get in.** A webcam has no depth sensor.
- **Someone can hold the Mac up to your face.** Closed eyes are refused, but the app doesn't check
  that you are looking at the screen or want to unlock it.
- **Software running as administrator** can read the password from memory while face unlock is on.
- **Accessibility permission is powerful.** An app that has it can control the whole Mac.
- **Lock detection and typing rely on behavior Apple doesn't document.** A macOS update can break
  them. The app is written to do nothing when it isn't sure the Mac is locked.
- After a restart, the first login always needs the password. FileVault is not affected.

## How the match limits were set

Measured on 7,925 photos of 2,071 people from Labeled Faces in the Wild, with 5 photos saved per person
(1,715 tries by the right person, 2.46 million by strangers). These are rates for one frame. The app
needs several matching frames, which are not independent of each other.

| Strictness | Limit | Strangers accepted | Right person refused |
| --- | --- | --- | --- |
| Relaxed | 0.45 | 1 in 6,000 | 0.4% |
| Standard | 0.50 | 1 in 32,000 | 0.9% |
| Strict | 0.55 | 1 in 300,000 | 3.3% |

The Strict figure rests on only 8 wrong matches, so read it as a rough size. The photos are mostly of
public figures in good light, and the set underrepresents women, children, older people and many ethnic
groups. Error rates can be higher for them, and for relatives. The liveness limits have **not** been
measured this way: they were only checked on three sample pictures.
