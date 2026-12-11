# Nabd relay on Cloudflare Workers

The relay in `server/` is a single Go binary that needs a machine to stay up.
`server/worker/` is the same protocol served by Cloudflare Workers and D1, on the
free plan: no server to keep alive, no card, no custom domain.

Live hostname: `https://nabd-relay.03pu17.workers.dev`

## What it is

One ES module Worker (`server/worker/index.mjs`) plus a D1 schema
(`server/worker/schema.sql`). No build step, no dependencies, no `npm install`:
the Worker is uploaded as source.

| Piece | Where |
| --- | --- |
| Routes and handlers | `server/worker/index.mjs` |
| Tables | `server/worker/schema.sql` |
| Ed25519 session verification | WebCrypto `crypto.subtle` inside the Worker |
| Storage | D1 (SQLite), tables mirror `server/internal/store/store.go` |

Protocol version stays 1 and the client contract is identical to the Go relay, so
the app does not change when it points at either one.

## Differences from the Go relay

- **Challenge nonces live in D1**, in the `challenges` table, one per identity,
  overwritten on each request. The Go relay keeps them in memory, which works on
  one machine but not across Worker isolates.
- **Ciphertext and blob bytes are stored base64url** in D1 text columns. D1
  supports blobs, but text keeps the SQL and the JSON views identical.
- **`uptime_seconds` is always 0**, because each request may be a different
  isolate. The field is kept so the client sees the same shape.
- **`GET /v1/ws` is not implemented yet.** The app polls `GET /v1/envelopes`
  today, so the two-identity exchange and delivery work without it. The wake-up
  channel is the next step (Durable Objects).
- **Rate limiting is per identity, in D1.** The Go relay counts per client IP in
  memory. The Worker counts per identity in a `rate_limits` table, in fixed
  one-minute windows, and refuses with `429` and `Retry-After` once the number it
  advertises in `/v1/config` is passed: 240 a minute, and 30 for the two auth
  endpoints. The count and the decision are one statement with `RETURNING`, so a
  burst of requests in flight at once cannot all read the same value.
- **Expired rows are swept on a share of requests**, not on a timer: a Worker
  has no clock of its own and this deployment has no cron trigger. About one
  request in fifty deletes expired envelopes, blobs, challenges, sessions and
  counters older than an hour.
- **Blob reads are a capability, not ownership.** Any authenticated identity can
  `GET /v1/blobs/{id}`; only `DELETE` is owner-scoped. That matches the Go relay
  and it has to: the recipient of an attachment is never the identity that
  uploaded the blob. An earlier version of this Worker checked the owner on read
  and returned 403 to every recipient, which the attachment tests caught the
  moment they ran against the Worker instead of the Go relay.

## Deploy

```bash
export CLOUDFLARE_API_TOKEN=...          # Workers Scripts:Edit, D1:Edit
export CLOUDFLARE_ACCOUNT_ID=...

# 1. schema (once, or after a migration). Strip -- comments before flattening:
# a flattened statement would otherwise comment out everything after it.
python3 - <<'PY' > /tmp/stmts.txt
import re
s = open('server/worker/schema.sql').read()
lines = [re.sub(r'--.*$', '', ln) for ln in s.splitlines()]
for st in [x.strip() for x in '\n'.join(lines).split(';') if x.strip()]:
    print(' '.join(st.split()))
PY
while IFS= read -r st; do
  jq -n --arg sql "$st" '{sql:$sql}' |
    curl -s -X POST "https://api.cloudflare.com/client/v4/accounts/$CLOUDFLARE_ACCOUNT_ID/d1/database/$DB_ID/query" \
      -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" -H 'Content-Type: application/json' --data @-
done < /tmp/stmts.txt

# 2. upload the Worker
curl -s -X PUT "https://api.cloudflare.com/client/v4/accounts/$CLOUDFLARE_ACCOUNT_ID/workers/scripts/nabd-relay" \
  -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
  -F 'metadata={"main_module":"index.mjs","compatibility_date":"2026-12-01","bindings":[{"type":"d1","name":"DB","id":"'"$DB_ID"'"}]};type=application/json' \
  -F 'index.mjs=@server/worker/index.mjs;type=application/javascript+module'
```

`wrangler deploy` works too if you prefer it; the API call above is what CI-less
deploys here use, because it needs nothing installed.

A freshly created `workers.dev` subdomain serves an incomplete TLS certificate
for a minute or two. HTTPS requests fail with a handshake error until it
finishes; retry before concluding anything is wrong.

## Proof it works

Run against the live Worker, from outside the build machine:

- `GET https://nabd-relay.03pu17.workers.dev/v1/healthz` → 200
  `{"status":"ok","db":"ok","version":"0.1.0","protocol":1,"uptime_seconds":0}`
- `cd app && flutter test test/integration/relay_test.dart --dart-define=NABD_TEST_RELAY=https://nabd-relay.03pu17.workers.dev`
  → two identities exchange an end-to-end encrypted message through the Worker.
- The same flow driven from a browser over HTTPS: challenge and session for two
  Ed25519 identities (a bad signature is rejected with 401), prekey bundle put
  and read back byte for byte, a missing bundle returns 404, an envelope is
  stored and listed with the right sender and ciphertext, posting the same
  envelope id twice still leaves one, ack deletes exactly one, and an
  unauthenticated list returns 401.
