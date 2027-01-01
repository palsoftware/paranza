#!/usr/bin/env bash
# Copyright (C) 2026 palsoftware
# SPDX-License-Identifier: GPL-3.0-only
# With an additional term about the attribution: see NOTICE
# Build the test app without Gradle, and install it on the connected phone with "--install".
# Needs the Android SDK (ANDROID_HOME) and a JDK 17 or later (JAVA_HOME).
set -euo pipefail
cd "$(dirname "$0")"
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
export PATH="$JAVA_HOME/bin:$PATH"
tools="$sdk/build-tools/$(ls "$sdk/build-tools" | sort -V | tail -1)"
platform="$sdk/platforms/$(ls "$sdk/platforms" | sort -V | tail -1)/android.jar"

rm -rf build
mkdir -p build/classes
"$tools/aapt2" link --manifest AndroidManifest.xml -I "$platform" -o build/unaligned.apk
javac --release 11 -Xlint:-options -cp "$platform" -d build/classes src/paranza/playground/*.java
"$tools/d8" --min-api 29 --lib "$platform" --output build $(find build/classes -name '*.class')
(cd build && zip -q unaligned.apk classes.dex)
"$tools/zipalign" 4 build/unaligned.apk build/aligned.apk

# The standard Android debug key: public password, only good for local builds
key="$HOME/.android/debug.keystore"
[ -f "$key" ] || { mkdir -p "$HOME/.android"; keytool -genkeypair -keystore "$key" -storepass android \
    -alias androiddebugkey -keypass android -keyalg RSA -validity 10000 -dname "CN=Android Debug,O=Android,C=US"; }
"$tools/apksigner" sign --ks "$key" --ks-pass pass:android --out build/playground.apk build/aligned.apk
echo "Built playground/build/playground.apk"
if [ "${1:-}" = --install ]; then "${ADB:-adb}" install -r build/playground.apk; fi
