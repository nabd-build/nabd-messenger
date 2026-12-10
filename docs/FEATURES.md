# Feature table

Legend: **Working** = a test or a real run proves it. **Built, unverified** =
code is complete but has not been run on a device. **Partial** = some of it
works. **Not done** = not implemented; tracked in an issue.

## Core messenger

| Feature | State | Notes |
| --- | --- | --- |
| 1:1 text chat | Working below the UI | `app/test/messenger/engine_test.dart` drives two real `MessengerService` instances over a real relay: the message leaves the outbox, arrives, and is stored on the other device. The screen that types it has still never run on a device. |
| Group chat | Partial | sender-key crypto and engine done; no group UI yet |
| Reactions | Built, unverified | stored and propagated as reaction payloads |
| Replies | Built, unverified | `reply_to` on messages and in the composer |
| Forward | Working below the UI | `forwardMessage` keeps the body and, for media, the same sealed blob; the copy is a new message with its own id. Long-press, Forward, pick a chat. Proven in `engine_test.dart`; the dialog has not run on a device. |
| Edit / delete for everyone | Built, unverified | edit + delete payloads |
| Delivery / read ticks | Built, unverified | receipt payloads |
| Typing indicator | Built, unverified | never stored, encrypted |
| Photos, videos, files | Built, unverified | sealed blob upload + download, no gallery picker yet |
| Voice notes | Not done | recording plugin not added |
| Link previews | Not done | must be generated on the sender's device |
| Polls, stickers | Not done | |
| Status (24 h) | Not done | table exists, no UI |
| 1:1 voice/video calls | Not done | issue #8 (needs `flutter_webrtc`) |
| Mute / archive / pin / star | Partial | columns and star action exist; mute/pin UI is minimal |
| Disappearing messages | Built, unverified | per-chat timer, purge on schedule |
| App lock | Working | PIN, salted hash in secure storage |
| Screenshot blocking | Not done | Android `FLAG_SECURE` to add |
| Block / report | Partial | block column + flag; no report flow |
| Message requests | Working | first contact from a stranger lands in requests |

## Signature features

| Feature | State | Notes |
| --- | --- | --- |
| A. Personas | Working | unlimited, derived per index, own keys, own relay URL |
| B. Mesh mode | Not done | issue #9 |
| C. Capsules (time/place/both-online) | Partial | payload + storage + time unlock; no UI, no geofence |
| D. Tone Guard | Not done | needs an on-device model |
| E. Live typing | Not done | plain typing indicator works instead |
| F. Duress PIN + decoy space | Not done | issue #10 |
| G. Smart voice notes | Not done | issue #11 |
| H. Urgency ladder + check-in | Partial | urgency is carried and shown; DND bypass and check-in flow missing |
| I. Memory Lane | Partial | `onThisDay` query exists; no UI, no embeddings |
| J. Presence Rooms | Not done | |

## Platform

| Feature | State |
| --- | --- |
| Arabic (RTL) / English / French | Working |
| Light / dark / system theme | Working |
| Screen reader labels and 2x text scaling | Partial (text scaling enforced; labels not audited) |
| Encrypted backup export | Working |
| Backup import | Built in the service, not wired to the UI |
| Push wake-ups | Not done (WebSocket wake works) |
| iOS build | Unsigned macOS job in CI; never installed on a device |
| Android APKs published on a tag | Working | `v0.1.0` release: three per-ABI APKs and one universal APK, downloaded anonymously and opened |
