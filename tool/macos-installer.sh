#!/usr/bin/env bash
# Makes an installer package that puts NBT Editor into Applications:
# build/macos-installer/nbt-editor-macos-installer.pkg
#
# People can open it themselves, and Atlantis (from 0.13.0 on) takes the app out
# of it. It then runs no scripts, so nothing may depend on one.
#
#   flutter build macos --release
#   tool/macos-sign.sh "build/macos/Build/Products/Release/NBT Editor.app" macos/Runner/Release.entitlements
#   tool/macos-installer.sh ["NBT Editor.app"]
#
# The app in it is taken as it is, so sign (and notarize) it first.
#
# Settings (environment variables), besides those of tool/macos-notarize.sh:
#   MACOS_INSTALLER_IDENTITY  the certificate: its name, part of it, or its
#                         SHA-1. Default: "Developer ID Installer". That is
#                         another one than "Developer ID Application", which
#                         signs the app, and than "3rd Party Mac Developer
#                         Installer", which is only for the App Store.
#   MACOS_NOTARIZE        "true" to notarize and staple the package.
#   MACOS_SIGNING         "required": fail if the certificate is missing (CI).
#                         "optional" (default): warn, and make a package that
#                         isn't signed, which macOS blocks after a download.
#   MACOS_KEYCHAIN_PASSWORD  if set, unlocks the login keychain first.
set -euo pipefail
cd "$(dirname "$0")/.."

app="${1:-build/macos/Build/Products/Release/NBT Editor.app}"
identity_name="${MACOS_INSTALLER_IDENTITY:-Developer ID Installer}"
out=build/macos-installer
package="$out/nbt-editor-macos-installer.pkg"
id=com.zontreck.nbtedit
[ -d "$app" ] || { echo "ERROR: there is no $app. Run flutter build macos --release first." >&2; exit 1; }

# An old package must not be left to be mistaken for a new one.
rm -rf "$out"

if [ -n "${MACOS_KEYCHAIN_PASSWORD:-}" ]; then
  security unlock-keychain -p "$MACOS_KEYCHAIN_PASSWORD" "$HOME/Library/Keychains/login.keychain-db"
fi
# Installer certificates aren't for code, so "-p codesigning" doesn't list them.
matches="$(security find-identity -v | grep -F "$identity_name" || true)"
if [ -z "$matches" ]; then
  problem="No certificate matching \"$identity_name\" in the keychain. Create a \"Developer ID Installer\" certificate (developer.apple.com > Certificates; only the team's Account Holder can) and install it, with its private key, in this Mac's login keychain."
  if [ "${MACOS_SIGNING:-optional}" = required ]; then echo "ERROR: $problem" >&2; exit 1; fi
  echo "WARNING: $problem" >&2
elif [ "$(echo "$matches" | awk '{print $2}' | sort -u | wc -l | tr -d ' ')" != 1 ]; then
  echo "ERROR: more than one certificate matches \"$identity_name\"; set MACOS_INSTALLER_IDENTITY to one of these SHA-1s:" >&2
  echo "$matches" >&2
  exit 1
fi

info() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Contents/Info.plist"; }
version="$(info CFBundleShortVersionString)"
archs="$(lipo -archs "$app/Contents/MacOS/$(info CFBundleExecutable)" | tr ' ' ',')"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/root" "$out"
ditto "$app" "$work/root/NBT Editor.app"

# Always into Applications. Otherwise macOS would rather replace a copy it
# knows of somewhere else, such as one in Downloads.
pkgbuild --analyze --root "$work/root" "$work/components.plist" >/dev/null
# From macOS 27 on that is the default, and isn't listed.
/usr/libexec/PlistBuddy -c 'Delete :0:BundleIsRelocatable' "$work/components.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c 'Add :0:BundleIsRelocatable bool false' "$work/components.plist"
pkgbuild --root "$work/root" --component-plist "$work/components.plist" \
  --identifier "$id" --version "$version" --install-location /Applications "$work/nbt-editor.pkg" >/dev/null

# must-close: the installer asks to quit NBT Editor when it is running.
cat > "$work/distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>NBT Editor</title>
    <options customize="never" require-scripts="false" hostArchitectures="$archs"/>
    <domains enable_anywhere="false" enable_currentUserHome="false" enable_localSystem="true"/>
    <volume-check>
        <allowed-os-versions><os-version min="$(info LSMinimumSystemVersion)"/></allowed-os-versions>
    </volume-check>
    <choices-outline><line choice="nbt-editor"/></choices-outline>
    <choice id="nbt-editor" title="NBT Editor"><pkg-ref id="$id"/></choice>
    <pkg-ref id="$id" version="$version">nbt-editor.pkg</pkg-ref>
    <pkg-ref id="$id"><must-close><app id="$id"/></must-close></pkg-ref>
</installer-gui-script>
XML
sign=()
[ -z "$matches" ] || sign=(--sign "$(echo "$matches" | awk 'NR == 1 {print $2}')" --timestamp)
productbuild --distribution "$work/distribution.xml" --package-path "$work" \
  ${sign[@]+"${sign[@]}"} "$package" >/dev/null

if [ -z "$matches" ]; then
  echo "Not signed: $package"
elif [ "${MACOS_NOTARIZE:-false}" = true ]; then
  tool/macos-notarize.sh "$package"
else
  echo "Signed (not notarized): $package"
fi
