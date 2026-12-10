# Nabd 0.2.2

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
