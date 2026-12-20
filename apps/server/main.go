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
	instances := flag.Int("instances", 1, "map instances (slots) hosted by this realm process")
	realmID := flag.String("realm-id", testRealm, "realm identifier")
	realmName := flag.String("realm-name", "夜色边境", "realm display name")
	realmStatus := flag.String("realm-status", realmStatusOpen, "realm status: open or maintenance")
	flag.Parse()

	if *instances < 1 || *instances > 8 {
		return fmt.Errorf("instances must be from 1 to 8")
	}
	if *realmStatus != realmStatusOpen && *realmStatus != realmStatusMaintenance {
		return fmt.Errorf("realm-status must be open or maintenance")
	}
	if *realmID == "" || len(*realmID) > 64 {
		return fmt.Errorf("invalid realm id")
	}

	listener, err := net.Listen("tcp", *addr)
	if err != nil {
		return err
	}
	defer listener.Close()

	mux := routes()
	ctx, cancel := context.WithCancel(context.Background())
	var stores []*postgresStore
	var worlds []*worldEndpoint
	var lockDone []chan struct{}
	defer func() {
		cancel()
		for _, world := range worlds {
			<-world.done
			<-world.workerDone
		}
		for _, done := range lockDone {
			<-done
		}
		for _, store := range stores {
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
			for slot := 0; slot < *instances; slot++ {
				startup, stop := context.WithTimeout(ctx, 5*time.Second)
				store, err := openPostgresForMapSlot(startup, databaseURL, *realmID, config.Layout.mapID(), slot)
				stop()
				if err != nil {
					return fmt.Errorf("start persistent world slot %d: %w", slot, err)
				}
				stores = append(stores, store)
			}
			for _, store := range stores {
				done := make(chan struct{})
				lockDone = append(lockDone, done)
				go func(s *postgresStore, signal chan struct{}) {
					defer close(signal)
					s.watchLock(ctx, cancel)
				}(store, done)
			}
			log.Printf("PostgreSQL character persistence enabled (%d map instances)", *instances)
		} else {
			log.Print("local in-memory world enabled")
		}
		hub := newRealmHub(nil)
		for slot := 0; slot < *instances; slot++ {
			var store *postgresStore
			if slot < len(stores) {
				store = stores[slot]
			}
			world, err := newWorldEndpointWithHub(ctx, config, store, hub, *realmID, slot)
			if err != nil {
				return fmt.Errorf("start world: %w", err)
			}
			hub.addEndpoint(world)
			worlds = append(worlds, world)
		}
		mux.HandleFunc("GET /world", hub.serveWorld)
		mux.HandleFunc("GET /metrics", hub.metricsHandler)
		var apiStore *postgresStore
		if len(stores) > 0 {
			apiStore = stores[0]
		}
		registerAccountAPI(mux, &accountAPI{
			realmID: *realmID, realmName: *realmName, realmStatus: *realmStatus,
			mapID: config.Layout.mapID(), contentVersion: config.ContentVersion,
			layout: config.Layout, hub: hub, store: apiStore,
		})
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
		if len(worlds) > 0 {
			shutdownCtx, stop := context.WithTimeout(context.Background(), 10*time.Second)
			var shutdownErr error
			for _, world := range worlds {
				if err := world.stop(shutdownCtx); err != nil && shutdownErr == nil {
					shutdownErr = fmt.Errorf("world shutdown could not save all positions: %w", err)
				}
			}
			stop()
			if shutdownErr != nil {
				return shutdownErr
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
