# Paranza

A native Mac app to see and use your Android phone, as natural as holding it in your
hand. Read the [manifesto](MANIFESTO.md) for where this is going.

A *paranza* is a pair of Neapolitan fishing boats pulling one net together: two hulls, one
catch. Here they are your phone and your Mac.

> **Status: early prototype.** It works, but it has only been tested on one phone
> (Android 16) and one Apple silicon Mac.

## What works

- Live screen, decoded in hardware by macOS
- Click to tap, click and drag to swipe, right-click to go back
- Two fingers on the trackpad act as one finger on the phone, edge gestures included
- No window border: move the pointer to the top of the phone to show the bar which moves,
  minimizes and closes it. The window reopens where you left it
- When the phone sleeps, a small octopus keeps its place: click it to wake the phone
- Typing with your Mac keyboard layout, accents included
- <kbd>Cmd</kbd>+<kbd>V</kbd> to paste text from the Mac to the phone

Not there yet: audio, copying from the phone to the Mac, pinch to zoom, file transfer,
choosing between several phones.

## Requirements

- macOS 14.4 or later
- The Swift toolchain (`xcode-select --install`)
- adb (`brew install --cask android-platform-tools`). It is expected in
  `/opt/homebrew/bin/adb`.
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

`playground/` is a small Android app to try Paranza without touching your own apps. It has
three pages (touches, a long list, text), needs no permission, and logs everything it
receives. It needs the Android SDK and a JDK, not Gradle.

```bash
playground/build.sh --install
adb shell am start -n paranza.playground/.MainActivity --es page list
adb logcat -v raw -s ParanzaPlayground
```

Remove it with `adb uninstall paranza.playground`.

## How it works

The app starts the unmodified [scrcpy](https://github.com/Genymobile/scrcpy) 5.2 server on
the phone through adb. The server streams the screen as H.264 and receives input events.
Everything on the Mac side is written in Swift with system frameworks only.

| File | Role |
|---|---|
| `Phone.swift` | adb, server startup, sockets |
| `Stream.swift` | Video packets, self-test |
| `Control.swift` | Messages sent to the phone |
| `PhoneView.swift` | Video layer, mouse, trackpad and keyboard |
| `Mascot.swift` | The octopus shown while the phone sleeps |
| `Placement.swift` | Size and position of the window |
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

Paranza is not affiliated with Google, Genymobile or the scrcpy project. Android is a
trademark of Google LLC.
