# Threat model

## What Nabd protects

- **Message content and attachments** against the relay and anyone watching it:
  everything is sealed on the device (X3DH + Double Ratchet for 1:1, sender keys
  for groups, ChaCha20-Poly1305 for blobs).
- **Account identity**: no phone number or email is required, so a SIM swap or an
  address book does not reveal who you are.
- **Local data at rest**: SQLCipher with a key derived from the master seed, which
  lives in platform secure storage.
- **Content-free notifications**: the relay's wake-up carries a count, nothing else.

## What Nabd does not protect

- **Metadata.** The relay sees which identity sends to which identity, when, and
  how large each envelope is. Sealed sender is not implemented. Per-persona relays
  reduce linkability but do not remove it.
- **Compromised devices.** Malware with the app's privileges can read the database
  once the app is unlocked. Dart cannot guarantee key wiping: the garbage collector
  may have copied key bytes.
- **A hostile contact.** They can screenshot, forward or re-share anything.
- **Deniability.** A duress PIN and decoy space are not implemented, and
  cryptographic deniability does not survive a seized unlocked device.
- **Availability.** One relay is one point of failure; a relay that lies can drop
  messages (it cannot read them).
- **Post-quantum.** X3DH with X25519 only; no PQXDH.

## Adversaries considered

1. **Passive network observer** (ISP, Wi-Fi): sees TLS metadata, cannot read
   content. The relay must be served over TLS in production.
2. **The relay operator**: can read metadata, drop or delay messages, and serve
   fake prekey bundles. A fake bundle is detectable through the safety number.
3. **A malicious contact**: can send anything; messages from strangers land in
   requests and can be blocked.
4. **Someone who steals the phone**: the app lock and SQLCipher key protect data
   at rest only while the device is off or the app is locked.

## Deliberate limitations

- No audit has been done. Treat this as beta software.
- The safety number scheme is ours (30 digits), not Signal's 60.
- One device per persona in 0.1.0; keys are shaped so linked devices can be added.
- Skipped message keys are stored and bounded at 1000 per ratchet.
