#!/bin/bash
# Build Cubie Gates for Android.  Usage: tools/export_android.sh debug|release [apk|aab]
# Release signing reads keystore/keystore.properties (never commit it; back it up safely).
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-/Volumes/Work/Raj/Project/Github-Game/Game-SubwaySurfer/tools/godot/bin/Godot.app/Contents/MacOS/Godot}"
MODE="${1:-debug}"
FMT="${2:-apk}"
PRESET="Android APK"; EXT=apk
if [ "$FMT" = "aab" ]; then PRESET="Android AAB"; EXT=aab; fi
mkdir -p "$ROOT/build"
OUT="$ROOT/build/CubieGates-$MODE.$EXT"
if [ "$MODE" = "release" ]; then
  P="$ROOT/keystore/keystore.properties"
  export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$ROOT/$(grep '^storeFile=' "$P" | cut -d= -f2)"
  export GODOT_ANDROID_KEYSTORE_RELEASE_USER="$(grep '^keyAlias=' "$P" | cut -d= -f2)"
  export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$(grep '^storePassword=' "$P" | cut -d= -f2)"
  "$GODOT" --headless --path "$ROOT/game" --export-release "$PRESET" "$OUT"
else
  export GODOT_ANDROID_KEYSTORE_DEBUG_PATH="$HOME/.android/debug.keystore"
  export GODOT_ANDROID_KEYSTORE_DEBUG_USER="androiddebugkey"
  export GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD="android"
  "$GODOT" --headless --path "$ROOT/game" --export-debug "$PRESET" "$OUT"
fi
ls -la "$OUT"
