# To do

## Before going public

- [ ] On GitHub, turn off pull requests, issues and projects, and turn on Sponsorships for the Ko-fi button
- [ ] Make the first release with `./make_app.sh --notarize`, and try its zip on a Mac which has never seen Paranza
- [ ] With the repository public, look for updates from the app: the address must answer

## One clipboard for the Mac and the phone

As between an iPhone and a Mac: copy on one, paste on the other, with nothing to press in between.
The texts work. The server only knows text, so the pictures need our own helper on the phone, as
`Notify.java`. Tried on the Redmi with a test app: both ways work.

Pictures
- [ ] A picture or a screenshot copied on the Mac, pasted in an app of the phone: send the file, find its
  link in the gallery of Android, and put the link in the clipboard
- [ ] A picture copied on the phone, pasted on the Mac: the helper must stay there to notice it, because
  the server says nothing, then `content read` gives the file
- [ ] Which apps accept it: WhatsApp, Telegram, Gmail, Chrome, the notes

To decide later: files, and text with its style.

## To test by hand

What the self-test and the simulated checks cannot tell.

Pairing
- [ ] Scan the QR code with a real phone: it pairs, connects and opens by itself
- [ ] Pair with the 6-digit code of Android
- [ ] Pair and connect by writing the address
- [ ] First start on a Mac which has never seen Paranza: the question about the local network, and
  what the home says if the answer is no

Files
- [ ] Drag a file with the mouse onto the phone, also in full screen
- [ ] Drag a file onto the home
- [ ] Drag a picture from Photos, and an attachment from Mail
- [ ] A name which is too long, and an APK which the phone refuses
- [ ] A phone without enough space: the message, and nothing left behind
- [ ] Quit while a file is being sent
- [ ] The notification over the screen as soon as a file arrives: on the Redmi it only goes to the shade.
  Try again after allowing floating notifications for Shell in the settings of the phone
- [ ] The buttons of the notification with the Mac disconnected
- [ ] The notification on a phone which is not a Xiaomi, and on an older Android

Clipboard
- [ ] On a macOS which asks before an app reads the clipboard: the question, the alert after it, the text in
  the General settings, and Cmd+V after a no
- [ ] A copy from a real password manager
- [ ] A text over 300 characters from the dictation of the Mac: it is pasted, then the clipboard is put back

Phones
- [ ] Two phones connected at the same time: choose one in the home, then the other
- [ ] A phone with the cable, and the same phone with the cable and over Wi-Fi
- [ ] Turn Wireless debugging off and on, which changes the port: it connects again by itself

Interface
- [ ] Move through the home, the pairing and the settings with Tab, after turning on Keyboard navigation
  in System Settings › Keyboard
- [ ] Listen to the windows with VoiceOver
