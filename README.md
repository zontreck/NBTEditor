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
- Continue with a file on another device: directly over the same network, through
  Astara Sync, or in iCloud on Apple devices
- Otherwise files never leave the device

Region files (`.mca`) are not supported.

## Accounts and licenses

The apps need an [Astara account](https://atlantis.zontreck.com) and a license,
or the demo, which lasts 30 minutes on each kind of device. The web version and
the command line tool are free and need neither.

- On Windows, macOS and Linux, a license key unlocks the app, or an account whose
  phone has the subscription. If both are on the same network, this happens by
  itself
- On iOS, Android and in the Mac App Store, it is a monthly or annual
  subscription. It includes a license for the desktop app

People change their password, turn on two-factor codes or delete their account
at `/account` on the server, which the app opens in the browser.

## Announcements

Admins send announcements from the server, to everyone or to one product. The
app asks for those to everyone and to `nbt-editor` or `nbt-editor-mobile`, and
shows a notification for new ones. It asks at the start and every 30 minutes
while it is open. Phones also do it while it is closed, every three hours at
most and whenever the system finds it fitting. The web version doesn't have it.

## Settings

`lib/astara` has all that needs the server. These settings can be given to `flutter build` with
`--dart-define`:

| Name | |
|---|---|
| `ATLANTIS_SERVER` | another server than https://atlantis.zontreck.com |
| `ATLANTIS_LICENSE_KEY` | the `x` of the key in the server's `/license/.well-known/jwks.json`. Without it, the app trusts the first one it sees |
| `MAC_APP_STORE` | `true` for the Mac App Store, which `tool/macos-app-store.sh` does |

What is sent where is in [PRIVACY.md](PRIVACY.md), which the app also shows. Two
devices on a network find each other with mDNS (`_astara-nbt._tcp`). Both know a
secret that the server gives to all devices of an account, prove it to each
other, and encrypt what they send (X25519, HKDF, ChaCha20-Poly1305).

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

Install Flutter, then run `flutter pub get` and `flutter run`. Linux also needs
`libsecret-1-dev`, and Windows Visual Studio's ATL.

- Linux, Android and web: `./compile.sh`
- Windows, with an installer: `compile.bat`. It downloads Inno Setup by
  itself
- macOS: `flutter build macos`. `tool/macos-sign.sh` signs and notarizes it,
  `tool/macos-installer.sh` makes an installer of it, which is also what Atlantis
  installs, and `tool/macos-app-store.sh` makes the package for the Mac App Store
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

## Trying things

`tool/dev` has what helps with that. Each script explains itself at the top.

| Script | |
| --- | --- |
| `fake-atlantis.py` | A stand-in for the server, with a license and announcements |
| `macos-test-copy.sh` | A Mac build that leaves the sign-in of the real app alone |
| `android-emulator.sh` | Starts an Android emulator without a window |
| `jenkins-build.sh` | Waits for a Jenkins build, and shows how it went |
| `check-images.swift` | Size and transparency of store pictures |

## Store pictures

`store/` has the pictures for the App Store and Google Play, ready to upload:

| Folder | Where it goes |
| --- | --- |
| `ios/showcase/…`, `mac/showcase` | App Store screenshots with a headline, for each device below and the Mac |
| `ios/iphone-6.9`, `ios/iphone-6.3` | iPhone, large and medium, without a headline |
| `ios/iphone-duo-inner`, `ios/iphone-duo-outer` | iPhone Duo |
| `ios/ipad-13`, `ios/ipad-11` | iPad |
| `ios/header.png`, `ios/search-results.png` | Header of the product page, and search results |
| `ios/universal.png` | One image for both of these instead |
| `android/phone`, `android/tablet-7`, `android/tablet-10` | Phone, 7-inch and 10-inch tablet |
| `android/foldable-wide`, `android/foldable-square` | Foldable, all 8 together |
| `android/icon.png`, `android/feature-graphic.jpg` | App icon and feature graphic |
| `ios/subscription-review` | The purchase page, for the review information of both subscriptions |
| `mac/window` | Not to upload: what the Mac showcases are made of |

After a change to how the app looks, take them again with
`tool/store_screenshots/store-screenshots.sh`, which explains itself at the top.
The drawn images come from `apple-graphics.swift` and `play-graphics.swift` next
to it.

## Encryption

[compliance](compliance/README.md) has what Apple, France and the US want to know
about the app's encryption.
