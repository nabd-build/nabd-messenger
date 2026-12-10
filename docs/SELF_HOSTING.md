# Self-hosting the relay

## Docker (anywhere)

```bash
cd server
docker compose up -d
curl http://localhost:8080/v1/healthz
```

Then in the app: Settings, Relay server, `http://<host>:8080`, Save and test.

## One binary

```bash
cd server
go build -o nabd-relay ./cmd/nabd-relay
NABD_ADDR=:8080 NABD_DB=/var/lib/nabd/nabd.db ./nabd-relay
```

## Configuration

Every limit is an environment variable; the app reads the relay's advertised
limits instead of hard-coding them. See `server/.env.example`.

| Variable | Default | Meaning |
| --- | --- | --- |
| `NABD_ADDR` | `:8080` | listen address |
| `NABD_DB` | `./data/nabd.db` | SQLite file |
| `NABD_ENVELOPE_TTL` | `720h` | how long undelivered envelopes live |
| `NABD_BLOB_TTL` | `720h` | attachment lifetime |
| `NABD_MAX_ENVELOPE_BYTES` | `262144` | envelope size cap |
| `NABD_MAX_BLOB_BYTES` | `26214400` | attachment size cap |
| `NABD_MAX_ENVELOPES_PER_USER` | `10000` | mailbox cap |
| `NABD_RATE_PER_MINUTE` | `240` | per-IP request cap |
| `NABD_AUTH_RATE_PER_MINUTE` | `30` | per-IP login cap |
| `NABD_TRUST_PROXY` | `false` | trust `X-Forwarded-For` |

## Home server with a free tunnel

1. Run the binary or the container on the machine.
2. Put a TLS terminator in front. Caddy is one line:
   `relay.example.org { reverse_proxy 127.0.0.1:8080 }`.
3. With no public address, a free tunnel (Cloudflare Tunnel, Tailscale Funnel)
   works; set `NABD_TRUST_PROXY=true` behind them.
4. Back up `nabd.db` if you care about undelivered envelopes; everything else is
   on the devices.

## TURN for calls

Calls are not implemented yet, so there is no TURN setup to document. When they
land, `server/coturn/docker-compose.yml` will hold a self-hosted TURN server.
