#!/usr/bin/env bash
# Has Apple notarize something that is signed already, and staples the ticket.
#
#   tool/macos-notarize.sh <App.app or Installer.pkg>
#
# Ends well without a ticket when Apple takes too long: see MACOS_NOTARY_WAIT.
#
# Settings (environment variables):
#   MACOS_NOTARY_PROFILE  notarytool credentials saved in the keychain with
#                         `xcrun notarytool store-credentials <name>`.
#                         Default: "ci-notary"
#   MACOS_NOTARY_WAIT     how long to wait for Apple before going on signed
#                         but not stapled (notarytool's --timeout). Default: 30m
set -euo pipefail

item="${1:?usage: macos-notarize.sh <App.app or Installer.pkg>}"
notary_profile="${MACOS_NOTARY_PROFILE:-ci-notary}"

echo "Notarizing $item (this usually takes a few minutes)"
upload="$(mktemp -d)"
trap 'rm -rf "$upload"' EXIT
case "$item" in
  *.pkg) file="$item" ;;
  *) file="$upload/notarize.zip"; ditto -c -k --keepParent "$item" "$file" ;;
esac
# Apple's notary service is sometimes slow for hours. Waiting without a limit
# left whole builds hanging, so after MACOS_NOTARY_WAIT (30 minutes) it
# is kept signed but not stapled. Apple goes on checking it: if it's
# accepted later, Gatekeeper finds the ticket online when it is opened.
xcrun notarytool submit "$file" --keychain-profile "$notary_profile" --wait \
  --timeout "${MACOS_NOTARY_WAIT:-30m}" --output-format plist > "$upload/result.plist" || true
status="$(/usr/libexec/PlistBuddy -c 'Print :status' "$upload/result.plist" 2>/dev/null || echo unknown)"
submission="$(/usr/libexec/PlistBuddy -c 'Print :id' "$upload/result.plist" 2>/dev/null || true)"
if [ "$status" = "In Progress" ] || { [ "$status" = unknown ] && [ -n "$submission" ]; }; then
  echo "WARNING: Apple hasn't finished notarizing $item after ${MACOS_NOTARY_WAIT:-30m} (submission $submission)." >&2
  echo "It is signed but not stapled. Check later with: xcrun notarytool info $submission --keychain-profile $notary_profile" >&2
  exit 0
fi
if [ "$status" != Accepted ]; then
  echo "ERROR: notarization finished with status \"$status\". Apple's log:" >&2
  [ -n "$submission" ] && xcrun notarytool log "$submission" --keychain-profile "$notary_profile" >&2 || true
  exit 1
fi

# Attach the ticket, so it opens even offline.
xcrun stapler staple "$item"
if [ -d "$item" ]; then
  spctl --assess --type execute --verbose=2 "$item"
else
  spctl --assess --type install --verbose=2 "$item"
fi
echo "Signed, notarized and stapled: $item"
