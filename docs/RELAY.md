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

## A stable public hostname for free: an ngrok static dev domain

A quick tunnel gives a new random address every time it starts, which is useless
if you want an install to keep working. ngrok's free plan includes one static
dev domain per account (email and password only, no card), and the address does
not change when the agent restarts:

```bash
# terminal 1
cd server && docker compose up -d

# terminal 2, once the account has a dev domain
ngrok config add-authtoken <your-authtoken>
ngrok http --domain=<your-name>.ngrok-free.dev 8080
```

The relay then answers on `https://<your-name>.ngrok-free.dev`. Set
`NABD_TRUST_PROXY=true` so it reads the client address from the forwarded
headers. The hostname is stable; the machine behind it still has to be running.

## A public URL with no account and no card: cloudflared quick tunnel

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

## The relay behind the demo APK

The `v0.2.0` APK was built with `NABD_RELAY_URL` pointing at a cloudflared quick
tunnel from a development machine, so it works on install without anyone typing
an address. Treat that address as temporary: when the tunnel stops, the app
cannot reach the relay until you set your own in Settings.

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
