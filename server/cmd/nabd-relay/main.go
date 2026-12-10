// Command nabd-relay runs the Nabd relay server.
package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/azdinfahd75-create/nabd-messenger/server/internal/api"
	"github.com/azdinfahd75-create/nabd-messenger/server/internal/config"
	"github.com/azdinfahd75-create/nabd-messenger/server/internal/store"
)

func main() {
	slog.SetDefault(slog.New(slog.NewJSONHandler(os.Stdout, &slog.HandlerOptions{Level: slog.LevelInfo})))

	cfg, err := config.FromEnv()
	if err != nil {
		slog.Error("bad configuration", "err", err)
		os.Exit(2)
	}
	st, err := store.Open(cfg.DBPath)
	if err != nil {
		slog.Error("cannot open database", "err", err, "path", cfg.DBPath)
		os.Exit(1)
	}
	defer func() { _ = st.Close() }()

	srv := api.New(cfg, st)
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	go srv.RunCleanup(ctx, cfg.CleanupInterval)

	httpSrv := &http.Server{
		Addr:              cfg.Addr,
		Handler:           srv.Handler(),
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       60 * time.Second,
		WriteTimeout:      120 * time.Second,
		IdleTimeout:       120 * time.Second,
	}

	go func() {
		slog.Info("nabd-relay listening", "addr", cfg.Addr, "version", api.Version,
			"envelope_ttl", cfg.EnvelopeTTL.String(), "blob_ttl", cfg.BlobTTL.String())
		if err := httpSrv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			slog.Error("server failed", "err", err)
			stop()
		}
	}()

	<-ctx.Done()
	slog.Info("shutting down")
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	if err := httpSrv.Shutdown(shutdownCtx); err != nil {
		slog.Warn("shutdown error", "err", err)
	}
}
