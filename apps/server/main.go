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
	"net/url"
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
	apiBaseFlag := flag.String("api-base", "", "public API base URL advertised in the realm directory")
	allowRemote := flag.Bool("allow-remote", false, "allow binding a non-loopback address with compiled content")
	flag.Parse()
	statusExplicit := false
	flag.Visit(func(flag *flag.Flag) {
		if flag.Name == "realm-status" {
			statusExplicit = true
		}
	})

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
	var feedDone <-chan struct{}
	defer func() {
		cancel()
		if feedDone != nil {
			<-feedDone
		}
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
		if !*allowRemote && !listener.Addr().(*net.TCPAddr).IP.IsLoopback() {
			return errors.New("the test world must listen on a loopback address (pass -allow-remote to serve LAN clients)")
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
		effectiveAPIBase := strings.TrimSpace(*apiBaseFlag)
		if effectiveAPIBase == "" {
			host, port, splitErr := net.SplitHostPort(listener.Addr().String())
			if splitErr != nil {
				return fmt.Errorf("derive realm api base: %w", splitErr)
			}
			if host == "" || host == "0.0.0.0" || host == "::" {
				host = "127.0.0.1"
			}
			effectiveAPIBase = "http://" + net.JoinHostPort(host, port)
		}
		if !validRealmAPIBase(effectiveAPIBase) {
			return fmt.Errorf("invalid realm api base %q", effectiveAPIBase)
		}
		hub := newRealmHub(nil)
		// /world without ?map= must land on the primary map the account API enters into.
		hub.primaryMap = *mapID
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
		if apiStore != nil {
			if err := apiStore.registerRealm(ctx, realmRegistration{
				RealmID: *realmID, DisplayName: *realmName, Status: *realmStatus,
				ApplyStatus: statusExplicit, APIBase: effectiveAPIBase, MapID: *mapID,
				ContentVersion: primaryConfig.ContentVersion, MapInstances: *instances,
				MaxPlayersPerMap: maxWorldSessions,
			}); err != nil {
				return fmt.Errorf("register realm directory entry: %w", err)
			}
			go runRealmHeartbeat(ctx, apiStore, *realmID, hub)
			feedDone = hub.watchRealmFeed(ctx, apiStore)
		}
		layouts := make(map[string]mapLayout, len(configs))
		for id, config := range configs {
			layouts[id] = config.Layout
		}
		registerAccountAPI(mux, &accountAPI{
			realmID: *realmID, realmName: *realmName, realmStatus: *realmStatus,
			mapID: *mapID, contentVersion: primaryConfig.ContentVersion,
			apiBase: effectiveAPIBase, mapInstances: *instances,
			layout: primaryConfig.Layout, layouts: layouts, hub: hub, store: apiStore,
		})
		registerOpsAPI(mux, &opsAPI{store: apiStore, events: primaryConfig.Layout.Events})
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

func validRealmAPIBase(value string) bool {
	if value == "" || len(value) > 256 {
		return false
	}
	parsed, err := url.Parse(value)
	if err != nil || parsed.User != nil || parsed.Path != "" || parsed.RawQuery != "" || parsed.Fragment != "" {
		return false
	}
	if parsed.Scheme != "http" && parsed.Scheme != "https" {
		return false
	}
	return parsed.Host != "" && !strings.ContainsAny(value, " \t\r\n")
}

func runRealmHeartbeat(ctx context.Context, store *postgresStore, realmID string, hub *realmHub) {
	beat := func() {
		if ctx.Err() != nil {
			return
		}
		online := 0
		if hub != nil {
			online = hub.onlinePlayers()
		}
		beatCtx, cancel := context.WithTimeout(ctx, time.Second)
		err := store.heartbeatRealm(beatCtx, realmID, online)
		cancel()
		if err != nil && ctx.Err() == nil {
			log.Printf("realm heartbeat failed: %v", err)
		}
	}
	beat()
	ticker := time.NewTicker(realmHeartbeatInterval)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			beat()
		}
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
