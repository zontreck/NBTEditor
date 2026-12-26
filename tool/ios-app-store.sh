#!/usr/bin/env bash
# Builds the iOS app for TestFlight and the App Store and saves it as
# build/ios-store/NBTEditor.ipa, ready to be dropped into Apple's Transporter.
# Fails if it could not be signed.
#
#   tool/ios-app-store.sh
#
# Signing is automatic: Xcode uses the certificates and the Apple account of the
# user running this, registers the app's identifier with the team if it's new,
# and makes or renews the provisioning profile.
#
# The build number is the number of commits; see tool/build-number.sh. Every
# upload to the store needs a higher one than the last.
#
# Settings (environment variables):
#   IOS_TEAM                  Apple team ID. Default: the one below.
#   MACOS_KEYCHAIN_PASSWORD   if set, unlocks the login keychain first (a CI
#                             agent started without a login session needs it).
set -euo pipefail
cd "$(dirname "$0")/.."

team="${IOS_TEAM:-74RFEKP7R5}"
bundle_id=com.zontreck.nbtedit
out=build/ios-store
fail() { echo "ERROR: $1" >&2; exit 1; }

if [ -n "${MACOS_KEYCHAIN_PASSWORD:-}" ]; then
  security unlock-keychain -p "$MACOS_KEYCHAIN_PASSWORD" "$HOME/Library/Keychains/login.keychain-db"
fi

# Flutter can finish without an .ipa when only the export fails, so an old one
# must not be left to be mistaken for a new one.
rm -rf "$out" build/ios/ipa
mkdir -p "$out"

cat > "$out/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>app-store-connect</string>
	<key>destination</key>
	<string>export</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>iCloudContainerEnvironment</key>
	<string>Production</string>
	<key>teamID</key>
	<string>$team</string>
	<key>manageAppVersionAndBuildNumber</key>
	<false/>
</dict>
</plist>
PLIST
number="$(tool/build-number.sh)"
flutter build ipa --release --build-number="$number" --export-options-plist="$out/ExportOptions.plist"

set -- build/ios/ipa/*.ipa
[ -f "$1" ] || fail "No .ipa was made. The reason is in the output above."
ipa="$1"

# Transporter only finds these out after the upload, so look now.
ditto -x -k "$ipa" "$out/expanded"
app="$out/expanded/Payload/Runner.app"
[ -d "$app" ] || fail "There is no app in the .ipa."
codesign --verify --deep --strict "$app"
codesign -dvv "$app" 2> "$out/signature.txt"
grep -q "^TeamIdentifier=$team\$" "$out/signature.txt" ||
  fail "The app isn't signed by team $team."
grep -qE '^Authority=(Apple|iPhone) Distribution' "$out/signature.txt" ||
  fail "The app isn't signed with a distribution certificate."
[ -f "$app/embedded.mobileprovision" ] || fail "The app has no provisioning profile."
codesign -d --entitlements "$out/entitlements.plist" --xml "$app" 2>/dev/null
entitlement() { /usr/libexec/PlistBuddy -c "Print :$1" "$out/entitlements.plist" 2>/dev/null || true; }
[ "$(entitlement application-identifier)" = "$team.$bundle_id" ] ||
  fail "The app's signature doesn't carry its identifier."
[ "$(entitlement com.apple.developer.icloud-container-identifiers:0)" = iCloud.com.zontreck.nbtedit ] ||
  fail "The app's signature doesn't allow iCloud. Turn on iCloud Documents with the container iCloud.com.zontreck.nbtedit for its identifier at developer.apple.com."
[ "$(entitlement get-task-allow)" != true ] ||
  fail "The app is signed for development, not for the App Store."

# Every library in it too, also those inside other frameworks.
while IFS= read -r -d '' item; do
  file -b "$item" | grep -q Mach-O || continue
  codesign -dvv "$item" 2> "$out/signature.txt" || true
  grep -q "^TeamIdentifier=$team\$" "$out/signature.txt" &&
    grep -qE '^Authority=(Apple|iPhone) Distribution|^Authority=3rd Party Mac Developer Application' "$out/signature.txt" ||
    fail "$item isn't signed with the team's distribution certificate."
done < <(find "$app" -type f -print0)
tool/check-usage-texts.sh "$app"
info() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Info.plist"; }
version="$(info CFBundleShortVersionString) ($(info CFBundleVersion))"
mv "$ipa" "$out/NBTEditor.ipa"
rm -rf "$out/expanded"
echo "Ready for Transporter: $out/NBTEditor.ipa, version $version"
