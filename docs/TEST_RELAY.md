# Test relay

**Status: one public relay is live, and it stays up without any machine of ours
running.**

Address: `https://nabd-relay.03pu17.workers.dev`

It is the relay ported to Cloudflare Workers with D1 storage, on the free plan:
no card, no domain, no process to keep alive. Check it yourself, from anywhere:

```bash
curl https://nabd-relay.03pu17.workers.dev/v1/healthz
```

A healthy answer looks like this:

```json
{"status":"ok","db":"ok","version":"0.1.0","protocol":1,"uptime_seconds":0}
```

`db` is the part that matters: the Worker reached D1 and ran a query.
`uptime_seconds` is always 0 because every request may land on a different
isolate, not because the relay restarted.

What is stable and what is not:

- The hostname and the service behind it do not depend on this project's
  machines. Nothing has to be running for it to answer.
- It is public, so anyone with the address can reach it. Message bodies are
  sealed on the device before they arrive and the relay cannot read them. It
  still sees who talks to whom and when, which is in
  [THREAT_MODEL.md](THREAT_MODEL.md).
- It is free-plan infrastructure, run by one person for this project. It is not
  a promise of uptime and not a place for conversations you cannot afford to
  lose; for those, run your own ([RELAY.md](RELAY.md),
  [SELF_HOSTING.md](SELF_HOSTING.md)).

The current APK has this address baked in as its default, so a fresh install can
send without anyone typing an address first. Settings, Relay server, still
overrides it.

## Prove it works, don't take the address on trust

Two independent checks, both in this repository:

```bash
# 1. two identities, a real X3DH handshake, a sealed message through the relay
cd app
flutter test test/integration/relay_test.dart \
  --dart-define=NABD_TEST_RELAY=https://nabd-relay.03pu17.workers.dev

# 2. the relay's own behaviour, no client involved
curl -s https://nabd-relay.03pu17.workers.dev/v1/config
```

The first one is the one that matters: it registers two fresh identities, signs a
challenge with each Ed25519 key, publishes a prekey bundle, sends a sealed
message, and asserts the plaintext that comes out the other side.

## How this relay is deployed

[WORKER.md](WORKER.md) has the schema, the upload call and the caveats
(including the one that costs ten minutes of confusion: a brand new
`workers.dev` subdomain serves an incomplete TLS certificate for a minute or
two).

The Go relay in `server/` still works and still has things the Worker does not:
the WebSocket wake channel and rate limiting. Both are on the list in
[NEXT_STEPS.md](NEXT_STEPS.md). The client contract is identical, so the app
does not care which one it talks to.
