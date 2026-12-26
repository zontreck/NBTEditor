#!/usr/bin/env bash
# Signs a macOS app with a Developer ID certificate and, when asked, has
# Apple notarize it and staples the ticket.
#
#   tool/macos-sign.sh <App.app> [entitlements.plist]
#
# Settings (environment variables):
#   MACOS_SIGN_IDENTITY   the certificate, as shown by
#                         `security find-identity -v -p codesigning`: its
#                         name, part of it, or its SHA-1.
#                         Default: "Developer ID Application"
#   MACOS_PROVISION_PROFILE  a "Developer ID" provisioning profile for the app
#                         (developer.apple.com > Profiles) that includes
#                         iCloud. With it, <entitlements> may ask for iCloud;
#                         macOS doesn't open an app that does without one.
#   MACOS_NOTARIZE        "true" to notarize and staple after signing.
#                         Default: sign only. Apple limits notarizations per
#                         day, so CI does it only on main (unless
#                         NOTARIZE_MACOS is unticked) and release branches.
#   MACOS_NOTARY_PROFILE  notarytool credentials saved in the keychain with
#                         `xcrun notarytool store-credentials <name>`.
#                         Default: "ci-notary"
#   MACOS_NOTARY_WAIT     how long to wait for Apple before going on signed
#                         but not stapled (notarytool's --timeout). Default: 30m
#   MACOS_SIGNING         "required": fail if the certificate (or, when
#                         notarizing, the notary profile) is missing (CI).
#                         "optional" (default): warn and leave the app as it
#                         is, so local builds work without them.
#   MACOS_KEYCHAIN_PASSWORD  if set, unlocks the login keychain first (a CI
#                         agent started without a login session needs it).
#
# Only a "Developer ID Application" certificate works for apps handed out
# outside the Mac App Store. "Apple Development" and "Apple Distribution"
# certificates sign fine, but Apple won't notarize such apps.
#
# Signed but not notarized: a copy downloaded in a browser is quarantined, and
# macOS asks once: open it from System Settings > Privacy & Security > Open
# Anyway.
set -euo pipefail

app="${1:?usage: macos-sign.sh <App.app> [entitlements.plist]}"
entitlements="${2:-}"
identity_name="${MACOS_SIGN_IDENTITY:-Developer ID Application}"
notary_profile="${MACOS_NOTARY_PROFILE:-ci-notary}"
mode="${MACOS_SIGNING:-optional}"

problem() {
  if [ "$mode" = required ]; then
    echo "ERROR: $1" >&2
    exit 1
  fi
  echo "WARNING: $1" >&2
  echo "WARNING: $app is not signed for distribution; Gatekeeper will block it after a download." >&2
  exit 0
}

if [ -n "${MACOS_KEYCHAIN_PASSWORD:-}" ]; then
  security unlock-keychain -p "$MACOS_KEYCHAIN_PASSWORD" "$HOME/Library/Keychains/login.keychain-db"
fi

# The certificate, by SHA-1, so two similar names can't be confused.
matches="$(security find-identity -v -p codesigning | grep -F "$identity_name" || true)"
if [ -z "$matches" ]; then
  problem "No code signing certificate matching \"$identity_name\" in the keychain. Create a \"Developer ID Application\" certificate (developer.apple.com > Certificates; only the team's Account Holder can) and install it, with its private key, in this Mac's login keychain."
fi
if [ "$(echo "$matches" | wc -l | tr -d ' ')" != 1 ]; then
  echo "ERROR: more than one certificate matches \"$identity_name\"; set MACOS_SIGN_IDENTITY to one of these SHA-1s:" >&2
  echo "$matches" >&2
  exit 1
fi
identity="$(echo "$matches" | awk '{print $2}')"
echo "Signing $app with $(echo "$matches" | cut -d'"' -f2)"

# Sign from the inside out: frameworks and libraries first, then the app.
# Hardened runtime and a secure timestamp are required for notarization.
sign() { codesign --force --options runtime --timestamp --sign "$identity" "$@"; }
# Frameworks can have libraries and programs of their own inside, which signing
# the framework leaves as they were, and Apple then won't notarize the app.
if [ -d "$app/Contents/Frameworks" ]; then
  find "$app/Contents/Frameworks" -type f -print0 |
    while IFS= read -r -d '' item; do
      if file -b "$item" | grep -q Mach-O; then sign "$item"; fi
    done
  find "$app/Contents/Frameworks" -depth -name '*.framework' -print0 |
    while IFS= read -r -d '' item; do sign "$item"; done
fi
if [ -n "${MACOS_PROVISION_PROFILE:-}" ]; then
  [ -f "$MACOS_PROVISION_PROFILE" ] || { echo "ERROR: there is no $MACOS_PROVISION_PROFILE" >&2; exit 1; }
  cp "$MACOS_PROVISION_PROFILE" "$app/Contents/embedded.provisionprofile"
  # macOS compares the signature with the profile by these.
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  security cms -D -i "$MACOS_PROVISION_PROFILE" -o "$work/profile.plist"
  cp "${entitlements:?A profile needs entitlements that make use of it}" "$work/app.entitlements"
  entitlements="$work/app.entitlements"
  buddy=/usr/libexec/PlistBuddy
  for key in com.apple.application-identifier com.apple.developer.team-identifier; do
    value="$($buddy -c "Print :Entitlements:$key" "$work/profile.plist")"
    $buddy -c "Add :$key string $value" "$entitlements"
  done
  $buddy -c "Add :com.apple.developer.icloud-container-environment string Production" "$entitlements"
elif [ -n "$entitlements" ] && grep -q com.apple.developer. "$entitlements"; then
  echo "ERROR: $entitlements needs MACOS_PROVISION_PROFILE" >&2
  exit 1
fi
if [ -n "$entitlements" ]; then
  sign --entitlements "$entitlements" "$app"
else
  sign "$app"
fi
codesign --verify --deep --strict "$app"

# What Apple would turn the app down for, found without waiting for Apple.
find "$app" -type f -print0 | while IFS= read -r -d '' item; do
  file -b "$item" | grep -q Mach-O || continue
  details="$(codesign -dvv "$item" 2>&1)"
  for wanted in '^Authority=Developer ID Application' '^Timestamp=' 'flags=.*runtime'; do
    if ! grep -q "$wanted" <<< "$details"; then
      echo "ERROR: $item is not signed for notarization (no match for $wanted)" >&2
      exit 1
    fi
  done
done

if [ "${MACOS_NOTARIZE:-false}" != true ]; then
  echo "Signed (not notarized): $app"
  exit 0
fi

if ! xcrun notarytool history --keychain-profile "$notary_profile" >/dev/null 2>&1; then
  problem "No notarytool credentials named \"$notary_profile\" in the keychain. Save them once with: xcrun notarytool store-credentials $notary_profile --apple-id <Apple ID> --team-id <Team ID> (it asks for an app-specific password from appleid.apple.com)."
fi

echo "Notarizing $app (this usually takes a few minutes)"
upload="$(mktemp -d)"
trap 'rm -rf "$upload"' EXIT
ditto -c -k --keepParent "$app" "$upload/notarize.zip"
# Apple's notary service is sometimes slow for hours. Waiting without a limit
# left whole builds hanging, so after MACOS_NOTARY_WAIT (30 minutes) the app
# is kept signed but not stapled. Apple goes on checking it: if it's
# accepted later, Gatekeeper finds the ticket online when the app is opened.
xcrun notarytool submit "$upload/notarize.zip" --keychain-profile "$notary_profile" --wait \
  --timeout "${MACOS_NOTARY_WAIT:-30m}" --output-format plist > "$upload/result.plist" || true
status="$(/usr/libexec/PlistBuddy -c 'Print :status' "$upload/result.plist" 2>/dev/null || echo unknown)"
submission="$(/usr/libexec/PlistBuddy -c 'Print :id' "$upload/result.plist" 2>/dev/null || true)"
if [ "$status" = "In Progress" ] || { [ "$status" = unknown ] && [ -n "$submission" ]; }; then
  echo "WARNING: Apple hasn't finished notarizing $app after ${MACOS_NOTARY_WAIT:-30m} (submission $submission)." >&2
  echo "It is signed but not stapled. Check later with: xcrun notarytool info $submission --keychain-profile $notary_profile" >&2
  exit 0
fi
if [ "$status" != Accepted ]; then
  echo "ERROR: notarization finished with status \"$status\". Apple's log:" >&2
  [ -n "$submission" ] && xcrun notarytool log "$submission" --keychain-profile "$notary_profile" >&2 || true
  exit 1
fi

# Attach the ticket to the app, so it opens even offline.
xcrun stapler staple "$app"
spctl --assess --type execute --verbose=2 "$app"
echo "Signed, notarized and stapled: $app"
