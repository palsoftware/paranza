# AndroidView

A native Mac app to see and use your Android phone, as natural as holding it in your
hand. Read the [manifesto](MANIFESTO.md) for where this is going.

> **Status: early prototype.** It works, but it has only been tested on one phone
> (Android 16) and one Apple silicon Mac.

## What works

- Live screen, decoded in hardware by macOS
- Click to tap, click and drag to swipe, right-click to go back
- Two fingers on the trackpad act as one finger on the phone, edge gestures included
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
open AndroidView.app
```

Run the self-test with `AndroidView.app/Contents/MacOS/AndroidView --self-test`, and add
`--stats` instead to print the frame rate.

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
| `Placement.swift` | Opens the window next to the Claude app, if it is running |

The client and the server must have the same version. To update the server, replace
`Resources/scrcpy-server`, change `serverVersion` in `Phone.swift`, and check the protocol
for changes.

## Security

Debugging gives a computer broad access to your phone. Only authorize computers you own,
and turn debugging off when you don't need it.

## License

[Apache License 2.0](LICENSE). `Resources/scrcpy-server` is part of scrcpy, copyright
Genymobile and Romain Vimont, under the [same license](Resources/LICENSE-scrcpy).

AndroidView is not affiliated with Google, Genymobile or the scrcpy project. Android is a
trademark of Google LLC.
