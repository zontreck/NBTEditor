# NBT Editor

An editor for Minecraft's data files, on Windows, macOS, Linux, Android, iOS and
the web.

<img src="Icons/app/logo.png" width="112" alt="">

## Features

- Opens Java Edition files (compressed or not), Bedrock Edition files and SNBT
  text, finds out by itself which of them a file is, and saves it the same way
- Every type of tag: numbers, text, lists, compounds, and byte, int and long
  arrays
- A tree with a panel next to it on wide screens, and one folder at a time on
  phones
- Undo and redo for everything, search in names and values, copy and paste as
  SNBT, and conversion between types where nothing gets lost
- Any part of a file can be edited as text
- 64-bit numbers stay exact, also in the browser
- Files never leave the device

Region files (`.mca`) are not supported.

## Command line

`nbteditor-cli` prints, changes and converts files:

```
nbteditor-cli level.dat --path Data.Player.Pos
nbteditor-cli level.dat --update --path Data.hardcore --value 1b
nbteditor-cli level.dat --output level.snbt --format snbt
```

`nbteditor-cli --help` lists everything.

## Building

Install Flutter, then run `flutter pub get` and `flutter run`.

- Linux, Android and web: `./compile.sh`
- Windows, with an installer: `compile.bat`. Needs Inno Setup, with `iscc` in the
  path
- macOS: `flutter build macos`. `tool/macos-sign.sh` signs and notarizes it, and
  `tool/macos-app-store.sh` makes the package for the Mac App Store
- iOS: `tool/ios-app-store.sh` makes the package for the App Store

Jenkins builds all of them; see [Jenkinsfile](Jenkinsfile).

For Google Play, `android/key.properties` has to name the key to sign with:

```
storeFile=/absolute/path/to/upload.jks
storePassword=...
keyAlias=...
keyPassword=...
```

The version is Major.Minor.Patch+CommitNumber. It is in `pubspec.yaml` and
`lib/version.dart`; builds take the commit number from `tool/build-number.sh`.

To work on LibAC at the same time, put its checkouts next to this one and name
them in `pubspec_overrides.yaml`, which git ignores:

```yaml
dependency_overrides:
  libac_dart:
    path: ../LibAC-dart
  libacflutter:
    path: ../LibAC-flutter
```

After changing the icon, run `swift tool/make_icons.swift` on a Mac, then
`dart run flutter_launcher_icons`.
