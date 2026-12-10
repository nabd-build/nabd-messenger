package api

import (
	"crypto/ed25519"
	"encoding/base64"
	"encoding/json"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

func TestWebSocketWakeIsContentFree(t *testing.T) {
	e := newTestEnv(t, nil)
	_, alicePriv, alice := newIdentity()
	_, bobPriv, bob := newIdentity()
	aliceTok := e.login(nil, alicePriv, alice)
	bobTok := e.login(nil, bobPriv, bob)

	wsURL := "ws" + strings.TrimPrefix(e.hs.URL, "http") + "/v1/ws?token=" + bobTok
	conn, _, err := websocket.DefaultDialer.Dial(wsURL, nil)
	if err != nil {
		t.Fatalf("dial ws: %v", err)
	}
	defer func() { _ = conn.Close() }()

	// The relay greets a fresh socket with the current pending count.
	_ = conn.SetReadDeadline(time.Now().Add(3 * time.Second))
	_, first, err := conn.ReadMessage()
	if err != nil {
		t.Fatalf("read greeting: %v", err)
	}
	var greet struct {
		Type    string `json:"type"`
		Pending int    `json:"pending"`
	}
	if err := json.Unmarshal(first, &greet); err != nil {
		t.Fatalf("decode greeting: %v", err)
	}
	if greet.Type != "wake" || greet.Pending != 0 {
		t.Fatalf("unexpected greeting: %s", first)
	}

	payload := base64.RawURLEncoding.EncodeToString([]byte("sealed"))
	code, body := e.do(http.MethodPost, "/v1/envelopes",
		map[string]any{"to": bob, "id": "ws-1", "ciphertext": payload}, aliceTok)
	if code != http.StatusCreated {
		t.Fatalf("post envelope: %d %s", code, body)
	}

	_ = conn.SetReadDeadline(time.Now().Add(3 * time.Second))
	_, msg, err := conn.ReadMessage()
	if err != nil {
		t.Fatalf("read wake: %v", err)
	}
	var wake struct {
		Type    string `json:"type"`
		Pending int    `json:"pending"`
	}
	if err := json.Unmarshal(msg, &wake); err != nil {
		t.Fatalf("decode wake: %v", err)
	}
	if wake.Type != "wake" || wake.Pending != 1 {
		t.Fatalf("unexpected wake payload: %s", msg)
	}
	// The push must not leak who sent it or what it contains.
	for _, leak := range []string{alice, "sealed", "ciphertext"} {
		if strings.Contains(string(msg), leak) {
			t.Fatalf("wake payload leaks %q: %s", leak, msg)
		}
	}
}

func TestWebSocketRequiresToken(t *testing.T) {
	e := newTestEnv(t, nil)
	wsURL := "ws" + strings.TrimPrefix(e.hs.URL, "http") + "/v1/ws"
	conn, resp, err := websocket.DefaultDialer.Dial(wsURL, nil)
	if err == nil {
		_ = conn.Close()
		t.Fatal("expected the upgrade to be refused without a token")
	}
	if resp == nil || resp.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected 401, got %+v", resp)
	}
}

// ed25519 is used through newIdentity in the shared test helpers; this keeps the
// import meaningful if helpers move.
var _ = ed25519.PublicKeySize
