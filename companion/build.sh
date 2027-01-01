#!/usr/bin/env bash
# Build Resources/companion.apk. Needed only after a change to the companion app.
# Needs the Android SDK (ANDROID_HOME) and a JDK 17 or later (JAVA_HOME).
set -euo pipefail
cd "$(dirname "$0")"
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
export PATH="$JAVA_HOME/bin:$PATH"
tools="$sdk/build-tools/$(ls "$sdk/build-tools" | sort -V | tail -1)"
platform="$sdk/platforms/$(ls "$sdk/platforms" | sort -V | tail -1)/android.jar"
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT
mkdir "$build/classes"
"$tools/aapt2" link --manifest AndroidManifest.xml -I "$platform" -o "$build/unaligned.apk"
javac --release 11 -Xlint:-options -cp "$platform" -d "$build/classes" src/it/palsoftware/paranza/*.java
"$tools/d8" --release --min-api 30 --lib "$platform" --output "$build" $(find "$build/classes" -name '*.class')
(cd "$build" && zip -q unaligned.apk classes.dex)
"$tools/zipalign" 4 "$build/unaligned.apk" "$build/aligned.apk"

# shortcut: the debug key of this Mac, use a key of our own before the first release: Android refuses
# an update signed with another one
key="$HOME/.android/debug.keystore"
[ -f "$key" ] || { mkdir -p "$HOME/.android"; keytool -genkeypair -keystore "$key" -storepass android \
    -alias androiddebugkey -keypass android -keyalg RSA -validity 10000 -dname "CN=Android Debug,O=Android,C=US"; }
"$tools/apksigner" sign --ks "$key" --ks-pass pass:android --v4-signing-enabled false \
    --out ../Resources/companion.apk "$build/aligned.apk"
echo "Built Resources/companion.apk"
