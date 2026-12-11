// Package api implements the Nabd relay HTTP/WebSocket API.
//
// The wire contract is documented in docs/PROTOCOL.md. Nothing in this package
// parses message content: envelopes and blobs are opaque byte strings.
package api

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/azdinfahd75-create/nabd-messenger/server/internal/config"
	"github.com/azdinfahd75-create/nabd-messenger/server/internal/store"
)

// Version is the relay protocol version. It is bumped only on breaking changes.
const Version = "0.1.0"

// ProtocolVersion is the integer the client negotiates against.
const ProtocolVersion = 1

// Server is the relay.
type Server struct {
	cfg     config.Config
	store   *store.Store
	hub     *Hub
	chal    *challengeStore
	limiter *Limiter
	authLim *Limiter
	now     func() time.Time
	started time.Time
}

// New builds a relay around an open store.
func New(cfg config.Config, st *store.Store) *Server {
	return &Server{
		cfg:     cfg,
		store:   st,
		hub:     newHub(),
		chal:    newChallengeStore(cfg.ChallengeTTL),
		limiter: NewLimiter(cfg.RatePerMinute, time.Minute),
		authLim: NewLimiter(cfg.AuthRatePerMinute, time.Minute),
		now:     time.Now,
		started: time.Now(),
	}
}

// Handler returns the routed, instrumented HTTP handler.
func (s *Server) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /v1/healthz", s.handleHealth)
	mux.HandleFunc("GET /v1/config", s.handleConfig)
	mux.HandleFunc("POST /v1/auth/challenge", s.handleChallenge)
	mux.HandleFunc("POST /v1/auth/session", s.handleSession)
	mux.HandleFunc("DELETE /v1/auth/session", s.handleLogout)
	mux.HandleFunc("PUT /v1/keys", s.handlePutKeys)
	mux.HandleFunc("GET /v1/keys/{identity}", s.handleGetKeys)
	mux.HandleFunc("POST /v1/envelopes", s.handlePostEnvelope)
	mux.HandleFunc("GET /v1/envelopes", s.handleListEnvelopes)
	mux.HandleFunc("POST /v1/envelopes/ack", s.handleAckEnvelopes)
	mux.HandleFunc("POST /v1/blobs", s.handlePostBlob)
	mux.HandleFunc("GET /v1/blobs/{id}", s.handleGetBlob)
	mux.HandleFunc("DELETE /v1/blobs/{id}", s.handleDeleteBlob)
	mux.HandleFunc("GET /v1/ws", s.handleWS)
	return s.middleware(mux)
}

func (s *Server) middleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Referrer-Policy", "no-referrer")
		w.Header().Set("Cache-Control", "no-store")
		if s.cfg.AllowOrigin != "" {
			w.Header().Set("Access-Control-Allow-Origin", s.cfg.AllowOrigin)
			w.Header().Set("Access-Control-Allow-Headers", "Authorization, Content-Type, X-Blob-Id")
			w.Header().Set("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS")
		}
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		lim := s.limiter
		if strings.HasPrefix(r.URL.Path, "/v1/auth/") {
			lim = s.authLim
		}
		if ok, wait := lim.Allow(clientIP(r, s.cfg.TrustProxy)); !ok {
			w.Header().Set("Retry-After", strconv.Itoa(int(wait.Seconds())+1))
			writeError(w, http.StatusTooManyRequests, "rate_limited", "too many requests, slow down")
			return
		}
		defer func() {
			if rec := recover(); rec != nil {
				slog.Error("panic serving request", "path", r.URL.Path, "panic", rec)
				writeError(w, http.StatusInternalServerError, "internal", "internal error")
			}
			slog.Info("request", "method", r.Method, "path", r.URL.Path, "status_ok", true,
				"ms", time.Since(start).Milliseconds())
		}()
		next.ServeHTTP(w, r)
	})
}

func clientIP(r *http.Request, trustProxy bool) string {
	if trustProxy {
		if xff := r.Header.Get("X-Forwarded-For"); xff != "" {
			parts := strings.Split(xff, ",")
			return strings.TrimSpace(parts[0])
		}
	}
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}

// authenticate resolves the caller's identity from its session token.
func (s *Server) authenticate(r *http.Request) (string, bool) {
	tok := bearerToken(r)
	if tok == "" {
		tok = r.URL.Query().Get("token") // WebSocket clients cannot set headers everywhere
	}
	if tok == "" {
		return "", false
	}
	identity, err := s.store.SessionIdentity(r.Context(), hashToken(tok), s.now())
	if err != nil {
		return "", false
	}
	return identity, true
}

func writeJSON(w http.ResponseWriter, status int, body any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	if body == nil {
		return
	}
	if err := json.NewEncoder(w).Encode(body); err != nil {
		slog.Warn("encode response failed", "err", err)
	}
}

type errorBody struct {
	Error struct {
		Code    string `json:"code"`
		Message string `json:"message"`
	} `json:"error"`
}

func writeError(w http.ResponseWriter, status int, code, message string) {
	var b errorBody
	b.Error.Code = code
	b.Error.Message = message
	writeJSON(w, status, b)
}

func readJSON(w http.ResponseWriter, r *http.Request, dst any, maxBytes int64) error {
	if maxBytes <= 0 {
		maxBytes = 1 << 20
	}
	r.Body = http.MaxBytesReader(w, r.Body, maxBytes)
	dec := json.NewDecoder(r.Body)
	dec.DisallowUnknownFields()
	if err := dec.Decode(dst); err != nil {
		return err
	}
	return nil
}

func (s *Server) handleHealth(w http.ResponseWriter, r *http.Request) {
	dbStatus := "ok"
	if err := s.store.DB().PingContext(r.Context()); err != nil {
		dbStatus = "error"
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"status":         "ok",
		"db":             dbStatus,
		"version":        Version,
		"protocol":       ProtocolVersion,
		"uptime_seconds": int64(time.Since(s.started).Seconds()),
	})
}

func (s *Server) handleConfig(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{
		"version":              Version,
		"protocol":             ProtocolVersion,
		"envelope_ttl_seconds": int64(s.cfg.EnvelopeTTL.Seconds()),
		"blob_ttl_seconds":     int64(s.cfg.BlobTTL.Seconds()),
		"max_envelope_bytes":   s.cfg.MaxEnvelopeBytes,
		"max_blob_bytes":       s.cfg.MaxBlobBytes,
		"max_envelopes":        s.cfg.MaxEnvelopesPerUser,
		"rate_per_minute":      s.cfg.RatePerMinute,
	})
}

type challengeReq struct {
	Identity string `json:"identity"`
}

func (s *Server) handleChallenge(w http.ResponseWriter, r *http.Request) {
	var req challengeReq
	if err := readJSON(w, r, &req, 4096); err != nil {
		writeError(w, http.StatusBadRequest, "bad_request", "invalid JSON body")
		return
	}
	if !validIdentity(req.Identity) {
		writeError(w, http.StatusBadRequest, "bad_identity", "identity must be a base64url Ed25519 public key")
		return
	}
	nonce, exp := s.chal.issue(req.Identity)
	writeJSON(w, http.StatusOK, map[string]any{
		"nonce":      nonce,
		"expires_at": exp.Unix(),
		"sign_hint":  "sign the ASCII bytes of nonce with your Ed25519 identity key",
	})
}

type sessionReq struct {
	Identity  string `json:"identity"`
	Nonce     string `json:"nonce"`
	Signature string `json:"signature"`
}

func (s *Server) handleSession(w http.ResponseWriter, r *http.Request) {
	var req sessionReq
	if err := readJSON(w, r, &req, 8192); err != nil {
		writeError(w, http.StatusBadRequest, "bad_request", "invalid JSON body")
		return
	}
	if !validIdentity(req.Identity) {
		writeError(w, http.StatusBadRequest, "bad_identity", "identity must be a base64url Ed25519 public key")
		return
	}
	expected, ok := s.chal.consume(req.Identity)
	if !ok {
		writeError(w, http.StatusUnauthorized, "no_challenge", "request a challenge first")
		return
	}
	// The signature covers "nabd-auth-v1\n<nonce>". Clients from before the
	// prefix signed the bare nonce, and are still let in for one release so an
	// installed app does not lose its relay on upgrade day.
	prefixed := verifySignature(req.Identity, "nabd-auth-v1\n"+expected, req.Signature)
	bare := verifySignature(req.Identity, expected, req.Signature)
	if req.Nonce != expected || !(prefixed || bare) {
		writeError(w, http.StatusUnauthorized, "bad_signature", "signature does not verify")
		return
	}
	now := s.now()
	token := randomToken(32)
	expires := now.Add(s.cfg.SessionTTL)
	if err := s.store.CreateSession(r.Context(), hashToken(token), req.Identity, expires, now); err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not create session")
		return
	}
	if err := s.store.TouchIdentity(r.Context(), req.Identity, now); err != nil {
		slog.Warn("touch identity failed", "err", err)
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"token":      token,
		"identity":   req.Identity,
		"expires_at": expires.Unix(),
	})
}

func (s *Server) handleLogout(w http.ResponseWriter, r *http.Request) {
	identity, ok := s.authenticate(r)
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "missing or invalid session token")
		return
	}
	_ = identity
	if err := s.store.DeleteSession(r.Context(), hashToken(bearerToken(r))); err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not revoke session")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *Server) handlePutKeys(w http.ResponseWriter, r *http.Request) {
	identity, ok := s.authenticate(r)
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "missing or invalid session token")
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, s.cfg.MaxPrekeyBundle)
	bundle, err := io.ReadAll(r.Body)
	if err != nil {
		writeError(w, http.StatusRequestEntityTooLarge, "too_large", "prekey bundle too large")
		return
	}
	if len(bundle) == 0 || !json.Valid(bundle) {
		writeError(w, http.StatusBadRequest, "bad_bundle", "prekey bundle must be a JSON object")
		return
	}
	if err := s.store.PutBundle(r.Context(), identity, bundle, s.now()); err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not store bundle")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *Server) handleGetKeys(w http.ResponseWriter, r *http.Request) {
	identity := r.PathValue("identity")
	if !validIdentity(identity) {
		writeError(w, http.StatusBadRequest, "bad_identity", "identity must be a base64url Ed25519 public key")
		return
	}
	bundle, err := s.store.TakeBundle(r.Context(), identity, s.now())
	if errors.Is(err, store.ErrNotFound) {
		writeError(w, http.StatusNotFound, "no_bundle", "no prekey bundle published for that identity")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not read bundle")
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(bundle)
}

type envelopeReq struct {
	To         string `json:"to"`
	ID         string `json:"id"`
	Ciphertext string `json:"ciphertext"`
	TTLSeconds int64  `json:"ttl_seconds,omitempty"`
}

func (s *Server) handlePostEnvelope(w http.ResponseWriter, r *http.Request) {
	sender, ok := s.authenticate(r)
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "missing or invalid session token")
		return
	}
	var req envelopeReq
	if err := readJSON(w, r, &req, s.cfg.MaxEnvelopeBytes+8192); err != nil {
		writeError(w, http.StatusRequestEntityTooLarge, "too_large", "envelope too large")
		return
	}
	if !validIdentity(req.To) {
		writeError(w, http.StatusBadRequest, "bad_recipient", "to must be a base64url Ed25519 public key")
		return
	}
	ct, err := base64.RawURLEncoding.DecodeString(req.Ciphertext)
	if err != nil || len(ct) == 0 {
		writeError(w, http.StatusBadRequest, "bad_ciphertext", "ciphertext must be base64url")
		return
	}
	if int64(len(ct)) > s.cfg.MaxEnvelopeBytes {
		writeError(w, http.StatusRequestEntityTooLarge, "too_large", "envelope too large")
		return
	}
	id := req.ID
	if id == "" {
		id = randomToken(16)
	}
	if len(id) > 128 {
		writeError(w, http.StatusBadRequest, "bad_id", "id too long")
		return
	}
	now := s.now()
	ttl := s.cfg.EnvelopeTTL
	if req.TTLSeconds > 0 {
		want := time.Duration(req.TTLSeconds) * time.Second
		if want < ttl {
			ttl = want
		}
	}
	env := store.Envelope{
		ID:         id,
		Recipient:  req.To,
		Sender:     sender,
		Ciphertext: ct,
		CreatedAt:  now.Unix(),
		ExpiresAt:  now.Add(ttl).Unix(),
	}
	if err := s.store.PutEnvelope(r.Context(), env, s.cfg.MaxEnvelopesPerUser); err != nil {
		if errors.Is(err, store.ErrQuota) {
			writeError(w, http.StatusInsufficientStorage, "mailbox_full", "recipient mailbox is full")
			return
		}
		writeError(w, http.StatusInternalServerError, "internal", "could not store envelope")
		return
	}
	pending, _ := s.store.CountEnvelopes(r.Context(), req.To)
	s.hub.wake(req.To, pending)
	writeJSON(w, http.StatusCreated, map[string]any{
		"id":         env.ID,
		"expires_at": env.ExpiresAt,
	})
}

type envelopeView struct {
	ID         string `json:"id"`
	From       string `json:"from"`
	Ciphertext string `json:"ciphertext"`
	CreatedAt  int64  `json:"created_at"`
	ExpiresAt  int64  `json:"expires_at"`
}

func (s *Server) handleListEnvelopes(w http.ResponseWriter, r *http.Request) {
	identity, ok := s.authenticate(r)
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "missing or invalid session token")
		return
	}
	limit := 100
	if v := r.URL.Query().Get("limit"); v != "" {
		if n, err := strconv.Atoi(v); err == nil && n > 0 && n <= 500 {
			limit = n
		}
	}
	envs, err := s.store.ListEnvelopes(r.Context(), identity, limit, s.now())
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not list envelopes")
		return
	}
	out := make([]envelopeView, 0, len(envs))
	for _, e := range envs {
		out = append(out, envelopeView{
			ID:         e.ID,
			From:       e.Sender,
			Ciphertext: base64.RawURLEncoding.EncodeToString(e.Ciphertext),
			CreatedAt:  e.CreatedAt,
			ExpiresAt:  e.ExpiresAt,
		})
	}
	writeJSON(w, http.StatusOK, map[string]any{"count": len(out), "envelopes": out})
}

type ackReq struct {
	IDs []string `json:"ids"`
}

func (s *Server) handleAckEnvelopes(w http.ResponseWriter, r *http.Request) {
	identity, ok := s.authenticate(r)
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "missing or invalid session token")
		return
	}
	var req ackReq
	if err := readJSON(w, r, &req, 1<<20); err != nil {
		writeError(w, http.StatusBadRequest, "bad_request", "invalid JSON body")
		return
	}
	if len(req.IDs) > 1000 {
		writeError(w, http.StatusBadRequest, "too_many", "ack at most 1000 ids per call")
		return
	}
	n, err := s.store.AckEnvelopes(r.Context(), identity, req.IDs)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not delete envelopes")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"deleted": n})
}

func (s *Server) handlePostBlob(w http.ResponseWriter, r *http.Request) {
	owner, ok := s.authenticate(r)
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "missing or invalid session token")
		return
	}
	id := r.URL.Query().Get("id")
	if id == "" {
		id = r.Header.Get("X-Blob-Id")
	}
	if id == "" {
		id = randomToken(16)
	}
	if len(id) < 8 || len(id) > 128 {
		writeError(w, http.StatusBadRequest, "bad_id", "blob id must be 8..128 characters")
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, s.cfg.MaxBlobBytes)
	data, err := io.ReadAll(r.Body)
	if err != nil {
		writeError(w, http.StatusRequestEntityTooLarge, "too_large", "blob exceeds this relay's limit")
		return
	}
	if len(data) == 0 {
		writeError(w, http.StatusBadRequest, "empty", "blob is empty")
		return
	}
	now := s.now()
	blob := store.Blob{ID: id, Owner: owner, Data: data, CreatedAt: now.Unix(), ExpiresAt: now.Add(s.cfg.BlobTTL).Unix()}
	if err := s.store.PutBlob(r.Context(), blob); err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not store blob")
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{
		"id":         blob.ID,
		"size":       len(data),
		"expires_at": blob.ExpiresAt,
	})
}

func (s *Server) handleGetBlob(w http.ResponseWriter, r *http.Request) {
	if _, ok := s.authenticate(r); !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "missing or invalid session token")
		return
	}
	id := r.PathValue("id")
	blob, err := s.store.GetBlob(r.Context(), id, s.now())
	if errors.Is(err, store.ErrNotFound) {
		writeError(w, http.StatusNotFound, "not_found", "blob not found or expired")
		return
	}
	if err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not read blob")
		return
	}
	w.Header().Set("Content-Type", "application/octet-stream")
	w.Header().Set("X-Expires-At", strconv.FormatInt(blob.ExpiresAt, 10))
	w.Header().Set("Content-Length", strconv.Itoa(len(blob.Data)))
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(blob.Data)
}

func (s *Server) handleDeleteBlob(w http.ResponseWriter, r *http.Request) {
	owner, ok := s.authenticate(r)
	if !ok {
		writeError(w, http.StatusUnauthorized, "unauthorized", "missing or invalid session token")
		return
	}
	if err := s.store.DeleteBlob(r.Context(), r.PathValue("id"), owner); err != nil {
		writeError(w, http.StatusInternalServerError, "internal", "could not delete blob")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// RunCleanup purges expired rows until ctx is done.
func (s *Server) RunCleanup(ctx context.Context, interval time.Duration) {
	if interval <= 0 {
		return
	}
	t := time.NewTicker(interval)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
			env, blobs, sess, err := s.store.PurgeExpired(ctx, s.now())
			if err != nil {
				slog.Warn("cleanup failed", "err", err)
				continue
			}
			if env+blobs+sess > 0 {
				slog.Info("cleanup", "envelopes", env, "blobs", blobs, "sessions", sess)
			}
		}
	}
}
