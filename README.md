# NBT Editor

An editor for NBT and SNBT files of any kind, on Windows, macOS, Linux, Android,
iOS and the web. That includes the files of Minecraft Java and Bedrock Edition,
but NBT isn't only used by Minecraft.

<img src="Icons/app/logo.png" width="112" alt="">

## Features

- Opens NBT files, big-endian (as in Minecraft Java Edition) or little-endian (as
  in Bedrock Edition), compressed or not, and SNBT text. It finds out by itself
  which of them a file is, and saves it the same way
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

`nbteditor-cli` does the same without a window:

```
nbteditor-cli get     level.dat Data.Player.Pos
nbteditor-cli set     level.dat Data.hardcore 1
nbteditor-cli add     level.dat Data.Player.Tags vip
nbteditor-cli remove  level.dat Data.Player.Inventory.0
nbteditor-cli convert level.dat level.snbt
nbteditor-cli edit    level.dat Data.Player
```

`set` keeps the type of the tag, so the `1` above stays a byte. `edit` opens the
file, or a part of it, as SNBT in the editor that `EDITOR` names, and saves it in
its own format again. `nbteditor-cli help` explains the rest.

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
