# Developer tools

These are not part of the app and are never compiled into it: `tool/` sits
outside `lib/`, so nothing here reaches an APK or the AAB.

`nabd_say.dart` is a one-off command line client that speaks the relay protocol
exactly as the app does: it makes a throwaway identity, publishes its prekey
bundle, fetches the other side's bundle, runs the X3DH handshake, seals one
message with the double ratchet and posts the envelope, and it can read and
decrypt a reply the same way. Its identity is throwaway and lives only in
`app/.nabd_say_state.json` (git-ignored), so it is a stranger to the person it
writes to, not one of their contacts and not a persona of anyone's.

It keeps its identity and its ratchet state in one small state file so a
reply can be opened later and answered in the same session. Set
NABD_SAY_STATE to point it at a different file, which is how two throwaway
identities talk to each other in a test.

    cd app
    dart run tool/nabd_say.dart publish https://relay.example.org
    dart run tool/nabd_say.dart send https://relay.example.org <their-code> "message"
    dart run tool/nabd_say.dart read https://relay.example.org
    dart run tool/nabd_say.dart reply https://relay.example.org "message"
