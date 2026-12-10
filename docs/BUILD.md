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
