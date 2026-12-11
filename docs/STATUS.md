# Status

> **Work stopped on 11 December 2026 at his instruction.** He decided to leave
> this app and start something else. Nothing here is release-ready: the list at
> the end of this note is what is still open.
>
> **Proven.** The app ran on his own phone (0.4.2) and a message from a second
> identity arrived and was shown on it, confirmed by him on 11 December 2026.
> The relay is live and does end-to-end encrypted exchange, one-time prekey
> distribution, per-identity rate limiting and expiry sweeps, all proven against
> the deployed Worker. 192 local tests pass and CI is green on `988a355`
> (https://github.com/nabd-build/nabd-messenger/actions/runs/48727219741),
> including the client driven against a relay built on the runner.
>
> **Not proven.** Calls: the emulator run has never handed back a line past
> "identities published their prekey bundles", so no call has been placed
> between two devices. No emulator run has ever produced a screenshot (the
> runner's `screencap` writes 0 bytes), so no L2 row exists and the store
> listings have no screenshots. No group attachment, no mesh radio, no video, no
> iOS build, no cryptographic capsule lock, no account model. Nothing is on a
> store: Uptodown and APKPure both have a draft that will not save without
> screenshots.
>
> **Still open from the reviews.** First pass: minors M2 to M8, M10 and M12
> (skipped-key cap, `pn` malleability, out-of-order group messages, duress
> helpers usable in the decoy space, recovery-phrase loss, the non-cryptographic
> capsule lock). Second pass: M2 to M5, M7, M8, M12 and the Lows L1 to L26.
> Third pass: L28, L29 and L31. Everything marked C, H and N, and M13 to M17, is
> fixed and carries a test. Sender-key rotation is not implemented, so a
> legitimate re-key is refused by the replay rule; the relay never learns about
> deletions, so a deleted picture stays on the relay until it expires; blocking
> stops what arrives, not what is sent.

Levels, exactly one per row. Only the user grants L3.

| Level | Meaning |
| --- | --- |
| L0 | Not built. No button, no stub, nothing shipped that pretends. |
| L1 | Built and tested in code only (unit or relay integration test). Never run on a device. |
| L2 | Runs on an Android emulator in CI, with the run linked. Blocked until CI exists. |
| L3 | Verified on the user's own phone by the user. Only he can grant this. |

One row is L3: the app ran on his own phone (0.4.2) and a message from a second
identity arrived and was shown on it, confirmed by him on 11 December 2026. That
is delivery to a real device and nothing more: the reply in the other direction
was not read, because the client that sent the first message had thrown away its
session key, which is a bug in that test client and not in the app.

Everything else is L1 or below. No emulator run has ever handed back a screen
(L2 needs a capture, not just a live process).

## The fifteen problems

| # | Problem | State | Level | Evidence |
| --- | --- | --- | --- | --- |
| 1 | 0.2.2 crashed at startup, cause unknown | Partial | L1 | Static bisect of the APKs (manifest, native libs, dex) found no difference that explains a launch death; the engine and SQLCipher are byte-identical between the build that launched and the one that did not. What changed instead: a launch that dies now leaves a report. `MainActivity` catches `Throwable` around plugin attach, a native uncaught handler writes `Downloads/nabd-native-crash.txt`, Android's `ApplicationExitInfo` history is read on the next launch, and a launch marker turns the next start into the recovery screen. Commits `4be7900`, `b1c8cd7`, this one. Root cause still open: it needs one logcat or one error file from his phone. |
| 2 | Emulator integration tests on the release build | Open | L0 | Needs CI (problem 15) first. This box has no `/dev/kvm`, 1 vCPU and ~2 GB of RAM, so a local emulator is not realistic. |
| 3 | Calls | Voice built, video not built | L1 | Audio only, over WebRTC with DTLS-SRTP, signalled inside the existing ratchet through the relay: `offer`, `answer`, `ice`, `decline`, `hangup`, one call at a time, 40 s ring timeout, 25 s connect timeout, a row written on both sides afterwards. 15 unit cases (`test/call/`) drive both ends with a fake microphone. The call screen is the same language as the list: ringing, in call with mute and speaker, and an end state that says why. `integration_test/call_test.dart` places a real call between two identities on an emulator, one `NABD-CALL` line per stage in the job log. STUN only, because the free TURN options are gone: `docs/CALLS.md` says which networks that fails on and how to point it at your own coturn. Not proven between two phones, no video, no call while the app is closed. |
| 4 | Mesh mode | Partial | L1 | The store-carry-forward queue is real and tested (hop limit, TTL, dedupe, refusing malformed bundles: 10 cases in `test/mesh/mesh_test.dart`). No radio: no Nearby Connections, no BLE, so a phone cannot hand a bundle to another phone. Marked L1 because a queue is not mesh. |
| 5 | Group attachments | Open | L0 | Not built: attachments are 1:1 only and throw for a group. |
| 6 | Capsules (time lock) | Partial | L1 | A display lock: the bubble hides the body until the time passes, proven through the relay. Not cryptography; the body sits in the local encrypted database. Real drand/tlock is not built. |
| 7 | Status seen-by | Open | L0 | Not built. |
| 8 | Video compression | Open | L0 | Not built. Photos are compressed by the system picker; video is sent as it is. |
| 9 | Tone Guard | Partial | L1 | A rule list (insults in English, French, darija/MSA, blame phrases, shouting, piled punctuation), opt-in, with a real cancellable 30-second outbox hold and a soften suggestion that is never sent on its own. 25 unit cases plus 3 relay cases. No classifier. |
| 10 | Duress PIN | Partial | L1 | A second PIN opens a decoy persona whose chats are separate; the real personas are filtered out of the list. One encrypted database with per-persona keys, not two databases, so the honest limit stands: someone with the real key can read both. No alert to trusted contacts yet. |
| 11 | Place capsules | Partial | L1 | A 200 m circle, coordinates in the payload, distance checked on the receiving device, no fix means locked. A soft lock by construction: the phone reports its own location. |
| 12 | Signing | Partial | L1 | 0.4.0 is the first build signed with the real release key (`CN=Nabd`, SHA-256 `91:CA:59:33...25:B3`), and all three 0.4.0 APKs carry it: apksigner-verified. The switch costs one uninstall, because Android refuses a new signature over the old one. The key is not backed up yet, and CI still has no secret to sign with: `docs/SIGNING.md` carries the fingerprint and the backup list. |
| 13 | iOS | Open | L0 | No macOS build has ever run. Needs a GitHub macOS runner job with `--no-codesign`. |
| 14 | Real server (push, rate limits, math) | Partial | L1 | A Cloudflare Worker relay is live and every relay test runs against it: blobs, envelopes, auth. It is still polled by the app, not pushed over WebSocket; rate limits are per-identity token buckets in the Worker. `docs/WORKER.md` documents it. No load test yet. |
| 15 | CI | Partial | L2 | Live on GitHub: https://github.com/nabd-build/nabd-messenger. First green run 48644928558 on commit 5d23117, all three jobs: Go relay (gofmt, vet, test -race), Flutter app (analyze --fatal-infos, test with coverage), and the client driven end to end against a relay built and started on the runner. The full-history secret scan is clean (gitleaks 8.28.0 over 58 commits, plus a check that the GitLab and Cloudflare tokens never appear in the history), so the blocker for going public is cleared. Not yet L3: the emulator job has not run, and the release job has not produced a signed artifact on a runner. |

## Fixed after the second review

| # | Defect | Level | Evidence |
| --- | --- | --- | --- |
| N1 | The group chain advanced its sending key after the await, so two overlapping sends sealed with the same key and nonce, and a forged group message advanced the receiving chain before the tag was checked. | L1 | The sending chain advances before the encryption, and decryption walks forward on a copy that is kept only when the tag verifies. 2 cases in `app/test/crypto/ratchet_commit_test.dart`. |
| N2 | The Double Ratchet deleted a skipped key and ran the DH ratchet before the tag verified, so a forged header could desync a live session with no key at all. | L1 | Decryption runs on a copy of the whole session and commits it only after the tag verifies; a skipped key is spent only once its message opens. 2 cases in the same file. |
| N5 | A login signature and a prekey signature were both a bare signature by the same key over 32 bytes, so one could be replayed as the other. | L1 | The login covers `nabd-auth-v1` and the nonce; the signed prekey covers `nabd-spk-v1` and the key. Both relays accept the prefixed form and the bare one for one release, so an installed 0.5.0 app keeps working. |
| N3 | The app lock took unlimited PIN guesses, so a four-digit PIN could be tried until it opened. | L1 | Five wrong PINs are free, then the lock refuses for thirty seconds, doubling to fifteen minutes and staying there. The count and the lockout time live in secure storage, so closing the app does not reset them, and a correct PIN (real or duress) clears them. The lock screen shows the countdown and the pad stops taking digits. 3 cases in `app/test/safety/pin_backoff_test.dart`. Honest limit: the wait is inside the app, so an attacker who copies the encrypted database file and attacks it elsewhere is not slowed by it, only by the PIN hash (S4's Argon2id covers backups). |
| N4 | Group data and check-in rows were not scoped by persona, so a decoy space could show real data. | L1 | Schema 4: `sender_keys` carries `persona_index` in its primary key (table recreated in the migration, existing rows mapped to persona 0) and `checkins` gained the column. Every read and write of a sender key or a check-in now takes the persona, and the decoy persona has its own. The whole suite runs on the new schema. |
| N6 | The wake-up socket carried its token in the query string, and the app lock opened without a PIN when its key was missing. | L1 | The token travels in an Authorization header; the lock now stays shut and says why instead of opening. |

## Fixed after the third review

| # | Defect | Level | Evidence |
| --- | --- | --- | --- |
| P1 | A sender-key distribution was stored with no membership check, and a group message from a stranger created a chat row on the fly, so anybody with a session could put a group in the chat list. | L1 | A distribution for a group this device has is taken only from a member, and one for a group it has not got is taken only from somebody already in the contacts list, never from a pending request. No group is invented when a group message arrives: the group has to be here already. 3 cases in `app/test/messenger/incoming_scope_test.dart`. |
| P2 | A sender-key distribution overwrote the chain with no iteration check, so a replayed old distribution reset the chain. | L1 | A distribution carrying the chain key already stored, at or behind the iteration already reached, is dropped. A different chain key is a new chain and replaces the old one, because two chains cannot be ordered against each other. 1 case in the same file. |
| P3 | Receipts, reactions, edits and deletes could reach a message id outside the sender's chat. | L1 | Closed by S2 at `a42ed89`, before this review: a receipt only lands on a message of ours in the sender's chat, an edit or delete only on their own message in it, a reaction only on a message in it. 7 cases in `app/test/messenger/route_test.dart`. |
| P4 | `payload['c']` overrode the chat the session opened, so a peer could address a message into another existing chat. | L1 | The session decides the chat. A payload may name another chat only to name the group its own group message or sender key belongs to, and only a group this device has and the sender is in. 2 cases in `incoming_scope_test.dart`. |

| S3 | The outbox only left the phone when the user sent something, so a message written while the relay was unreachable sat there. | L1 | A poll now flushes whatever is due on the same beat, so a queued message goes out within one poll interval of the relay coming back. 1 case in `app/test/messenger/poll_guard_test.dart`. |
| S5 | The block switch was stored and never read, so blocking a contact did nothing. | L1 | A blocked contact's envelopes are acknowledged without being opened or stored, checked before the envelope is read. Honest limit: the composer is still there in a blocked chat, so blocking stops what arrives and does not stop what is sent; the screen does not yet say the contact is blocked. 2 cases in the same file. |
| S6 | A reaction, an edit, a delete for everybody and a typing notice returned quietly in a group, while the message menu showed all four. | L1 | The four refuse with an error instead of doing nothing, the message menu no longer offers them in a group, and a group chat sends no typing notices. 4 cases in `app/test/messenger/group_noops_test.dart`. |
| S7 | The Worker answered `rate_per_minute: 240` in `/v1/config` and enforced nothing, and nothing ever deleted expired rows. | L1 | The Worker now counts requests per identity in a fixed one-minute window in D1 and refuses with 429 and `Retry-After` once the advertised number is passed, with the counting and the decision in one statement so a burst cannot slip past it; the auth endpoints have their own 30-a-minute bucket. Expired envelopes, blobs, challenges, sessions and old counters are deleted by a sweep that runs on about one request in fifty. Proven against the live Worker: 480 concurrent requests from one identity got a mix of 200 and 429 and a fresh identity was still served (`app/test/integration/rate_limit_test.dart`), and an envelope inserted into D1 already expired was gone after 300 requests. |

| H5/H8 | A message that could not be filed, and a group message that arrived before its sender key, were acknowledged and lost while the sender saw "sent". | L1 | H5 was closed with S1 at `f8a1b79`: the ack comes only after the message is stored, a failure that can clear leaves the envelope on the relay, and one that cannot parks its ciphertext. H8 was still open until now: a missing sender key returned quietly, so the envelope was acked. It refuses instead, so the payload is parked with its reason and filing parked messages again reads it once the key has arrived. 1 case in `app/test/messenger/incoming_scope_test.dart`. |
| H9 | Call signals dropped the authenticated sender, so the call handler could not tell who was calling. | L1 | `CallEvent` carries the identity the ratchet authenticated, and the call controller looks up the chat and acts only when that identity is the other side of it. A call id is not a password. 1 case in `app/test/call/call_controller_test.dart`. |
| M13 | A receipt could name any state it liked. | L1 | The membership half was closed with P4 at `bbb421c`, since the chat is now the one the session opened. The status is now only `delivered` or `read`; anything else is stored as `delivered`. 1 case in `app/test/messenger/route_test.dart`. |

| M14 | An expired session deleted the queued message instead of logging in again. | L1 | A 401 now renews the session and backs the row off, so the message goes out on the next pass instead of being thrown away. |
| M15 | Only a relay error was queued; any other failure to seal a message dropped it. | L1 | Every failure is queued now, so a message the user typed is not lost because the session could not be built on the first try. |
| M16 | A message that failed to send was sealed again on each retry, spending a new ratchet counter every time. | L1 | The sealed bytes are written back to the queued row before the send, so a retry sends the same envelope. |
| M17 | "Delete for everybody" left the picture or voice note on the phone. | L1 | Deleting also forgets the message's media: the cached blob row and the pointer to it. Honest limit: the blob on the relay is left to expire, because a relay that never learned the message was deleted cannot be told without a new protocol message. |
| L30 | A message of an unknown kind was acknowledged and dropped. | L1 | It is refused and parked with its kind, so a version that understands it can read it. |

## Fixed after the first external review

| # | Defect | Level | Evidence |
| --- | --- | --- | --- |
| C1 | An unsigned initial message could be replayed or re-addressed by the relay to reset a session or impersonate a sender. | L1 | The init is now Ed25519-signed over its routing fields and key material, and the receiver checks the signature, the associated data, the relay-stamped sender and a stored `(from, dhi, ek)` fingerprint. 7 attack cases in `app/test/crypto/init_auth_test.dart`. |
| C2 | A prekey bundle was not bound to the identity it named. | L1 | `dhi_sig` covers `dh_identity \|\| spk`, and key agreement refuses a bundle for another identity. 4 cases in the same file. |
| S4 | A backup passphrase was stretched with HKDF, which is fast and therefore cheap to attack offline. | L1 | Backups are version 2 and use Argon2id at 64 MiB, 3 passes, one lane, written here and checked against the RFC 9106 test vector. Version 1 files still open, and their parameters are read back from the file within bounds so a hostile file cannot demand unbounded work. `app/test/crypto/argon2_test.dart` (5 cases) and `app/test/sync/backup_test.dart`. |
| S8 | The relay served the same one-time prekeys to every fetcher, so two people writing at the same moment shared one and anybody could drain the set. | L1 | `GET /v1/keys/{identity}` now hands out at most one one-time prekey and removes it, with a compare-and-swap so two concurrent fetches cannot take the same key, in both relay implementations. The client republishes its bundle every 30 minutes while it polls, so the set refills. Deployed to the live Worker and proven against it: 13 fetches of one bundle returned each of the 10 prekeys once, then an empty list, and the bundle still served. `app/test/integration/opk_test.dart`, plus a Go case. |
| S9 | Repeat detection hashed the transport bytes, so the same message re-encoded was treated as new. | L1 | Envelopes are named by what they say (sender, ratchet key, counter, nonce, and for an init the sender's DH and ephemeral keys), so a re-serialised copy is recognised and acked quietly instead of failing in the ratchet. One case in `app/test/messenger/park_test.dart`. |
| S2b | A read receipt named our own newest message instead of the peer's, so it asked the other side to mark a message of theirs read on our word. | L1 | Found while fixing S2, which refuses a receipt for a message that is not ours. `markRead` now names the newest message from the peer. The live-relay feature test asserts the message Alice sent is the one that turns read. |
| S2 | A payload named its own chat, and an edit, a delete, a reaction or a receipt could reach a message its sender had no claim on. | L1 | The chat id inside a payload has to be a chat the sender belongs to (their own direct chat, or a group they are a member of); an edit or a delete only lands on their own message in that chat; a reaction only on a message in that chat; a receipt only on one of ours. 7 cases in `app/test/messenger/route_test.dart`. |
| S1 | A message that failed to open was acknowledged and dropped, so a lost message was silent. | L1 | Nothing is acked before it is stored. A failure that could clear is retried for three polls and stays on the relay; one that cannot is parked in the encrypted database with its reason, and one that opened but could not be filed keeps its plaintext for a later retry. Settings shows the count with a retry button. 5 cases in `app/test/messenger/park_test.dart`. |

## Changed in 0.5.0

| Change | Level | Evidence |
| --- | --- | --- |
| The shipped default relay answers | L1 | The default is `https://nabd-relay.03pu17.workers.dev`, which answers `/v1/healthz` with `protocol 1` and `db ok`. 0.4.2 shipped `https://relay.nabd.chat`, which does not resolve: that is why a fresh install could not send anything. L3 only when a fresh install with nobody typing an address reaches a phone. |
| The relay check says what happened | L1 | `test/net/relay_probe_test.dart`: healthy, wrong protocol, HTTP 503, unhealthy relay, a name that does not resolve, and an address with no server in it, each with its own answer. The screen shows that answer instead of "could not reach that relay". |
| A duplicate envelope is dropped, not reported | L1 | `pollOnce` hashes the sealed bytes and acks a repeat before decryption. Proven in a harness with the app's own crypto: the second copy raises `SecretBoxAuthenticationError`, which the app turned into a visible "could not read a message" error. Two byte-identical envelopes reached the relay under different ids on 11 December; the cause of the double post is not settled. |

## The look he chose

On 11 December he sent a reference screen and asked for the chats list in that
language. It is built (L1: rendered from the real widgets in a golden capture,
never yet run on a phone) and nothing in it pretends.

- Warm cream ground (`#F6F3EC`), the app's teal seed, and the Arabic face the
  app now bundles (Noto Kufi Arabic, SIL OFL 1.1, attribution in
  `THIRD_PARTY_LICENSES.md`), so the screen looks the same on every phone.
- Header: the نبض wordmark with a drawn heartbeat, then search and one overflow
  menu. Chips: personas, because the app really has several identities and no
  chat folders. Pill: the relay's real state, and nothing else.
- Rows: tinted round avatar, name, the newest message, and on the other side the
  day or time with a filled count when unread. A locked capsule reads as a
  capsule with its opening time, a voice note as a voice note with its length,
  your own last message carries one tick or two.
- Bottom bar: chats, status, settings.

Left out on purpose, because drawing them would be a lie:

| In the reference | Why it is not here |
| --- | --- |
| Calls tab | Calls are L0. No WebRTC, no signalling UI, nothing behind the tab. |
| Mesh message row ("mesh via the road, two hops") | Mesh is a store-and-forward queue with no radio. No phone can hand a bundle to another phone yet, so a row claiming it crossed by mesh would be fiction. |
| "3 devices nearby" in the connection pill | The app knows whether the relay answers. It does not know how many of your devices are online. |
| Contact-group chips (family, work, friends) | The app has no chat folders. The chips are personas, which it does have. |

## Self test (one phone, nobody else)

Settings > Self test runs one message through this phone: two identities derived
on the device, the X3DH handshake, the double ratchet, an envelope to the real
relay and back, and a throwaway encrypted database written and read back. Each
stage reports pass, fail or skipped with a reason. With no connection the local
stages still pass and the network stages say they were skipped.

Level L1: built, unit-tested, and compiled into 0.4.0, never run on a phone. It
becomes L3 only when the user runs it himself. It proves one phone can complete
the whole path; it does not prove delivery between two real phones.

## What is proven, and how

Every "proven" claim below means: a test drives the real code path, and where it
crosses the network it goes through the live Worker relay.

- Identity, keys, add-contact, 1:1 text, groups, attachments, voice notes,
  reply/reaction/edit/delete/typing/receipts/expiry, search, backup: relay tests.
- Capsules (time and place), photo statuses, Tone Guard's hold: relay tests.
- Duress space selection, capsule arithmetic, tone rules, mesh queue rules,
  startup log and recovery screen: unit and widget tests.

The full suite: `cd app && flutter test --dart-define=NABD_TEST_RELAY=https://nabd-relay.03pu17.workers.dev`.

## Not proven, and not claimed

Almost anything on a phone. The Downloads log write, the native crash handler,
the `ApplicationExitInfo` read, screenshot blocking, notifications and every
Settings screen have only been compiled and unit-tested where they can be. The
one exception is stated above: 0.4.2 ran on his phone and showed a message that
arrived from a second identity.
