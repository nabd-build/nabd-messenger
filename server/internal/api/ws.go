package api

import (
	"encoding/json"
	"log/slog"
	"net/http"
	"sync"
	"time"

	"github.com/gorilla/websocket"
)

// wakeMessage is the only thing the relay ever pushes: a content-free hint that
// something is waiting. It carries no sender, no body and no type of content.
type wakeMessage struct {
	Type    string `json:"type"`
	Pending int    `json:"pending"`
	TS      int64  `json:"ts"`
}

// Hub tracks live WebSocket sessions per identity so the relay can wake a
// device without knowing anything about the message it is delivering.
type Hub struct {
	mu    sync.RWMutex
	conns map[string]map[*wsClient]struct{}
}

func newHub() *Hub { return &Hub{conns: make(map[string]map[*wsClient]struct{})} }

type wsClient struct {
	conn *websocket.Conn
	out  chan []byte
}

func (h *Hub) add(identity string, c *wsClient) {
	h.mu.Lock()
	defer h.mu.Unlock()
	set, ok := h.conns[identity]
	if !ok {
		set = make(map[*wsClient]struct{})
		h.conns[identity] = set
	}
	set[c] = struct{}{}
}

func (h *Hub) remove(identity string, c *wsClient) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if set, ok := h.conns[identity]; ok {
		delete(set, c)
		if len(set) == 0 {
			delete(h.conns, identity)
		}
	}
}

// wake tells every live device of identity that pending items are waiting.
func (h *Hub) wake(identity string, pending int) {
	payload, err := json.Marshal(wakeMessage{Type: "wake", Pending: pending, TS: time.Now().Unix()})
	if err != nil {
		return
	}
	h.mu.RLock()
	set := h.conns[identity]
	targets := make([]*wsClient, 0, len(set))
	for c := range set {
		targets = append(targets, c)
	}
	h.mu.RUnlock()
	for _, c := range targets {
		select {
		case c.out <- payload:
		default: // slow client: drop the hint, it will poll instead
		}
	}
}

// online reports how many devices are connected for identity.
func (h *Hub) online(identity string) int {
	h.mu.RLock()
	defer h.mu.RUnlock()
	return len(h.conns[identity])
}

var upgrader = websocket.Upgrader{
	ReadBufferSize:  1024,
	WriteBufferSize: 1024,
	// The relay is an API server for native apps, not a browser site; the
	// origin check is therefore configurable and defaults to allowing all.
	CheckOrigin: func(r *http.Request) bool { return true },
}

func (s *Server) handleWS(w http.ResponseWriter, r *http.Request) {
	identity, ok := s.authenticate(r)
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "missing or invalid session token")
		return
	}
	conn, err := upgrader.Upgrade(w, r, nil)
	if err != nil {
		return // Upgrade already replied
	}
	client := &wsClient{conn: conn, out: make(chan []byte, 8)}
	s.hub.add(identity, client)
	defer func() {
		s.hub.remove(identity, client)
		_ = conn.Close()
	}()

	// Writer.
	go func() {
		ticker := time.NewTicker(30 * time.Second)
		defer ticker.Stop()
		for {
			select {
			case msg, ok := <-client.out:
				if !ok {
					return
				}
				_ = conn.SetWriteDeadline(time.Now().Add(10 * time.Second))
				if err := conn.WriteMessage(websocket.TextMessage, msg); err != nil {
					return
				}
			case <-ticker.C:
				_ = conn.SetWriteDeadline(time.Now().Add(10 * time.Second))
				if err := conn.WriteMessage(websocket.PingMessage, nil); err != nil {
					return
				}
			}
		}
	}()

	// Tell the client immediately how much is waiting, so a reconnect does not
	// need a second round trip.
	if n, err := s.store.CountEnvelopes(r.Context(), identity); err == nil {
		payload, _ := json.Marshal(wakeMessage{Type: "wake", Pending: n, TS: time.Now().Unix()})
		select {
		case client.out <- payload:
		default:
		}
	}

	// Reader: the client only sends pings/acks on this socket; anything else is ignored.
	conn.SetReadLimit(4096)
	_ = conn.SetReadDeadline(time.Now().Add(90 * time.Second))
	conn.SetPongHandler(func(string) error {
		return conn.SetReadDeadline(time.Now().Add(90 * time.Second))
	})
	for {
		if _, _, err := conn.ReadMessage(); err != nil {
			slog.Debug("ws closed", "identity_prefix", identity[:6], "err", err)
			return
		}
		_ = conn.SetReadDeadline(time.Now().Add(90 * time.Second))
	}
}
