// Nabd relay on Cloudflare Workers + D1. Protocol version 1, same HTTP contract
// as server/ (Go). Stateless: every request reads and writes D1.

const VERSION = '0.1.0';
const PROTOCOL = 1;
const IDENTITY_BYTES = 32;
const SESSION_TTL = 720 * 3600;
const ENVELOPE_TTL = 720 * 3600;
const MAX_ENVELOPE_BYTES = 262144;
const MAX_BLOB_BYTES = 26214400;
const MAX_ENVELOPES_PER_USER = 10000;
const CHALLENGE_TTL = 300;
// The same numbers the Go relay uses by default: 240 requests a minute for a
// signed-in identity, 30 for the auth endpoints, counted in fixed one-minute
// windows in D1 so every isolate sees the same counter.
const RATE_PER_MINUTE = 240;
const AUTH_RATE_PER_MINUTE = 30;
const SWEEP_CHANCE = 0.02;

const enc = new TextEncoder();
const dec = new TextDecoder();

function b64uDecode(s) {
  const pad = s.length % 4 === 0 ? '' : '='.repeat(4 - (s.length % 4));
  const bin = atob(s.replace(/-/g, '+').replace(/_/g, '/') + pad);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function b64uEncode(bytes) {
  let bin = '';
  const arr = new Uint8Array(bytes);
  for (let i = 0; i < arr.length; i++) bin += String.fromCharCode(arr[i]);
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function randomToken(n) {
  const b = new Uint8Array(n);
  crypto.getRandomValues(b);
  return b64uEncode(b);
}

async function hashToken(token) {
  const d = await crypto.subtle.digest('SHA-256', enc.encode(token));
  return b64uEncode(new Uint8Array(d));
}

function validIdentity(s) {
  if (typeof s !== 'string' || s.length === 0) return false;
  try {
    return b64uDecode(s).length === IDENTITY_BYTES;
  } catch {
    return false;
  }
}

async function verifySignature(identity, nonce, sigB64) {
  try {
    const key = await crypto.subtle.importKey('raw', b64uDecode(identity), { name: 'Ed25519' }, false, ['verify']);
    return await crypto.subtle.verify('Ed25519', key, b64uDecode(sigB64), enc.encode(nonce));
  } catch {
    return false;
  }
}

function json(status, body, extraHeaders) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
      ...(extraHeaders || {}),
    },
  });
}

function err(status, code, message) {
  return json(status, { error: { code, message } });
}

function nowSec() {
  return Math.floor(Date.now() / 1000);
}

// Counts one request in this minute's window for [bucket] and says whether the
// caller is over [limit]. One statement does the counting, so two requests in
// flight at once cannot both read the same number.
async function overLimit(env, bucket, limit) {
  const now = nowSec();
  const windowStart = now - (now % 60);
  // One statement counts and hands the new number back, so a burst of requests
  // in flight at once cannot all read the same value and pass. RETURNING is what
  // makes it atomic: a second SELECT would let a hundred requests each decide on
  // a number that was true before the others arrived.
  const row = await env.DB.prepare(
    'INSERT INTO rate_limits(bucket, window_start, count) VALUES(?,?,1) ' +
      'ON CONFLICT(bucket) DO UPDATE SET count = CASE WHEN window_start = ? THEN count + 1 ELSE 1 END, window_start = ? ' +
      'RETURNING count, window_start',
  )
    .bind(bucket, windowStart, windowStart, windowStart)
    .first();
  const used = row && row.window_start === windowStart ? row.count : 1;
  return used > limit;
}

function rateLimited() {
  return json(429, { error: { code: 'rate_limited', message: 'too many requests, slow down' } }, { 'retry-after': '60' });
}

// Deletes what has expired. A Worker has no timer of its own, so this runs on a
// small share of requests instead of on a clock: one request in fifty.
async function purgeExpired(env) {
  const now = nowSec();
  await env.DB.batch([
    env.DB.prepare('DELETE FROM envelopes WHERE expires_at <= ?').bind(now),
    env.DB.prepare('DELETE FROM blobs WHERE expires_at <= ?').bind(now),
    env.DB.prepare('DELETE FROM challenges WHERE expires_at <= ?').bind(now),
    env.DB.prepare('DELETE FROM sessions WHERE expires_at <= ?').bind(now),
    env.DB.prepare('DELETE FROM rate_limits WHERE window_start < ?').bind(now - 3600),
  ]);
}

async function bodyJSON(request, max) {
  const text = await request.text();
  if (text.length > max) throw new Error('too_large');
  return JSON.parse(text);
}

async function authenticate(request, env) {
  let token = '';
  const h = request.headers.get('Authorization') || '';
  if (h.startsWith('Bearer ') && h.length > 7) token = h.slice(7);
  if (!token) {
    const u = new URL(request.url);
    token = u.searchParams.get('token') || '';
  }
  if (!token) return null;
  const hash = await hashToken(token);
  const row = await env.DB.prepare('SELECT identity, expires_at FROM sessions WHERE token_hash = ?').bind(hash).first();
  if (!row) return null;
  if (row.expires_at < nowSec()) return null;
  return row.identity;
}

async function handleHealth(env) {
  let db = 'ok';
  try {
    await env.DB.prepare('SELECT 1').first();
  } catch {
    db = 'error';
  }
  return json(200, { status: 'ok', db, version: VERSION, protocol: PROTOCOL, uptime_seconds: 0 });
}

function handleConfig() {
  return json(200, {
    version: VERSION,
    protocol: PROTOCOL,
    envelope_ttl_seconds: ENVELOPE_TTL,
    blob_ttl_seconds: ENVELOPE_TTL,
    max_envelope_bytes: MAX_ENVELOPE_BYTES,
    max_blob_bytes: MAX_BLOB_BYTES,
    max_envelopes: MAX_ENVELOPES_PER_USER,
    rate_per_minute: RATE_PER_MINUTE,
    auth_rate_per_minute: AUTH_RATE_PER_MINUTE,
  });
}

async function handleChallenge(request, env) {
  const req = await bodyJSON(request, 4096);
  if (!validIdentity(req.identity)) return err(400, 'bad_identity', 'identity must be a base64url Ed25519 public key');
  if (await overLimit(env, 'auth:' + req.identity, AUTH_RATE_PER_MINUTE)) return rateLimited();
  const nonce = randomToken(32);
  const exp = nowSec() + CHALLENGE_TTL;
  await env.DB.prepare('INSERT INTO challenges(identity, nonce, expires_at) VALUES(?,?,?) ON CONFLICT(identity) DO UPDATE SET nonce=excluded.nonce, expires_at=excluded.expires_at')
    .bind(req.identity, nonce, exp)
    .run();
  return json(200, { nonce, expires_at: exp, sign_hint: 'sign the ASCII bytes of nonce with your Ed25519 identity key' });
}

async function handleSession(request, env) {
  const req = await bodyJSON(request, 8192);
  if (!validIdentity(req.identity)) return err(400, 'bad_identity', 'identity must be a base64url Ed25519 public key');
  if (await overLimit(env, 'auth:' + req.identity, AUTH_RATE_PER_MINUTE)) return rateLimited();
  const row = await env.DB.prepare('SELECT nonce, expires_at FROM challenges WHERE identity = ?').bind(req.identity).first();
  if (!row) return err(401, 'no_challenge', 'request a challenge first');
  await env.DB.prepare('DELETE FROM challenges WHERE identity = ?').bind(req.identity).run();
  if (row.expires_at < nowSec()) return err(401, 'no_challenge', 'request a challenge first');
  // The signature covers "nabd-auth-v1\n<nonce>"; the bare nonce is accepted
  // for clients from before the prefix, for one release.
  const prefixed = await verifySignature(req.identity, 'nabd-auth-v1\n' + row.nonce, req.signature);
  const bare = await verifySignature(req.identity, row.nonce, req.signature);
  if (req.nonce !== row.nonce || !(prefixed || bare)) {
    return err(401, 'bad_signature', 'signature does not verify');
  }
  const token = randomToken(32);
  const expires = nowSec() + SESSION_TTL;
  const hash = await hashToken(token);
  await env.DB.prepare('INSERT INTO sessions(token_hash, identity, created_at, expires_at) VALUES(?,?,?,?)')
    .bind(hash, req.identity, nowSec(), expires)
    .run();
  await env.DB.prepare('INSERT INTO identities(identity, first_seen, last_seen) VALUES(?,?,?) ON CONFLICT(identity) DO UPDATE SET last_seen=excluded.last_seen')
    .bind(req.identity, nowSec(), nowSec())
    .run();
  return json(200, { token, identity: req.identity, expires_at: expires });
}

async function handleLogout(request, env) {
  const identity = await authenticate(request, env);
  if (!identity) return err(401, 'unauthorized', 'missing or invalid session token');
  if (await overLimit(env, 'id:' + identity, RATE_PER_MINUTE)) return rateLimited();
  const h = request.headers.get('Authorization') || '';
  const token = h.startsWith('Bearer ') ? h.slice(7) : '';
  if (token) {
    const hash = await hashToken(token);
    await env.DB.prepare('DELETE FROM sessions WHERE token_hash = ?').bind(hash).run();
  }
  return new Response(null, { status: 204 });
}

async function handlePutKeys(request, env) {
  const identity = await authenticate(request, env);
  if (!identity) return err(401, 'unauthorized', 'missing or invalid session token');
  if (await overLimit(env, 'id:' + identity, RATE_PER_MINUTE)) return rateLimited();
  const bundle = await request.text();
  if (!bundle.length || bundle.length > 65536) return err(400, 'bad_bundle', 'prekey bundle must be a JSON object');
  try {
    JSON.parse(bundle);
  } catch {
    return err(400, 'bad_bundle', 'prekey bundle must be a JSON object');
  }
  await env.DB.prepare('INSERT INTO prekey_bundles(identity, bundle, updated_at) VALUES(?,?,?) ON CONFLICT(identity) DO UPDATE SET bundle=excluded.bundle, updated_at=excluded.updated_at')
    .bind(identity, bundle, nowSec())
    .run();
  return new Response(null, { status: 204 });
}

// Serves an identity's prekey bundle with at most one one-time prekey, and
// removes that prekey from what is stored.
//
// A one-time prekey is only worth its name if it goes to one fetcher. Serving
// the same ten to everybody means two people who write at the same moment share
// a prekey, and anybody can drain the set by fetching it a few times. The
// removal is a compare-and-swap on the stored text, so two concurrent fetches
// cannot both walk away with the same key.
async function handleGetKeys(identity, env) {
  if (!validIdentity(identity)) return err(400, 'bad_identity', 'identity must be a base64url Ed25519 public key');
  for (let attempt = 0; attempt < 4; attempt++) {
    const row = await env.DB.prepare('SELECT bundle FROM prekey_bundles WHERE identity = ?').bind(identity).first();
    if (!row) return err(404, 'no_bundle', 'no prekey bundle published for that identity');
    let bundle;
    try {
      bundle = JSON.parse(row.bundle);
    } catch {
      // Stored bytes we cannot read: serve them as they are rather than
      // inventing a shape.
      return bundleResponse(row.bundle);
    }
    const opks = Array.isArray(bundle.opks) ? bundle.opks : [];
    if (opks.length === 0) return bundleResponse(row.bundle);
    const served = JSON.stringify({ ...bundle, opks: [opks[0]] });
    const remaining = JSON.stringify({ ...bundle, opks: opks.slice(1) });
    const res = await env.DB.prepare('UPDATE prekey_bundles SET bundle = ?, updated_at = ? WHERE identity = ? AND bundle = ?')
      .bind(remaining, nowSec(), identity, row.bundle)
      .run();
    if ((res?.meta?.changes ?? 0) === 1) return bundleResponse(served);
  }
  // Someone kept winning the race. Serving a bundle with no one-time prekey is
  // correct, if weaker, and never hands the same key out twice.
  return bundleResponse(JSON.stringify({ opks: [] }));
}

function bundleResponse(body) {
  return new Response(body, { status: 200, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } });
}

async function handlePostEnvelope(request, env) {
  const sender = await authenticate(request, env);
  if (!sender) return err(401, 'unauthorized', 'missing or invalid session token');
  if (await overLimit(env, 'id:' + sender, RATE_PER_MINUTE)) return rateLimited();
  let req;
  try {
    req = await bodyJSON(request, MAX_ENVELOPE_BYTES + 8192);
  } catch {
    return err(413, 'too_large', 'envelope too large');
  }
  if (!validIdentity(req.to)) return err(400, 'bad_recipient', 'to must be a base64url Ed25519 public key');
  let ct;
  try {
    ct = b64uDecode(req.ciphertext || '');
  } catch {
    return err(400, 'bad_ciphertext', 'ciphertext must be base64url');
  }
  if (!ct || ct.length === 0) return err(400, 'bad_ciphertext', 'ciphertext must be base64url');
  if (ct.length > MAX_ENVELOPE_BYTES) return err(413, 'too_large', 'envelope too large');
  const id = req.id || randomToken(16);
  if (id.length > 128) return err(400, 'bad_id', 'id too long');
  const now = nowSec();
  let ttl = ENVELOPE_TTL;
  if (req.ttl_seconds > 0) ttl = Math.min(ttl, req.ttl_seconds);
  const count = await env.DB.prepare('SELECT COUNT(*) AS n FROM envelopes WHERE recipient = ?').bind(req.to).first();
  if (count && count.n >= MAX_ENVELOPES_PER_USER) return err(507, 'mailbox_full', 'recipient mailbox is full');
  const expires = now + ttl;
  await env.DB.prepare('INSERT INTO envelopes(id, recipient, sender, ciphertext, created_at, expires_at) VALUES(?,?,?,?,?,?) ON CONFLICT(recipient, id) DO NOTHING')
    .bind(id, req.to, sender, b64uEncode(ct), now, expires)
    .run();
  return json(201, { id, expires_at: expires });
}

async function handleListEnvelopes(request, env) {
  const identity = await authenticate(request, env);
  if (!identity) return err(401, 'unauthorized', 'missing or invalid session token');
  if (await overLimit(env, 'id:' + identity, RATE_PER_MINUTE)) return rateLimited();
  const u = new URL(request.url);
  let limit = 100;
  const raw = u.searchParams.get('limit');
  if (raw) {
    const n = parseInt(raw, 10);
    if (n > 0 && n <= 500) limit = n;
  }
  const rows = await env.DB.prepare('SELECT id, sender, ciphertext, created_at, expires_at FROM envelopes WHERE recipient = ? AND expires_at > ? ORDER BY created_at ASC LIMIT ?')
    .bind(identity, nowSec(), limit)
    .all();
  const out = (rows.results || []).map((r) => ({
    id: r.id,
    from: r.sender,
    ciphertext: r.ciphertext,
    created_at: r.created_at,
    expires_at: r.expires_at,
  }));
  return json(200, { count: out.length, envelopes: out });
}

async function handleAckEnvelopes(request, env) {
  const identity = await authenticate(request, env);
  if (!identity) return err(401, 'unauthorized', 'missing or invalid session token');
  if (await overLimit(env, 'id:' + identity, RATE_PER_MINUTE)) return rateLimited();
  let req;
  try {
    req = await bodyJSON(request, 1 << 20);
  } catch {
    return err(400, 'bad_request', 'invalid JSON body');
  }
  const ids = Array.isArray(req.ids) ? req.ids : [];
  if (ids.length > 1000) return err(400, 'too_many', 'ack at most 1000 ids per call');
  let deleted = 0;
  for (const id of ids) {
    const res = await env.DB.prepare('DELETE FROM envelopes WHERE recipient = ? AND id = ?').bind(identity, String(id)).run();
    deleted += (res.meta && res.meta.changes) || 0;
  }
  return json(200, { deleted });
}

async function handlePostBlob(request, env) {
  const owner = await authenticate(request, env);
  if (!owner) return err(401, 'unauthorized', 'missing or invalid session token');
  if (await overLimit(env, 'id:' + owner, RATE_PER_MINUTE)) return rateLimited();
  const u = new URL(request.url);
  const id = u.searchParams.get('id') || randomToken(16);
  const buf = new Uint8Array(await request.arrayBuffer());
  if (buf.length === 0) return err(400, 'bad_blob', 'blob is empty');
  if (buf.length > MAX_BLOB_BYTES) return err(413, 'too_large', 'blob too large');
  const now = nowSec();
  const expires = now + ENVELOPE_TTL;
  await env.DB.prepare('INSERT INTO blobs(id, owner, data, created_at, expires_at) VALUES(?,?,?,?,?) ON CONFLICT(id) DO NOTHING')
    .bind(id, owner, b64uEncode(buf), now, expires)
    .run();
  return json(201, { id, expires_at: expires });
}

async function handleGetBlob(request, env, id) {
  const reader = await authenticate(request, env);
  if (!reader) return err(401, 'unauthorized', 'missing or invalid session token');
  if (await overLimit(env, 'id:' + reader, RATE_PER_MINUTE)) return rateLimited();
  const row = await env.DB.prepare('SELECT data, expires_at FROM blobs WHERE id = ?').bind(id).first();
  if (!row || row.expires_at < nowSec()) return err(404, 'no_blob', 'no such blob');
  // Any authenticated identity may read a blob: the id is an unguessable
  // capability, and the recipient of an attachment is never its uploader. Only
  // deleting is restricted to the owner, exactly as the Go relay does it.
  return new Response(b64uDecode(row.data), { status: 200, headers: { 'content-type': 'application/octet-stream', 'cache-control': 'no-store' } });
}

async function handleDeleteBlob(request, env, id) {
  const owner = await authenticate(request, env);
  if (!owner) return err(401, 'unauthorized', 'missing or invalid session token');
  if (await overLimit(env, 'id:' + owner, RATE_PER_MINUTE)) return rateLimited();
  await env.DB.prepare('DELETE FROM blobs WHERE id = ? AND owner = ?').bind(id, owner).run();
  return new Response(null, { status: 204 });
}

export default {
  async fetch(request, env, ctx) {
    // One request in fifty sweeps expired rows in the background. Waiting on it
    // would make that request slower, and a Worker has no timer to do it later.
    if (ctx && typeof ctx.waitUntil === 'function' && Math.random() < SWEEP_CHANCE) {
      ctx.waitUntil(purgeExpired(env).catch(() => {}));
    }
    const u = new URL(request.url);
    const path = u.pathname;
    const method = request.method;
    if (method === 'OPTIONS') {
      return new Response(null, {
        status: 204,
        headers: {
          'access-control-allow-origin': '*',
          'access-control-allow-headers': 'Authorization, Content-Type, X-Blob-Id',
          'access-control-allow-methods': 'GET, POST, PUT, DELETE, OPTIONS',
        },
      });
    }
    try {
      if (method === 'GET' && path === '/v1/healthz') return await handleHealth(env);
      if (method === 'GET' && path === '/v1/config') return handleConfig();
      if (method === 'POST' && path === '/v1/auth/challenge') return await handleChallenge(request, env);
      if (method === 'POST' && path === '/v1/auth/session') return await handleSession(request, env);
      if (method === 'DELETE' && path === '/v1/auth/session') return await handleLogout(request, env);
      if (method === 'PUT' && path === '/v1/keys') return await handlePutKeys(request, env);
      if (method === 'GET' && path.startsWith('/v1/keys/')) return await handleGetKeys(decodeURIComponent(path.slice('/v1/keys/'.length)), env);
      if (method === 'POST' && path === '/v1/envelopes') return await handlePostEnvelope(request, env);
      if (method === 'GET' && path === '/v1/envelopes') return await handleListEnvelopes(request, env);
      if (method === 'POST' && path === '/v1/envelopes/ack') return await handleAckEnvelopes(request, env);
      if (method === 'POST' && path === '/v1/blobs') return await handlePostBlob(request, env);
      if (method === 'GET' && path.startsWith('/v1/blobs/')) return await handleGetBlob(request, env, decodeURIComponent(path.slice('/v1/blobs/'.length)));
      if (method === 'DELETE' && path.startsWith('/v1/blobs/')) return await handleDeleteBlob(request, env, decodeURIComponent(path.slice('/v1/blobs/'.length)));
      return err(404, 'not_found', 'no such endpoint');
    } catch (e) {
      return err(500, 'internal', 'internal error: ' + (e && e.message ? e.message : 'unknown'));
    }
  },
};
