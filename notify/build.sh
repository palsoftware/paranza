#!/usr/bin/env bash
# Copyright (C) 2026 palsoftware
# SPDX-License-Identifier: GPL-3.0-only
# With an additional term about the attribution: see NOTICE
# Build Resources/notify.jar. Needed only after a change to Notify.java.
# Needs the Android SDK (ANDROID_HOME) and a JDK 17 or later (JAVA_HOME).
set -euo pipefail
cd "$(dirname "$0")"
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
export PATH="$JAVA_HOME/bin:$PATH"
tools="$sdk/build-tools/$(ls "$sdk/build-tools" | sort -V | tail -1)"
platform="$sdk/platforms/$(ls "$sdk/platforms" | sort -V | tail -1)/android.jar"
classes="$(mktemp -d)"
trap 'rm -rf "$classes"' EXIT
javac --release 11 -Xlint:-options -cp "$platform" -d "$classes" Notify.java
"$tools/d8" --release --min-api 29 --lib "$platform" --output ../Resources/notify.jar "$classes"/*.class
echo "Built Resources/notify.jar"
