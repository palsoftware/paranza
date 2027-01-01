#!/usr/bin/env bash
# Copyright (C) 2026 palsoftware
# SPDX-License-Identifier: GPL-3.0-only
# With an additional term about the attribution: see NOTICE
# Build Resources/companion.apk. Needed only after a change to the companion app.
# For a test: PARANZA_KEY=none DEBUG=1 OUT=/tmp/companion.apk companion/build.sh
# Needs the Android SDK (ANDROID_HOME) and a JDK 17 or later (JAVA_HOME).
set -euo pipefail
cd "$(dirname "$0")"
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
export PATH="$JAVA_HOME/bin:$PATH"
tools="$sdk/build-tools/$(ls "$sdk/build-tools" | sort -V | tail -1)"
platform="$sdk/platforms/$(ls "$sdk/platforms" | sort -V | tail -1)/android.jar"
out="${OUT:-$PWD/../Resources/companion.apk}"
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT
mkdir "$build/classes" "$build/test"
javac -d "$build/test" src/it/palsoftware/paranza/Blame.java test/BlameTest.java
java -cp "$build/test" it.palsoftware.paranza.BlameTest
version="$(sed -n 's/.*static let version = \([0-9]*\).*/\1/p' ../Sources/Paranza/Companion.swift)" # Paranza offers the update
"$tools/aapt2" compile --dir res -o "$build/res.zip" # the icon, which icons/draw.py writes
"$tools/aapt2" link "$build/res.zip" --manifest AndroidManifest.xml -I "$platform" -o "$build/unaligned.apk" \
    --version-code "${version:?}" --version-name "$version" ${DEBUG:+--debug-mode}
javac --release 11 -Xlint:-options -cp "$platform" -d "$build/classes" src/it/palsoftware/paranza/*.java
"$tools/d8" --release --min-api 30 --lib "$platform" --output "$build" $(find "$build/classes" -name '*.class')
(cd "$build" && zip -q unaligned.apk classes.dex)
"$tools/zipalign" 4 "$build/unaligned.apk" "$build/aligned.apk"

# Android refuses an update signed with another key. Ours stays out of the repository, and apksigner asks its password,
# unless it is in the keychain: security add-generic-password -U -a "$USER" -s "Paranza Companion key" -w
key="${PARANZA_KEY:-$HOME/.paranza/companion.keystore}"
saved="Paranza Companion key"
password=()
if [ ! -f "$key" ]; then
    echo "WARNING: $key is missing. Signing with the debug key of this Mac: do not distribute this one." >&2
    key="$HOME/.android/debug.keystore"
    password=(--ks-pass pass:android)
    [ -f "$key" ] || { mkdir -p "$HOME/.android"; keytool -genkeypair -keystore "$key" -storepass android \
        -alias androiddebugkey -keypass android -keyalg RSA -validity 10000 -dname "CN=Android Debug,O=Android,C=US"; }
fi
sign() {
    "$tools/apksigner" sign --ks "$key" ${password[@]+"${password[@]}"} --v4-signing-enabled false \
        --out "$out" "$build/aligned.apk"
}
if [ ${#password[@]} = 0 ] && security find-generic-password -s "$saved" >/dev/null 2>&1; then
    password=(--ks-pass stdin) # not an argument, which every program can read
    security find-generic-password -s "$saved" -w | sign
else
    sign
fi
echo "$version" > "${out%.apk}.version" # the self-test of Paranza compares it
echo "Built $out, signed by:"
"$tools/apksigner" verify --print-certs "$out" | grep -E 'DN|SHA-256' | head -2
