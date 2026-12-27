#!/bin/sh
# Starts an Android emulator without a window, and waits until it is ready.
#
#   tool/dev/android-emulator.sh [name]    the first one without a name
#   adb -s emulator-5554 emu kill          stops it
#
# SKIN is for emulators whose own skin is missing ("unknown skin name"), such as
# SKIN=1280x2856 for a Pixel 10 Pro.
set -eu
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
name="${1:-$("$sdk/emulator/emulator" -list-avds | grep -v '^INFO' | head -1)}"
[ -n "$name" ] || { echo "Make an emulator in Android Studio first." >&2; exit 1; }
set -- -avd "$name" -no-window -no-audio -no-boot-anim -no-snapshot
[ -z "${SKIN:-}" ] || set -- "$@" -skin "$SKIN"
log="${TMPDIR:-/tmp}/android-emulator.log"
nohup "$sdk/emulator/emulator" "$@" > "$log" 2>&1 &
pid=$!
tries=0
until [ "$("$sdk/platform-tools/adb" -e shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; do
  tries=$((tries + 1))
  if ! kill -0 $pid 2>/dev/null || [ $tries -gt 100 ]; then
    echo "$name didn't start:" >&2; tail -5 "$log" >&2; exit 1
  fi
  sleep 3
done
echo "$name is ready"
