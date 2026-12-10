# Nabd relay protocol, version 1

Any server that implements this contract can serve the app. The reference
implementation is `server/` (Go, one binary, SQLite).

## Identity

An identity is a **base64url Ed25519 public key** (32 bytes, no padding). There
are no usernames, phone numbers or emails. The same key signs the relay login.

## Authentication

1. `POST /v1/auth/challenge` `{"identity":"<b64url>"}` returns
   `{"nonce":"<b64url>","expires_at":<unix>}`. Nonces are single use, 2 minutes.
2. Sign the **ASCII bytes of the nonce** with the identity key.
3. `POST /v1/auth/session`
   `{"identity":...,"nonce":...,"signature":"<b64url sig>"}` returns
   `{"token":"<opaque>","identity":...,"expires_at":<unix>}`.
4. Send `Authorization: Bearer <token>` on every authenticated call. Tokens are
   stored hashed; revoke with `DELETE /v1/auth/session`.

## Prekeys

- `PUT /v1/keys` (auth) with the bundle JSON as the body. Stored opaquely.
- `GET /v1/keys/{identity}` returns the bundle (public key material).

Bundle shape (the relay does not interpret it):

```json
{
  "identity_key": "<b64url Ed25519>",
  "dh_identity": "<b64url X25519>",
  "spk_id": 1,
  "spk": "<b64url X25519>",
  "spk_sig": "<b64url Ed25519 signature over spk>",
  "opks": [{"id": 1, "pub": "<b64url X25519>"}],
  "persona": 0,
  "updated_at": 1765368000
}
```

## Envelopes (offline delivery)

- `POST /v1/envelopes` (auth)
  `{"to":"<identity>","id":"<client id>","ciphertext":"<b64url>","ttl_seconds":?}`
  returns `201 {"id":...,"expires_at":...}`. The id is idempotent: a retry with
  the same id does not duplicate. `507` when the recipient's mailbox is full.
- `GET /v1/envelopes?limit=100` (auth) returns
  `{"count":n,"envelopes":[{id,from,ciphertext,created_at,expires_at}]}`.
  Listing does **not** delete.
- `POST /v1/envelopes/ack` (auth) `{"ids":[...]}` returns `{"deleted":n}`. The
  client acks only after it has stored and decrypted the message.
- Expired envelopes are never delivered and are purged on a timer.

## Blobs (attachments)

- `POST /v1/blobs?id=<optional>` (auth, `application/octet-stream`) returns
  `201 {"id","size","expires_at"}`.
- `GET /v1/blobs/{id}` (auth) returns the bytes. The id is the capability.
- `DELETE /v1/blobs/{id}` (auth, owner only) returns `204`.

Attachments are sealed on the device (ChaCha20-Poly1305) before upload; the relay
stores ciphertext only.

## Wake-ups

`GET /v1/ws?token=<token>` upgrades to a WebSocket. The relay sends
`{"type":"wake","pending":n,"ts":...}` on connect and whenever a new envelope
arrives. **It never contains a sender, a chat or a body.**

## Message format inside an envelope

The envelope ciphertext is a JSON object sealed by the Double Ratchet:

```json
{
  "v": 1, "t": "i", "from": "...", "to": "...", "chat": "...",
  "ad": "<b64url associated data>",
  "r": {"header": {"dh": "...", "pn": 0, "n": 0}, "nonce": "...", "ct": "..."},
  "dhi": "<init only>", "ek": "<init only>", "spk": 1, "opk": 7
}
```

`t` is `i` for an X3DH initial message and `m` for a ratcheted message. The
associated data is `x3dhAssociatedData(identityA, identityB)`: both Ed25519
identity keys in lexicographic order, concatenated.

Plaintext payloads are JSON with `k` (kind): `text`, `media`, `reaction`, `edit`,
`delete`, `receipt`, `typing`, `ske` (sender key), `group`, `call`, `capsule`,
`checkin`, `location`, `presence`. Every stored payload also carries `c` (chat
id) and `i` (message id) so the outer routing fields cannot be swapped.

### Capsule payload

```
{"k": "capsule", "c": "<chat>", "i": "<id>", "mode": "time|place|both",
 "b": "<body>", "at": <unlock at, seconds>, "place": "<label>",
 "plat": <lat>, "plon": <lon>, "prad": <radius in metres>}
```

`at` is sent for `time` and `both`; the three place keys are sent for `place` and
`both`. The coordinates are the circle the receiving device checks itself
against: a receiver with no fix, or outside the circle, keeps the capsule shut.

## KDF labels

| Use | Info string |
| --- | --- |
| HKDF persona keys | `nabd/v1/persona/<n>/ed25519`, `.../x25519` |
| Database key | `nabd/v1/database-key` |
| X3DH | `nabd/v1/x3dh` |
| Ratchet root | `nabd/v1/ratchet-root` |
| Message key | `nabd/v1/message-key` |
| Group message key | `nabd/v1/group-message-key` |
| Backup key | `nabd/v1/backup-key` |

## Errors

`{"error":{"code":"...","message":"..."}}` with `400`, `401`, `404`, `413`,
`429` (with `Retry-After`) or `507`.
