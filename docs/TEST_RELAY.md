# Test relay

**Status: one test relay is live, on a static hostname that survives restarts.**

Address: `https://dreamy-churn-landing.ngrok-free.dev`

It is the Go relay running on a development machine, exposed through ngrok's
free static dev domain (free plan, one static domain per account, no card). Check
it yourself:

```bash
curl https://dreamy-churn-landing.ngrok-free.dev/v1/healthz
```

What is stable and what is not:

- The hostname does not change when the relay or the tunnel restarts, which is
  the whole point. It stays the same as long as the ngrok account exists and an
  agent runs `ngrok http --domain=dreamy-churn-landing.ngrok-free.dev 8090`.
- The relay behind it lives on a development machine. If that machine stops, the
  address stops answering until the relay is started again somewhere. The
  address is stable; the server is not always up.
- It is public, so anyone with the address can reach it. Message bodies are
  still sealed end to end and the relay cannot read them.

The `v0.2.2` APK has this address baked in as its default, so a fresh install
can send without anyone typing an address first. Settings, Relay server, still
overrides it.

Run your own relay instead ([docs/RELAY.md](RELAY.md), [docs/SELF_HOSTING.md](SELF_HOSTING.md));
it is one Go binary or one container and needs no account.
