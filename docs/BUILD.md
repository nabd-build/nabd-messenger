# Building

## Requirements

- Flutter 3.50.2 (stable), Dart 3.14
- Go 1.26
- Android SDK for APKs (CI provides it)

## Locally

```bash
cd app
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi
```

The end-to-end test needs a running relay:

```bash
cd server && go run ./cmd/nabd-relay &
cd app && flutter test test/integration --dart-define=NABD_TEST_RELAY=http://127.0.0.1:8080
```

## Signing your own APKs

The release build uses your keystore when these repository secrets exist:

| Secret | Content |
| --- | --- |
| `NABD_KEYSTORE_BASE64` | your `.jks`, base64 encoded |
| `NABD_KEYSTORE_PASSWORD` | store password |
| `NABD_KEY_ALIAS` | key alias |
| `NABD_KEY_PASSWORD` | key password |

Without them CI generates a throwaway debug key at a path it controls and signs
the APK with that, so the build never fails and the release notes say so. An APK
signed that way installs, but a later store-signed build cannot update over it.

To sign locally:

```bash
export NABD_KEYSTORE_PATH=/path/to/nabd.jks
export NABD_KEYSTORE_PASSWORD=...
export NABD_KEY_ALIAS=nabd
export NABD_KEY_PASSWORD=...
flutter build apk --release
```

## iOS

`flutter build ios --release --no-codesign` runs on a macOS runner and uploads an
unsigned `Runner.app`. Installing it needs your own signing identity and a
sideloading tool; there is no App Store build.

## Building on a small machine (about 2 GB of RAM)

A normal `flutter build apk --release` needs more memory than a 2 GB box has: the
Dart frontend server peaks near 1.2 GB and the Gradle JVM needs several hundred
megabytes, and running them at the same time gets one of them killed by the
kernel OOM killer. The build can still be produced by compiling Dart first, on
its own, and then letting Gradle package the result.

```bash
# 1. AOT-compile Dart alone. This is the memory-heavy step, so nothing else runs.
flutter assemble --no-version-check --quiet \
  --output=build/app/intermediates/flutter/release \
  -dTargetFile=lib/main.dart -dTargetPlatform=android -dBuildMode=release \
  -dTreeShakeIcons=true -dAndroidArchs=arm64 \
  android_aot_bundle_release_android-arm64

# 2. Hand the output to Gradle as ordinary source assets. Both paths are in
#    .gitignore; they are build output, never sources.
mkdir -p android/app/src/main/jniLibs/arm64-v8a android/app/src/main/assets
cp build/app/intermediates/flutter/release/arm64-v8a/app.so \
   android/app/src/main/jniLibs/arm64-v8a/libapp.so
cp -r build/app/intermediates/flutter/release/flutter_assets \
   android/app/src/main/assets/flutter_assets

# 3. Package without the Dart step, with R8 off to save memory.
#    cmake;3.22.1 from sdkmanager has to be on PATH: one plugin has native code.
NABD_MINIFY=false ./gradlew :app:assembleRelease \
  -x :app:compileFlutterBuildRelease -Ptarget-platform=android-arm64
```

The APK lands in `app/build/app/outputs/flutter-apk/app-release.apk`. Without a
keystore it is signed with the debug key, so it installs and runs but cannot be
published to a store. Set `NABD_MINIFY=true` (the default) on a machine with
enough memory to get the shrunk build.
