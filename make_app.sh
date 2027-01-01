#!/usr/bin/env bash
# Build "Paranza.app" in the given folder (default: this one).
# Usage: ./make_app.sh [folder]
set -euo pipefail
version=0.1.0 # tag the commit as v$version when it is released
cd "$(dirname "$0")"
root="$PWD"
cd "$OLDPWD" && out="$(cd "${1:-$root}" && pwd)" # fails here if the folder does not exist
cd "$root"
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
cp Resources/* "$app/Resources/"
if [ -n "$adb" ]; then
    # Only a new one: its server may be running, and macOS may keep it out of the network once replaced
    cmp -s "$adb" "$app/Resources/adb" || { rm -f "$app/Resources/adb" && cp "$adb" "$app/Resources/adb"; }
    cp "$license" "$app/Resources/LICENSE-adb"
else
    echo "adb not found: the app will need the one of the Mac where it runs" >&2
fi
cat > "$app/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Paranza</string>
    <key>CFBundleIdentifier</key><string>local.paranza</string>
    <key>CFBundleExecutable</key><string>Paranza</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$build</string>
    <key>CFBundleIconFile</key><string>Paranza</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSMinimumSystemVersion</key><string>14.4</string>
    <key>NSHighResolutionCapable</key><true/>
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
codesign --force -s - "$out/Paranza.app"
