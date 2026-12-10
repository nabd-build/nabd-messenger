# Nabd (نبض)

A privacy-first messenger. No phone number, no email, no ads, no trackers, no
paid tier. The client is a real Flutter app (Android and iOS), the relay is a
single Go binary you can run yourself, and everything the relay carries is
encrypted on the device before it leaves.

> **Status: 0.1.0, early.** Phase 0 and Phase 1 of the plan are built and
> tested; later phases are partly built. The feature table below is the honest
> state of each item. Nothing is marked Working unless a test or a run proves it.

- Repository: https://github.com/azdinfahd75-create/nabd-messenger
- Releases (APKs): https://github.com/azdinfahd75-create/nabd-messenger/releases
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

The Android APK is built by GitHub Actions from this repository; it is
debug-signed unless a keystore secret is configured (`docs/BUILD.md`).

## Five commands to run it locally

```bash
git clone https://github.com/azdinfahd75-create/nabd-messenger && cd nabd-messenger
cd server && go test ./... && go run ./cmd/nabd-relay          # relay on :8080
cd ../app && flutter pub get && flutter test && flutter run    # client
```

Point the app at your relay in Settings, Relay server.

## How it is built

```
app/      Flutter client (Dart): crypto, encrypted database, relay client, UI
server/   Go relay: one binary, SQLite, REST + WebSocket
docs/     PROTOCOL, THREAT_MODEL, DECISIONS, FEATURES, SELF_HOSTING, BUILD, NEXT_STEPS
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
