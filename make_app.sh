#!/usr/bin/env bash
# Build "Paranza.app" in the given folder (default: this one).
# Usage: ./make_app.sh [folder]
set -euo pipefail
cd "$(dirname "$0")"
root="$PWD"
cd "$OLDPWD" && out="$(cd "${1:-$root}" && pwd)" # fails here if the folder does not exist
cd "$root"
swift build -c release
app="$out/Paranza.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
rm -f "$app/MacOS/Paranza" # unlink first: overwriting would crash a running instance
cp .build/release/Paranza "$app/MacOS/"
cp Resources/* "$app/Resources/"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Paranza</string>
    <key>CFBundleIdentifier</key><string>local.paranza</string>
    <key>CFBundleExecutable</key><string>Paranza</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSMinimumSystemVersion</key><string>14.4</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSLocalNetworkUsageDescription</key><string>Used to find your phone on the Wi-Fi network.</string>
</dict>
</plist>
PLIST
codesign --force -s - "$out/Paranza.app"
