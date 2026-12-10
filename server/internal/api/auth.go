package api

import (
	"crypto/ed25519"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"net/http"
	"sync"
	"time"
)

// identityBytes is the length of an Ed25519 public key.
const identityBytes = ed25519.PublicKeySize

// challengeStore holds short-lived login nonces in memory.
type challengeStore struct {
	mu    sync.Mutex
	items map[string]challenge
	ttl   time.Duration
	now   func() time.Time
}

type challenge struct {
	nonce   string
	expires time.Time
}

func newChallengeStore(ttl time.Duration) *challengeStore {
	return &challengeStore{items: make(map[string]challenge), ttl: ttl, now: time.Now}
}

func (c *challengeStore) issue(identity string) (string, time.Time) {
	nonce := randomToken(32)
	exp := c.now().Add(c.ttl)
	c.mu.Lock()
	defer c.mu.Unlock()
	if len(c.items) > 50000 {
		for k, v := range c.items {
			if c.now().After(v.expires) {
				delete(c.items, k)
			}
		}
	}
	c.items[identity] = challenge{nonce: nonce, expires: exp}
	return nonce, exp
}

// consume returns the nonce for identity and removes it: a nonce is single use.
func (c *challengeStore) consume(identity string) (string, bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	ch, ok := c.items[identity]
	if !ok {
		return "", false
	}
	delete(c.items, identity)
	if c.now().After(ch.expires) {
		return "", false
	}
	return ch.nonce, true
}

func randomToken(n int) string {
	b := make([]byte, n)
	if _, err := rand.Read(b); err != nil {
		panic("crypto/rand failed: " + err.Error())
	}
	return base64.RawURLEncoding.EncodeToString(b)
}

// validIdentity reports whether s is a base64url-encoded 32-byte public key.
func validIdentity(s string) bool {
	b, err := base64.RawURLEncoding.DecodeString(s)
	return err == nil && len(b) == identityBytes
}

// identityKey decodes a validated identity into an Ed25519 public key.
func identityKey(s string) (ed25519.PublicKey, error) {
	b, err := base64.RawURLEncoding.DecodeString(s)
	if err != nil || len(b) != identityBytes {
		return nil, errors.New("invalid identity")
	}
	return ed25519.PublicKey(b), nil
}

// verifySignature checks sig over the ASCII bytes of nonce.
func verifySignature(identity, nonce, sigB64 string) bool {
	pub, err := identityKey(identity)
	if err != nil {
		return false
	}
	sig, err := base64.RawURLEncoding.DecodeString(sigB64)
	if err != nil || len(sig) != ed25519.SignatureSize {
		return false
	}
	return ed25519.Verify(pub, []byte(nonce), sig)
}

func hashToken(token string) []byte {
	sum := sha256.Sum256([]byte(token))
	return sum[:]
}

// bearerToken extracts the session token from the Authorization header.
func bearerToken(r *http.Request) string {
	h := r.Header.Get("Authorization")
	const prefix = "Bearer "
	if len(h) > len(prefix) && h[:len(prefix)] == prefix {
		return h[len(prefix):]
	}
	return ""
}
