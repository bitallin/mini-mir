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
	"strings"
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
	mapID := flag.String("map", testMap, "primary map ID from the compiled content bundle")
	mapsFlag := flag.String("maps", "", "comma-separated map IDs hosted by this realm process (defaults to -map)")
	instances := flag.Int("instances", 1, "map instances (slots) per hosted map")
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
		mapIDs := []string{*mapID}
		if strings.TrimSpace(*mapsFlag) != "" {
			mapIDs = mapIDs[:0]
			for _, item := range strings.Split(*mapsFlag, ",") {
				if trimmed := strings.TrimSpace(item); trimmed != "" {
					mapIDs = append(mapIDs, trimmed)
				}
			}
			if len(mapIDs) == 0 {
				return errors.New("maps flag must name at least one map")
			}
			primaryFound := false
			for _, id := range mapIDs {
				if id == *mapID {
					primaryFound = true
					break
				}
			}
			if !primaryFound {
				mapIDs = append([]string{*mapID}, mapIDs...)
			}
		}
		configs, err := loadWorldConfigs(*content, mapIDs)
		if err != nil {
			return err
		}
		primaryConfig := configs[*mapID]
		if primaryConfig.ContentVersion == "" {
			return fmt.Errorf("server content lacks %s", *mapID)
		}
		type endpointSpec struct {
			mapID  string
			slot   int
			config worldConfig
		}
		var specs []endpointSpec
		for _, id := range mapIDs {
			config := configs[id]
			if config.ContentVersion != primaryConfig.ContentVersion {
				return fmt.Errorf("map %s content version differs inside one bundle", id)
			}
			for slot := 0; slot < *instances; slot++ {
				specs = append(specs, endpointSpec{mapID: id, slot: slot, config: config})
			}
		}
		if databaseURL := os.Getenv("DATABASE_URL"); databaseURL != "" {
			for _, spec := range specs {
				startup, stop := context.WithTimeout(ctx, 5*time.Second)
				store, err := openPostgresForMapSlot(startup, databaseURL, *realmID, spec.mapID, spec.slot)
				stop()
				if err != nil {
					return fmt.Errorf("start persistent world %s slot %d: %w", spec.mapID, spec.slot, err)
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
			log.Printf("PostgreSQL character persistence enabled (%d map instances across %d map(s))", len(specs), len(mapIDs))
		} else {
			log.Print("local in-memory world enabled")
		}
		hub := newRealmHub(nil)
		for index, spec := range specs {
			var store *postgresStore
			if index < len(stores) {
				store = stores[index]
			}
			world, err := newWorldEndpointWithHub(ctx, spec.config, store, hub, *realmID, spec.slot)
			if err != nil {
				return fmt.Errorf("start world %s slot %d: %w", spec.mapID, spec.slot, err)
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
		layouts := make(map[string]mapLayout, len(configs))
		for id, config := range configs {
			layouts[id] = config.Layout
		}
		registerAccountAPI(mux, &accountAPI{
			realmID: *realmID, realmName: *realmName, realmStatus: *realmStatus,
			mapID: *mapID, contentVersion: primaryConfig.ContentVersion,
			layout: primaryConfig.Layout, layouts: layouts, hub: hub, store: apiStore,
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
