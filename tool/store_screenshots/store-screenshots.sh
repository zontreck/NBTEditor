#!/usr/bin/env bash
# Takes the pictures for the App Store and Google Play, and saves them in
# store/, in the sizes that both ask for.
#
#   tool/store_screenshots/store-screenshots.sh ios <simulator> <folder> [display]
#   tool/store_screenshots/store-screenshots.sh android <serial> <folder> <width>x<height> <density>
#
#   tool/store_screenshots/store-screenshots.sh mac
#
# `ios` needs the simulator to run, `android` an emulator. The first one of
# each builds the app; BUILD=false uses the last build again. Needs ffmpeg.
#
#   ... ios "iPhone 18 Pro Max" iphone-6.9
#   ... ios "iPhone 18 Pro" iphone-6.3
#   ... ios "iPad Pro 13-inch (M5)" ipad-13
#   ... ios "iPhone Duo" iphone-duo-inner 3    # opened, by hand
#   ... ios "iPhone Duo" iphone-duo-outer 1    # closed, by hand
#   ... android emulator-5554 phone 1080x1920 420
#   ... android emulator-5554 tablet-7 1080x1920 288
#   ... android emulator-5554 tablet-10 2560x1440 288
#   ... android emulator-5554 foldable-wide 2208x1656 380
#   ... android emulator-5554 foldable-square 2160x2160 400
#   ... android emulator-5554 foldable-folded 1200x1920 440
#   ... android emulator-5554 desktop 2560x1440 220
#   ... android emulator-5554 xr 3840x2400 400
#
# Google Play takes 8 pictures of foldables in all, and wants all three shapes:
# 4:3 and 1:1 unfolded, 10:16 folded. So choose with SCENES="1-tree 2-value
# 3-search" for wide, "1-tree 4-text 6-dark" for square, and "1-tree 2-value"
# for folded. Headsets (xr) need 8:5, at least 4 of them.
# The purchase page, for the review of the subscriptions:
#   SCENES=subscribe ... ios "iPhone 18 Pro Max" subscription-review
#
# The icon and the wide graphic for Google Play: play-graphics.swift.
#
# What is on the pictures: main.dart next to this.
set -euo pipefail
cd "$(dirname "$0")/../.."

system="${1:?ios, android or mac}"
[ "$system" = mac ] && set -- mac - window
device="${2:?which device}" folder="${3:?which folder}"
app=com.zontreck.nbtedit
target=tool/store_screenshots/main.dart
read -ra scenes <<< "${SCENES:-1-tree 2-value 3-search 4-text 5-devices 6-dark}"
out="store/$system/$folder"
rm -rf "$out"
mkdir -p "$out"
raw="$(mktemp -d)"
trap 'rm -rf "$raw"' EXIT

# Neither store takes pictures with an alpha channel.
save() { ffmpeg -v error -y -i "$raw/$1.png" -pix_fmt rgb24 "$out/$1.png"; }

if [ "$system" = mac ]; then
  # What is in the window; showcase.swift puts a frame around it. This is the
  # edition of the Mac App Store.
  if [ "${BUILD:-true}" = true ]; then
    flutter build macos --debug -t "$target" --dart-define=MAC_APP_STORE=true
  fi
  for scene in "${scenes[@]}"; do
    SCENE="$scene" "build/macos/Build/Products/Debug/NBT Editor.app/Contents/MacOS/NBT Editor" 2>/dev/null |
      sed -n 's/^PICTURE //p' | base64 -d > "$raw/$scene.png"
    save "$scene"
  done
elif [ "$system" = ios ]; then
  display="${4:-}"
  if [ "${BUILD:-true}" = true ]; then
    flutter build ios --simulator --debug -t "$target"
  fi
  xcrun simctl install "$device" build/ios/iphonesimulator/Runner.app
  xcrun simctl status_bar "$device" override --time 9:41 --batteryState discharging \
    --batteryLevel 100 --wifiBars 3 --cellularBars 4
  for scene in "${scenes[@]}"; do
    xcrun simctl launch --terminate-running-process "$device" $app -scene "$scene" >/dev/null
    sleep "${WAIT:-12}"
    xcrun simctl io "$device" screenshot ${display:+--display="$display"} "$raw/$scene.png" 2>/dev/null
    save "$scene"
  done
  xcrun simctl terminate "$device" $app
  xcrun simctl status_bar "$device" clear
else
  size="${4:?width x height}" density="${5:?density}"
  adb() { "${ANDROID_HOME:-$HOME/Library/Android/sdk}/platform-tools/adb" -s "$device" "$@"; }
  if [ "${BUILD:-true}" = true ]; then
    flutter build apk --debug -t "$target"
  fi
  adb install -r build/app/outputs/flutter-apk/app-debug.apk >/dev/null
  adb shell wm size "$size"
  adb shell wm density "$density"
  adb shell settings put system accelerometer_rotation 0
  # A tidy status bar.
  adb shell settings put global sysui_demo_allowed 1
  demo() { adb shell am broadcast -a com.android.systemui.demo -e command "$@" >/dev/null; }
  sleep 4
  demo enter
  demo clock -e hhmm 0941
  demo battery -e level 100 -e plugged false
  demo network -e wifi show -e level 4 -e fully true
  demo notifications -e visible false
  # The first start after an installation takes much longer.
  adb shell am start -n $app/.MainActivity >/dev/null
  sleep 40
  for scene in "${scenes[@]}"; do
    adb shell am force-stop $app
    adb shell am start -n $app/.MainActivity --es route "/$scene" >/dev/null
    sleep "${WAIT:-14}"
    adb exec-out screencap -p > "$raw/$scene.png"
    save "$scene"
  done
  demo exit
  adb shell am force-stop $app
  adb shell wm size reset
  adb shell wm density reset
fi
ls "$out"
