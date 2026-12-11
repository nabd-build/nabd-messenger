# Nabd 0.5.0

Built by CI from tag `v0.5.0` (commit `4ee73b5`), signed with the project's
release key, certificate SHA-256
`91:CA:59:33:F9:1A:1B:0E:C6:84:F6:74:D9:06:E8:7D:E5:E2:73:1A:AF:5C:B2:7B:91:1D:C2:12:CB:AA:25:B3`
(`CN=Nabd`, valid to 2054-04-27), verified from the downloaded APK by reading
its v2 signature block. Release page:
https://github.com/nabd-build/nabd-messenger/releases/tag/v0.5.0

| Asset | Bytes | sha256 |
| --- | --- | --- |
| `app-arm64-v8a-release.apk` | 26,580,227 | `9a9c2d604145e784c6929501af7dc647acacd46ca8825e220b45f0446742d209` |
| `app-armeabi-v7a-release.apk` | 22,918,501 | - |
| `app-x86_64-release.apk` | 28,433,028 | - |
| `nabd-universal.apk` | 73,178,498 | `b63442269820ae5cc9aff2bbdfa4c2dddc608702d77bbd80c77233c28dc992c4` |

The same key signed 0.4.0 and later, so this installs over 0.4.2 with no
uninstall. The arm64 build contains the new default relay string and no
occurrence of the old placeholder.

The first build whose shipped default relay actually answers, and whose relay
check tells you what happened.

New since 0.4.2:

- **The default relay answers.** 0.4.2 shipped `https://relay.nabd.chat`, a name
  that does not resolve, so a fresh install could not send or receive anything
  until someone typed a working address by hand. The default is now the
  project's Worker at `https://nabd-relay.03pu17.workers.dev`.
- **The relay check says what happened.** Settings, Relay server, Save and test
  now reports which of these it found: a healthy relay with its protocol
  version; an address with no server in it; a name that does not resolve; no
  answer in time; a certificate problem; something answering that is not a
  relay, with its HTTP status; a relay speaking another protocol version; or a
  relay that says it is unwell. Before, every one of those was a single line:
  "could not reach that relay".
- **A duplicate envelope is dropped instead of reported.** If the same sealed
  envelope reaches the relay twice under two ids, the second copy used to fail
  the ratchet's authentication and show "could not read a message". It is now
  acknowledged and dropped silently.

Everything else keeps its level in `docs/STATUS.md`. These three are L1 until
this build runs on a phone.

# Nabd 0.3.0

`nabd-0.3.0-arm64.apk`, 42,240,241 bytes, md5
`9e202d83bd1bc73c08142dbe0a3d85b0`, versionName 0.3.0, versionCode 7,
arm64-v8a, release build, minSdk 24, targetSdk 36. Built from `main` at commit
`b1c8cd7` with the Cloudflare Worker relay
(`https://nabd-relay.03pu17.workers.dev`) baked in. Release page: `v0.3.0`,
one asset.

md5 chain, so the packaged snapshot can be traced:

| Step | md5 | bytes |
| --- | --- | --- |
| `flutter assemble` AOT snapshot (`app.so`) | `ad859861a88ab8d46fc33adacbbb14f5` | 10,772,xxx |
| packaged `lib/arm64-v8a/libapp.so` after strip | `970f55f22eadd5cdd4ba87565402edee` | - |
| `nabd-0.3.0-arm64.apk` | `9e202d83bd1bc73c08142dbe0a3d85b0` | 42,240,241 |

New since 0.2.3:

- **Voice notes**: record, send, play back, length carried with the message.
- **Duress PIN with a decoy space**: a second PIN opens a separate persona; the
  real ones are filtered out of the list.
- **Place-locked capsules**: a message that opens inside a 200 m circle, or after
  a time and inside the circle.
- **Tone Guard** (opt-in): a rule list on the device that offers send anyway, a
  real 30-second hold that can be cancelled, or a softened rewrite for review.
- **Photo statuses**: sealed blob, decrypted on the receiving device.
- **A startup that can no longer die silently**: `configureFlutterEngine` is
  wrapped in `catch(Throwable)`, so a plugin that throws an `Error` while
  attaching leaves that one feature missing instead of killing the process, and
  the throwable is written to `Downloads/nabd-startup-error.txt`, where a file
  manager on Android 11+ can actually reach it. The failure screen also has a
  "Save the log to Downloads" button.

Honest limits: launch on a real device is still unproven; calls, mesh radio and
group attachments are not built; the APK is debug-signed with a throwaway key.

# Nabd 0.2.3

`nabd-0.2.3-arm64.apk`, 39,335,364 bytes, md5
`7b97b1f6e34a4d4983b6a051d2864267`, arm64-v8a, release build, minSdk 24,
targetSdk 36. Release page: `v0.1.1`.

The relay it points at is the Cloudflare Worker
`https://nabd-relay.03pu17.workers.dev`, which answers whether or not any of our
machines is running. That is the whole change of address; the protocol and the
client contract are untouched.

Also new: a startup crash reporter. `FlutterError.onError` and
`PlatformDispatcher.onError` write the exception and stack to
`nabd_startup_error.txt` in the app cache directory, and a failure before
`runApp` draws a plain screen reading "Nabd could not start" with the same text
selectable. A launch failure that happens in Dart now names itself.

Honest limits: launch on a real device is still unproven, the APK carries
armeabi-v7a and x86_64 copies of three plugin libraries it does not need (about
15 MB of bloat), and it is debug-signed with a throwaway key.

# Nabd 0.2.2 (superseded)

> Superseded by 0.2.3. This build points at an ngrok tunnel that is retired, and
> it crashes at launch on a real phone. Its relay fix is carried forward.

`nabd-0.2.2-arm64.apk` points at a static relay hostname
(`https://dreamy-churn-landing.ngrok-free.dev`) instead of a quick tunnel that
died on the first restart. Size 39,335,364 bytes, md5
`25df100417070aaf6815de5f3123508d`, arm64-v8a only, release build signed with a
throwaway debug key, minSdk 24, targetSdk 36. Launch on a real device is still
not proven: no device or emulator was available.

Relay fix in this version: envelope ids were unique across the whole table, so
two users who happened to use the same client-side envelope id silently lost one
of the two messages. The key is now `(recipient, id)` and a duplicate is an
idempotent no-op only for the same recipient. The two-identity end-to-end test
now passes against a long-lived relay, which is how the bug surfaced.

# Nabd 0.2.1 (relay baked in)

`nabd-0.2.1-arm64.apk` is the same app as 0.2.0 with one change: the default
relay address is compiled in, so a fresh install can send without anyone typing
an address first. That address is a temporary Cloudflare quick tunnel from a
development machine (`docs/TEST_RELAY.md`). When it dies, set your own relay in
Settings, Relay server.

Size 39,335,364 bytes, md5 `baaf30b8ac633f9ac0a57d95a60c6755`, arm64-v8a only,
release build signed with a throwaway debug key, minSdk 24, targetSdk 36. Launch
on a real device is still not proven: no device or emulator was available.

# Nabd 0.1.0

The first build of Nabd: a private messenger with no phone number and no email.

**Working and tested in this release**

- Identity: a 12-word recovery phrase, checked against the official BIP-39 vectors.
- End-to-end encryption: X3DH handshake and Double Ratchet, tested for both
  directions, out-of-order delivery, tampering and restarts.
- Group sender keys, safety numbers, an encrypted local database.
- Relay server with offline envelopes, attachments, prekey distribution, TTLs,
  rate limits and content-free wake-ups.
- An end-to-end test that runs the real client against the real relay in CI.
- Arabic (right to left), English and French; light, dark and system themes.

**Built but not yet run on a device** (see `docs/FEATURES.md`): sending and
receiving 1:1 messages, attachments, reactions, replies, edits, deletes, read
receipts and typing indicators from the UI.

**Not in this release**: calls, Status, capsules UI, mesh mode, voice notes,
tone guard, duress PIN, check-in, Memory Lane.

APKs are debug-signed unless the repository has a keystore configured.
