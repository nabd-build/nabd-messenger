# Test relay

**Status: one test relay is live as of 2026-12-10 15:41 UTC, and it is temporary.**

Address: `https://request-isbn-donate-pickup.trycloudflare.com`

It is a Go relay running on a development machine behind a free Cloudflare
quick tunnel. Check it yourself:

```bash
curl https://request-isbn-donate-pickup.trycloudflare.com/v1/healthz
```

Expect it to disappear. The address belongs to one cloudflared process: when
that process stops, the address is dead for good and a new run gets a different
one. Every device has to be repointed in Settings, Relay server, when that
happens. It is public, so treat the address as something anyone could reach; the
relay still cannot read message bodies.

The `v0.2.0` APK has this address baked in as its default, so a fresh install
can send without anyone typing an address first. That is a convenience for the
demo, not a service.

Run your own relay instead ([docs/RELAY.md](RELAY.md), [docs/SELF_HOSTING.md](SELF_HOSTING.md));
it is one Go binary or one container and needs no account.
