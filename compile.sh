#!/usr/bin/env bash
# Builds what Linux can: the Linux and Android apps, the web app and the
# command line tool.
set -euo pipefail
cd "$(dirname "$0")"

number="$(tool/build-number.sh)"
flutter pub get
flutter build linux --release --build-number="$number"
flutter build apk --release --build-number="$number"
flutter build appbundle --release --build-number="$number"
flutter build web --release --no-web-resources-cdn --build-number="$number"
mkdir -p out
dart compile exe -o out/nbteditor-cli cli/nbtcli.dart
