package api

import (
	"bytes"
	"crypto/ed25519"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/azdinfahd75-create/nabd-messenger/server/internal/config"
	"github.com/azdinfahd75-create/nabd-messenger/server/internal/store"
)

type testEnv struct {
	t   *testing.T
	srv *Server
	hs  *httptest.Server
}

func newTestEnv(t *testing.T, tweak func(*config.Config)) *testEnv {
	t.Helper()
	cfg := config.Default()
	cfg.DBPath = ":memory:"
	cfg.RatePerMinute = 0 // disabled unless a test turns it on
	cfg.AuthRatePerMinute = 0
	if tweak != nil {
		tweak(&cfg)
	}
	st, err := store.Open(":memory:")
	if err != nil {
		t.Fatalf("open store: %v", err)
	}
	t.Cleanup(func() { _ = st.Close() })
	s := New(cfg, st)
	hs := httptest.NewServer(s.Handler())
	t.Cleanup(hs.Close)
	return &testEnv{t: t, srv: s, hs: hs}
}

func (e *testEnv) do(method, path string, body any, token string) (int, []byte) {
	e.t.Helper()
	var rdr io.Reader
	switch b := body.(type) {
	case nil:
		rdr = nil
	case []byte:
		rdr = bytes.NewReader(b)
	default:
		raw, err := json.Marshal(b)
		if err != nil {
			e.t.Fatalf("marshal body: %v", err)
		}
		rdr = bytes.NewReader(raw)
	}
	req, err := http.NewRequest(method, e.hs.URL+path, rdr)
	if err != nil {
		e.t.Fatalf("new request: %v", err)
	}
	if body != nil && token == "" {
		req.Header.Set("Content-Type", "application/json")
	}
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		e.t.Fatalf("do request: %v", err)
	}
	defer func() { _ = resp.Body.Close() }()
	out, _ := io.ReadAll(resp.Body)
	return resp.StatusCode, out
}

func newIdentity() (ed25519.PublicKey, ed25519.PrivateKey, string) {
	pub, priv, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		panic(err)
	}
	return pub, priv, base64.RawURLEncoding.EncodeToString(pub)
}

// login performs the full challenge/response flow and returns a session token.
func (e *testEnv) login(_ ed25519.PublicKey, priv ed25519.PrivateKey, identity string) string {
	e.t.Helper()
	code, body := e.do(http.MethodPost, "/v1/auth/challenge", map[string]string{"identity": identity}, "")
	if code != http.StatusOK {
		e.t.Fatalf("challenge: status %d body %s", code, body)
	}
	var ch struct {
		Nonce string `json:"nonce"`
	}
	if err := json.Unmarshal(body, &ch); err != nil {
		e.t.Fatalf("decode challenge: %v", err)
	}
	sig := base64.RawURLEncoding.EncodeToString(ed25519.Sign(priv, []byte(ch.Nonce)))
	code, body = e.do(http.MethodPost, "/v1/auth/session",
		map[string]string{"identity": identity, "nonce": ch.Nonce, "signature": sig}, "")
	if code != http.StatusOK {
		e.t.Fatalf("session: status %d body %s", code, body)
	}
	var sess struct {
		Token string `json:"token"`
	}
	if err := json.Unmarshal(body, &sess); err != nil {
		e.t.Fatalf("decode session: %v", err)
	}
	if sess.Token == "" {
		e.t.Fatal("empty session token")
	}
	return sess.Token
}

func TestHealthAndConfig(t *testing.T) {
	e := newTestEnv(t, nil)
	code, body := e.do(http.MethodGet, "/v1/healthz", nil, "")
	if code != http.StatusOK {
		t.Fatalf("health status %d", code)
	}
	if !strings.Contains(string(body), `"status":"ok"`) {
		t.Fatalf("unexpected health body: %s", body)
	}
	code, body = e.do(http.MethodGet, "/v1/config", nil, "")
	if code != http.StatusOK {
		t.Fatalf("config status %d", code)
	}
	var cfg struct {
		Protocol       int   `json:"protocol"`
		MaxEnvelopeLen int64 `json:"max_envelope_bytes"`
	}
	if err := json.Unmarshal(body, &cfg); err != nil {
		t.Fatalf("decode config: %v", err)
	}
	if cfg.Protocol != ProtocolVersion || cfg.MaxEnvelopeLen == 0 {
		t.Fatalf("unexpected config: %+v", cfg)
	}
}

func TestAuthRejectsBadSignatureAndReplay(t *testing.T) {
	e := newTestEnv(t, nil)
	_, priv, identity := newIdentity()
	_, otherPriv, _ := newIdentity()

	code, body := e.do(http.MethodPost, "/v1/auth/challenge", map[string]string{"identity": identity}, "")
	if code != http.StatusOK {
		t.Fatalf("challenge status %d: %s", code, body)
	}
	var ch struct {
		Nonce string `json:"nonce"`
	}
	_ = json.Unmarshal(body, &ch)

	// Signed by the wrong key.
	badSig := base64.RawURLEncoding.EncodeToString(ed25519.Sign(otherPriv, []byte(ch.Nonce)))
	code, _ = e.do(http.MethodPost, "/v1/auth/session",
		map[string]string{"identity": identity, "nonce": ch.Nonce, "signature": badSig}, "")
	if code != http.StatusUnauthorized {
		t.Fatalf("expected 401 for bad signature, got %d", code)
	}

	// The nonce was consumed by the failed attempt, so a correct signature now
	// must also fail: nonces are single use.
	goodSig := base64.RawURLEncoding.EncodeToString(ed25519.Sign(priv, []byte(ch.Nonce)))
	code, _ = e.do(http.MethodPost, "/v1/auth/session",
		map[string]string{"identity": identity, "nonce": ch.Nonce, "signature": goodSig}, "")
	if code != http.StatusUnauthorized {
		t.Fatalf("expected 401 for reused nonce, got %d", code)
	}

	// A fresh flow succeeds, and the token is then usable.
	tok := e.login(nil, priv, identity)
	code, _ = e.do(http.MethodGet, "/v1/envelopes", nil, tok)
	if code != http.StatusOK {
		t.Fatalf("expected 200 with fresh token, got %d", code)
	}
}

func TestAuthRejectsMalformedIdentity(t *testing.T) {
	e := newTestEnv(t, nil)
	for _, id := range []string{"", "not-base64!!", base64.RawURLEncoding.EncodeToString([]byte("short"))} {
		code, _ := e.do(http.MethodPost, "/v1/auth/challenge", map[string]string{"identity": id}, "")
		if code != http.StatusBadRequest {
			t.Fatalf("identity %q: expected 400, got %d", id, code)
		}
	}
}

func TestProtectedEndpointsRequireToken(t *testing.T) {
	e := newTestEnv(t, nil)
	for _, tc := range []struct{ method, path string }{
		{http.MethodGet, "/v1/envelopes"},
		{http.MethodPost, "/v1/envelopes"},
		{http.MethodPost, "/v1/envelopes/ack"},
		{http.MethodPost, "/v1/blobs"},
		{http.MethodDelete, "/v1/auth/session"},
	} {
		code, _ := e.do(tc.method, tc.path, map[string]string{}, "")
		if code != http.StatusUnauthorized {
			t.Fatalf("%s %s: expected 401, got %d", tc.method, tc.path, code)
		}
	}
}

func TestEnvelopeLifecycle(t *testing.T) {
	e := newTestEnv(t, nil)
	_, alicePriv, alice := newIdentity()
	_, bobPriv, bob := newIdentity()
	aliceTok := e.login(nil, alicePriv, alice)
	bobTok := e.login(nil, bobPriv, bob)

	payload := base64.RawURLEncoding.EncodeToString([]byte("sealed-bytes"))
	code, body := e.do(http.MethodPost, "/v1/envelopes",
		map[string]any{"to": bob, "id": "env-1", "ciphertext": payload}, aliceTok)
	if code != http.StatusCreated {
		t.Fatalf("post envelope: status %d body %s", code, body)
	}

	// Idempotent retry with the same id must not duplicate.
	code, _ = e.do(http.MethodPost, "/v1/envelopes",
		map[string]any{"to": bob, "id": "env-1", "ciphertext": payload}, aliceTok)
	if code != http.StatusCreated {
		t.Fatalf("retry envelope: status %d", code)
	}

	code, body = e.do(http.MethodGet, "/v1/envelopes", nil, bobTok)
	if code != http.StatusOK {
		t.Fatalf("list envelopes: status %d", code)
	}
	var list struct {
		Count     int `json:"count"`
		Envelopes []struct {
			ID         string `json:"id"`
			From       string `json:"from"`
			Ciphertext string `json:"ciphertext"`
		} `json:"envelopes"`
	}
	if err := json.Unmarshal(body, &list); err != nil {
		t.Fatalf("decode list: %v", err)
	}
	if list.Count != 1 {
		t.Fatalf("expected exactly 1 envelope after retry, got %d", list.Count)
	}
	if list.Envelopes[0].From != alice {
		t.Fatalf("expected sender to be the authenticated identity, got %s", list.Envelopes[0].From)
	}
	if list.Envelopes[0].Ciphertext != payload {
		t.Fatalf("ciphertext round trip mismatch")
	}

	// Alice must not see Bob's mail.
	code, body = e.do(http.MethodGet, "/v1/envelopes", nil, aliceTok)
	if code != http.StatusOK || !strings.Contains(string(body), `"count":0`) {
		t.Fatalf("alice should have an empty mailbox, got %d %s", code, body)
	}

	code, body = e.do(http.MethodPost, "/v1/envelopes/ack", map[string]any{"ids": []string{"env-1"}}, bobTok)
	if code != http.StatusOK || !strings.Contains(string(body), `"deleted":1`) {
		t.Fatalf("ack: status %d body %s", code, body)
	}
	code, body = e.do(http.MethodGet, "/v1/envelopes", nil, bobTok)
	if !strings.Contains(string(body), `"count":0`) {
		t.Fatalf("mailbox should be empty after ack: %s", body)
	}
}

func TestEnvelopeQuota(t *testing.T) {
	e := newTestEnv(t, func(c *config.Config) { c.MaxEnvelopesPerUser = 2 })
	_, alicePriv, alice := newIdentity()
	_, bobPriv, bob := newIdentity()
	aliceTok := e.login(nil, alicePriv, alice)
	_ = e.login(nil, bobPriv, bob)
	payload := base64.RawURLEncoding.EncodeToString([]byte("x"))
	for i := 0; i < 2; i++ {
		code, body := e.do(http.MethodPost, "/v1/envelopes",
			map[string]any{"to": bob, "id": fmt.Sprintf("e%d", i), "ciphertext": payload}, aliceTok)
		if code != http.StatusCreated {
			t.Fatalf("envelope %d: status %d body %s", i, code, body)
		}
	}
	code, _ := e.do(http.MethodPost, "/v1/envelopes",
		map[string]any{"to": bob, "id": "e3", "ciphertext": payload}, aliceTok)
	if code != http.StatusInsufficientStorage {
		t.Fatalf("expected 507 when mailbox full, got %d", code)
	}
}

func TestEnvelopeSizeLimit(t *testing.T) {
	e := newTestEnv(t, func(c *config.Config) { c.MaxEnvelopeBytes = 64 })
	_, alicePriv, alice := newIdentity()
	_, _, bob := newIdentity()
	aliceTok := e.login(nil, alicePriv, alice)
	big := base64.RawURLEncoding.EncodeToString(bytes.Repeat([]byte("a"), 200))
	code, _ := e.do(http.MethodPost, "/v1/envelopes",
		map[string]any{"to": bob, "id": "big", "ciphertext": big}, aliceTok)
	if code != http.StatusRequestEntityTooLarge {
		t.Fatalf("expected 413 for oversized envelope, got %d", code)
	}
}

func TestPrekeyBundleRoundTrip(t *testing.T) {
	e := newTestEnv(t, nil)
	_, alicePriv, alice := newIdentity()
	aliceTok := e.login(nil, alicePriv, alice)

	bundle := []byte(`{"identity":"abc","signed_prekey":"def","one_time_prekeys":["g","h"]}`)
	code, body := e.do(http.MethodPut, "/v1/keys", bundle, aliceTok)
	if code != http.StatusNoContent {
		t.Fatalf("put keys: status %d body %s", code, body)
	}
	// Reading a bundle needs no session: it is public key material.
	code, body = e.do(http.MethodGet, "/v1/keys/"+alice, nil, "")
	if code != http.StatusOK {
		t.Fatalf("get keys: status %d", code)
	}
	if !bytes.Equal(body, bundle) {
		t.Fatalf("bundle mismatch: %s", body)
	}
	_, _, stranger := newIdentity()
	code, _ = e.do(http.MethodGet, "/v1/keys/"+stranger, nil, "")
	if code != http.StatusNotFound {
		t.Fatalf("expected 404 for unknown identity, got %d", code)
	}
	code, _ = e.do(http.MethodPut, "/v1/keys", []byte("not json"), aliceTok)
	if code != http.StatusBadRequest {
		t.Fatalf("expected 400 for non-JSON bundle, got %d", code)
	}
}

func TestOneTimePreKeyIsHandedOutOnce(t *testing.T) {
	e := newTestEnv(t, nil)
	_, alicePriv, alice := newIdentity()
	aliceTok := e.login(nil, alicePriv, alice)

	bundle := []byte(`{"identity":"abc","opks":[{"id":1,"pub":"a"},{"id":2,"pub":"b"},{"id":3,"pub":"c"}]}`)
	if code, body := e.do(http.MethodPut, "/v1/keys", bundle, aliceTok); code != http.StatusNoContent {
		t.Fatalf("put keys: status %d body %s", code, body)
	}
	seen := map[string]bool{}
	for i := 0; i < 3; i++ {
		code, body := e.do(http.MethodGet, "/v1/keys/"+alice, nil, "")
		if code != http.StatusOK {
			t.Fatalf("get keys: status %d", code)
		}
		var got struct {
			OPKs []struct {
				ID  int    `json:"id"`
				Pub string `json:"pub"`
			} `json:"opks"`
		}
		if err := json.Unmarshal(body, &got); err != nil {
			t.Fatalf("bundle is not JSON: %s", body)
		}
		if len(got.OPKs) != 1 {
			t.Fatalf("fetch %d served %d one-time prekeys, want exactly 1: %s", i, len(got.OPKs), body)
		}
		if seen[got.OPKs[0].Pub] {
			t.Fatalf("one-time prekey %q was served twice", got.OPKs[0].Pub)
		}
		seen[got.OPKs[0].Pub] = true
	}
	// Nothing left: the bundle is still served, with no one-time prekey, because
	// a session can start without one.
	code, body := e.do(http.MethodGet, "/v1/keys/"+alice, nil, "")
	if code != http.StatusOK {
		t.Fatalf("get keys after drain: status %d", code)
	}
	var empty struct {
		OPKs []any `json:"opks"`
	}
	if err := json.Unmarshal(body, &empty); err != nil {
		t.Fatalf("drained bundle is not JSON: %s", body)
	}
	if len(empty.OPKs) != 0 {
		t.Fatalf("drained bundle still offers %d prekeys: %s", len(empty.OPKs), body)
	}
}

func TestBlobLifecycle(t *testing.T) {
	e := newTestEnv(t, nil)
	_, alicePriv, alice := newIdentity()
	_, bobPriv, bob := newIdentity()
	aliceTok := e.login(nil, alicePriv, alice)
	bobTok := e.login(nil, bobPriv, bob)

	payload := bytes.Repeat([]byte("encrypted-blob"), 100)
	code, body := e.do(http.MethodPost, "/v1/blobs?id=blob-abc123", payload, aliceTok)
	if code != http.StatusCreated {
		t.Fatalf("post blob: status %d body %s", code, body)
	}

	// The recipient can fetch it by id (the id is the capability).
	code, got := e.do(http.MethodGet, "/v1/blobs/blob-abc123", nil, bobTok)
	if code != http.StatusOK || !bytes.Equal(got, payload) {
		t.Fatalf("get blob: status %d len %d", code, len(got))
	}

	// A non-owner delete is a no-op, so the blob survives.
	code, _ = e.do(http.MethodDelete, "/v1/blobs/blob-abc123", nil, bobTok)
	if code != http.StatusNoContent {
		t.Fatalf("delete returned %d", code)
	}
	code, _ = e.do(http.MethodGet, "/v1/blobs/blob-abc123", nil, aliceTok)
	if code != http.StatusOK {
		t.Fatalf("blob should still exist after a non-owner delete, got %d", code)
	}

	// The owner can delete it.
	code, _ = e.do(http.MethodDelete, "/v1/blobs/blob-abc123", nil, aliceTok)
	if code != http.StatusNoContent {
		t.Fatalf("owner delete returned %d", code)
	}
	code, _ = e.do(http.MethodGet, "/v1/blobs/blob-abc123", nil, aliceTok)
	if code != http.StatusNotFound {
		t.Fatalf("expected 404 after owner delete, got %d", code)
	}
}

func TestBlobSizeLimit(t *testing.T) {
	e := newTestEnv(t, func(c *config.Config) { c.MaxBlobBytes = 32 })
	_, alicePriv, alice := newIdentity()
	aliceTok := e.login(nil, alicePriv, alice)
	code, _ := e.do(http.MethodPost, "/v1/blobs", bytes.Repeat([]byte("z"), 500), aliceTok)
	if code != http.StatusRequestEntityTooLarge {
		t.Fatalf("expected 413, got %d", code)
	}
}

func TestRateLimit(t *testing.T) {
	e := newTestEnv(t, func(c *config.Config) { c.AuthRatePerMinute = 2 })
	_, _, identity := newIdentity()
	for i := 0; i < 2; i++ {
		code, _ := e.do(http.MethodPost, "/v1/auth/challenge", map[string]string{"identity": identity}, "")
		if code != http.StatusOK {
			t.Fatalf("challenge %d: expected 200, got %d", i, code)
		}
	}
	code, body := e.do(http.MethodPost, "/v1/auth/challenge", map[string]string{"identity": identity}, "")
	if code != http.StatusTooManyRequests {
		t.Fatalf("expected 429 after the limit, got %d body %s", code, body)
	}
}

func TestPurgeExpired(t *testing.T) {
	st, err := store.Open(":memory:")
	if err != nil {
		t.Fatalf("open: %v", err)
	}
	defer func() { _ = st.Close() }()
	ctx := t.Context()
	now := time.Now()
	past := now.Add(-time.Hour)
	if err := st.PutEnvelope(ctx, store.Envelope{
		ID: "old", Recipient: "r", Sender: "s", Ciphertext: []byte("x"),
		CreatedAt: past.Unix(), ExpiresAt: past.Unix(),
	}, 0); err != nil {
		t.Fatalf("put: %v", err)
	}
	if err := st.PutEnvelope(ctx, store.Envelope{
		ID: "fresh", Recipient: "r", Sender: "s", Ciphertext: []byte("y"),
		CreatedAt: now.Unix(), ExpiresAt: now.Add(time.Hour).Unix(),
	}, 0); err != nil {
		t.Fatalf("put: %v", err)
	}
	env, blobs, sessions, err := st.PurgeExpired(ctx, now)
	if err != nil {
		t.Fatalf("purge: %v", err)
	}
	if env != 1 || blobs != 0 || sessions != 0 {
		t.Fatalf("expected 1 envelope purged, got env=%d blobs=%d sessions=%d", env, blobs, sessions)
	}
	left, err := st.ListEnvelopes(ctx, "r", 10, now)
	if err != nil {
		t.Fatalf("list: %v", err)
	}
	if len(left) != 1 || left[0].ID != "fresh" {
		t.Fatalf("unexpected remaining envelopes: %+v", left)
	}
}

func TestEnvelopeExpiredNotDelivered(t *testing.T) {
	e := newTestEnv(t, nil)
	_, alicePriv, alice := newIdentity()
	_, bobPriv, bob := newIdentity()
	aliceTok := e.login(nil, alicePriv, alice)
	bobTok := e.login(nil, bobPriv, bob)
	payload := base64.RawURLEncoding.EncodeToString([]byte("x"))
	code, _ := e.do(http.MethodPost, "/v1/envelopes",
		map[string]any{"to": bob, "id": "ttl", "ciphertext": payload, "ttl_seconds": 1}, aliceTok)
	if code != http.StatusCreated {
		t.Fatalf("post: %d", code)
	}
	// Move the relay clock forward instead of sleeping.
	e.srv.now = func() time.Time { return time.Now().Add(3 * time.Second) }
	code, body := e.do(http.MethodGet, "/v1/envelopes", nil, bobTok)
	if code != http.StatusOK || !strings.Contains(string(body), `"count":0`) {
		t.Fatalf("expired envelope must not be delivered: %d %s", code, body)
	}
}
