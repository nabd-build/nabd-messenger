# Nabd

## Honest status levels

Every feature carries exactly one level in `docs/STATUS.md`, which is the table
to trust: **L0** not built, **L1** tested in code only, **L2** runs on an Android
emulator in CI, **L3** verified on a real phone by the user. Only the user grants
L3.

One thing here is L3, because he ran it: 0.4.2 installed on his own phone, and a
message from a second identity arrived and was shown on it. Everything else is
still L1 or below. The emulator job runs the app but has never handed back a
screen, so nothing is claimed for it. Features that are built but unproven are
L1 and marked Experimental; features that are not built are L0 with no button
and no stub.

 (نبض)

A privacy-first messenger. No phone number, no email, no ads, no trackers, no
paid tier. The client is a real Flutter app (Android and iOS), the relay is a
small Cloudflare Worker (or a single Go binary you can run yourself), and
everything the relay carries is encrypted on the device before it leaves.

> **Status: 0.5.0, early.** Phase 0 and Phase 1 of the plan are built and
> tested; later phases are partly built. The feature table below is the honest
> state of each item. Nothing is marked Working unless a test or a run proves it.
>
> The Android app has run on one real phone (0.4.2) and a message reached it
> there. That is the only L3 evidence in this project.

- Repository: https://github.com/nabd-build/nabd-messenger (mirror: https://gitlab.com/nabd2/nabd-messenger)
- Releases (APKs): https://github.com/nabd-build/nabd-messenger/releases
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
| Relay default and the one-tap relay check | L1, code only | `test/net/relay_probe_test.dart`, 6 cases. The check names what happened: bad address, name that does not resolve, timeout, certificate, HTTP status, wrong protocol, unhealthy relay. From 0.5.0 the shipped default is a relay that answers; 0.4.2 shipped a placeholder that did not resolve at all |
| A duplicate envelope is dropped instead of failing | L1, code only | `pollOnce` fingerprints the sealed bytes and acks a repeat silently. Without it the second copy fails the ratchet's authentication and the user sees "could not read a message" |
| Personas (one account, several identities) | Working (engine + UI) | derivation tested; switching rebuilds the crypto context |
| App lock (PIN) | Working | `test/widget_test.dart` renders it |
| Arabic / English / French, RTL, light/dark | Working | `test/widget_test.dart` |
| Encrypted backup export | Working (service); import not wired to the UI | `lib/core/sync/backup.dart` |
| Calls (WebRTC audio) | Built, **unproven until the emulator call job runs** | `test/call/` (15 cases: the state machine on both sides with a fake microphone, the signals, the ICE configuration); `integration_test/call_test.dart` places a real call between two identities through the relay on an emulator. STUN only: `docs/CALLS.md` says plainly which networks that fails on |
| Status, capsules, check-in, memory lane, mesh, voice notes, tone guard, duress PIN | **Not done** (some have storage + payload support only) | see `docs/NEXT_STEPS.md` |

The Android APK is built from this repository (see `docs/BUILD.md`, including
the recipe for a 2 GB machine); it is
debug-signed unless a keystore secret is configured (`docs/BUILD.md`).

## Trying it with someone else

A freshly installed app needs a relay address before it can send anything. The
default baked into the build is the relay this project runs: a Cloudflare Worker
at `https://nabd-relay.03pu17.workers.dev`. It is public, it costs nothing, and it
keeps answering with no machine of ours running. `docs/TEST_RELAY.md` has the
address and two ways to check it yourself; `docs/WORKER.md` has the deploy steps
if you want your own copy.

- **Your own relay instead.** One Go binary or one container, on a laptop, a
  Raspberry Pi or any free tier you already have. See `docs/SELF_HOSTING.md`, then
  put its address in Settings, Relay server.

`https://relay.nabd.chat` is a placeholder, not a working service: nobody runs a
relay there, and the name does not even resolve. 0.4.2 shipped it as the default,
which is why a fresh install of that build could not send anything until someone
typed a working address by hand. From 0.5.0 the shipped default is the Worker
above, and Settings, Relay server, Save and test says in one tap whether the
address in the box is a relay you can use, and if not, why not.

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
