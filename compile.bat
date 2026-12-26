@echo off
rem Builds the Windows app, the command line tool and the installer.
rem The installer needs Inno Setup, with iscc in the path.

for /f %%i in ('git rev-list --count HEAD') do set COMMITS=%%i
for /f "tokens=2 delims=+ " %%i in ('findstr /b "version:" pubspec.yaml') do set VERSION=%%i

call flutter pub get || exit /b 1
call flutter build windows --release --build-number=%COMMITS% || exit /b 1
if not exist out mkdir out
call dart compile exe -o out\nbteditor-cli.exe cli\nbtcli.dart || exit /b 1
iscc /DMyAppVersion=%VERSION%+%COMMITS% wininst.iss || exit /b 1
