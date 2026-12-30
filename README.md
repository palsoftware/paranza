# Paranza

A native Mac app to see and use your Android phone, as natural as holding it in your
hand. Read the [manifesto](MANIFESTO.md) for where this is going.

A *paranza* is a pair of Neapolitan fishing boats pulling one net together: two hulls, one
catch. Here they are your phone and your Mac.

> **Status: early prototype.** It works, but it has only been tested on one phone
> (Android 16) and one Apple silicon Mac.

## What works

- Live screen at the frame rate of the phone, up to 120 fps, decoded in hardware by macOS. A
  short buffer keeps the motion even when the Wi-Fi does not; choose how long in the settings
- Capture Audio: the sound of the phone plays on the Mac, in time with the picture, and not on the
  phone. The speaker in the bar turns it off, to leave the sound on the phone. It needs Android 11
- When the connection drops, Paranza looks for the phone until it is back; the mascot waits with you
- Click to tap, click and drag to swipe, right-click to go back
- Fast and long swipes are shortcuts; the others turn pages, scroll lists and drag. Choose how fast
  and how long in the settings (<kbd>Cmd</kbd>+<kbd>,</kbd>)
  - Two fingers to a side: back
  - Two fingers up: home
  - Two fingers down: notifications
- Three fingers up, at any speed, show the recent apps. In System Settings, Mission Control must
  use four fingers
- Two fingers on the trackpad act as one finger on the phone, edge gestures included. They
  touch the screen as soon as they rest: hold them still for a long press, then drag
- A translucent white circle replaces the cursor over the phone: it follows your fingers, even
  out of the window, gets smaller while it touches, and shows the icon of each shortcut
- For debugging, an orange ring shows where the phone is really touched: a long swipe lifts and
  lands again at the edges. Turn it off in the settings
- No window border: move the pointer to the top of the phone to show the bar which moves,
  minimizes and closes it. The window reopens where you left it
- Move the pointer to an edge of the phone and a key slides out from behind it: back on the left,
  recent apps on the right, home at the bottom. They stay hidden while you use the rest of the phone
- When the phone turns, it turns on the Mac too, the same way as in your hand
- Phone held sideways: the icon in the top left corner, or <kbd>Ctrl</kbd>+<kbd>Cmd</kbd>+<kbd>F</kbd>,
  fills the screen of the Mac. It ends with <kbd>Esc</kbd>, or when the phone turns upright again
- The phone stays on while you use it from the Mac, and sleeps as usual when you stop
- The moon in the bar turns off only the screen of the phone, while you keep using it from the
  Mac. The phone stays unlocked: its power button turns the screen on again
- When the phone sleeps, a small octopus keeps its place: click it to wake the phone
- Typing with your Mac keyboard layout, accents included
- The phone sees a physical keyboard while Paranza is connected, so the one of Android stays away.
  If the phone is set to show it anyway, Paranza turns that option off, and on again at the end.
  If you open it yourself, with the round button of Gboard, it stays until the next connection
- While you are not writing on the phone, some keys are shortcuts: <kbd>Space</kbd> home,
  <kbd>Backspace</kbd> back, <kbd>N</kbd> notifications, <kbd>R</kbd> recent apps.
  Turn them on and off with the keyboard in the bar, or with <kbd>Cmd</kbd>+<kbd>K</kbd>
- Text copied on the phone, in any way, is ready to paste on the Mac. <kbd>Cmd</kbd>+<kbd>C</kbd>
  and <kbd>Cmd</kbd>+<kbd>X</kbd> copy and cut the text selected on the phone,
  <kbd>Cmd</kbd>+<kbd>V</kbd> pastes there the text of the Mac
- The other shortcuts are those of the Mac too: <kbd>Cmd</kbd>+<kbd>A</kbd> selects all,
  <kbd>Cmd</kbd>+<kbd>Z</kbd> undoes, <kbd>Option</kbd> or <kbd>Cmd</kbd> with an arrow or
  <kbd>Backspace</kbd> moves or deletes by word or by line. In general <kbd>Cmd</kbd> is the
  <kbd>Ctrl</kbd> of Android, except for the shortcuts of Paranza itself

Not there yet: pinch to zoom, file transfer,
choosing between several phones.

## Requirements

- macOS 14.4 or later
- The Swift toolchain (`xcode-select --install`)
- adb (`brew install --cask android-platform-tools`, or the one of Android Studio). If yours is
  somewhere else, set `ADB` to its path
- An Android phone with USB debugging or Wireless debugging turned on in the
  [developer options](https://developer.android.com/studio/debug/dev-options)

For Wireless debugging, pair the phone once with `adb pair IP:PORT`, using the address and
code shown by "Pair device with pairing code".

## Build and run

```bash
./make_app.sh
open Paranza.app
```

To build it somewhere else, pass the folder: `./make_app.sh ~/Desktop`.

Run the self-test with `Paranza.app/Contents/MacOS/Paranza --self-test`, and add
`--stats` instead to print the frame rate.

## Testing on a phone

`playground/` is a small Android app to try Paranza without touching your own apps. It needs
no permission, and logs everything it receives. To build it you need the Android SDK and a
JDK, not Gradle.

| Page | What it is for |
|---|---|
| `touch` | Shows the path of every finger |
| `list` | A long list to scroll |
| `text` | Typing and pasting |
| `blocks` | Numbered blocks to hold and drag, like the icons of the Home screen |
| `motion` | A detailed picture which scrolls and zooms for 20 seconds, the worst case for the video |
| `delay` | How long your touch on the Mac takes to reach the phone, and to be seen back on the Mac |
| `back` | Counts every Back without leaving the page; the ✕ at the top closes it |

```bash
playground/build.sh --install
adb shell am start -n paranza.playground/.MainActivity --es page list
adb logcat -v raw -s ParanzaPlayground
```

Remove it with `adb uninstall paranza.playground`.

## How it works

The app starts the unmodified [scrcpy](https://github.com/Genymobile/scrcpy) 5.2 server on
the phone through adb. The server streams the screen as H.265, or H.264 if the phone has no
hardware encoder for it, and receives input events.
Everything on the Mac side is written in Swift with system frameworks only.

| File | Role |
|---|---|
| `Phone.swift` | adb, server startup, sockets |
| `Stream.swift` | Video packets |
| `Control.swift` | Messages sent to the phone |
| `FullScreenButton.swift` | The icon to fill the screen, when the phone is sideways |
| `Fingertip.swift` | The circle which replaces the cursor, and the ring for debugging |
| `Pacer.swift` | When to show each frame, to keep the pace of the phone |
| `DelayMeter.swift` | Times the touches for the `delay` page of the Playground, if installed |
| `KeyShortcuts.swift` | Keys which are shortcuts while nobody is writing |
| `SoftKeyboard.swift` | Asks the phone whether its keyboard is open |
| `Flick.swift` | Recognizes the fast swipe |
| `Swipe.swift` | Turns two fingers on the trackpad into touches |
| `Sound.swift` | Plays the sound of the phone |
| `PhoneView.swift` | Video layer, mouse, trackpad and keyboard |
| `Mascot.swift` | The octopus shown while the phone sleeps |
| `Placement.swift` | Size and position of the window |
| `Turn.swift` | The phone which turns when it is rotated |
| `SelfTest.swift` | The self-test |
| `SideBar.swift` | The keys which slide out of the edges of the phone |
| `SettingsWindow.swift` | The settings, beside the phone |
| `TitleBar.swift` | The bar which appears above the phone |

The client and the server must have the same version. To update the server, replace
`Resources/scrcpy-server`, change `serverVersion` in `Phone.swift`, and check the protocol
for changes.

## Security

Debugging gives a computer broad access to your phone. Only authorize computers you own,
and turn debugging off when you don't need it.

## License

[Apache License 2.0](LICENSE). `Resources/scrcpy-server` is part of scrcpy, copyright
Genymobile and Romain Vimont, under the [same license](Resources/LICENSE-scrcpy).
The icons of the shortcuts are Material Icons by Google, under the same license too.

Paranza is not affiliated with Google, Genymobile or the scrcpy project. Android is a
trademark of Google LLC.
