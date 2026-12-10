# Single-device self test

## Why

The app can only prove itself with two identities. Someone with one phone can
create an identity and a chat, but nothing arrives, and that is indistinguishable
from a broken app. The self test gives one phone a way to check itself.

## What it does

A screen reachable from Settings, never from the chat list, labelled **Self test
(not a real person)**. It runs one round trip inside the app:

1. Create a second identity in memory, using the same key derivation the app
   uses for real identities.
2. Add it as a contact of the phone's own identity, through the normal
   add-contact path, so the prekey bundle exchange is exercised.
3. Send one message to it through the relay client the app really uses.
4. Receive it with the second identity, decrypt it, and send a reply back.
5. Show the reply in the phone's own chat, then read the message back from the
   database to prove it was stored and can be reloaded.

Each stage reports pass or fail with a short reason, and the screen states the
total time. Nothing is written to the real chat list: the test identities live
in their own namespace and are deleted when the screen closes.

## What it proves, and what it does not

Proves: the relay is reachable from this phone and this network, an envelope can
be sent and received, the double ratchet encrypts and decrypts, the encrypted
database stores the result, and the UI renders it.

Does not prove: delivery between two real phones, push notifications, anything
about another person's keys or device, or that a specific contact's phone is
reachable. It is one phone talking to itself through the same wire.

## Level

Built in 0.4.0 (Settings > Self test), three tests in
`test/features/self_test_test.dart`. L1 while it exists only in code and in tests. It becomes L3 only when the user
runs it on his own phone and sees it pass; nobody else can grant that.

## Offline

Without a connection the local stages still run (key derivation, encryption
round trip, database write and read, UI render) and the network stages are
reported as skipped, with the reason, rather than failed.
