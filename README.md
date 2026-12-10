# Nabd (نبض)

A privacy-first messenger. No phone number, no email, no ads, no trackers, no
paid tier. The client is a real Flutter app (Android and iOS), the relay is a
single Go binary you can run yourself, and everything the relay carries is
encrypted on the device before it leaves.

> **Status: 0.1.0, early.** Phase 0 and Phase 1 of the plan are built and
> tested; later phases are partly built. The feature table below is the honest
> state of each item. Nothing is marked Working unless a test or a run proves it.
>
> The tests described here were run on the previous host, before the move to
> GitLab. The GitLab pipeline has not run yet: it needs the account owner to
> verify an identity first, and that has not happened. See `docs/DECISIONS.md`.

- Repository: https://gitlab.com/nabd2/nabd-messenger
- Releases (APKs): https://gitlab.com/nabd2/nabd-messenger/-/releases
- License: Apache-2.0

## What works today

| Area | State | Evidence |
| --- | --- | --- |
| Identity: 12-word recovery phrase, no phone/email | Working | `test/crypto/mnemonic_test.dart` against the official BIP-39 vectors |
| X3DH handshake | Working | `test/crypto/session_test.dart` (agreement, tampered bundle rejected) |
| Double Ratchet (1:1) | Working | `test/crypto/session_test.dart` (both directions, out of order, tamper, restart) |
| Group sender keys | Working (crypto only) | `test/crypto/session_test.dart` |
| Safety numbers | Working | `test/crypto/session_test.dart` |
| Relay server: auth, envelopes, blobs, prekeys, TTL, rate limits, WebSocket wake | Working | `server/internal/api/*_test.go` |
| Client to relay end to end | Working | `test/integration/relay_test.dart` runs against a real relay process in CI |
| Encrypted local database (SQLCipher) + FTS5 search | Working (schema + code; search not yet exercised by a test) | `lib/core/db/database.dart` |
| 1:1 text chat, receipts, typing, reactions, edit, delete, media upload/download | Built, **UNVERIFIED on a device** | code complete, no device run yet |
| Personas (one account, several identities) | Working (engine + UI) | derivation tested; switching rebuilds the crypto context |
| App lock (PIN) | Working | `test/widget_test.dart` renders it |
| Arabic / English / French, RTL, light/dark | Working | `test/widget_test.dart` |
| Encrypted backup export | Working (service); import not wired to the UI | `lib/core/sync/backup.dart` |
| Calls (WebRTC) | **Not done** | needs `flutter_webrtc`; issue #8 |
| Status, capsules, check-in, memory lane, mesh, voice notes, tone guard, duress PIN | **Not done** (some have storage + payload support only) | see `docs/NEXT_STEPS.md` |

The Android APK is built from this repository (see `docs/BUILD.md`, including
the recipe for a 2 GB machine); it is
debug-signed unless a keystore secret is configured (`docs/BUILD.md`).

## Trying it with someone else

A freshly installed app needs a relay address before it can send anything.
There are two honest options:

- **The temporary test relay.** `docs/TEST_RELAY.md` holds the address of a relay
  running behind a free Cloudflare quick tunnel. No account, no card, no cost. It
  is public, it stops when that tunnel process stops, and its address changes on
  every restart. The `v0.2.0` APK has the address baked in, so a fresh install
  can send straight away; paste a different one in Settings, Relay server when it
  dies.
- **Your own relay.** One Go binary or one container, on a laptop, a Raspberry Pi
  or any free tier you already have. See `docs/SELF_HOSTING.md`.

The default address shipped in the app, `https://relay.nabd.chat`, is a
placeholder: nobody runs a relay there yet, so an app left on the default cannot
reach anyone. That is a deliberate, documented default (`docs/DECISIONS.md`), not
a working service.

## iPhone

The same Flutter code runs on iOS, and the Xcode project is in the repository
with the permission strings, the bundle id and the iOS 15 deployment target
already set. **No iOS build has been produced or run**: there is no Mac in the
build environment, and `flutter build ios` does not even exist on Linux.

The free route is a macOS build on Codemagic's free plan (500 minutes a month,
no card) and then sideloading with a free Apple ID, which needs a re-sign every
seven days. The details, the numbers, and exactly what is verified and what is
not are in [docs/IOS.md](docs/IOS.md).

## Five commands to run it locally

```bash
git clone https://gitlab.com/nabd2/nabd-messenger && cd nabd-messenger
cd server && go test ./... && go run ./cmd/nabd-relay          # relay on :8080
cd ../app && flutter pub get && flutter test && flutter run    # client
```

Point the app at your relay in Settings, Relay server.

## How it is built

```
app/      Flutter client (Dart): crypto, encrypted database, relay client, UI
server/   Go relay: one binary, SQLite, REST + WebSocket
docs/     PROTOCOL, THREAT_MODEL, DECISIONS, FEATURES, RELAY, SELF_HOSTING, BUILD, NEXT_STEPS
```

- `docs/PROTOCOL.md` is the wire contract. Any server that speaks it works.
- `docs/THREAT_MODEL.md` says what Nabd protects against and what it does not.
- `docs/DECISIONS.md` records every default chosen without asking.
- `docs/NEXT_STEPS.md` says exactly where to continue.

## Security

Read `docs/THREAT_MODEL.md` before trusting Nabd with anything. It is new code:
it has not been audited, it is not a replacement for Signal for people at real
risk, and the relay still sees who talks to whom and when. Report problems per
`SECURITY.md`.
