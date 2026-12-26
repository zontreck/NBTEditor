#!/usr/bin/env bash
# Builds the macOS app for the Mac App Store and saves it as
# build/macos-store/NBTEditor.pkg, ready to be dropped into Apple's Transporter.
# Fails if it could not be signed or is missing something Apple insists on.
#
#   tool/macos-app-store.sh
#
# This is not the app to hand out yourself: macOS won't open it until Apple has
# signed it for the store. tool/macos-sign.sh makes that one. Apps for the
# store are never notarized; Apple checks them after the upload instead.
#
# This edition sells the subscription, and takes no license keys, since Apple
# wants everything that unlocks an app to be bought through the store.
#
# Signing is automatic: Xcode uses the certificates and the Apple account of the
# user running this. What is missing it makes: it registers the app's identifier
# with the team, creates or renews the store provisioning profile, and signs the
# package with the team's Mac installer certificate.
#
# The build number is the number of commits; see tool/build-number.sh. Every
# upload to the store needs a higher one than the last.
#
# Settings (environment variables):
#   MACOS_TEAM                Apple team ID. Default: the one below.
#   MACOS_KEYCHAIN_PASSWORD   if set, unlocks the login keychain first (a CI
#                             agent started without a login session needs it).
set -euo pipefail
cd "$(dirname "$0")/.."

team="${MACOS_TEAM:-74RFEKP7R5}"
out=build/macos-store
fail() { echo "ERROR: $1" >&2; exit 1; }

if [ -n "${MACOS_KEYCHAIN_PASSWORD:-}" ]; then
  security unlock-keychain -p "$MACOS_KEYCHAIN_PASSWORD" "$HOME/Library/Keychains/login.keychain-db"
fi

# An old package must not be left to be mistaken for a new one.
rm -rf "$out"
mkdir -p "$out"

# Writes the version and build number for Xcode.
number="$(tool/build-number.sh)"
flutter build macos --release --config-only --build-number="$number" \
  --dart-define=MAC_APP_STORE=true

# The archive is signed for this computer only ("-"), and the export replaces
# that signature with the store's. Signing it for development instead would need
# a Mac to be registered with the team.
xcodebuild archive -quiet \
  -workspace macos/Runner.xcworkspace -scheme Runner -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath build/macos \
  -archivePath "$out/NBTEditor.xcarchive" \
  DEVELOPMENT_TEAM="$team" CODE_SIGN_IDENTITY=-

# The export goes by what the archived app is allowed to do. Xcode would insist
# on a development profile for iCloud, so that is added here.
set -- "$out"/NBTEditor.xcarchive/Products/Applications/*.app
[ -d "$1" ] || fail "There is no app in the archive."
codesign --force --sign - --options runtime \
  --entitlements macos/Runner/AppStore.entitlements "$1"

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
xcodebuild -exportArchive -archivePath "$out/NBTEditor.xcarchive" \
  -exportPath "$out/export" -exportOptionsPlist "$out/ExportOptions.plist" \
  -allowProvisioningUpdates

set -- "$out"/export/*.pkg
[ -f "$1" ] || fail "No package was made. The reason is in the output above."
pkg="$1"

# Transporter only finds these out after the upload, so look now.
pkgutil --check-signature "$pkg" | tee "$out/signature.txt"
grep -qE '(3rd Party Mac Developer Installer|Mac Installer Distribution).*'"$team" "$out/signature.txt" ||
  fail "The package isn't signed with the team's Mac installer certificate."

pkgutil --expand-full "$pkg" "$out/expanded"
app="$(find "$out/expanded" -maxdepth 4 -name '*.app' -print -quit)"
[ -d "$app" ] || fail "There is no app in the package."
codesign --verify --deep --strict "$app"
codesign -dvv "$app" 2> "$out/signature.txt"
grep -q "^TeamIdentifier=$team\$" "$out/signature.txt" ||
  fail "The app isn't signed by team $team."
grep -qE '^Authority=(Apple Distribution|3rd Party Mac Developer Application)' "$out/signature.txt" ||
  fail "The app isn't signed with a distribution certificate."
[ -f "$app/Contents/embedded.provisionprofile" ] ||
  fail "The app has no provisioning profile."
codesign -d --entitlements "$out/entitlements.plist" --xml "$app" 2>/dev/null
entitlement() { /usr/libexec/PlistBuddy -c "Print :$1" "$out/entitlements.plist" 2>/dev/null || true; }
[ "$(entitlement com.apple.security.app-sandbox)" = true ] ||
  fail "The app isn't sandboxed, which the Mac App Store requires."
[ "$(entitlement com.apple.security.network.client)" = true ] ||
  fail "The app isn't allowed to use the network."
[ "$(entitlement com.apple.developer.icloud-container-identifiers:0)" = iCloud.com.zontreck.nbtedit ] ||
  fail "The app's signature doesn't allow iCloud. Turn on iCloud Documents with the container iCloud.com.zontreck.nbtedit for its identifier at developer.apple.com."
info() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Contents/Info.plist" 2>/dev/null || true; }
[ "$(entitlement com.apple.application-identifier)" = "$team.$(info CFBundleIdentifier)" ] ||
  fail "The app's signature doesn't carry its identifier."
# Every library in it too, also those inside other frameworks.
while IFS= read -r -d '' item; do
  file -b "$item" | grep -q Mach-O || continue
  codesign -dvv "$item" 2> "$out/signature.txt" || true
  grep -q "^TeamIdentifier=$team\$" "$out/signature.txt" &&
    grep -qE '^Authority=(Apple|iPhone) Distribution|^Authority=3rd Party Mac Developer Application' "$out/signature.txt" ||
    fail "$item isn't signed with the team's distribution certificate."
done < <(find "$app" -type f -print0)
tool/check-usage-texts.sh "$app"
[ -n "$(info LSApplicationCategoryType)" ] || fail "Info.plist names no App Store category."

mv "$pkg" "$out/NBTEditor.pkg"
version="$(info CFBundleShortVersionString) ($(info CFBundleVersion))"
rm -rf "$out/expanded" "$out/export"
echo "Ready for Transporter: $out/NBTEditor.pkg, version $version"
