CREATE TABLE IF NOT EXISTS identities (
  identity   TEXT PRIMARY KEY,
  first_seen INTEGER NOT NULL,
  last_seen  INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS challenges (
  identity   TEXT PRIMARY KEY,
  nonce      TEXT NOT NULL,
  expires_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS prekey_bundles (
  identity   TEXT PRIMARY KEY,
  bundle     TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS sessions (
  token_hash TEXT PRIMARY KEY,
  identity   TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS sessions_identity ON sessions(identity);
CREATE TABLE IF NOT EXISTS envelopes (
  id         TEXT NOT NULL,
  recipient  TEXT NOT NULL,
  sender     TEXT NOT NULL,
  ciphertext TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL,
  PRIMARY KEY (recipient, id)
);
CREATE INDEX IF NOT EXISTS envelopes_recipient ON envelopes(recipient, created_at);
CREATE INDEX IF NOT EXISTS envelopes_expiry ON envelopes(expires_at);
CREATE TABLE IF NOT EXISTS blobs (
  id         TEXT PRIMARY KEY,
  owner      TEXT NOT NULL,
  data       TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS blobs_expiry ON blobs(expires_at);

-- One fixed-window counter per bucket per minute. A bucket is "id:<identity>"
-- for a signed-in caller or "auth:<identity>" for the challenge and session
-- endpoints, which have no session yet.
CREATE TABLE IF NOT EXISTS rate_limits (
  bucket       TEXT PRIMARY KEY,
  window_start INTEGER NOT NULL,
  count        INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS rate_limits_window ON rate_limits(window_start);
