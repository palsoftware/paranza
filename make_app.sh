#!/usr/bin/env bash
# Build "AndroidView.app" in this folder.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
app="AndroidView.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
rm -f "$app/MacOS/AndroidView" # unlink first: overwriting would crash a running instance
cp .build/release/AndroidView "$app/MacOS/"
cp Resources/* "$app/Resources/"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>AndroidView</string>
    <key>CFBundleIdentifier</key><string>local.androidview</string>
    <key>CFBundleExecutable</key><string>AndroidView</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSMinimumSystemVersion</key><string>14.4</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSLocalNetworkUsageDescription</key><string>Used to find your phone on the Wi-Fi network.</string>
</dict>
</plist>
PLIST
codesign --force -s - "AndroidView.app"
