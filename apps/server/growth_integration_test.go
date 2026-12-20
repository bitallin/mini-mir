//go:build integration

package main

import (
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"math"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"strings"
	"syscall"
	"testing"
	"time"

	"github.com/coder/websocket"
)

func integrationGrowthStore(t *testing.T, mapID string) *postgresStore {
	t.Helper()
	url := os.Getenv("MINI_LEGEND_TEST_DATABASE_URL")
	if url == "" {
		t.Fatal("MINI_LEGEND_TEST_DATABASE_URL is required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	store, err := openPostgresForMap(ctx, url, mapID)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(store.Close)
	return store
}

func integrationGrowthConfig(mapID string) worldConfig {
	layout := testCombatLayout([]spawnDef{{ID: "actor.dummy", Monster: "monster.dummy", X: 8, Z: 0}})
	layout.MapID = mapID
	layout.Spawn = [2]float64{6.4, 0}
	profile := testGrowthProfile()
	profile.Map = mapID
	layout.Growth = profile
	layout.Combat.Monsters["monster.dummy"] = func() monsterRules {
		rules := layout.Combat.Monsters["monster.dummy"]
		rules.Timings.RespawnTicks = 20
		return rules
	}()
	return worldConfig{ContentVersion: strings.Repeat("f", 64), Layout: layout}
}

func randomHexToken(t *testing.T) string {
	t.Helper()
	secret := make([]byte, 32)
	if _, err := rand.Read(secret); err != nil {
		t.Fatal(err)
	}
	return hex.EncodeToString(secret)
}

func dialPersistent(t *testing.T, ctx context.Context, server *httptest.Server, version, creationToken, resumeToken string) (*websocket.Conn, welcome) {
	t.Helper()
	conn, _, err := websocket.Dial(ctx, "ws"+strings.TrimPrefix(server.URL, "http"), nil)
	if err != nil {
		t.Fatal(err)
	}
	request := hello{Type: "hello", Protocol: protocolVersion, ContentVersion: version}
	if creationToken != "" {
		request.CreationToken = creationToken
	}
	if resumeToken != "" {
		request.ResumeToken = resumeToken
	}
	if err := writeMessage(ctx, conn, request); err != nil {
		t.Fatal(err)
	}
	var joined welcome
	if err := readMessage(ctx, conn, &joined); err != nil {
		t.Fatal(err)
	}
	return conn, joined
}

func waitSnapshot(t *testing.T, ctx context.Context, conn *websocket.Conn, done func(snapshot) bool) snapshot {
	t.Helper()
	deadline := time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline) {
		var snap snapshot
		if err := readMessage(ctx, conn, &snap); err != nil {
			t.Fatal(err)
		}
		if done(snap) {
			return snap
		}
	}
	t.Fatal("expected snapshot did not arrive")
	return snapshot{}
}

func TestPostgresPickupClaimIsAtomicIdempotentAndFenced(t *testing.T) {
	const mapID = "map.growth_claim_test"
	store := integrationGrowthStore(t, mapID)
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	defer func() {
		_, _ = store.db.ExecContext(ctx, "DELETE FROM world_drop_state WHERE realm_id=$1 AND map_id=$2", testRealm, mapID)
		_, _ = store.db.ExecContext(ctx, "DELETE FROM world_combat_state WHERE realm_id=$1 AND map_id=$2", testRealm, mapID)
	}()

	tokenA := rand.Text()
	recordA, err := store.create(ctx, tokenA, position{X: 6.4, Z: 0})
	if err != nil {
		t.Fatal(err)
	}
	defer store.db.ExecContext(ctx, "DELETE FROM characters WHERE realm_id=$1 AND character_id=$2", testRealm, recordA.ID)
	tokenB := rand.Text()
	recordB, err := store.create(ctx, tokenB, position{X: 6.4, Z: 0})
	if err != nil {
		t.Fatal(err)
	}
	defer store.db.ExecContext(ctx, "DELETE FROM characters WHERE realm_id=$1 AND character_id=$2", testRealm, recordB.ID)

	progress := &playerProgressState{
		Level: 1, XP: 25, Equipped: starterInstanceID,
		Bag:              []ownedItem{{ID: starterInstanceID, Item: "item.moss_iron_spear"}, {ID: "drop.1", Item: "item.lost_moonspine"}},
		FirstDropGranted: true,
		Pickups:          []pickupRecord{{RequestID: "req-1", DropID: "drop.1", Item: "item.lost_moonspine"}},
	}
	drops := &mapGrowthState{NextDrop: 1}
	point := checkpoint{
		token: tokenA, characterID: recordA.ID, operationID: rand.Text(), expectedRevision: 0,
		position: position{ID: recordA.ID, X: 6.4, Z: 0},
		progress: progress, drops: drops, dropsVersion: 1,
		pickup: &pickupClaim{RequestID: "req-1", DropID: "drop.1", Item: "item.lost_moonspine"},
	}
	revision, err := store.save(ctx, point)
	if err != nil || revision != 1 {
		t.Fatalf("atomic pickup checkpoint: revision=%d err=%v", revision, err)
	}
	stored, err := store.load(ctx, tokenA)
	if err != nil || stored.Progress == nil || stored.Progress.XP != 25 || len(stored.Progress.Bag) != 2 ||
		stored.Progress.Bag[1].ID != "drop.1" || stored.Progress.Pickups[0].RequestID != "req-1" {
		t.Fatalf("stored progress mismatch: %+v err=%v", stored.Progress, err)
	}
	loadedDrops, err := store.loadMapDrops(ctx)
	if err != nil || loadedDrops == nil || loadedDrops.NextDrop != 1 || len(loadedDrops.Drops) != 0 {
		t.Fatalf("stored drop state mismatch: %+v err=%v", loadedDrops, err)
	}
	var claims int
	if err := store.db.QueryRowContext(ctx, `SELECT count(*) FROM pickup_claims
		WHERE realm_id=$1 AND map_id=$2 AND character_id=$3 AND request_id='req-1' AND drop_id='drop.1'`,
		testRealm, mapID, recordA.ID).Scan(&claims); err != nil || claims != 1 {
		t.Fatalf("pickup claim row missing: count=%d err=%v", claims, err)
	}

	// Retrying the same operation ID with identical data is idempotent.
	if replay, err := store.save(ctx, point); err != nil || replay != revision {
		t.Fatalf("replayed pickup checkpoint: revision=%d err=%v", replay, err)
	}
	// Same operation ID with different progress must be refused as reuse.
	reused := point
	changed := *progress
	changed.XP = 50
	reused.progress = &changed
	if _, err := store.save(ctx, reused); !errors.Is(err, errOperationReuse) {
		t.Fatalf("operation reuse with different progress: %v", err)
	}

	// Reusing the request key for another drop is refused by the claim key.
	reuseRequest := point
	reuseRequest.operationID = rand.Text()
	reuseRequest.expectedRevision = revision
	reuseRequest.pickup = &pickupClaim{RequestID: "req-1", DropID: "drop.2", Item: "item.lost_moonspine"}
	reuseRequest.drops = &mapGrowthState{NextDrop: 2}
	if _, err := store.save(ctx, reuseRequest); !errors.Is(err, errPickupClaimed) {
		t.Fatalf("reused request key was not refused: %v", err)
	}
	// A second character cannot claim the same drop.
	other := checkpoint{
		token: tokenB, characterID: recordB.ID, operationID: rand.Text(), expectedRevision: 0,
		position: position{ID: recordB.ID, X: 6.4, Z: 0},
		progress: &playerProgressState{Level: 1, Equipped: starterInstanceID,
			Bag: []ownedItem{{ID: starterInstanceID, Item: "item.moss_iron_spear"}, {ID: "drop.1", Item: "item.lost_moonspine"}}},
		drops:  &mapGrowthState{NextDrop: 1},
		pickup: &pickupClaim{RequestID: "req-b", DropID: "drop.1", Item: "item.lost_moonspine"},
	}
	if _, err := store.save(ctx, other); !errors.Is(err, errPickupClaimed) {
		t.Fatalf("duplicate drop claim was not refused: %v", err)
	}
	storedB, err := store.load(ctx, tokenB)
	if err != nil || storedB.Progress != nil || storedB.revision != 0 {
		t.Fatalf("failed claim changed the other character: %+v err=%v", storedB, err)
	}

	// A failing transaction rolls back progress, drops and the claim together.
	bad := checkpoint{
		token: tokenA, characterID: recordA.ID, operationID: "", expectedRevision: revision,
		position: position{ID: recordA.ID, X: 6.4, Z: 0},
		progress: &playerProgressState{Level: 1, XP: 0, Equipped: starterInstanceID,
			Bag: []ownedItem{{ID: starterInstanceID, Item: "item.moss_iron_spear"}}},
		drops:  &mapGrowthState{NextDrop: 3},
		pickup: &pickupClaim{RequestID: "req-fail", DropID: "drop.3", Item: "item.lost_moonspine"},
	}
	if _, err := store.save(ctx, bad); err == nil {
		t.Fatal("invalid checkpoint unexpectedly succeeded")
	}
	stored, err = store.load(ctx, tokenA)
	if err != nil || stored.Progress.XP != 25 || len(stored.Progress.Bag) != 2 || stored.revision != revision {
		t.Fatalf("failed transaction was not rolled back: %+v err=%v", stored.Progress, err)
	}
	if err := store.db.QueryRowContext(ctx, `SELECT count(*) FROM pickup_claims
		WHERE realm_id=$1 AND character_id=$2 AND request_id='req-fail'`, testRealm, recordA.ID).Scan(&claims); err != nil || claims != 0 {
		t.Fatalf("failed transaction left a claim row: count=%d err=%v", claims, err)
	}
	loadedDrops, err = store.loadMapDrops(ctx)
	if err != nil || loadedDrops.NextDrop != 1 {
		t.Fatalf("failed transaction changed drop state: %+v err=%v", loadedDrops, err)
	}

	// A lost response retry through the world returns the original pickup without
	// adding a second item.
	worldCtx, stopWorld := context.WithCancel(ctx)
	world, err := newWorldEndpoint(worldCtx, integrationGrowthConfig(mapID), store)
	if err != nil {
		t.Fatal(err)
	}
	server := httptest.NewServer(http.HandlerFunc(world.serve))
	conn, joined := dialPersistent(t, ctx, server, world.contentVersion, "", tokenA)
	if joined.Baseline.Combat == nil || len(joined.Baseline.Combat.Players) != 1 {
		t.Fatalf("resumed baseline lacks player: %+v", joined.Baseline.Combat)
	}
	growth := joined.Baseline.Combat.Players[0].Growth
	if growth == nil || growth.XP != 25 || len(growth.Bag) != 2 || growth.Equipped != starterInstanceID {
		t.Fatalf("growth state did not survive load: %+v", growth)
	}
	request := "req-1"
	drop := "drop.1"
	if err := writeMessage(ctx, conn, actionMessage{
		Type: "action", ActionSeq: 1, Action: "pickup", DropID: &drop, RequestID: &request,
	}); err != nil {
		t.Fatal(err)
	}
	seen := false
	deadline := time.Now().Add(4 * time.Second)
	for time.Now().Before(deadline) && !seen {
		var snap snapshot
		if err := readMessage(ctx, conn, &snap); err != nil {
			t.Fatal(err)
		}
		if snap.Combat == nil {
			continue
		}
		for _, event := range snap.Combat.Events {
			if event.Kind == eventPickup && event.Request == "req-1" && event.Drop == "drop.1" {
				seen = true
			}
		}
		if len(snap.Combat.Players) == 1 && snap.Combat.Players[0].Growth != nil &&
			len(snap.Combat.Players[0].Growth.Bag) != 2 {
			t.Fatalf("retried request duplicated the item: %+v", snap.Combat.Players[0].Growth)
		}
	}
	if !seen {
		t.Fatal("retried pickup request was not acknowledged")
	}
	conn.CloseNow()
	if err := world.stop(ctx); err != nil {
		t.Fatalf("world stop: %v", err)
	}
	server.Close()
	stopWorld()
	<-world.done
	<-world.workerDone
	_, _ = store.db.ExecContext(ctx, "DELETE FROM pickup_claims WHERE realm_id=$1 AND character_id IN ($2,$3)", testRealm, recordA.ID, recordB.ID)
}

func TestPostgresWorldRestoresGrowthAndDropsAfterRestart(t *testing.T) {
	const mapID = "map.growth_restart_test"
	store := integrationGrowthStore(t, mapID)
	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()
	config := integrationGrowthConfig(mapID)

	worldCtx1, stopWorld1 := context.WithCancel(ctx)
	world1, err := newWorldEndpoint(worldCtx1, config, store)
	if err != nil {
		t.Fatal(err)
	}
	server1 := httptest.NewServer(http.HandlerFunc(world1.serve))
	token := randomHexToken(t)
	conn, joined := dialPersistent(t, ctx, server1, config.ContentVersion, token, "")
	characterID := joined.SelfID
	defer func() {
		_, _ = store.db.ExecContext(ctx, "DELETE FROM characters WHERE realm_id=$1 AND character_id=$2", testRealm, characterID)
		_, _ = store.db.ExecContext(ctx, "DELETE FROM pickup_claims WHERE realm_id=$1 AND character_id=$2", testRealm, characterID)
	}()
	seq := uint64(1)
	held := true
	if err := writeMessage(ctx, conn, actionMessage{Type: "action", ActionSeq: seq, Action: "attack", Held: &held}); err != nil {
		t.Fatal(err)
	}
	seq++
	var dropID string
	var dropX, dropZ float64
	waitSnapshot(t, ctx, conn, func(snap snapshot) bool {
		if snap.Combat == nil {
			return false
		}
		for _, event := range snap.Combat.Events {
			if event.Kind == eventLoot {
				dropID, dropX, dropZ = event.Drop, event.X, event.Z
				return true
			}
		}
		return false
	})
	held = false
	if err := writeMessage(ctx, conn, actionMessage{Type: "action", ActionSeq: seq, Action: "attack", Held: &held}); err != nil {
		t.Fatal(err)
	}
	seq++
	if dropID == "" {
		t.Fatal("kill did not produce a guaranteed drop")
	}
	if math.Hypot(dropX-6.4, dropZ) > config.Layout.Growth.Player.PickupRangeM {
		t.Fatalf("fixture drop %.2f,%.2f is outside pickup range from spawn", dropX, dropZ)
	}
	requestID := "restart-req-1"
	if err := writeMessage(ctx, conn, actionMessage{
		Type: "action", ActionSeq: seq, Action: "pickup", DropID: &dropID, RequestID: &requestID,
	}); err != nil {
		t.Fatal(err)
	}
	seq++
	waitSnapshot(t, ctx, conn, func(snap snapshot) bool {
		if snap.Combat == nil {
			return false
		}
		for _, event := range snap.Combat.Events {
			if event.Kind == eventDenied {
				t.Fatalf("pickup denied unexpectedly: %+v", event)
			}
			if event.Kind == eventPickup && event.Request == requestID {
				return true
			}
		}
		return false
	})
	// Kill the respawned dummy again and leave its drop on the ground.
	waitSnapshot(t, ctx, conn, func(snap snapshot) bool {
		return snap.Combat != nil && len(snap.Combat.Monsters) == 1 &&
			snap.Combat.Monsters[0].State == combatStateIdle && snap.Combat.Monsters[0].HP == 150
	})
	held = true
	if err := writeMessage(ctx, conn, actionMessage{Type: "action", ActionSeq: seq, Action: "attack", Held: &held}); err != nil {
		t.Fatal(err)
	}
	seq++
	var groundDrop string
	waitSnapshot(t, ctx, conn, func(snap snapshot) bool {
		if snap.Combat == nil {
			return false
		}
		for _, event := range snap.Combat.Events {
			if event.Kind == eventLoot && event.Drop != dropID {
				groundDrop = event.Drop
				return true
			}
		}
		return false
	})
	held = false
	if err := writeMessage(ctx, conn, actionMessage{Type: "action", ActionSeq: seq, Action: "attack", Held: &held}); err != nil {
		t.Fatal(err)
	}
	seq++
	if groundDrop == "" || groundDrop == dropID {
		t.Fatalf("second kill did not produce a new drop: %q", groundDrop)
	}
	if err := world1.stop(ctx); err != nil {
		t.Fatalf("shutdown flush: %v", err)
	}
	server1.Close()
	conn.CloseNow()
	stopWorld1()
	<-world1.done
	<-world1.workerDone

	saved, err := store.load(ctx, token)
	if err != nil || saved.Progress == nil || saved.Progress.XP != 50 || len(saved.Progress.Bag) != 2 ||
		saved.Progress.Pickups[0].RequestID != requestID {
		t.Fatalf("committed progress mismatch: %+v err=%v", saved.Progress, err)
	}
	dropsState, err := store.loadMapDrops(ctx)
	if err != nil || dropsState == nil || len(dropsState.Drops) != 1 || dropsState.Drops[0].ID != groundDrop {
		t.Fatalf("committed drop state mismatch: %+v err=%v", dropsState, err)
	}
	store.Close()

	store2 := integrationGrowthStore(t, mapID)
	defer func() {
		_, _ = store2.db.ExecContext(ctx, "DELETE FROM world_drop_state WHERE realm_id=$1 AND map_id=$2", testRealm, mapID)
		_, _ = store2.db.ExecContext(ctx, "DELETE FROM world_combat_state WHERE realm_id=$1 AND map_id=$2", testRealm, mapID)
	}()
	worldCtx2, stopWorld2 := context.WithCancel(ctx)
	defer stopWorld2()
	world2, err := newWorldEndpoint(worldCtx2, config, store2)
	if err != nil {
		t.Fatal(err)
	}
	server2 := httptest.NewServer(http.HandlerFunc(world2.serve))
	defer server2.Close()
	conn2, resumed := dialPersistent(t, ctx, server2, config.ContentVersion, "", token)
	defer conn2.CloseNow()
	if resumed.Baseline.Combat == nil || len(resumed.Baseline.Combat.Players) != 1 ||
		len(resumed.Baseline.Combat.Drops) != 1 || resumed.Baseline.Combat.Drops[0].ID != groundDrop {
		t.Fatalf("drop state did not survive restart: %+v", resumed.Baseline.Combat)
	}
	restored := resumed.Baseline.Combat.Players[0].Growth
	if restored == nil || restored.XP != 50 || len(restored.Bag) != 2 || restored.Bag[1].ID != dropID ||
		restored.Equipped != starterInstanceID {
		t.Fatalf("growth state did not survive restart: %+v", restored)
	}
	// Retrying the pickup key after restart returns the original confirmation and
	// does not add a third item.
	if err := writeMessage(ctx, conn2, actionMessage{
		Type: "action", ActionSeq: 1, Action: "pickup", DropID: &dropID, RequestID: &requestID,
	}); err != nil {
		t.Fatal(err)
	}
	replayed := false
	deadline := time.Now().Add(4 * time.Second)
	for time.Now().Before(deadline) && !replayed {
		var snap snapshot
		if err := readMessage(ctx, conn2, &snap); err != nil {
			t.Fatal(err)
		}
		if snap.Combat == nil {
			continue
		}
		for _, event := range snap.Combat.Events {
			if event.Kind == eventPickup && event.Request == requestID {
				replayed = true
			}
		}
		if len(snap.Combat.Players) == 1 && len(snap.Combat.Players[0].Growth.Bag) != 2 {
			t.Fatalf("retry after restart duplicated the item: %+v", snap.Combat.Players[0].Growth)
		}
	}
	if !replayed {
		t.Fatal("pickup retry after restart was not acknowledged")
	}
	if err := world2.stop(ctx); err != nil {
		t.Fatalf("second shutdown flush: %v", err)
	}
}

func TestPostgresGrowthSchemaVersion(t *testing.T) {
	store := integrationGrowthStore(t, "map.growth_schema_test")
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	var version int
	if err := store.db.QueryRowContext(ctx, "SELECT MAX(version) FROM schema_migrations").Scan(&version); err != nil {
		t.Fatal(err)
	}
	if version < 3 {
		t.Fatalf("schema version %d is older than growth migration", version)
	}
	var count int
	if err := store.db.QueryRowContext(ctx, `SELECT count(*) FROM information_schema.tables
		WHERE table_name IN ('world_drop_state','pickup_claims')`).Scan(&count); err != nil || count != 2 {
		t.Fatalf("growth tables missing: count=%d err=%v", count, err)
	}
	var columns int
	if err := store.db.QueryRowContext(ctx, `SELECT count(*) FROM information_schema.columns
		WHERE table_name='characters' AND column_name='progress_state'`).Scan(&columns); err != nil || columns != 1 {
		t.Fatalf("progress_state column missing: count=%d err=%v", columns, err)
	}
}

func TestGrowthProcessRestartRestoresProgressAndIdempotentPickup(t *testing.T) {
	binary, databaseURL := os.Getenv("MINI_LEGEND_TEST_SERVER"), os.Getenv("MINI_LEGEND_TEST_DATABASE_URL")
	if binary == "" || databaseURL == "" {
		t.Fatal("server binary and test database URL are required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 35*time.Second)
	defer cancel()
	const mapID = "map.growth_process_test"
	config := integrationGrowthConfig(mapID)
	config.ContentVersion = strings.Repeat("c", 64)
	config.Layout.MapID = mapID
	config.Layout.Growth.Map = mapID
	bundleRaw, err := json.Marshal(processBundle{
		SchemaVersion: 1, ContentVersion: config.ContentVersion,
		Maps:   map[string]mapLayout{mapID: config.Layout},
		Combat: map[string]*combatProfile{mapID: config.Layout.Combat},
		Growth: map[string]*growthProfile{mapID: config.Layout.Growth},
	})
	if err != nil {
		t.Fatal(err)
	}
	bundlePath := t.TempDir() + "/maps.json"
	if err := os.WriteFile(bundlePath, bundleRaw, 0o600); err != nil {
		t.Fatal(err)
	}
	db, err := sql.Open("pgx", databaseURL)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	addr := listener.Addr().String()
	listener.Close()
	logPath := t.TempDir() + "/server.log"
	readLog := func() string {
		raw, _ := os.ReadFile(logPath)
		return string(raw)
	}
	startServer := func() (*exec.Cmd, chan error) {
		t.Helper()
		logFile, err := os.OpenFile(logPath, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o600)
		if err != nil {
			t.Fatal(err)
		}
		cmd := exec.Command(binary, "-addr", addr, "-content", bundlePath, "-map", mapID)
		cmd.Env = append(os.Environ(), "DATABASE_URL="+databaseURL)
		cmd.Stdout, cmd.Stderr = logFile, logFile
		if err := cmd.Start(); err != nil {
			logFile.Close()
			t.Fatal(err)
		}
		wait := make(chan error, 1)
		go func() {
			err := cmd.Wait()
			logFile.Close()
			wait <- err
		}()
		deadline := time.Now().Add(8 * time.Second)
		for time.Now().Before(deadline) {
			select {
			case err := <-wait:
				t.Fatalf("server exited before listening: %v %s", err, readLog())
			default:
			}
			response, err := http.Get("http://" + addr + "/healthz")
			if err == nil {
				response.Body.Close()
				return cmd, wait
			}
			select {
			case <-ctx.Done():
				t.Fatal("server did not start")
			case <-time.After(20 * time.Millisecond):
			}
		}
		t.Fatalf("server did not start: %s", readLog())
		return nil, nil
	}
	dial := func(creationToken, resumeToken string) (*websocket.Conn, welcome) {
		t.Helper()
		conn, _, err := websocket.Dial(ctx, "ws://"+addr+"/world", nil)
		if err != nil {
			t.Fatal(err)
		}
		request := hello{Type: "hello", Protocol: protocolVersion, ContentVersion: config.ContentVersion}
		if creationToken != "" {
			request.CreationToken = creationToken
		}
		if resumeToken != "" {
			request.ResumeToken = resumeToken
		}
		if err := writeMessage(ctx, conn, request); err != nil {
			t.Fatal(err)
		}
		var joined welcome
		if err := readMessage(ctx, conn, &joined); err != nil {
			t.Fatal(err)
		}
		return conn, joined
	}
	first, firstWait := startServer()
	finished := false
	defer func() {
		if !finished && first.Process != nil {
			_ = first.Process.Kill()
			<-firstWait
		}
	}()
	token := randomHexToken(t)
	conn, joined := dial(token, "")
	characterID := joined.SelfID
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 3*time.Second)
		defer stop()
		_, _ = db.ExecContext(cleanup, "DELETE FROM characters WHERE realm_id=$1 AND character_id=$2", testRealm, characterID)
		_, _ = db.ExecContext(cleanup, "DELETE FROM world_drop_state WHERE realm_id=$1 AND map_id=$2", testRealm, mapID)
		_, _ = db.ExecContext(cleanup, "DELETE FROM world_combat_state WHERE realm_id=$1 AND map_id=$2", testRealm, mapID)
	}()
	seq := uint64(1)
	held := true
	if err := writeMessage(ctx, conn, actionMessage{Type: "action", ActionSeq: seq, Action: "attack", Held: &held}); err != nil {
		t.Fatal(err)
	}
	seq++
	var dropID string
	waitSnapshot(t, ctx, conn, func(snap snapshot) bool {
		if snap.Combat == nil {
			return false
		}
		for _, event := range snap.Combat.Events {
			if event.Kind == eventLoot {
				dropID = event.Drop
				return true
			}
		}
		return false
	})
	held = false
	if err := writeMessage(ctx, conn, actionMessage{Type: "action", ActionSeq: seq, Action: "attack", Held: &held}); err != nil {
		t.Fatal(err)
	}
	seq++
	requestID := "process-req-1"
	if err := writeMessage(ctx, conn, actionMessage{
		Type: "action", ActionSeq: seq, Action: "pickup", DropID: &dropID, RequestID: &requestID,
	}); err != nil {
		t.Fatal(err)
	}
	waitSnapshot(t, ctx, conn, func(snap snapshot) bool {
		if snap.Combat == nil {
			return false
		}
		for _, event := range snap.Combat.Events {
			if event.Kind == eventPickup && event.Request == requestID {
				return true
			}
		}
		return false
	})
	// Wait until the atomic pickup checkpoint is visible in PostgreSQL.
	committed := false
	deadline := time.Now().Add(6 * time.Second)
	for time.Now().Before(deadline) {
		var rawProgress []byte
		var claims int
		err := db.QueryRowContext(ctx, `SELECT progress_state FROM characters WHERE realm_id=$1 AND character_id=$2`,
			testRealm, characterID).Scan(&rawProgress)
		if err == nil {
			var progress playerProgressState
			if json.Unmarshal(rawProgress, &progress) == nil && len(progress.Bag) == 2 && progress.XP == 25 &&
				db.QueryRowContext(ctx, `SELECT count(*) FROM pickup_claims WHERE realm_id=$1 AND character_id=$2 AND request_id=$3`,
					testRealm, characterID, requestID).Scan(&claims) == nil && claims == 1 {
				committed = true
				break
			}
		}
		time.Sleep(25 * time.Millisecond)
	}
	if !committed {
		t.Fatal("pickup checkpoint was not committed before crash")
	}
	if err := first.Process.Kill(); err != nil {
		t.Fatal(err)
	}
	killErr := <-firstWait
	finished = true
	if killErr == nil || first.ProcessState.ExitCode() != -1 {
		t.Fatalf("expected SIGKILL termination, got %v exit=%d", killErr, first.ProcessState.ExitCode())
	}
	conn.CloseNow()

	second, secondWait := startServer()
	defer func() {
		if second.Process != nil && secondWait != nil {
			_ = second.Process.Signal(syscall.SIGTERM)
			select {
			case <-secondWait:
			case <-time.After(4 * time.Second):
				_ = second.Process.Kill()
				<-secondWait
			}
		}
	}()
	resumedConn, resumed := dial("", token)
	defer resumedConn.CloseNow()
	if resumed.Baseline.Combat == nil || len(resumed.Baseline.Combat.Players) != 1 ||
		len(resumed.Baseline.Combat.Drops) != 0 {
		t.Fatalf("restarted baseline mismatch: %+v", resumed.Baseline.Combat)
	}
	growth := resumed.Baseline.Combat.Players[0].Growth
	if growth == nil || growth.XP != 25 || len(growth.Bag) != 2 || growth.Bag[1].ID != dropID ||
		growth.Equipped != starterInstanceID {
		t.Fatalf("growth progress did not survive SIGKILL: %+v", growth)
	}
	// Retrying the same request key after restart is acknowledged once, no duplicate.
	if err := writeMessage(ctx, resumedConn, actionMessage{
		Type: "action", ActionSeq: 1, Action: "pickup", DropID: &dropID, RequestID: &requestID,
	}); err != nil {
		t.Fatal(err)
	}
	replayed := false
	deadline = time.Now().Add(4 * time.Second)
	for time.Now().Before(deadline) && !replayed {
		var snap snapshot
		if err := readMessage(ctx, resumedConn, &snap); err != nil {
			t.Fatal(err)
		}
		if snap.Combat == nil {
			continue
		}
		for _, event := range snap.Combat.Events {
			if event.Kind == eventPickup && event.Request == requestID {
				replayed = true
			}
		}
		if len(snap.Combat.Players) == 1 && len(snap.Combat.Players[0].Growth.Bag) != 2 {
			t.Fatalf("retry duplicated the item after restart: %+v", snap.Combat.Players[0].Growth)
		}
	}
	if !replayed {
		t.Fatal("pickup retry was not acknowledged after restart")
	}
}
