#!/usr/bin/env bash
# Checks which key an .aab or .apk was signed with. Fails if it is the debug
# key, which Google Play refuses.
#
#   tool/android-key.sh path/to/app-release.aab
set -euo pipefail

signer="$(keytool -printcert -jarfile "${1:?usage: android-key.sh <file>}")"
if grep -q 'CN=Android Debug' <<< "$signer"; then
  echo "$1 is signed with the debug key" >&2
  exit 1
fi
grep -m1 'Owner:' <<< "$signer"
