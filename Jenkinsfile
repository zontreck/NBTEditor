// NBT Editor CI. Every build runs the checks, then builds the apps in parallel.
//
// Agents (by label):
//   linux   - analysis and tests, and the Linux, web and Android apps. Needs
//             Flutter, the Android SDK, a JDK, clang, cmake, ninja, pkg-config
//             and the GTK 3 and libsecret headers (libgtk-3-dev,
//             libsecret-1-dev).
//   macos   - the macOS and iOS apps. Needs Flutter and Xcode. CocoaPods is not
//             used: every plugin comes through Swift Package Manager.
//   windows - the Windows app and its installer. Needs Flutter and Visual
//             Studio's C++ tools with ATL. Inno Setup is downloaded from nuget.org
//             by tool/windows-installer.ps1.
//             Tick SKIP_WINDOWS to leave it out while that agent is offline.
//
// Artifacts:
//   nbt-editor-linux.tar.gz
//   nbteditor-cli-linux             the command line tool
//   nbt-editor-web.tar.gz           to unpack at the root of a web server
//   nbt-editor-android.apk          to install directly
//   nbt-editor-google-play.aab      for Google Play
//   nbt-editor-macos.zip            to hand out yourself
//   nbt-editor-macos-installer.pkg  the same app, put into Applications by macOS'
//                                   installer. This one is uploaded to Atlantis
//   nbt-editor-macos-app-store.pkg  to upload with Transporter
//   nbt-editor-ios-unsigned.zip     without a signature
//   nbt-editor-ios-app-store.ipa    to upload with Transporter
//   nbt-editor-windows.zip          not signed
//   nbt-editor-windows-setup.exe    not signed
//   nbteditor-cli.exe               the command line tool
//
// Signing for Apple: the two App Store packages are always signed, and the
// build fails if they cannot be. The macos agent has to run as a logged-in user
// whose keychain has the team's "Apple Distribution" certificate and whose
// Xcode is signed in to the team's Apple account. nbt-editor-macos.zip is
// signed with the "Developer ID Application" certificate, and
// nbt-editor-macos-installer.pkg also with "Developer ID Installer".
//
// Atlantis: main uploads nbt-editor-linux.tar.gz, nbt-editor-windows.zip and
// nbt-editor-macos-installer.pkg to Atlantis as the product "nbt-editor", and
// publishes that version. The one for the Mac only once Apple has notarized it.
// Windows gets the .zip: Atlantis installs and updates it itself, and would
// start the setup program anew each time. Untick UPLOAD_TO_ATLANTIS to upload
// nothing. A published version stays as it is, so another build of it only adds
// what was missing. It is never left unpublished:
// the server would refuse every copy of that version, also from the Mac App
// Store. This uses the "Secret text" credential "atlantis-cdn-token", the one
// that Atlantis' own job has: an access token made in Atlantis, with "Upload
// builds" for "All products". One for "atlantis" alone is refused here.
// Without it the build is marked unstable.
//
// Notarizing nbt-editor-macos.zip and the installer: on release branches (release/<version>)
// always, and on main unless NOTARIZE_MACOS is unticked. There the build fails
// if the app cannot be signed or Apple turns it down, and is marked unstable if
// Apple has not finished in time. Other branches are signed when the
// certificate is there, never notarized. It uses notarytool credentials saved
// on the agent as "ci-notary"; see tool/macos-sign.sh.
//
// iCloud: the App Store packages always have it, for which the app's identifier
// needs iCloud Documents with the container iCloud.com.zontreck.nbtedit.
// nbt-editor-macos.zip only has it when MACOS_PROVISION_PROFILE, set on the
// macos agent, is the path of a "Developer ID" provisioning profile with it.
//
// Signing for Android: with the key that /key.properties on the linux agent
// names. Its storeFile has to be an absolute path. Without that file the debug
// key is used, which Google Play refuses, and the build is marked unstable.
//
// Versions are Major.Minor.Patch+CommitNumber. The stores only take a higher
// number than they had before, so upload builds of main.
//
// LibAC-dart and LibAC-flutter have to be published before this can use a new
// version of them.

def isRelease() {
    return (env.BRANCH_NAME ?: '').startsWith('release/')
}

def isMain() {
    // BRANCH_NAME is only set by multibranch jobs.
    return (env.BRANCH_NAME ?: env.GIT_BRANCH ?: '') in ['main', 'origin/main']
}

def shouldNotarize() {
    // Parameters are not defined on the first build of a new branch.
    return isRelease() || (isMain() && params.NOTARIZE_MACOS != false)
}

pipeline {
    agent none

    options {
        buildDiscarder(logRotator(numToKeepStr: '20', artifactNumToKeepStr: '5'))
        disableConcurrentBuilds()
        // Long enough for Windows; the other stages have shorter limits.
        timeout(time: 10, unit: 'HOURS')
    }

    parameters {
        booleanParam(name: 'SKIP_WINDOWS', defaultValue: false,
            description: 'Leave out the Windows app, for when the windows agent is offline.')
        booleanParam(name: 'NOTARIZE_MACOS', defaultValue: true,
            description: 'Have Apple notarize the macOS app when building main. Release branches always do, and other branches never do. Apple limits notarizations per day.')
        booleanParam(name: 'UPLOAD_TO_ATLANTIS', defaultValue: true,
            description: 'Publish the Linux, Windows and macOS apps in Atlantis when building main, unless this version is there already. The macOS app only if Apple notarized it.')
    }

    environment {
        CI = 'true'
        FLUTTER_SUPPRESS_ANALYTICS = 'true'
    }

    stages {
        stage('Check') {
            agent { label 'linux' }
            options { timeout(time: 60, unit: 'MINUTES') }
            steps {
                sh '''
                    set -eu
                    flutter --version
                    flutter pub get
                    flutter analyze --no-pub
                    flutter test --no-pub
                '''
            }
        }

        stage('Build') {
            parallel {
                // One after the other: they share an agent, and a checkout.
                stage('Linux, web and Android') {
                    agent { label 'linux' }
                    options { timeout(time: 120, unit: 'MINUTES') }
                    steps {
                        sh '''
                            set -eu
                            rm -rf build nbt-editor-* nbteditor-cli-*
                            flutter pub get
                        '''
                        // Each of these stands alone: a problem with one fails
                        // the build, but the others are still made.
                        catchError(buildResult: 'FAILURE', stageResult: 'FAILURE') {
                            sh '''
                                set -eu
                                number="$(tool/build-number.sh)"
                                flutter build linux --release --build-number="$number"
                                tar -czf nbt-editor-linux.tar.gz -C build/linux/*/release/bundle .
                                dart compile exe -o nbteditor-cli-linux cli/nbtcli.dart
                            '''
                            archiveArtifacts artifacts: 'nbt-editor-linux.tar.gz,nbteditor-cli-linux', fingerprint: true
                            stash name: 'linux', includes: 'nbt-editor-linux.tar.gz'
                            script {
                                // Only set when there is one to upload, as for
                                // the others.
                                env.LINUX_PLATFORM = fileExists('build/linux/arm64/release/bundle') ? 'linux-arm64' : 'linux-x64'
                            }
                        }
                        catchError(buildResult: 'FAILURE', stageResult: 'FAILURE') {
                            sh '''
                                set -eu
                                number="$(tool/build-number.sh)"
                                flutter build web --release --no-web-resources-cdn --build-number="$number"
                                tar -czf nbt-editor-web.tar.gz -C build/web .
                            '''
                            archiveArtifacts artifacts: 'nbt-editor-web.tar.gz', fingerprint: true
                        }
                        catchError(buildResult: 'FAILURE', stageResult: 'FAILURE') {
                            sh '''
                                set -eu
                                number="$(tool/build-number.sh)"
                                rm -f android/key.properties
                                trap 'rm -f android/key.properties' EXIT
                                if [ -f /key.properties ]; then
                                    install -m 600 /key.properties android/key.properties
                                fi
                                flutter build apk --release --build-number="$number"
                                flutter build appbundle --release --build-number="$number"
                                cp build/app/outputs/flutter-apk/app-release.apk nbt-editor-android.apk
                                cp build/app/outputs/bundle/release/app-release.aab nbt-editor-google-play.aab
                            '''
                            archiveArtifacts artifacts: 'nbt-editor-android.apk,nbt-editor-google-play.aab', fingerprint: true
                            script {
                                if (sh(returnStatus: true, script: 'tool/android-key.sh nbt-editor-google-play.aab') != 0) {
                                    unstable('Google Play will not take nbt-editor-google-play.aab: it is not signed with a release key. Put key.properties at / on the linux agent.')
                                }
                            }
                        }
                    }
                }

                stage('macOS and iOS') {
                    agent { label 'macos' }
                    options { timeout(time: 180, unit: 'MINUTES') }
                    environment {
                        MACOS_NOTARIZE = "${shouldNotarize()}"
                        MACOS_SIGNING = "${shouldNotarize() ? 'required' : 'optional'}"
                    }
                    steps {
                        sh '''
                            set -eu
                            rm -rf nbt-editor-*
                            flutter pub get
                        '''
                        catchError(buildResult: 'FAILURE', stageResult: 'FAILURE') {
                            sh '''
                                set -eu
                                number="$(tool/build-number.sh)"
                                flutter build macos --release --build-number="$number"
                                app="build/macos/Build/Products/Release/NBT Editor.app"
                                entitlements=Release
                                [ -z "${MACOS_PROVISION_PROFILE:-}" ] || entitlements=AppStore
                                tool/macos-sign.sh "$app" "macos/Runner/$entitlements.entitlements"
                                ditto -c -k --keepParent "$app" nbt-editor-macos.zip
                            '''
                            archiveArtifacts artifacts: 'nbt-editor-macos.zip', fingerprint: true
                            script {
                                // tool/macos-sign.sh goes on without the ticket
                                // when Apple is too slow.
                                if (shouldNotarize() && sh(returnStatus: true, script:
                                        'xcrun stapler validate "build/macos/Build/Products/Release/NBT Editor.app"') != 0) {
                                    unstable('nbt-editor-macos.zip is signed, but Apple had not finished notarizing it.')
                                }
                            }
                            sh '''
                                set -eu
                                tool/macos-installer.sh
                                mv build/macos-installer/nbt-editor-macos-installer.pkg .
                            '''
                            archiveArtifacts artifacts: 'nbt-editor-macos-installer.pkg', fingerprint: true
                            script {
                                if (shouldNotarize()) {
                                    if (sh(returnStatus: true, script: 'xcrun stapler validate nbt-editor-macos-installer.pkg') == 0) {
                                        // Flutter can be set to build only for
                                        // Apple silicon, and Intel Macs can't
                                        // run that.
                                        def archs = sh(returnStdout: true, script:
                                            'lipo -archs "build/macos/Build/Products/Release/NBT Editor.app/Contents/MacOS/NBT Editor"').trim()
                                        stash name: 'macos-installer', includes: 'nbt-editor-macos-installer.pkg'
                                        env.MACOS_PLATFORMS = archs.contains('x86_64') ? 'macos-arm64,macos-x64' : 'macos-arm64'
                                    } else {
                                        unstable('nbt-editor-macos-installer.pkg is signed, but Apple had not finished notarizing it, so it is not uploaded to Atlantis.')
                                    }
                                }
                            }
                        }
                        catchError(buildResult: 'FAILURE', stageResult: 'FAILURE') {
                            sh '''
                                set -eu
                                number="$(tool/build-number.sh)"
                                flutter build ios --release --no-codesign --build-number="$number"
                                ditto -c -k --keepParent build/ios/iphoneos/Runner.app nbt-editor-ios-unsigned.zip
                            '''
                            archiveArtifacts artifacts: 'nbt-editor-ios-unsigned.zip', fingerprint: true
                        }
                        catchError(buildResult: 'FAILURE', stageResult: 'FAILURE') {
                            sh '''
                                set -eu
                                tool/ios-app-store.sh
                                mv build/ios-store/NBTEditor.ipa nbt-editor-ios-app-store.ipa
                            '''
                            archiveArtifacts artifacts: 'nbt-editor-ios-app-store.ipa', fingerprint: true
                        }
                        catchError(buildResult: 'FAILURE', stageResult: 'FAILURE') {
                            sh '''
                                set -eu
                                tool/macos-app-store.sh
                                mv build/macos-store/NBTEditor.pkg nbt-editor-macos-app-store.pkg
                            '''
                            archiveArtifacts artifacts: 'nbt-editor-macos-app-store.pkg', fingerprint: true
                        }
                    }
                }

                stage('Windows') {
                    // Checked before an agent is requested, so the build doesn't
                    // wait for an offline windows node.
                    when {
                        beforeAgent true
                        expression { !params.SKIP_WINDOWS }
                    }
                    agent { label 'windows' }
                    options { timeout(time: 8, unit: 'HOURS') }
                    steps {
                        bat 'flutter --version'
                        bat 'call compile.bat'
                        powershell '''
                            $ErrorActionPreference = "Stop"
                            # Not Compress-Archive, which separates folders with
                            # backslashes, against the standard.
                            $release = "build/windows/x64/runner/Release"
                            Remove-Item nbt-editor-windows.zip -ErrorAction Ignore
                            & "$env:SystemRoot/System32/tar.exe" -a -c -f nbt-editor-windows.zip -C $release @(Get-ChildItem $release -Name)
                            if ($LASTEXITCODE -ne 0) { throw "The .zip could not be made." }
                            Copy-Item out/NBTEditor-setup.exe nbt-editor-windows-setup.exe -Force
                            Copy-Item out/nbteditor-cli.exe nbteditor-cli.exe -Force
                        '''
                        archiveArtifacts artifacts: 'nbt-editor-windows.zip,nbt-editor-windows-setup.exe,nbteditor-cli.exe', fingerprint: true
                        stash name: 'windows', includes: 'nbt-editor-windows.zip'
                        script { env.WINDOWS_PLATFORM = 'windows-x64' }
                    }
                }
            }
        }

        stage('Upload to Atlantis') {
            when {
                beforeAgent true
                expression { isMain() && params.UPLOAD_TO_ATLANTIS != false &&
                    (env.LINUX_PLATFORM || env.WINDOWS_PLATFORM || env.MACOS_PLATFORMS) }
            }
            agent { label 'linux' }
            options { timeout(time: 60, unit: 'MINUTES') }
            steps {
                sh 'rm -rf upload && mkdir upload'
                dir('upload') {
                    script {
                        if (env.LINUX_PLATFORM) { unstash 'linux' }
                        if (env.WINDOWS_PLATFORM) { unstash 'windows' }
                        if (env.MACOS_PLATFORMS) { unstash 'macos-installer' }
                    }
                }
                script {
                    try {
                        withCredentials([string(credentialsId: 'atlantis-cdn-token', variable: 'ATLANTIS_TOKEN')]) {
                            sh '''
                                set -eu
                                version="$(sed -n 's/^version: *\\([0-9.]*\\).*/\\1/p' pubspec.yaml)"
                                set --
                                [ -z "${LINUX_PLATFORM:-}" ] || set -- "$@" "$LINUX_PLATFORM=upload/nbt-editor-linux.tar.gz"
                                [ -z "${WINDOWS_PLATFORM:-}" ] || set -- "$@" "$WINDOWS_PLATFORM=upload/nbt-editor-windows.zip"
                                [ -z "${MACOS_PLATFORMS:-}" ] || set -- "$@" "$MACOS_PLATFORMS=upload/nbt-editor-macos-installer.pkg"
                                PUBLISH=true SKIP_PUBLISHED=true tool/upload-to-atlantis.sh nbt-editor "$version" "$@"
                            '''
                        }
                    } catch (org.jenkinsci.plugins.credentialsbinding.impl.CredentialNotFoundException e) {
                        unstable('Not uploaded to Atlantis: Jenkins has no credential "atlantis-cdn-token". The top of the Jenkinsfile says how to make it.')
                    }
                }
            }
            post {
                always { sh 'rm -rf upload' }
            }
        }
    }
}
