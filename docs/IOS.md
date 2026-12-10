# iPhone

The app is written in Flutter, so the iPhone build is the same Dart code. What
differs is the Xcode project around it and the fact that Apple does not let you
install an app on an iPhone without a Mac somewhere in the loop.

## What is in the repository

| Item | Value |
| --- | --- |
| Xcode project | `app/ios/Runner.xcodeproj`, workspace `app/ios/Runner.xcworkspace` |
| Bundle identifier | `app.nabd.nabd` (tests: `app.nabd.nabd.RunnerTests`) |
| Deployment target | iOS 15.0 |
| Display name | Nabd |
| Localisations declared | `ar`, `en`, `fr` (`CFBundleLocalizations`) |
| Swift | `AppDelegate.swift` plus `SceneDelegate.swift`, Flutter's implicit-engine template |

`Info.plist` carries the usage strings the app can reach, so iOS asks with a real
sentence instead of crashing on first use:

- `NSCameraUsageDescription`, `NSMicrophoneUsageDescription` for taking a photo
  to send, voice messages and calls.
- `NSPhotoLibraryUsageDescription`, `NSPhotoLibraryAddUsageDescription` for
  picking a photo and for saving one.
- `NSLocalNetworkUsageDescription` because a relay on your own network is a
  local-network connection, and iOS 14 and later asks before allowing it.
- `NSAppTransportSecurity` with `NSAllowsLocalNetworking` only. Plain HTTP is
  allowed to a machine on your own network and nowhere else, so a public relay
  has to be HTTPS. This is a deliberate limit, not an oversight.
- `UIBackgroundModes: audio`, so a call keeps its audio session when the app is
  not in front.

No push entitlement is declared, because the relay does not send push
notifications; it holds envelopes until a client reconnects.

## What was verified here, and what was not

Verified on this machine (Linux, no Xcode):

- The Xcode project, workspace, scheme and Swift sources are the Flutter 3.50.2
  template's own, unmodified except for the plist above.
- `Info.plist` parses as a property list, and the deployment target, bundle id
  and display name are the values in the table.
- Every dependency has an iOS implementation: `sqflite_sqlcipher` (SQLCipher
  through CocoaPods), `flutter_secure_storage` (Keychain), `path_provider`,
  `shared_preferences`, `web_socket_channel`, `http`, `qr_flutter`,
  `cryptography` and `crypto` are pure Dart or have iOS support.

**Not verified, and cannot be from here:**

- That the project compiles. `flutter build ios` does not exist as a subcommand
  on Linux at all: `flutter build ios` answers `Could not find a subcommand
  named "ios" for "flutter build"`. There is no Xcode and no macOS in this
  environment, so no iOS binary of any kind has been produced.
- That the two native plugins resolve. `sqflite_sqlcipher` pulls SQLCipher
  through CocoaPods, and the iOS plugin dependency graph is only exercised on a
  Mac.
- Signing, installation, and anything the app does on an iPhone. Treat the
  iPhone build as UNVERIFIED until someone runs it on a Mac.

## The only free route: a Mac in CI, then sideloading with a free Apple ID

Nothing here costs money. It costs time and one weekly chore.

1. **Build on a free macOS CI tier.** Codemagic's free individual plan gives
   **500 build minutes per month on a macOS M2 machine**, reset on the 1st of
   each month, and the free plan needs no card: billing only exists if you buy
   minutes beyond the 500, at $0.095 per minute. Codemagic signs in with a
   GitLab account, so it can take this repository as it stands.
   ([pricing](https://docs.codemagic.io/billing/pricing.md),
   [GitLab integration](https://codemagic.io/integrations/))
2. **Sign with a free Apple ID.** A free Apple Account gives a Personal Team:
   profiles expire **seven days** after issuance, **up to three apps** installed
   per device, **up to ten App IDs** per seven-day window, **up to three
   devices** registered. ([the limits, traced to Apple's own
   page](https://cert.fish/guide/methods/free-apple-account))
3. **Install and re-sign weekly.** Sideloadly or AltStore installs the `.ipa`
   over a cable with that free Apple ID and refreshes it before the profile
   expires. Miss the refresh and the app stops opening until it is re-signed;
   local data survives a re-sign of the same bundle identifier.

The chore is the real cost: roughly one cable-connected re-sign per week per
device, and three apps is the whole budget on that device.

Other hosts, for the record:

- **Cirrus CI** is free for public repositories and gives one macOS VM, but it
  signs in with GitHub, and the GitHub account is suspended.
- **GitLab's hosted macOS runners** are in beta and open to open-source programs
  and Premium/Ultimate plans, not to a free account. GitLab pipelines here also
  wait on an identity check.
- **Azure Pipelines** gives 1,800 free minutes a month but wants an Azure
  subscription linked, and its public projects are being retired in 2027.
- **Bitbucket Pipelines** gives 50 minutes a month free and no macOS at all.

`codemagic.yaml` in the repository root is the build definition for the first
step: an unsigned iOS build (no Apple account needed) and an Android APK.
