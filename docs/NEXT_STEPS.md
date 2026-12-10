# Next steps

Where to continue, in order. Every item names the files it touches.

## Phase 2 leftovers (finish before Phase 3)

1. **Group UI**: create a group, add members, distribute sender keys
   (`MessengerService.distributeSenderKey`), group chat screen. `lib/features/chats/`.
2. **Media picker**: `image_picker` + `file_picker`, wire into
   `MessengerService.sendAttachment`, show images in the bubble.
3. **Backup import UI**: `BackupService.import` exists; add a file picker and a
   passphrase dialog in `lib/features/settings/settings_screen.dart`.
4. **Search screen**: `NabdDatabase.search` exists; add a screen with results.
5. **Widget tests** for the chat screen and the composer.

## Phase 3

6. **Calls**: add `flutter_webrtc`, implement `CallService` on top of the `call`
   payload, a call screen, and the coturn compose file in `server/`.
7. **Status**: UI on top of the `statuses` table and a `status` payload kind.
8. ~~**Screenshot blocking**~~: `FLAG_SECURE` in `MainActivity.kt` plus
   `lib/core/platform/screen_security.dart`. Left: the iOS equivalent (a secure
   text field in the view hierarchy) and a device run.
9. ~~**Notifications**~~: `flutter_local_notifications`, content-free, wired to
   arriving messages and to the quiet-hours rule. Left: a device run, a tap
   action that opens the chat, and a foreground-service or push path so a
   message arriving while the app is closed still notifies (the app currently
   polls only while it is running).

## Phase 4 (signature features)

10. **Capsules**: time capsules are done (`chat_screen.dart` lock button,
    `capsuleLocked`/`capsuleLockLabel`). Place capsules are done too
    (`lib/core/safety/place.dart` for the distance, `lib/core/platform/location.dart`
    for the one guarded fix, coordinates carried in the capsule payload). Left: a
    geofence that re-checks while the app sits in the background (today the fix is
    taken when the chat opens), group capsules, and time-lock encryption
    (drand/tlock) so the body is not merely hidden by the UI.
11. ~~**Urgency ladder**~~: the rule is in `lib/core/safety/urgency.dart` with
    tests, and quiet hours are set in Settings. Left: the notification that
    applies it (see 9), and marking a contact as an emergency contact in the UI
    so the `important` rung has someone to answer to.
12. ~~**Check-in**~~: done in `lib/core/safety/checkin.dart` and
    `lib/features/safety/checkin_screen.dart`, released by the poll timer. Left:
    a home-screen widget or notification that reminds the user before the
    deadline.
13. **Tone Guard**: done as a rule set (`lib/core/safety/tone_guard.dart`, opt-in
    in Settings) with the real 30-second hold and a cancellable outbox entry.
    Left: an on-device model, which would catch sarcasm and indirect cruelty that
    a word list cannot.
14. **Smart voice notes**: `record` plus an on-device speech model, downloaded on demand.
15. **Duress PIN + decoy space**: a second database keyed by a second PIN.
16. **Memory Lane**: UI on `onThisDay`, then embeddings for semantic search.

## Phase 5 and 6

17. **Mesh mode**: `nearby_connections` (Android) and BLE (cross-platform).
18. **Hardening**: performance pass on 10k messages, battery pass on polling,
    a security checklist, then tag `v1.0.0`.

## Known gaps that are not features

- The app has never been run on a physical device from this environment: the
  Android APK is produced by CI, and every "built, unverified" row in
  `docs/FEATURES.md` needs a real device run before it can be called Working.
- iOS is built unsigned in CI only.
