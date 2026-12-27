#!/bin/sh
# Builds a Mac app for trying things, apart from the real NBT Editor.
#
#   tool/dev/macos-test-copy.sh [server]
#   open "build/test-copy/NBT Editor Test.app"
#
# It has its own ID, and so its own settings. It also has its own entry in the
# keychain: that one goes by a name and not by the ID, so another build would
# take over the sign-in of the real app, and replace it.
set -eu
cd "$(dirname "$0")/../.."
server="${1:-http://localhost:8089}"
id=com.zontreck.nbtedit.test
app="$PWD/build/test-copy/NBT Editor Test.app"
source="$PWD/build/test-copy/source"

# Changed in a copy, so that nothing of it can end up in a commit.
mkdir -p "$source"
rsync -a --delete --exclude=/.git --exclude=/build --exclude=.dart_tool \
  --exclude=ephemeral --exclude=/pubspec_overrides.yaml ./ "$source/"
cd "$source"

replace() { # file, old, new
  sed "s/$2/$3/" "$1" > "$1.new" && mv "$1.new" "$1"
  grep -q "$3" "$1" || { echo "$1 has changed: this script has to as well." >&2; exit 1; }
}
replace lib/astara/vault.dart 'MacOsOptions(usesData' "MacOsOptions(accountName: '$id', usesData"
replace macos/Runner/Configs/AppInfo.xcconfig \
  '^PRODUCT_BUNDLE_IDENTIFIER = .*' "PRODUCT_BUNDLE_IDENTIFIER = $id"

flutter build macos --debug --dart-define=ATLANTIS_SERVER="$server"
rm -rf "$app"
# Moved, or the system would find two apps with this ID.
mv "build/macos/Build/Products/Debug/NBT Editor.app" "$app"
echo "$app"
