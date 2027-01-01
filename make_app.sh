#!/usr/bin/env bash
# Copyright (C) 2026 palsoftware
# SPDX-License-Identifier: GPL-3.0-only
# With an additional term about the attribution: see NOTICE
# Build "Paranza.app" in the given folder (default: this one).
# Usage: ./make_app.sh [--notarize] [folder]
# --notarize is for a release: Apple checks the app, and the two files of the release are left beside it: the zip to download,
# and appcast.xml, which tells the older versions about it. It needs the certificate, the key of the updates in the
# keychain (generate_keys --account paranza, of Sparkle), and once: xcrun notarytool store-credentials paranza
set -euo pipefail
version=0.1.0 # tag the commit as v$version when it is released
team=LPSNU2T648 # who signs the releases
update_key=/l73O+CjuMJrjI1cXMLuewVfNYlFcFbOlJVfYeMp/1o= # the public half: the app accepts only the updates signed with the other one
releases=https://github.com/palsoftware/paranza/releases
notarize=
if [ "${1:-}" = --notarize ]; then notarize=1; shift; fi
cd "$(dirname "$0")"
root="$PWD"
cd "$OLDPWD" && out="$(cd "${1:-$root}" && pwd)" # fails here if the folder does not exist
cd "$root"
# Any other Mac signs without a certificate, which is enough to use the app there
if security find-identity -v -p codesigning | grep -F "($team)" >/dev/null; then sign="$team"; else sign=-; fi
[ -z "$notarize" ] || [ "$sign" != - ] || { echo "The certificate of $team is missing: cannot notarize" >&2; exit 1; }
# adb goes inside the app, so whoever uses it has nothing else to install
adb="${ADB:-$(PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/Library/Android/sdk/platform-tools" command -v adb || true)}"
if [ -n "$adb" ]; then
    adb="$(realpath "$adb")"
    license="$(dirname "$adb")/NOTICE.txt"
    [ -f "$license" ] || { echo "$license is missing: it must go with adb" >&2; exit 1; } # before touching the app
fi
build="$(git rev-list --count HEAD 2>/dev/null || echo 0)" # 0 when built from a source archive, without git
swift build -c release
app="$out/Paranza.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
rm -f "$app/MacOS/Paranza" # unlink first: overwriting would crash a running instance
cp .build/release/Paranza "$app/MacOS/"
cp LICENSE NOTICE Resources/* "$app/Resources/"
# Without its XPC services, which are only for apps in the sandbox
sparkle="$app/Frameworks/Sparkle.framework"
rm -rf "$sparkle"
ditto .build/release/Sparkle.framework "$sparkle"
rm -rf "$sparkle/XPCServices" "$sparkle/Versions/B/XPCServices"
cp .build/checkouts/Sparkle/LICENSE "$app/Resources/LICENSE-Sparkle"
# Only the app of the project updates itself: one signed by others would be replaced with it
updates=
[ "$sign" = - ] || updates="<key>SUFeedURL</key><string>$releases/latest/download/appcast.xml</string>
    <key>SUPublicEDKey</key><string>$update_key</string>
    <key>SUEnableAutomaticChecks</key><true/>"
if [ -n "$adb" ]; then
    # Only a new one: its server may be running, and macOS may keep it out of the network once replaced
    cmp -s "$adb" "$app/Resources/adb" || { rm -f "$app/Resources/adb" && cp "$adb" "$app/Resources/adb"; }
    cp "$license" "$app/Resources/LICENSE-adb"
elif [ -n "$notarize" ]; then
    echo "adb not found: a release must contain it" >&2; exit 1
else
    echo "adb not found: the app will need the one of the Mac where it runs" >&2
fi
cat > "$app/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Paranza</string>
    <key>CFBundleIdentifier</key><string>it.palsoftware.paranza</string>
    <key>CFBundleExecutable</key><string>Paranza</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$build</string>
    <key>CFBundleIconFile</key><string>Paranza</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSMinimumSystemVersion</key><string>14.4</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>Originally created by palsoftware. Copyright © 2026 palsoftware. Free software under the GNU General Public License, version 3.</string>
    $updates
    <key>NSLocalNetworkUsageDescription</key><string>Used to find your phone on the Wi-Fi network.</string>
    <key>NSBonjourServices</key>
    <array>
        <string>_adb-tls-connect._tcp</string>
        <string>_adb-tls-pairing._tcp</string>
        <string>_paranza._tcp</string>
    </array>
</dict>
</plist>
PLIST
# adb keeps the signature of Google. Only a release needs the time of Apple's server, which needs the network
timestamp=--timestamp=none
[ -z "$notarize" ] || timestamp=--timestamp
# The hardened runtime loads only libraries of the same team, and without a certificate there is no team
runtime=(--options runtime)
[ "$sign" != - ] || runtime=()
for code in "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle" "$out/Paranza.app"; do # from the inside
    codesign --force ${runtime[@]+"${runtime[@]}"} "$timestamp" -s "$sign" "$code"
done

[ -n "$notarize" ] || exit 0
codesign --verify --strict --deep "$out/Paranza.app"
upload="$(mktemp -d)"
trap 'rm -rf "$upload"' EXIT
ditto -c -k --keepParent "$out/Paranza.app" "$upload/Paranza.zip"
xcrun notarytool submit "$upload/Paranza.zip" --keychain-profile paranza --wait
xcrun stapler staple "$out/Paranza.app" # fails if Apple refused it: xcrun notarytool log <id> --keychain-profile paranza
spctl --assess --verbose "$out/Paranza.app"
zip="$out/Paranza-$version.zip"
rm -f "$zip"
# Without the attributes of macOS: the Finder would leave those of the links as files inside Sparkle, which break its signature
ditto -c -k --norsrc --noextattr --noacl --keepParent "$out/Paranza.app" "$zip"
unzip -q "$zip" -d "$upload/check" # not ditto, which would hide them
spctl --assess --verbose "$upload/check/Paranza.app"
mkdir "$upload/feed" && cp "$zip" "$upload/feed/"
.build/artifacts/sparkle/Sparkle/bin/generate_appcast --account paranza --download-url-prefix "$releases/download/v$version/" \
    -o "$out/appcast.xml" "$upload/feed"
echo "Built $zip and $out/appcast.xml: both go in the release v$version"
