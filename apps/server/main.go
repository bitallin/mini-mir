package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"
)

func main() {
	if err := run(); err != nil {
		log.Print(err)
		os.Exit(1)
	}
}

func run() error {
	addr := flag.String("addr", "127.0.0.1:8080", "HTTP listen address")
	content := flag.String("content", "", "compiled server map bundle for the local world")
	mapID := flag.String("map", testMap, "map ID from the compiled content bundle")
	flag.Parse()

	listener, err := net.Listen("tcp", *addr)
	if err != nil {
		return err
	}
	defer listener.Close()

	mux := routes()
	ctx, cancel := context.WithCancel(context.Background())
	var store *postgresStore
	var world *worldEndpoint
	var lockDone chan struct{}
	defer func() {
		cancel()
		if world != nil {
			<-world.done
			<-world.workerDone
		}
		if lockDone != nil {
			<-lockDone
		}
		if store != nil {
			store.Close()
		}
	}()
	if *content != "" {
		if !listener.Addr().(*net.TCPAddr).IP.IsLoopback() {
			return errors.New("the test world must listen on a loopback address")
		}
		config, err := loadWorldConfigForMap(*content, *mapID)
		if err != nil {
			return err
		}
		if databaseURL := os.Getenv("DATABASE_URL"); databaseURL != "" {
			startup, stop := context.WithTimeout(ctx, 5*time.Second)
			store, err = openPostgresForMap(startup, databaseURL, config.Layout.mapID())
			stop()
			if err != nil {
				return fmt.Errorf("start persistent world: %w", err)
			}
			lockDone = make(chan struct{})
			go func() { defer close(lockDone); store.watchLock(ctx, cancel) }()
			log.Print("PostgreSQL character persistence enabled")
		} else {
			log.Print("local in-memory world enabled")
		}
		world, err = newWorldEndpoint(ctx, config, store)
		if err != nil {
			return fmt.Errorf("start world: %w", err)
		}
		mux.HandleFunc("GET /world", world.serve)
		mux.HandleFunc("GET /metrics", world.metrics)
	}
	server := &http.Server{
		Handler:           mux,
		ReadHeaderTimeout: 3 * time.Second,
		ReadTimeout:       5 * time.Second,
		WriteTimeout:      5 * time.Second,
		IdleTimeout:       30 * time.Second,
	}

	signals, stopSignals := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stopSignals()
	served := make(chan error, 1)
	go func() { served <- server.Serve(listener) }()
	log.Printf("listening on %s", listener.Addr())
	select {
	case err := <-served:
		if !errors.Is(err, http.ErrServerClosed) {
			return err
		}
		return nil
	case <-ctx.Done():
		server.Close()
		return errors.New("world stopped after losing its database lock")
	case <-signals.Done():
		// Stop accepting requests first. Hijacked WebSockets are cancelled by the
		// world when it freezes, before the final checkpoints are scheduled.
		server.Close()
		if world != nil {
			shutdownCtx, stop := context.WithTimeout(context.Background(), 10*time.Second)
			err := world.stop(shutdownCtx)
			stop()
			if err != nil {
				return fmt.Errorf("world shutdown could not save all positions: %w", err)
			}
		}
		if ctx.Err() != nil {
			return errors.New("world stopped after losing its database lock")
		}
		log.Print("world shutdown completed")
		return nil
	}
}

func routes() *http.ServeMux {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		io.WriteString(w, "{\"status\":\"ok\"}\n")
	})
	return mux
}
