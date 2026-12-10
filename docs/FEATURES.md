# Feature table

Legend: **Working** = a test or a real run proves it. **Built, unverified** =
code is complete but has not been run on a device. **Partial** = some of it
works. **Not done** = not implemented; tracked in an issue.

## Core messenger

| Feature | State | Notes |
| --- | --- | --- |
| 1:1 text chat | Working below the UI | `app/test/messenger/engine_test.dart` drives two real `MessengerService` instances over a real relay: the message leaves the outbox, arrives, and is stored on the other device. The screen that types it has still never run on a device. |
| Group chat | Partial | Delivery proven for three members in `group_test.dart`. The app can now create a group (name it, tick contacts, sender key handed out before the first message) and send into it. The screen itself has not run on a device. |
| Reactions | Working below the UI | `features_test.dart`: bob reacts, alice polls, the reaction is on her message with his identity |
| Replies | Working below the UI | `features_test.dart`: the reply arrives pointing at the message it answers |
| Forward | Working below the UI | `forwardMessage` keeps the body and, for media, the same sealed blob; the copy is a new message with its own id. Long-press, Forward, pick a chat. Proven in `engine_test.dart`; the dialog has not run on a device. |
| Edit / delete for everyone | Working below the UI | `features_test.dart`: the edit and the delete both land on the other device |
| Delivery / read ticks | Partial | Read receipts proven end to end in `features_test.dart`; delivery ticks are not separately tested |
| Typing indicator | Working below the UI | `features_test.dart`: the signal arrives, is never stored |
| Photos, videos, files | Working below the UI | `attachment_test.dart` sends 64 KiB through the real relay: sealed on the sender, uploaded as an opaque blob, downloaded and decrypted byte-identical on the other device. The composer has an attach button (file_picker) that picks a photo, video or file and sends it; a received photo renders as an inline thumbnail, decrypted on demand and held only in memory (no plaintext on disk). Neither the picker nor the bubble has run on a device. |
| Voice notes | Built, unverified | Tap the microphone in a 1:1 composer to record, tap again to send. The note is sealed like any other attachment and the length travels in the media map, so the bubble shows a play button and "0:04" on both sides; proven end to end through the live Worker relay in `attachment_test.dart` (a voice note arrives with its `duration_ms` and the audio bytes come back identical). Recorder is `record` 7.2.0, playback is `just_audio` 0.10.6, and both objects are created lazily the first time a note is recorded or played, never at startup, with every platform call wrapped. UNVERIFIED: no device has run the recorder or the player, so the microphone permission dialog, the codec and the bubble have never been seen. |
| Link previews | Not done | must be generated on the sender's device |
| Polls, stickers | Not done | |
| Status (24 h) | Partial | Text and photo statuses, both delivered to every contact and gone after 24 hours. A photo is picked through the system picker with on-device compression (quality 70), sealed with a fresh key, uploaded as a blob, and the status carries that key, so the relay only ever holds ciphertext; the list decrypts it on the receiving device and shows a thumbnail, with a broken-image icon instead of a spinner if it cannot. An optional caption travels with the photo. Proven in `status_test.dart` through the real relay: the receiver's row is `kind=image` with the caption and the media keys, and the picture comes back byte-identical after decrypting the blob. Not built: a full-screen viewer with progress bars and a seen-by list, and replying to a status. Not run on a device. |
| 1:1 voice/video calls | Not done | issue #8 (needs `flutter_webrtc`) |
| Search across conversations | Working below the UI | FTS5 prefix search over this persona only, tested in `test/db/search_test.dart`; the screen has not run on a device |
| Mute / archive / pin / star | Partial | columns and star action exist; mute/pin UI is minimal |
| Disappearing messages | Partial | The expiry column and purge are proven in `features_test.dart`; the per-chat timer has no UI to set it yet |
| App lock | Working | PIN, salted hash in secure storage |
| Screenshot blocking | Built, unverified | Android `FLAG_SECURE` is set in `MainActivity.onCreate` before the first frame, which also blanks the recent-apps thumbnail, and `ScreenSecurity.enable()` re-applies it through a small channel at startup. iOS has no equivalent wired yet and reports false. UNVERIFIED: no Android build could be produced from here, so the flag has not been seen working on a device. |
| Content-free notifications | Built, unverified | `lib/core/notify/notifier.dart` shows "Nabd / New message" and nothing else: no sender, no text, marked `NotificationVisibility.secret` so the lock screen hides it. The quiet-hours ladder decides whether it appears at all, and it is wired to arriving messages in the app controller. The plugin is pinned to the 19.x line, which builds against the Flutter default compileSdk; the Android side needs core library desugaring, which `app/build.gradle.kts` now enables. UNVERIFIED: no build could be produced here, so no notification has been seen on a device. |
| Block / report | Partial | block column + flag; no report flow |
| Message requests | Working | first contact from a stranger lands in requests |

## Signature features

| Feature | State | Notes |
| --- | --- | --- |
| A. Personas | Working | unlimited, derived per index, own keys, own relay URL |
| B. Mesh mode | Not done | issue #9 |
| C. Capsules (time/place/both-online) | Partial | Time capsules work end to end: the lock button in a 1:1 composer sends the typed text as a capsule with a 1 h / 24 h / 7 d / 30 d unlock, the bubble shows a countdown instead of the text on both devices, and it turns readable when the time passes. Place capsules are built: the composer offers "unlock when I am here" (a 200 m circle around the current fix, label "Here") and "after 24 h, and only when I am here", the coordinates travel in the capsule payload, and the receiving device decides for itself whether it is inside the circle with the haversine distance in `place.dart`. No fix, location off, or permission denied all leave the capsule locked. Proven in `capsule_test.dart` through the real relay (the circle survives the wire) and in `test/safety/place_test.dart` (distance, inside/outside, mode matrix). The body is still in the local encrypted database while it is locked: this is a display lock, not time-lock encryption (drand/tlock is the upgrade path), and a place lock is only as strong as the device's honesty about where it is. Group capsules and a live geofence that re-checks while the app is backgrounded are not built; the fix is taken when the chat opens. Nothing here has run on a device. |
| D. Tone Guard | Partial | Opt-in switch in Settings, Security, off by default. When it is on, sending a message that reads angry (insults in English, French and darija/MSA, "you always / you never" blame, shouting, piled punctuation) opens a choice: send anyway, wait 30 seconds, or soften the wording. The 30-second wait is real: the envelope sits in the outbox with a future attempt time, so the message is on your screen but not on the wire, and Cancel deletes it before it ever leaves the phone. Soften puts a mechanically calmer version in the message box for you to read and edit; it never sends on its own. Nothing leaves the device and nothing is stored. Proven by `test/safety/tone_guard_test.dart` (25 cases across the three languages, plus the calm messages it must leave alone) and `test/messenger/tone_hold_test.dart` through the real relay (a held message arrives only when due, a cancelled one never arrives, an ordinary message is unaffected). It is a short rule list, not a model: it will miss sarcasm and indirect cruelty, and a calmer rewrite can still read wrong, which is why the softened text is offered for editing rather than sent. Not run on a device. |
| E. Live typing | Not done | plain typing indicator works instead |
| F. Duress PIN + decoy space | Partial | A second PIN opens a decoy space: its own persona, its own keys, its own conversations, and the real personas are filtered out of the list so they never appear. Set it in Settings, Security, Duress PIN once the app lock is on; it refuses a PIN shorter than four digits or one equal to the real PIN. Unlock picks the space by hashing the typed PIN, so the duress unlock looks exactly like a normal one: same screen, same speed, no banner. Proven by `test/safety/duress_test.dart` (which space a PIN opens, no duress PIN means no decoy, salt separation, the decoy index never colliding with a real persona). NOT built: the duress alert to a trusted contact, and the decoy persona's own name/avatar on first use. The separation is one encrypted database with two persona keys, not two files, so someone who can read the database with the real key can still see both. |
| G. Smart voice notes | Not done | issue #11 |
| H. Urgency ladder + check-in | Partial | The quiet-hours rule is implemented and tested (`urgency_test.dart`): a window that wraps past midnight, urgent always breaking through, important only from an emergency contact, normal waiting, and a 5-minute escalation for an unseen urgent message. Quiet hours are settable in Settings and stored on the persona row (`persona_test.dart`). Urgency is carried and shown. Safety check-ins are built: the screen starts one with a note, a deadline and the contacts to tell; a confirmed check-in never releases; an unconfirmed one sends the note, plus one line saying why it arrived on its own, over the normal encrypted path when the deadline passes. Proven end to end in `checkin_test.dart` (released, confirmed, not-yet-due, Arabic wording). DND bypass and the escalation timer are still missing, and the screen has not run on a device. |
| I. Memory Lane | Partial | Screen in Settings shows what was said on this day in earlier years; the query is tested in `test/db/search_test.dart`. No embeddings, so it is date-based only. |
| J. Presence Rooms | Not done | |

## Platform

| Feature | State |
| --- | --- |
| Arabic (RTL) / English / French | Working |
| Light / dark / system theme | Working |
| Screen reader labels and 2x text scaling | Partial (text scaling enforced; labels not audited) |
| Encrypted backup export | Working |
| Backup import | Working below the UI | Settings picks a `.nabd` file and asks for the passphrase. `test/sync/backup_test.dart` proves the file holds no plaintext, restores into the same identity, and is refused for another identity or a wrong passphrase. The screen has not run on a device. |
| Push wake-ups | Not done (WebSocket wake works) |
| iOS build | Unsigned macOS job in CI; never installed on a device |
| Android APKs published on a tag | Working | `v0.1.0` release: three per-ABI APKs and one universal APK, downloaded anonymously and opened |
