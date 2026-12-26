#!/usr/bin/env bash
# Fails if a built iOS or macOS app refers to something private, such as the
# camera, without the text Apple shows when asking for it. The App Store turns
# such apps down, even when only a library they include refers to it and it is
# never used.
#
#   tool/check-usage-texts.sh path/to/Some.app
set -euo pipefail

app="${1%/}"
if [ -d "$app/Contents" ]; then
  mac=true plist="$app/Contents/Info.plist"
else
  mac=false plist="$app/Info.plist"
fi
[ -f "$plist" ] || { echo "ERROR: $app is not an app" >&2; exit 1; }
missing=0 checked=0

# needs <Info.plist key> <class or function>...
needs() {
  local key="$1" name
  shift
  for name in "$@"; do
    if grep -qxE "_(OBJC_CLASS_\\\$_)?$name" <<< "$symbols" &&
      [ -z "$(plutil -extract "$key" raw -o - "$plist" 2>/dev/null)" ]; then
      echo "ERROR: $plist needs $key, because ${file#"$app"/} refers to $name" >&2
      missing=1
    fi
  done
}

# Libraries reach the local network in many ways, so go by what the app says it
# looks for there.
if [ -n "$(plutil -extract NSBonjourServices raw -o - "$plist" 2>/dev/null)" ] &&
  [ -z "$(plutil -extract NSLocalNetworkUsageDescription raw -o - "$plist" 2>/dev/null)" ]; then
  echo "ERROR: $plist needs NSLocalNetworkUsageDescription, because of NSBonjourServices" >&2
  missing=1
fi

while IFS= read -r -d '' file; do
  file -b "$file" | grep -q Mach-O || continue
  checked=$((checked + 1))
  symbols="$(nm -u "$file" 2>/dev/null | awk '/^ *_/ { print $1 }')" || true
  needs NSCameraUsageDescription AVCaptureDevice AVCaptureVideoDataOutput UIImagePickerController
  needs NSMicrophoneUsageDescription AVCaptureAudioDataOutput AVAudioRecorder AudioQueueNewInput
  needs NSSpeechRecognitionUsageDescription SFSpeechRecognizer
  needs NSContactsUsageDescription CNContactStore
  needs NSCalendarsFullAccessUsageDescription EKEventStore
  needs NSBluetoothAlwaysUsageDescription CBCentralManager CBPeripheralManager
  needs NSUserTrackingUsageDescription ATTrackingManager
  needs NSPhotoLibraryUsageDescription PHPhotoLibrary PHAsset PHImageManager
  if $mac; then
    needs NSLocationUsageDescription CLLocationManager
    needs NSScreenCaptureUsageDescription AVCaptureScreenInput SCStream \
      CGDisplayStreamCreate CGWindowListCreateImage CGDisplayCreateImage
    needs NSAppleEventsUsageDescription NSAppleScript AESendMessage
  else
    needs NSLocationWhenInUseUsageDescription CLLocationManager
    needs NSPhotoLibraryAddUsageDescription UIImageWriteToSavedPhotosAlbum \
      UISaveVideoAtPathToSavedPhotosAlbum PHPhotoLibrary
    needs NSMotionUsageDescription CMMotionActivityManager CMPedometer
    needs NSFaceIDUsageDescription LAContext
    needs NSAppleMusicUsageDescription MPMediaLibrary MPMediaQuery
  fi
done < <(find "$app" -type f -print0)

[ "$checked" -gt 0 ] || { echo "ERROR: $app has no programs in it" >&2; exit 1; }
[ "$missing" = 0 ] || exit 1
echo "No usage texts are missing ($checked programs checked)"
