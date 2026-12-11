// Package store is the relay's persistence layer: SQLite, no ORM.
//
// The relay only ever stores what it cannot avoid storing: a public prekey
// bundle, opaque sealed envelopes waiting for delivery, and opaque encrypted
// blobs. It never sees plaintext, contact lists or message metadata beyond the
// routing identity a recipient already knows (see docs/THREAT_MODEL.md).
package store

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"time"

	_ "modernc.org/sqlite"
)

// ErrNotFound is returned when a row does not exist or has expired.
var ErrNotFound = errors.New("not found")

// ErrQuota is returned when a recipient's mailbox is full.
var ErrQuota = errors.New("mailbox quota exceeded")

// Envelope is a sealed message waiting for its recipient.
type Envelope struct {
	ID         string
	Recipient  string
	Sender     string
	Ciphertext []byte
	CreatedAt  int64
	ExpiresAt  int64
}

// Blob is an opaque encrypted attachment.
type Blob struct {
	ID        string
	Owner     string
	Data      []byte
	CreatedAt int64
	ExpiresAt int64
}

// Store wraps the SQLite database.
type Store struct {
	db *sql.DB
}

const schema = `
CREATE TABLE IF NOT EXISTS identities (
  identity   TEXT PRIMARY KEY,
  created_at INTEGER NOT NULL,
  last_seen  INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS prekey_bundles (
  identity   TEXT PRIMARY KEY,
  bundle     BLOB NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS sessions (
  token_hash BLOB PRIMARY KEY,
  identity   TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS sessions_identity ON sessions(identity);
CREATE TABLE IF NOT EXISTS envelopes (
  id         TEXT NOT NULL,
  recipient  TEXT NOT NULL,
  sender     TEXT NOT NULL,
  ciphertext BLOB NOT NULL,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL,
  PRIMARY KEY (recipient, id)
);
CREATE INDEX IF NOT EXISTS envelopes_recipient ON envelopes(recipient, created_at);
CREATE INDEX IF NOT EXISTS envelopes_expiry ON envelopes(expires_at);
CREATE TABLE IF NOT EXISTS blobs (
  id         TEXT PRIMARY KEY,
  owner      TEXT NOT NULL,
  data       BLOB NOT NULL,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS blobs_expiry ON blobs(expires_at);
`

// Open opens (and migrates) the database at path. The special path ":memory:"
// opens a private in-memory database, which the tests use.
func Open(path string) (*Store, error) {
	dsn := path
	if path != ":memory:" {
		if dir := filepath.Dir(path); dir != "" && dir != "." {
			if err := os.MkdirAll(dir, 0o750); err != nil {
				return nil, fmt.Errorf("create data dir: %w", err)
			}
		}
		dsn = "file:" + path + "?_pragma=journal_mode(WAL)&_pragma=busy_timeout(5000)&_pragma=foreign_keys(1)"
	}
	db, err := sql.Open("sqlite", dsn)
	if err != nil {
		return nil, fmt.Errorf("open sqlite: %w", err)
	}
	if path == ":memory:" {
		// A single connection keeps the in-memory database alive and shared.
		db.SetMaxOpenConns(1)
	}
	if _, err := db.Exec(schema); err != nil {
		_ = db.Close()
		return nil, fmt.Errorf("migrate: %w", err)
	}
	return &Store{db: db}, nil
}

// Close closes the database.
func (s *Store) Close() error { return s.db.Close() }

// DB exposes the underlying handle for health checks.
func (s *Store) DB() *sql.DB { return s.db }

// TouchIdentity records that an identity was seen.
func (s *Store) TouchIdentity(ctx context.Context, identity string, now time.Time) error {
	_, err := s.db.ExecContext(ctx,
		`INSERT INTO identities(identity, created_at, last_seen) VALUES(?,?,?)
		 ON CONFLICT(identity) DO UPDATE SET last_seen=excluded.last_seen`,
		identity, now.Unix(), now.Unix())
	return err
}

// PutBundle stores (or replaces) an identity's prekey bundle.
func (s *Store) PutBundle(ctx context.Context, identity string, bundle []byte, now time.Time) error {
	_, err := s.db.ExecContext(ctx,
		`INSERT INTO prekey_bundles(identity, bundle, updated_at) VALUES(?,?,?)
		 ON CONFLICT(identity) DO UPDATE SET bundle=excluded.bundle, updated_at=excluded.updated_at`,
		identity, bundle, now.Unix())
	return err
}

// GetBundle returns an identity's prekey bundle.
func (s *Store) GetBundle(ctx context.Context, identity string) ([]byte, error) {
	var b []byte
	err := s.db.QueryRowContext(ctx, `SELECT bundle FROM prekey_bundles WHERE identity=?`, identity).Scan(&b)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, ErrNotFound
	}
	return b, err
}

// TakeBundle returns an identity's prekey bundle with at most one one-time
// prekey, and removes that prekey from the stored bundle.
//
// A one-time prekey is only worth its name if it is handed out once: serving
// the same ten to everybody means two people who write at the same moment share
// a prekey, and anybody who fetches the bundle can drain it. The exchange is a
// compare-and-swap on the stored text, retried a few times, so two concurrent
// fetches cannot both take the same key.
func (s *Store) TakeBundle(ctx context.Context, identity string, now time.Time) ([]byte, error) {
	for attempt := 0; attempt < 4; attempt++ {
		var stored []byte
		err := s.db.QueryRowContext(ctx, `SELECT bundle FROM prekey_bundles WHERE identity=?`, identity).Scan(&stored)
		if errors.Is(err, sql.ErrNoRows) {
			return nil, ErrNotFound
		}
		if err != nil {
			return nil, err
		}
		var bundle map[string]json.RawMessage
		if err := json.Unmarshal(stored, &bundle); err != nil {
			// Stored bytes we cannot read: serve them as they are rather than
			// inventing a shape.
			return stored, nil
		}
		var opks []json.RawMessage
		if raw, ok := bundle["opks"]; ok {
			_ = json.Unmarshal(raw, &opks)
		}
		if len(opks) == 0 {
			return stored, nil
		}
		served := map[string]json.RawMessage{}
		for k, v := range bundle {
			served[k] = v
		}
		oneOPK, _ := json.Marshal(opks[:1])
		served["opks"] = oneOPK
		remaining := map[string]json.RawMessage{}
		for k, v := range bundle {
			remaining[k] = v
		}
		rest, _ := json.Marshal(opks[1:])
		remaining["opks"] = rest
		servedBytes, _ := json.Marshal(served)
		remainingBytes, _ := json.Marshal(remaining)
		res, err := s.db.ExecContext(ctx,
			`UPDATE prekey_bundles SET bundle=?, updated_at=? WHERE identity=? AND bundle=?`,
			remainingBytes, now.Unix(), identity, stored)
		if err != nil {
			return nil, err
		}
		if n, _ := res.RowsAffected(); n == 1 {
			return servedBytes, nil
		}
	}
	// Someone else kept winning the race. Serving a bundle with no one-time
	// prekey is correct, if weaker, and never hands the same key out twice.
	return nil, ErrNotFound
}

// CreateSession stores a hashed session token.
func (s *Store) CreateSession(ctx context.Context, tokenHash []byte, identity string, expires time.Time, now time.Time) error {
	_, err := s.db.ExecContext(ctx,
		`INSERT INTO sessions(token_hash, identity, created_at, expires_at) VALUES(?,?,?,?)`,
		tokenHash, identity, now.Unix(), expires.Unix())
	return err
}

// SessionIdentity resolves a hashed token to its identity, rejecting expired tokens.
func (s *Store) SessionIdentity(ctx context.Context, tokenHash []byte, now time.Time) (string, error) {
	var identity string
	var expires int64
	err := s.db.QueryRowContext(ctx,
		`SELECT identity, expires_at FROM sessions WHERE token_hash=?`, tokenHash).Scan(&identity, &expires)
	if errors.Is(err, sql.ErrNoRows) {
		return "", ErrNotFound
	}
	if err != nil {
		return "", err
	}
	if expires <= now.Unix() {
		return "", ErrNotFound
	}
	return identity, nil
}

// DeleteSession revokes one session token.
func (s *Store) DeleteSession(ctx context.Context, tokenHash []byte) error {
	_, err := s.db.ExecContext(ctx, `DELETE FROM sessions WHERE token_hash=?`, tokenHash)
	return err
}

// PutEnvelope stores a sealed envelope, enforcing the recipient's mailbox quota.
func (s *Store) PutEnvelope(ctx context.Context, e Envelope, maxPerUser int) error {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback() }()
	if maxPerUser > 0 {
		var n int
		if err := tx.QueryRowContext(ctx,
			`SELECT COUNT(*) FROM envelopes WHERE recipient=?`, e.Recipient).Scan(&n); err != nil {
			return err
		}
		if n >= maxPerUser {
			return ErrQuota
		}
	}
	if _, err := tx.ExecContext(ctx,
		`INSERT INTO envelopes(id, recipient, sender, ciphertext, created_at, expires_at) VALUES(?,?,?,?,?,?)
		 ON CONFLICT(recipient, id) DO NOTHING`,
		e.ID, e.Recipient, e.Sender, e.Ciphertext, e.CreatedAt, e.ExpiresAt); err != nil {
		return err
	}
	return tx.Commit()
}

// ListEnvelopes returns a recipient's pending envelopes, oldest first.
func (s *Store) ListEnvelopes(ctx context.Context, recipient string, limit int, now time.Time) ([]Envelope, error) {
	if limit <= 0 {
		limit = 100
	}
	rows, err := s.db.QueryContext(ctx,
		`SELECT id, recipient, sender, ciphertext, created_at, expires_at FROM envelopes
		 WHERE recipient=? AND expires_at > ? ORDER BY created_at ASC LIMIT ?`,
		recipient, now.Unix(), limit)
	if err != nil {
		return nil, err
	}
	defer func() { _ = rows.Close() }()
	out := make([]Envelope, 0, 16)
	for rows.Next() {
		var e Envelope
		if err := rows.Scan(&e.ID, &e.Recipient, &e.Sender, &e.Ciphertext, &e.CreatedAt, &e.ExpiresAt); err != nil {
			return nil, err
		}
		out = append(out, e)
	}
	return out, rows.Err()
}

// AckEnvelopes deletes the envelopes the recipient confirmed it received.
func (s *Store) AckEnvelopes(ctx context.Context, recipient string, ids []string) (int64, error) {
	var total int64
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return 0, err
	}
	defer func() { _ = tx.Rollback() }()
	for _, id := range ids {
		res, err := tx.ExecContext(ctx, `DELETE FROM envelopes WHERE id=? AND recipient=?`, id, recipient)
		if err != nil {
			return total, err
		}
		n, _ := res.RowsAffected()
		total += n
	}
	if err := tx.Commit(); err != nil {
		return 0, err
	}
	return total, nil
}

// CountEnvelopes counts a recipient's pending envelopes.
func (s *Store) CountEnvelopes(ctx context.Context, recipient string) (int, error) {
	var n int
	err := s.db.QueryRowContext(ctx,
		`SELECT COUNT(*) FROM envelopes WHERE recipient=? AND expires_at > ?`,
		recipient, time.Now().Unix()).Scan(&n)
	return n, err
}

// PutBlob stores an opaque encrypted blob.
func (s *Store) PutBlob(ctx context.Context, b Blob) error {
	_, err := s.db.ExecContext(ctx,
		`INSERT INTO blobs(id, owner, data, created_at, expires_at) VALUES(?,?,?,?,?)
		 ON CONFLICT(id) DO NOTHING`,
		b.ID, b.Owner, b.Data, b.CreatedAt, b.ExpiresAt)
	return err
}

// GetBlob returns a blob by its unguessable id. The id is a capability: any
// authenticated caller who knows it may fetch the (still encrypted) blob.
func (s *Store) GetBlob(ctx context.Context, id string, now time.Time) (*Blob, error) {
	var b Blob
	err := s.db.QueryRowContext(ctx,
		`SELECT id, owner, data, created_at, expires_at FROM blobs WHERE id=? AND expires_at > ?`,
		id, now.Unix()).Scan(&b.ID, &b.Owner, &b.Data, &b.CreatedAt, &b.ExpiresAt)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, err
	}
	return &b, nil
}

// DeleteBlob deletes a blob owned by owner.
func (s *Store) DeleteBlob(ctx context.Context, id, owner string) error {
	_, err := s.db.ExecContext(ctx, `DELETE FROM blobs WHERE id=? AND owner=?`, id, owner)
	return err
}

// PurgeExpired removes expired rows. It runs on a timer and on startup.
func (s *Store) PurgeExpired(ctx context.Context, now time.Time) (envelopes, blobs, sessions int64, err error) {
	res, err := s.db.ExecContext(ctx, `DELETE FROM envelopes WHERE expires_at <= ?`, now.Unix())
	if err != nil {
		return 0, 0, 0, err
	}
	envelopes, _ = res.RowsAffected()
	res, err = s.db.ExecContext(ctx, `DELETE FROM blobs WHERE expires_at <= ?`, now.Unix())
	if err != nil {
		return envelopes, 0, 0, err
	}
	blobs, _ = res.RowsAffected()
	res, err = s.db.ExecContext(ctx, `DELETE FROM sessions WHERE expires_at <= ?`, now.Unix())
	if err != nil {
		return envelopes, blobs, 0, err
	}
	sessions, _ = res.RowsAffected()
	return envelopes, blobs, sessions, nil
}
