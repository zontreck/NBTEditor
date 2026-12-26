#!/usr/bin/env bash
# Prints the build number: how many commits there are. It goes after the + in
# Major.Minor.Patch+CommitNumber.
#
#   flutter build web --build-number="$(tool/build-number.sh)"
set -euo pipefail
cd "$(dirname "$0")/.."

# A shallow clone doesn't know how many commits came before it.
if [ "$(git rev-parse --is-shallow-repository)" = true ]; then
  git fetch --quiet --unshallow >&2
fi
git rev-list --count HEAD
