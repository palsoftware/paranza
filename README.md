# Paranza

A native Mac app to see and use your Android phone, as natural as holding it in your
hand. Read the [manifesto](MANIFESTO.md) for where this is going.

A *paranza* is a pair of Neapolitan fishing boats pulling one net together: two hulls, one
catch. Here they are your phone and your Mac.

## Download

1. Download `Paranza-….zip` from the [latest release](https://github.com/palsoftware/paranza/releases/latest) and open it
2. Drag Paranza into the Applications folder, and open it from there
3. Follow its first window to connect your phone

It needs a Mac with Apple silicon, macOS 14.4 or later, and an Android phone. There is nothing else to install: Paranza
Companion, the app for the phone, is optional. With it the phone comes back by itself after a restart, and the clipboard is
shared over Wi-Fi too.

Once a day Paranza asks GitHub whether there is a new version, and offers to install it. Turn this off in the General settings,
or look for it yourself with Check for Updates in the Paranza menu.

> **Status: early prototype.** It works, but it has only been tested on two phones
> (Android 16) and one Apple silicon Mac.

## What works

- Your phones, in one window: a phone already paired connects by itself over Wi-Fi and opens. Turn
  this off in the settings, to choose each time. The house in the bar of the phone, or
  <kbd>Cmd</kbd>+<kbd>0</kbd>, brings you back to them
- A phone which you disconnect stays there while it is on the Wi-Fi: Connect brings it back
- When the phone does not come back, its window shows what is missing: the QR code if you removed this Mac from the
  phone, or a button to connect it, with the optional companion. If you prefer the 6-digit code, open
  it on the phone: the window asks for it by itself. The companion
  shows a notification which opens the right settings, and turns the developer options on if they are off
- The + of that window adds a phone: scan its QR code, or open the 6-digit code on the phone and write it. If the phone
  is not found, write its address too
- Drop files and folders on the phone, or on that window, to send them to `Download/Paranza`; APKs
  are installed. Or choose them with Send Files in the File menu. Nothing on the phone is replaced: a name already there gets a number, and the
  characters which Android refuses become a dash. If the connection drops, the file is sent again
- What arrives is told by a notification on the phone, to open it, share it or find it. Nothing is
  installed for this, and it works without the Mac too
- Live screen at the frame rate of the phone, up to 120 fps, decoded in hardware by macOS. A
  short buffer keeps the motion even when the Wi-Fi does not. It follows the Wi-Fi by itself, for the
  picture and the sound together, or you can choose how long in the settings
- The sound of the phone plays on the Mac, in time with the picture, and not on the
  phone. The speaker in the bar turns it off, to leave the sound on the phone. It needs Android 11
- Paranza Companion is the app for the phone. Paranza offers to install it, and it is in the File menu and the
  settings too
- When the connection drops, Paranza looks for the phone until it is back; the mascot searches too, with a magnifying glass
- Click to tap, click and drag to swipe, right-click to go back
- Fast and long swipes are shortcuts; the others turn pages, scroll lists and drag. Choose how fast
  and how long in the settings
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
  lands again at the edges. Turn it off in the Advanced settings
- The settings (<kbd>Cmd</kbd>+<kbd>,</kbd>) open beside the phone, to try each value while you change it.
  They have four panes: General, Gestures, Video and Advanced
- Every command is in the menu bar, and the Phone menu also has the shortcuts of the gestures. Paranza
  Help, in the Help menu, lists all the gestures and keys
- No window border: move the pointer to the top of the phone to show the bar which moves,
  minimizes and closes it. The window reopens where you left it
- Move the pointer to an edge of the phone and a key slides out from behind it: back on the left,
  recent apps on the right, home at the bottom. They stay hidden while you use the rest of the phone,
  when the pointer comes from outside and when Paranza is not in front, so they do not cover the
  windows next to it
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
- One clipboard for the texts: copy on the Mac or on the phone, in any way, and paste on the other,
  with the finger too. The last copy wins; when the phone connects, it gets the last one of the Mac.
  Neither is ever emptied. Over Wi-Fi the Mac sends its own by itself only with the optional companion, which proves that
  the phone is really yours; without it, use <kbd>Cmd</kbd>+<kbd>V</kbd>. What a password manager marks as secret, files, and texts over 256 KB stay
  on the Mac. Turn it off in the General settings: then the Mac sends its text only with
  <kbd>Cmd</kbd>+<kbd>V</kbd>, and the phone still sends its own
- <kbd>Cmd</kbd>+<kbd>C</kbd> and <kbd>Cmd</kbd>+<kbd>X</kbd> copy and cut the text selected on the
  phone, <kbd>Cmd</kbd>+<kbd>V</kbd> pastes there the text of the Mac
- €, ç, emoji and long texts, which the phone cannot type, are pasted: a second later its clipboard has
  again the text of before
- Recent versions of macOS may ask before Paranza reads what you copy. To share the clipboard it must
  always be allowed: choose Allow in System Settings › Privacy & Security › Paste from Other Apps.
  If not, <kbd>Cmd</kbd>+<kbd>V</kbd> still works
- The other shortcuts are those of the Mac too: <kbd>Cmd</kbd>+<kbd>A</kbd> selects all,
  <kbd>Cmd</kbd>+<kbd>Z</kbd> undoes, <kbd>Option</kbd> or <kbd>Cmd</kbd> with an arrow or
  <kbd>Backspace</kbd> moves or deletes by word or by line. In general <kbd>Cmd</kbd> is the
  <kbd>Ctrl</kbd> of Android, except for the shortcuts of Paranza and of
  every Mac app: <kbd>Cmd</kbd> with <kbd>W</kbd> closes the window, with <kbd>M</kbd> minimizes it and
  with <kbd>H</kbd> hides Paranza. For those on the phone use <kbd>Ctrl</kbd>, which always reaches it

Not there yet: pinch to zoom, two phones open at the same time.

## Requirements to build it

- macOS 14.4 or later
- The Swift toolchain (`xcode-select --install`)
- adb to build (`brew install --cask android-platform-tools`, or the one of Android Studio). If yours
  is somewhere else, set `ADB` to its path. It is copied into the app, which then needs nothing else
- An Android phone with USB debugging or Wireless debugging turned on in the
  [developer options](https://developer.android.com/studio/debug/dev-options)

For Wireless debugging, which needs Android 11, pair the phone once: choose "Pair with a QR Code"
in Paranza, and "Pair device with QR code" on the phone.

## Build and run

```bash
./make_app.sh
open Paranza.app
```

To build it somewhere else, pass the folder: `./make_app.sh ~/Desktop`.

The releases are made with `./make_app.sh --notarize`, which needs the certificate of the project and the key of the updates.
It signs the app, has it checked by Apple, and leaves two files: the zip to download and `appcast.xml`, which tells the older
versions about the new one. Both go in a release with the tag `v` and the version: without `appcast.xml`, nobody gets the update.
Before the next one, raise `version` in the script and commit: the updates compare the number of commits.

An app built without that certificate never looks for updates.

Run the self-test with `Paranza.app/Contents/MacOS/Paranza --self-test`, and add
`--stats` instead to print the frame rate and the buffer.

## Paranza Companion on the phone

Paranza installs it for you. To get it by hand, scan this with an Android 11 phone or newer, or open
[the APK](https://github.com/palsoftware/paranza/raw/main/Resources/companion.apk) there:

<img src="docs/companion-qr.png" width="200" alt="QR code to download Paranza Companion, the same link as above">

Open the downloaded file, and allow your browser to install apps if Android asks. Then open the Companion: it shows the three
steps to connect the phone to Paranza, each with a button for the right page of the settings. Paranza gives it the
permission it needs to work: only the Mac can do that.

## On a Wi-Fi which is not yours

The phone checks that the Mac is the one it was paired with, but adb does not check the phone: on the same Wi-Fi, somebody
skilled could answer in its place, and receive what you type and the files you send. With Paranza Companion connected, Paranza
notices it, disconnects, and tells you. Without it, use the cable on a Wi-Fi you do not trust.

For a Mac which you have lost or sold, touch Forget My Macs in the Companion, and remove the Mac from the paired devices of
Wireless debugging.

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
Everything on the Mac side is written in Swift with system frameworks, plus [Sparkle](https://sparkle-project.org) for the
updates of the app.

| File | Role |
|---|---|
| `HomeView.swift` | The window with the phones |
| `PairingView.swift` | The sheet to add a phone |
| `HomeStyle.swift` | The accent color and the pieces which the windows share |
| `MainMenu.swift` | The menu bar |
| `DebugWindow.swift` | States, events and logs of the connection: <kbd>Ctrl</kbd>+<kbd>Option</kbd>+<kbd>Cmd</kbd>+<kbd>D</kbd> |
| `HelpWindow.swift` | The gestures, the keys, and how to prepare a phone |
| `Files.swift` | Files dropped on a window, and their names on the phone |
| `Arrival.swift` | The notification on the phone about what has arrived |
| `Companion.swift` | Offers the companion app for the phone |
| `CompanionLink.swift` | Talks with the companion over the Wi-Fi, without adb |
| `Phones.swift` | Which phones there are; pairs them, connects them again, sends them files |
| `PhoneState.swift` | How each phone is now, decided in one place for all the windows |
| `Device.swift` | The phones as adb sees them |
| `Wireless.swift` | Finds the phones on the Wi-Fi network |
| `Phone.swift` | adb, server startup, sockets |
| `Stream.swift` | Video packets |
| `Control.swift` | Messages sent to the phone |
| `Clipboard.swift` | What goes from one clipboard to the other, and when |
| `FullScreenButton.swift` | The icon to fill the screen, when the phone is sideways |
| `Fingertip.swift` | The circle which replaces the cursor, and the ring for debugging |
| `Pacer.swift` | When to show each frame, to keep the pace of the phone, and the buffer which follows the Wi-Fi |
| `DelayMeter.swift` | Times the touches for the `delay` page of the Playground, if installed |
| `KeyShortcuts.swift` | Keys which are shortcuts while nobody is writing |
| `SoftKeyboard.swift` | Asks the phone whether its keyboard is open |
| `Flick.swift` | Recognizes the fast swipe |
| `Swipe.swift` | Turns two fingers on the trackpad into touches |
| `Sound.swift` | Plays the sound of the phone |
| `PhoneView.swift` | Video layer, mouse, trackpad and keyboard |
| `Mascot.swift` | The octopus shown while the phone sleeps or cannot be found, and in the notices over the phone |
| `Placement.swift` | Size and position of the window |
| `Turn.swift` | The phone which turns when it is rotated |
| `SelfTest.swift` | The self-test |
| `Support.swift` | Asks once whether to support Paranza on Ko-fi |
| `Updates.swift` | Looks for the new versions of Paranza |
| `SideBar.swift` | The keys which slide out of the edges of the phone |
| `SettingsWindow.swift` | The settings, beside the phone |
| `TitleBar.swift` | The bar which appears above the phone |

The notification comes from `Resources/notify.jar`, a few KB which adb copies to the phone, runs as
its own shell and deletes. That is why Android may call the sender "Shell". Its source is
`notify/Notify.java`: build it again with `notify/build.sh`, which needs the Android SDK and a JDK.

The companion is `Resources/companion.apk`. adb installs it and gives it one permission, to change the protected
settings of Android. Its source is in `companion/`: build it again with
`companion/build.sh`, which needs the Android SDK and a JDK. Remove it like any other app.
After a change, raise `Companion.version`: Paranza then offers the update.

Paranza and the companion talk directly over the Wi-Fi, with TLS. They get to trust each other through adb: Paranza
learns the certificate of the phone, and gets a secret which the phone asks for at each connection. The Mac keeps it in
`~/Library/Application Support/it.palsoftware.paranza/companions.json`. When the phone restarts or loses its Wi-Fi, Android turns Wireless debugging
off: the companion starts by itself, also before the phone is unlocked, and turns it on again when your Mac asks. It
does not when you turned it off yourself. While it runs, the phone shows a notification.

It is signed with a key which is not in the repository, `~/.paranza/companion.keystore` or `PARANZA_KEY`. Without it
the script uses the debug key of your Mac: Android then asks to remove the other Companion first.

The icons of the two apps are two boats with one rope. `icons/draw.py` draws both, in all their sizes: after a
change run it, then build the two apps again.

The client and the server must have the same version. To update the server, replace
`Resources/scrcpy-server`, change `serverVersion` in `Phone.swift`, and check the protocol
for changes.

## Security

Debugging gives a computer broad access to your phone. Only authorize computers you own,
and turn debugging off when you don't need it.

## Support

Paranza is free, and complete for everybody. If you like it, you can [support it on Ko-fi](https://ko-fi.com/palsoftware).

Paranza is open source, but not open to contributions: pull requests are closed. If something does not work, or you have an idea, [open an issue](https://github.com/palsoftware/paranza/issues): they are read, but no answer or support is promised.

## License

Originally created by palsoftware. Copyright 2026 palsoftware. Paranza is free software under the
[GNU General Public License, version 3](LICENSE), with one [additional term](NOTICE): whoever shares a modified version must
keep "Originally created by palsoftware" in its README and in its About panel. Please give it another name and another icon too,
so nobody takes it for this one.

It contains parts by others, under the Apache License 2.0. `Resources/scrcpy-server` is part of scrcpy, copyright
Genymobile and Romain Vimont, with its license in `Resources/LICENSE-scrcpy`. The icons of the shortcuts are Material
Icons by Google.
The app also contains adb, by the Android Open Source Project, with its notices in `LICENSE-adb`,
and Sparkle, under the MIT license, in `LICENSE-Sparkle`.

Paranza is not affiliated with Google, Genymobile or the scrcpy project. Android is a
trademark of Google LLC.
