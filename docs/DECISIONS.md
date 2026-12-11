# Decisions

Every choice made without asking the user, and why. Newest last.

## Product and scope

1. **Name and package.** App name `Nabd` (نبض), Android `app.nabd.messenger`,
   Flutter package `nabd`. No WhatsApp or Meta names, icons or assets anywhere.
2. **License Apache-2.0.** No copyleft crypto library is used: `cryptography`
   (Apache-2.0), `crypto` (BSD-3), SQLCipher via `sqflite_sqlcipher` (BSD-style).
   Apache-2.0 keeps the relay easy to embed. See `THIRD_PARTY_LICENSES.md`.
3. **Default relay `https://relay.nabd.chat`.** A placeholder host; the app works
   with any relay and Settings offers to change it first. Nothing depends on that
   domain existing.
4. **Arabic first.** The app's first user writes Darija; the default locale is
   Arabic, English is the fallback, French is complete.

## Cryptography

5. **Two keys per persona instead of XEdDSA.** An Ed25519 key for authentication
   and signatures, an X25519 key for Diffie-Hellman, both derived from the master
   seed through separate HKDF labels (`persona/<n>/ed25519`, `persona/<n>/x25519`).
   Signal uses one key for both via XEdDSA; separate keys give the same properties
   without implementing XEdDSA ourselves.
6. **Double Ratchet and X3DH implemented from the published specs** on top of
   audited primitives (ChaCha20-Poly1305, HKDF-SHA256, X25519, Ed25519). HKDF is
   checked against the RFC 5869 vectors, Ed25519 against RFC 8032, BIP-39 against
   the reference vectors. Info strings are `nabd/v1/...` (`docs/PROTOCOL.md`).
7. **16-byte master seed, 12 words.** One BIP-39 phrase, exactly 128 bits.
8. **Skipped message keys are bounded** at 1000 per ratchet by default, because
   an unbounded skip is a denial-of-service vector. Configurable per session.
9. **Safety number is 30 digits in 6 groups**, not Signal's 60. Same properties
   (symmetric, changes with either key), cheaper to read aloud.
10. **Blob ids are capabilities.** An authenticated caller who knows a blob id can
    fetch it; only the owner can delete it. Ids are 128-bit random.

## Storage and state

11. **SQLCipher through `sqflite_sqlcipher`, raw SQL, no code generation.** The
    database key is HKDF(master seed, `database-key`). No build_runner step.
12. **Riverpod without code generation.** `Notifier`, `Provider`, plain widgets.
13. **No platform-specific secure storage options**: the default configuration is
    used so the plugin works on every platform without a custom keystore setup.
14. **Hand-written translations** in `lib/core/l10n/strings.dart` instead of ARB
    code generation, so there is no build step for text and every string is
    reviewable in one file.

## Build and CI

15. **Flutter 3.50.2, Go 1.26, minSdk 24.** Pinned in CI.
16. **Debug signing as the fallback.** If no keystore secrets are configured the
    release APK is debug-signed and the release job says so; it never fails.
17. **The relay is tested locally in CI** and the client's end-to-end test runs
    against a real relay process, so "green" means the wire protocol actually
    worked between two identities.
18. **The relay never parses content.** Envelopes and blobs are opaque bytes;
    limits live in the relay's configuration, not in the app.

## Hosting

19. **GitLab is the home of the project**, at
    https://gitlab.com/nabd2/nabd-messenger. The name `nabd` was already taken
    as a group namespace, so the group is `nabd2`. The project and the group are
    both public.
20. **The GitHub Actions workflows under `.github/` are kept for reference but
    are not the pipeline that runs.** `.gitlab-ci.yml` is. It carries the same
    jobs: Go format/vet/test with the race detector, Flutter analyze and tests,
    and the end-to-end test against a real relay process.
21. **The APK job in GitLab CI is manual**, or runs on a `v*` tag, so ordinary
    pushes do not spend CI minutes building APKs. It is debug-signed with a
    throwaway key generated inside the job, exactly like the GitHub release job
    was.
22. **The Docker image job and the unsigned iOS job are not ported yet.** Both
    need more than the free shared runners give (a Docker daemon in the job, and
    macOS). They are listed as next steps in the README rather than half-built.
23. **The Go module path stays `github.com/azdinfahd75-create/nabd-messenger/server`.**
    It is a module identifier, not a fetch URL, and rewriting it would touch
    every import in the relay for no functional gain. The relay is built from
    source in the repository.

24. **GitLab pipelines are blocked on an identity check, and the check has not
    been passed.** The first pipeline (3180877978) failed before it created a
    job, with "Verify your identity to run this pipeline". That page asks for a
    phone number and an SMS code, or a credit card. Neither is the maintainer's
    to give from here, so no pipeline has run on GitLab yet. The configuration
    is committed and passes `ci/lint`; it runs as soon as the owner completes
    that step. Until then, CI on GitLab is UNVERIFIED.
25. **iOS is prepared but not built.** The Xcode project is Flutter's own, with
    the permission strings, bundle id `app.nabd.nabd`, iOS 15 deployment target,
    `ar/en/fr` localisations, local-network permission and an ATS exception for
    local networking only. No iOS binary has been produced: the build host is
    Linux, where `flutter build ios` is not even a subcommand. See docs/IOS.md.
26. **Codemagic's free plan is the chosen macOS host**, because it gives 500
    macOS M2 minutes a month with no card and signs in with GitLab, which is
    where the repository lives. `codemagic.yaml` builds an unsigned iOS app and
    an Android APK. Signing stays with the owner's free Apple ID.
27. **Plain HTTP is allowed on iOS only for local networking.** A public relay
    must be HTTPS. Widening that would weaken every user's transport to suit one
    self-hoster.
28. **Two spare build hosts are prepared but not created.** `codemagic.yaml`
    (500 free macOS minutes a month, no card, GitLab login) for the unsigned iOS
    build, and `bitbucket-pipelines.yml` (50 free Linux minutes a month, no card)
    for an Android APK if GitLab stays blocked. Neither account exists: creating
    an account on a new host is the owner's call, so the files wait for it.
29. **An engine test now covers sending and receiving, not just the crypto.**
    `app/test/messenger/engine_test.dart` builds two real `MessengerService`
    instances on real (in-memory, FFI) databases, talks to a real relay, types a
    message into a chat and asserts it lands on the other device. To make that
    possible on the Dart VM, `NabdDatabase.openInMemory` takes an optional
    `DatabaseFactory`; the app never passes one, so production still goes through
    the SQLCipher plugin.
30. **`insertMessage` no longer writes NULL into `chats.unread`.** It used to
    pass `unread: message.outgoing ? 0 : null`, which violated the NOT NULL
    constraint on every incoming message: receiving a message failed to store at
    all. The column is only touched for outgoing messages, and the increment for
    incoming ones follows.
31. **Each test device gets its own in-memory database.** `sqflite`'s default
    single-instance cache keys on the path, and every in-memory database shares
    the path `:memory:`, so two "devices" in one test process silently became one
    database: the second device found the chat already there and skipped the code
    that creates it. `openInMemory` now opens with `singleInstance: false`, and
    the engine test asserts that each side holds exactly one chat with the same
    id, so the sharing cannot come back unnoticed.
32. **The in-memory test database runs the same `PRAGMA foreign_keys = ON` as
    the real one**, so a test cannot pass with orphan rows that production
    rejects.
33. **Every 1:1 feature is now exercised end to end, not just compiled.**
    `app/test/messenger/features_test.dart` runs reply, reaction, edit, delete,
    typing, read receipt and expiry through two real engines over a real relay,
    and each assertion checks the effect on the other device rather than a return
    value. Features it does not cover stay marked unverified in the table.
34. **A group message from an unknown group creates a group chat on the member,
    not a 1:1 chat.** Before this, `_storeIncoming` always created a `direct`
    chat, so a member saw the group's messages in a private chat with whoever
    wrote first. The group envelope now carries the title (`t`) and the receiver
    records a `groups` row when it does not already have one.
35. **A backup is refused for a different identity.** The file carries the seed
    it was made with; importing it into a device with another identity would
    restore history whose keys no longer match, so `import` compares the seed in
    constant time and throws instead of half-restoring. Settings now has an
    import row next to export.
36. **A place capsule carries coordinates, not a promise.** The sender's fix
    travels in the capsule payload (`plat`/`plon`/`prad` plus a label), and the
    receiving device decides for itself whether it is inside the circle. The
    alternative, asking a server to hold the location, would put the one thing
    the feature is about on someone else's disk. The lock is therefore a display
    lock that trusts the device about where it is: a rooted phone can lie, and
    the honest reading is that this stops a casual reader, not a determined one.
37. **No fix means locked.** `LocationService.current()` returns null for a
    disabled service, a denied permission, a plugin that is not there, or a
    timeout, and `capsuleLocked` treats null as "not here". A location failure
    must never open a capsule, so the safe direction is the only direction.
38. **The radius is fixed at 200 m and the label is the word "Here".** A radius
    slider and a reverse-geocoded street name would both be guesses dressed as
    precision (and reverse geocoding needs a network service or a database the
    app does not ship). 200 m is roughly a city block: close enough to mean "this
    place", wide enough that GPS noise on a phone does not keep a capsule shut.
    `Place.fromCapsule` keeps reading a stored radius, so a future slider needs no
    migration.
39. **Tone Guard is a rule list, and the app says so.** A real on-device
    classifier means a model download, a licence question and a size cost for a
    feature that only has to catch the message someone writes in the first angry
    minute. A short insult list in the three languages the app speaks, a shouting
    check, piled punctuation and the "you always / you never" shape does that,
    and it can be read and argued with in one file. The settings row says "a
    short rule list, not an AI" so nobody is told it understands them.
40. **The 30-second hold lives in the outbox, not in a timer.** A `Timer` in the
    chat screen would die with the screen and silently drop the message; the
    outbox already has `next_attempt_at` and a flush loop that skips rows that are
    not due, so a held message is a normal row with a future time. Cancel deletes
    that row and the message, so a called-back send leaves nothing behind on
    either device, which a test proves through the relay.
41. **Soften never sends.** It returns a string and the composer puts it in the
    message box. A rewrite the app decided on is a suggestion; sending it without
    the person reading it would put words in their mouth, which is exactly the
    failure the feature exists to prevent.
42. **Plugin attach is wrapped in catch(Throwable), not catch(Exception).**
    `GeneratedPluginRegistrant.registerWith` catches Exception, so a plugin that
    throws an Error takes the whole process down before Dart runs, which is
    indistinguishable from a silent crash. `MainActivity.configureFlutterEngine`
    now wraps the super call, records the throwable's class, message and stack,
    and lets the app start with that plugin missing instead of not starting at
    all. The trade-off is real and stated: a feature can be quietly absent, which
    is why the throwable is written to Downloads and repeated into the startup
    log rather than swallowed. `GeneratedPluginRegistrant.java` is never edited;
    the tool regenerates it.
43. **The failure log goes where a file manager can reach it.** The old report
    went to the app cache, which Android 11+ hides from every file manager, so
    the one file that explained a crash was the one file the user could not send.
    Our own MethodChannel writes it into MediaStore Downloads (no permission
    needed for a file the app owns on Android 10+) and replaces the earlier copy
    instead of piling up `(1)`, `(2)`. On Android 9 and older, where there is no
    scoped Downloads entry, it falls back to the app's external files directory.
    The failure screen also has a "Save the log to Downloads" button that reports
    where the file landed, or says plainly that it could not write.
44. **A photo status is a status with a sealed blob, not a new payload kind.**
    `postStatus` already took a kind and a media map, so a photo is
    `kind=image` plus the same `{blob, key, nonce, mime, name, size}` shape an
    attachment uses. That kept the wire format unchanged (an older build still
    receives the status, it just shows the file name), and it means the relay
    holds one kind of object for both features.
45. **The picker compresses, not the app.** `file_picker` takes a
    `compressionQuality`, which asks the platform's own image pipeline to shrink
    the picture before it is read. That is one line instead of an image codec
    dependency, and it does the compression on the device where the brief asked
    for it. 70 keeps a phone photo at a few hundred kilobytes with no visible
    loss at status size.
46. **Mesh mode stops at the queue, and says so.** The store-carry-forward rules
    (hop limit, TTL, dedupe, refusing a stranger's malformed bundle) are real,
    persisted in the encrypted database and covered by 10 tests. The radio is
    not built. A queue with no transport delivers nothing, so the feature row
    stays Not done; shipping an unproven Nearby/BLE plugin would add exactly the
    kind of attach-time risk that the launch work exists to remove.
47. **The schema version moved to 2 for one table.** `mesh_bundles` arrives with
    an explicit migration from version 1 rather than a wipe, because an app that
    asks someone to start over to gain a table is not an app that respects their
    history. The migration is one CREATE TABLE plus two indexes.
48. **No calls.** Signalling already exists in the protocol, but a WebRTC client
    needs a plugin, a TURN fallback and a device to hear anything through. It
    stays Not done, with the requirement written down, rather than a screen that
    opens a call that cannot connect.
49. **The first message is signed by the identity it names.** The initial
    message of a session was authenticated only by the ratchet that followed it,
    which left the routing fields (`from`, `chat`, `ad`) as an unsigned claim
    that the relay could rewrite. Now every `t: "i"` envelope carries an Ed25519
    signature over `nabd-init-v1`, the routing fields and the key material, and
    a receiver refuses an init whose signature, associated data, relay-stamped
    sender or `(from, dhi, ek)` history does not check out. A captured init
    cannot be replayed to reset a live session, because the fingerprint is kept
    in the encrypted database.
50. **A prekey bundle is bound to the identity it names.** `identity_key` was
    the name of the key, not the key: the X25519 identity inside the bundle had
    no signature, so a relay could pair a real name with its own DH key and read
    what it delivered. The bundle now carries `dhi_sig` over `dh_identity ||
    spk`, and `x3dhInitiate` takes the identity it means to reach and rejects
    any bundle that names another one. Both are covered by
    `app/test/crypto/init_auth_test.dart` (11 cases: a real init opens, and ten
    ways of faking one do not).
51. **A message that cannot be read is kept, not dropped.** Polling used to
    acknowledge every envelope whatever happened to it, so an undecryptable
    message vanished with one line in the log. Now the ack comes only after the
    message is stored: a failure that could be temporary (no session yet, a
    database that was busy) leaves the envelope on the relay for the next poll,
    three polls in a row at most; a failure that can never clear (malformed,
    unsigned, wrongly signed, replayed) parks the ciphertext at once; and a
    message that opened but whose routing threw parks its plaintext, because the
    ratchet has already moved and the bytes can no longer be replayed. The
    parked rows live in the encrypted database with their reason, and Settings
    shows how many there are with one button to file them again. The schema
    moves to 3 for the two tables, with a migration, not a wipe.
52. **A payload cannot choose a conversation it does not belong to.** The chat
    id travels inside the sealed payload, which is right, because the relay must
    not see it; but nothing checked that the sender had any business in that
    chat, so a payload could file a message into somebody else's conversation
    and an edit, a delete, a reaction or a receipt could reach a message its
    sender never wrote. Now the chat has to be the sender's own direct chat, or
    a group they are a member of; an edit or a delete only lands on their own
    message in that chat, a reaction only on a message in that chat, and a
    receipt only on a message of ours. A chat id nobody has seen yet is still
    accepted, because the sender is the one who named it and it is created for
    that sender alone.
53. **A message is named by what it says, not by its bytes.** Repeat detection
    hashed the sealed envelope as it arrived, so the same message re-encoded
    with its JSON keys in another order looked new, went to the ratchet, failed
    there, and surfaced as an unreadable message; for a first message it also
    meant a re-serialised replay only met the session check. The name is now
    built from the fields that identify the message: sender, ratchet key,
    counter and nonce, and for an init the sender's DH and ephemeral keys. One
    name, used by polling and by the session layer.
54. **One one-time prekey, one fetcher.** Both relays served a bundle whole to
    everyone, so the ten one-time prekeys in it were shared by everybody who
    fetched it: two people starting a conversation at the same moment used the
    same one, and a single client could drain the set by asking ten times. The
    fetch now takes one prekey and removes it, as a compare-and-swap on the
    stored bundle so two concurrent fetches cannot both take it, and a drained
    bundle is still served, because a session can start without a one-time
    prekey. The cost is that the relay must be asked again for more, so the
    client republishes every thirty minutes while it polls; a prekey the relay
    dropped without anybody using it can come back in that republish, which is
    the price of not tracking who was given what.
55. **A receipt is about the other side's message.** `markRead` queued a
    receipt naming the newest message in the chat, which is often our own, so a
    peer was told to mark a message of theirs read on our word. It names the
    newest message from the peer, and sends nothing when there is none.
56. **A backup passphrase is stretched with Argon2id, not HKDF.** HKDF is a
    key derivation function, not a password hash: it is fast by design, so a
    copied backup file could be attacked at the speed of the hardware. Backups
    are version 2 and use Argon2id (RFC 9106) at 64 MiB, three passes, one lane,
    implemented in `lib/core/crypto/argon2.dart` and checked against the RFC's
    own test vector rather than taken from a package. Version 1 files still
    import, and their stated cost is clamped, because a file is not a
    trustworthy place to ask a phone for an unbounded amount of work.
57. **A ratchet never moves on a message it could not verify.** Both chains
    advanced before the authentication tag was checked: the group chain advanced
    its sending key after the await, which let two overlapping sends reuse a key
    and a nonce, and both ratchets walked forward on a forged header, which
    could desync a session with no key at all. Sending now advances before the
    encryption, and receiving does all of its walking on a copy that replaces
    the session only once the tag verifies.
58. **Signatures carry the purpose they were made for.** A login signature and a
    signed prekey were both a bare signature by the identity key over thirty-two
    bytes, so a captured login could be replayed as a prekey and a relay could
    hand out a bundle the identity never vouched for. Both now cover a version
    prefix and the thing they sign. The relays accept the bare forms for one
    release, because an installed app cannot re-sign what it already sent.

59. **A guessed PIN costs time.** The app lock took guesses as fast as a finger
    could tap. Five wrong PINs are free, then the lock refuses for thirty
    seconds, doubling to fifteen minutes and staying there; the count and the
    lockout time are in secure storage, so closing the app is not a reset, and a
    correct PIN clears them. The wait is inside the app, which is worth saying
    plainly: somebody who copies the encrypted database and attacks it elsewhere
    is slowed only by the PIN hash, which is what the Argon2id work on backups
    is for.
60. **A decoy space gets its own group keys and check-ins.** Sender keys and
    check-ins were stored per device, not per persona, so the decoy space could
    read the real one's group chains and check-ins. Schema 4 puts the persona in
    both tables, existing rows going to persona 0, the persona in use when they
    were written.
61. **The session decides which chat a message belongs to.** The chat id inside
    a payload used to override the one the session opened, so a peer could file a
    message into a different conversation they were part of. A payload may name
    another chat only to name the group its own group message or sender key
    belongs to, and then only a group this device has and the sender is in.
62. **A group is not created by whoever writes into it, and a sender key comes
    only from a member.** A distribution for a group this device already has is
    taken only from a member; one for a group it has not got is the way a member
    is told the group exists, so it is taken only from somebody already in the
    contacts list and never from a pending request. A distribution that carries
    the chain key already stored, at or behind the iteration already reached, is
    a replay and is dropped, because storing it would throw away every message
    read since. A distribution with a different chain key is a new chain and
    replaces the old one: two chains cannot be ordered against each other.

63. **A queued message leaves on the poll beat.** The outbox was only flushed
    when the user sent something, so a message written while the relay was down
    waited for the next thing they typed. A poll now flushes what is due on the
    same beat, guarded by a count so an idle poll does not read the outbox.
64. **Blocking is decided before the envelope is opened.** The block switch was
    stored and never read. A blocked contact's envelope is now acknowledged
    without being opened or stored, so the relay stops offering it and nothing
    about it reaches the database. Blocking stops what arrives; it does not stop
    what is sent, and the chat screen does not yet say the contact is blocked.
65. **A group action that is not built refuses out loud.** A reaction, an edit, a
    delete for everybody and a typing notice returned quietly in a group while
    the menu offered them. They now throw, the menu leaves them out in a group,
    and the group sends no typing notices. Saying no is the honest version of not
    having the feature.
66. **The Worker enforces the limit it advertises.** `/v1/config` answered
    `rate_per_minute: 240` and nothing counted anything. Requests are now counted
    per identity in fixed one-minute windows in D1, counted and decided in one
    statement with RETURNING so a burst cannot read the same number twice, and
    refused with 429 and `Retry-After`. The auth endpoints get their own smaller
    bucket. Expired rows are swept on about one request in fifty, because a
    Worker has no timer of its own and a cron trigger is not part of what this
    deployment has.

67. **A group message without its key is kept, not acked.** A missing sender key
    returned quietly, which meant the envelope was marked seen and acknowledged,
    so the message was gone and the sender had been told it was sent. It refuses
    now, which parks the payload with its reason; filing the parked messages
    again once the key has arrived reads it.
68. **A call signal is acted on only from the other side of its chat.** The call
    handler was given a payload and nothing else, so the payload's own idea of
    who sent it was all it had. The identity the ratchet authenticated now
    travels with the event, and the controller looks up the chat and ignores the
    signal unless that identity is the chat's peer. A call id is not a password.
69. **A receipt says delivered or read, nothing else.** The state came off the
    wire as whatever string the sender chose. It is one of the two states a
    receipt can name now, and anything else is stored as delivered.

70. **A 401 is a login problem, not a reason to drop a message.** An expired
    session deleted the queued row. The client now logs in again and backs the
    row off, and any failure to seal a message is queued too, so what the user
    typed survives both.
71. **A sealed message is sealed once.** The queued row kept only the payload,
    so each retry sealed it again with a new ratchet counter. The sealed bytes
    are written back before the send.
72. **Deleting a message deletes its picture.** "Delete for everybody" cleared
    the text and left the media cache row and the blob pointer, so the content
    was still on the phone. Both are dropped now. The blob on the relay is left
    to expire: the relay never learns about deletions, and inventing a message to
    tell it would be a protocol change, not a fix.
73. **A rate-limit test only runs where a limit is advertised.** The new live
    test assumed the relay advertises 240 a minute; CI starts the Go relay with
    the limiter turned off, so it skipped nothing and failed. It now skips when
    the relay advertises 0, which is the relay saying it does not limit.
