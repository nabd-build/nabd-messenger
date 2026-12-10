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
