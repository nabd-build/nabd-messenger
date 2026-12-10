// Package config loads the relay's runtime configuration from the environment.
//
// Every limit the relay enforces is configurable here on purpose: the app itself
// must not hard-code caps, so the operator of a self-hosted relay decides what
// their own server accepts (see docs/DECISIONS.md, rule "no artificial limits").
package config

import (
	"fmt"
	"os"
	"strconv"
	"time"
)

// Config holds every tunable of the relay.
type Config struct {
	Addr                string
	DBPath              string
	EnvelopeTTL         time.Duration
	BlobTTL             time.Duration
	SessionTTL          time.Duration
	ChallengeTTL        time.Duration
	MaxEnvelopeBytes    int64
	MaxBlobBytes        int64
	MaxEnvelopesPerUser int
	RatePerMinute       int
	AuthRatePerMinute   int
	CleanupInterval     time.Duration
	MaxPrekeyBundle     int64
	TrustProxy          bool
	AllowOrigin         string
}

// Default returns the defaults used when an environment variable is absent.
func Default() Config {
	return Config{
		Addr:                ":8080",
		DBPath:              "./data/nabd.db",
		EnvelopeTTL:         30 * 24 * time.Hour,
		BlobTTL:             30 * 24 * time.Hour,
		SessionTTL:          30 * 24 * time.Hour,
		ChallengeTTL:        2 * time.Minute,
		MaxEnvelopeBytes:    256 << 10,
		MaxBlobBytes:        25 << 20,
		MaxEnvelopesPerUser: 10000,
		RatePerMinute:       240,
		AuthRatePerMinute:   30,
		CleanupInterval:     5 * time.Minute,
		MaxPrekeyBundle:     64 << 10,
		TrustProxy:          false,
		AllowOrigin:         "*",
	}
}

// FromEnv builds a Config from the process environment.
func FromEnv() (Config, error) {
	c := Default()
	var err error
	setStr("NABD_ADDR", &c.Addr)
	setStr("NABD_DB", &c.DBPath)
	setStr("NABD_ALLOW_ORIGIN", &c.AllowOrigin)
	if err = setDur("NABD_ENVELOPE_TTL", &c.EnvelopeTTL); err != nil {
		return c, err
	}
	if err = setDur("NABD_BLOB_TTL", &c.BlobTTL); err != nil {
		return c, err
	}
	if err = setDur("NABD_SESSION_TTL", &c.SessionTTL); err != nil {
		return c, err
	}
	if err = setDur("NABD_CLEANUP_INTERVAL", &c.CleanupInterval); err != nil {
		return c, err
	}
	if err = setInt64("NABD_MAX_ENVELOPE_BYTES", &c.MaxEnvelopeBytes); err != nil {
		return c, err
	}
	if err = setInt64("NABD_MAX_BLOB_BYTES", &c.MaxBlobBytes); err != nil {
		return c, err
	}
	if err = setInt64("NABD_MAX_PREKEY_BUNDLE_BYTES", &c.MaxPrekeyBundle); err != nil {
		return c, err
	}
	if err = setInt("NABD_MAX_ENVELOPES_PER_USER", &c.MaxEnvelopesPerUser); err != nil {
		return c, err
	}
	if err = setInt("NABD_RATE_PER_MINUTE", &c.RatePerMinute); err != nil {
		return c, err
	}
	if err = setInt("NABD_AUTH_RATE_PER_MINUTE", &c.AuthRatePerMinute); err != nil {
		return c, err
	}
	setBool("NABD_TRUST_PROXY", &c.TrustProxy)
	return c, nil
}

func setStr(key string, dst *string) {
	if v := os.Getenv(key); v != "" {
		*dst = v
	}
}

func setDur(key string, dst *time.Duration) error {
	v := os.Getenv(key)
	if v == "" {
		return nil
	}
	d, err := time.ParseDuration(v)
	if err != nil {
		return fmt.Errorf("%s: %w", key, err)
	}
	if d <= 0 {
		return fmt.Errorf("%s: must be positive", key)
	}
	*dst = d
	return nil
}

func setInt64(key string, dst *int64) error {
	v := os.Getenv(key)
	if v == "" {
		return nil
	}
	n, err := strconv.ParseInt(v, 10, 64)
	if err != nil || n <= 0 {
		return fmt.Errorf("%s: must be a positive integer", key)
	}
	*dst = n
	return nil
}

func setInt(key string, dst *int) error {
	v := os.Getenv(key)
	if v == "" {
		return nil
	}
	n, err := strconv.Atoi(v)
	if err != nil || n < 0 {
		return fmt.Errorf("%s: must be a non-negative integer", key)
	}
	*dst = n
	return nil
}

func setBool(key string, dst *bool) {
	if v := os.Getenv(key); v != "" {
		*dst = v == "1" || v == "true" || v == "TRUE" || v == "yes"
	}
}
