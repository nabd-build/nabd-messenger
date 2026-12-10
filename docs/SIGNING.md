# Signing

## The key

One release key, generated 2026-12-10, RSA 4096, valid until 2054-04-27.

| Field | Value |
| --- | --- |
| Certificate | `CN=Nabd, O=Nabd, C=MA` |
| Alias | `nabd` |
| SHA-256 fingerprint | `91:CA:59:33:F9:1A:1B:0E:C6:84:F6:74:D9:06:E8:7D:E5:E2:73:1A:AF:5C:B2:7B:91:1D:C2:12:CB:AA:25:B3` |
| SHA-1 fingerprint | `5E:54:2F:98:A2:75:EF:6A:F6:57:A2:76:DB:22:4B:0D:DB:C4:4C:3B` |
| Signature algorithm | SHA384withRSA |

Every APK from 0.4.0 on must carry that fingerprint. Check one before
installing or publishing:

    apksigner verify --print-certs nabd-0.4.0-arm64.apk

## Where the key file lives

Not in this repository, ever. It sits outside the tree, readable only by the
build account:

- keystore: `/home/sandbox/work/secrets/nabd-release.jks`
- password file: `/home/sandbox/work/secrets/pw.txt` (two lines, same value:
  store password, key password; `apksigner` needs both)

The build reads them through `--ks-pass file:` and `--key-pass file:`, so the
password never appears in a command line, a log or a commit.

**The key is not backed up yet.** If it is lost, every future update has to be
installed as a fresh app after an uninstall, and no one can update an installed
copy again. Three copies are needed before that matters:

1. GitHub Actions secrets once the repository exists: `KEYSTORE_BASE64`,
   `KEYSTORE_PASSWORD`, `KEY_ALIAS`.
2. An encrypted copy the owner keeps somewhere he controls.
3. A second offline copy.

## History, honestly

- 0.1.0 was signed on a GitHub Actions runner with a throwaway keystore
  (`CN=Nabd Debug`, SHA-256 `ab:63:43:99:...:dd:46`) and carries versionCode
  2001, higher than everything after it. Nothing can update it in place.
- 0.2.0 to 0.3.0 were signed with the Android debug key on the build machine
  (`CN=Android Debug`, SHA-256 `ce:11:8c:76:...:d3:aa`), which is why they
  install over each other but nothing else.
- 0.4.0 is the first build signed with the release key above. Because the
  signature changed, installing it over 0.3.0 is refused by Android: the app has
  to be uninstalled once. Local chats go with it unless they were backed up; the
  recovery phrase brings the identity back.

## Building a signed release

    # 1. AOT for each ABI (separate runs; this machine cannot run Dart and Gradle together)
    flutter assemble ... android_aot_bundle_release_android-arm64
    flutter assemble ... android_aot_bundle_release_android-arm
    # 2. copy both app.so files into android/app/src/main/jniLibs/<abi>/libapp.so
    # 3. python3 strip_reg.py   (drops the integration_test registration)
    # 4. gradlew :app:assembleRelease -Ptarget-platform=android-arm64,android-arm
    # 5. split lib/ per ABI, zipalign -p 4, then sign:

    apksigner sign --ks "$KEYSTORE" --ks-pass file:"$PWFILE" \
      --key-pass file:"$PWFILE" --min-sdk-version 24 \
      --v4-signing-enabled false --out nabd-0.4.0-arm64.apk aligned.apk

Steps 1 to 5 are what the GitHub Actions workflow automates once CI exists; the
manual recipe above is how 0.4.0 was actually built.
