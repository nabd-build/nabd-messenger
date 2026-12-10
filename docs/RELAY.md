# Running a relay

The app talks to one relay: the address in Settings, or the default baked into
the build. The relay stores sealed envelopes and attachments it cannot read.
Identity keys and session keys stay on the devices.

## The one command

```bash
cd server
docker compose up -d
curl http://localhost:8080/v1/healthz
```

`{"db":"ok","protocol":1,"status":"ok",...}` means it is up. That is the whole
self-hosted setup: Docker with the compose plugin, no account, no card, nothing
to sign up for. Data lives in the `nabd-data` volume.

Then in the app: **Settings, Relay server**, type `http://<host>:8080`, **Save
and test**.

## Pointing a build at a relay

```bash
flutter build apk --release --dart-define=NABD_RELAY_URL=https://relay.example.org
```

That value is only the default for a fresh install. Settings still lets anyone
change it, which matters when a temporary address stops working.

## A public relay with nothing to keep running: Cloudflare Workers

The relay the app ships pointed at is a Worker, not a server:
`https://nabd-relay.03pu17.workers.dev`. It runs on Cloudflare's free plan, needs
no card and no domain, and stays up with none of our machines running. The same
code can serve your own install; [WORKER.md](WORKER.md) has the deploy steps, and
they are two curl calls and one SQL script.

That is the only public relay this project runs. If you want your own stable
address for real use, either deploy the Worker on your own Cloudflare account
(free plan, email signup, no card) or run a relay on a host you control with
Caddy in front, described in [SELF_HOSTING.md](SELF_HOSTING.md).

## A tunnel for local development only: cloudflared quick tunnel

A relay on your own machine is reachable only on your network. To reach it from
anywhere, put a tunnel in front:

```bash
# terminal 1
cd server && docker compose up -d

# terminal 2
cloudflared tunnel --url http://localhost:8080
```

cloudflared prints an address like `https://random-words-here.trycloudflare.com`.
Check it from outside:

```bash
curl https://random-words-here.trycloudflare.com/v1/healthz
```

Behind a tunnel, set `NABD_TRUST_PROXY=true` so the relay reads the real client
address from the forwarded headers.

What that gives you, and what it does not:

- Free, no account, no card, HTTPS, works from mobile networks. Nothing to
  verify.
- The address is random and it belongs to that one process. Stop cloudflared,
  lose the connection, or reboot, and the address is gone; a new run gets a
  different one. Every device with the old address has to change it in Settings.
- Traffic is terminated at Cloudflare before it reaches your relay. Message
  bodies are still sealed end to end and the relay still cannot read them, but
  Cloudflare sees connection metadata: addresses, timing, sizes.
- It is a demo or a stopgap, not a permanent relay and not production.

For a fixed address, use a small server with Caddy in front
(`relay.example.org { reverse_proxy 127.0.0.1:8080 }`) or a named Cloudflare
Tunnel on a domain you own. Both are described in [SELF_HOSTING.md](SELF_HOSTING.md).

## The relay behind the shipped APK

The current APK is built with `NABD_RELAY_URL` set to the Worker,
`https://nabd-relay.03pu17.workers.dev`, so it works on install without anyone
typing an address, and the address keeps working whether or not any machine of
ours is awake. Settings, Relay server, still overrides it.

Earlier builds pointed at a cloudflared quick tunnel and then at an ngrok static
domain. Both are abandoned: a tunnel dies with the process behind it, and an
install that keeps working cannot depend on that. Do not follow an ngrok recipe
from an older note.

## Checking a relay end to end

The repository has a two-identity test that runs against any live relay. It
performs the X3DH handshake, sends a sealed message through the relay, decrypts
it on the second identity, and asserts the exact text, then does the reply:

```bash
cd app
flutter test test/integration/relay_test.dart \
  --dart-define=NABD_TEST_RELAY=https://your-relay.example.org
```

## Limits and retention

Every limit is an environment variable and the app reads the relay's advertised
values instead of hard-coding them: envelope and attachment lifetime, size caps,
mailbox size, rate limits. The full table is in
[SELF_HOSTING.md](SELF_HOSTING.md) and `server/.env.example`. Back up `nabd.db`
if undelivered envelopes matter to you; everything else lives on the devices.
