#!/usr/bin/env bash
# Uploads builds of a product to Atlantis. From scripts/upload-builds.sh there.
#
#   ATLANTIS_TOKEN=atl_... tool/upload-to-atlantis.sh <product> <version> <platform>=<file>...
#
# For example:
#
#   tool/upload-to-atlantis.sh nbt-editor 1.4.0 \
#       linux-x64=nbt-editor-linux.tar.gz macos-arm64=nbt-editor-macos-installer.pkg
#
# Makes the version if there is none, uploads every file (replacing one that is
# there), and publishes it when PUBLISH=true. The product must exist already.
#
# Settings (environment variables):
#   ATLANTIS_TOKEN  an access token that may upload builds, made in Atlantis
#                   under Administration, Access tokens
#   ATLANTIS_URL    default https://atlantis.zontreck.com
#   CHANNEL         release, beta, alpha or dev. Default: release
#   CHANGELOG       a file with what changed. Default: none
#   PUBLISH         "true" to let people download it. Default: only staff can,
#                   until somebody publishes it in the app. Until then the
#                   server also refuses copies of that version that came from
#                   elsewhere, such as the Mac App Store
#   SKIP_PUBLISHED  "true" to leave out builds that a published version has
#                   already, which can't be replaced, instead of failing. For
#                   CI that builds the same version many times
#
# Needs curl and python3.
set -euo pipefail

usage="usage: upload-to-atlantis.sh <product> <version> <platform>=<file>..."
product="${1:?$usage}"
version="${2:?$usage}"
shift 2
[ $# -gt 0 ] || { echo "$usage" >&2; exit 1; }
: "${ATLANTIS_TOKEN:?Set ATLANTIS_TOKEN to an access token that may upload builds}"
url="${ATLANTIS_URL:-https://atlantis.zontreck.com}"

# Everything is looked at first, so a typo doesn't leave half a version.
for build in "$@"; do
  [[ "$build" == *=* ]] || { echo "$usage" >&2; exit 1; }
  [ -f "${build#*=}" ] || { echo "There is no file ${build#*=}" >&2; exit 1; }
done

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# In a file only this user can read, so the token isn't among the arguments
# every other process can see.
(umask 077; printf 'header = "Authorization: Bearer %s"\n' "$ATLANTIS_TOKEN" > "$work/auth")

encode() { python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$1"; }
path="/cdn/products/$(encode "$product")/versions/$(encode "$version")"

# put <path> <curl options...>
put() {
  local to="$1" status
  shift
  # Every one can simply be done again, so a connection that breaks is retried.
  status="$(curl --config "$work/auth" --silent --show-error --retry 3 --retry-delay 10 --retry-all-errors \
    --connect-timeout 30 --output "$work/answer" --write-out '%{http_code}' --request PUT "$@" "$url$to")" || status="${status:-000}"
  case "$status" in
    2??) ;;
    *) echo "Uploading to $url$to failed (HTTP $status): $(head -c 500 "$work/answer" 2>/dev/null)" >&2; exit 1 ;;
  esac
}
json() { put "$path" --header 'Content-Type: application/json' --data-binary "$1"; }

if [ "${SKIP_PUBLISHED:-false}" = true ]; then
  json '{}'
  # The platforms that can't be uploaded any more.
  taken="$(python3 -c '
import json, sys
version = json.load(open(sys.argv[1], encoding="utf-8"))["version"]
if version["published"]: print("published", *(b["platform"] for b in version["builds"]))
' "$work/answer")"
fi
# A published version keeps its channel and changelog too.
[ -n "${taken:-}" ] || json "$(python3 - "${CHANNEL:-release}" "${CHANGELOG:-}" <<'PY'
import json, sys
body = {"channel": sys.argv[1]}
if sys.argv[2]:
    body["changelog"] = open(sys.argv[2], encoding="utf-8").read().strip()
print(json.dumps(body))
PY
)"

for build in "$@"; do
  file="${build#*=}"
  IFS=, read -ra platforms <<< "${build%%=*}"
  for platform in "${platforms[@]}"; do
    if [[ " ${taken:-} " == *" $platform "* ]]; then
      echo "$product $version is published with a build for $platform already"
      continue
    fi
    put "$path/builds/$(encode "$platform")?filename=$(encode "$(basename "$file")")" \
      --header 'Content-Type: application/octet-stream' --upload-file "$file"
    echo "Uploaded $(basename "$file") for $platform"
  done
done

if [ -n "${taken:-}" ]; then
  echo "$product $version was published before on $url"
elif [ "${PUBLISH:-false}" = true ]; then
  json '{"published": true}'
  echo "$product $version is published on $url"
else
  echo "$product $version is on $url. Publish it in Atlantis when it is ready."
fi
