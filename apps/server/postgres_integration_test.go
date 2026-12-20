//go:build integration

package main

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"errors"
	"math"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/coder/websocket"
)

func TestPostgresCheckpointsAndRecovery(t *testing.T) {
	url := os.Getenv("MINI_LEGEND_TEST_DATABASE_URL")
	if url == "" {
		t.Fatal("MINI_LEGEND_TEST_DATABASE_URL is required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	store, err := openPostgres(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	if other, err := openPostgres(ctx, url); err == nil {
		other.Close()
		t.Fatal("a second world acquired the same database lock")
	}

	token := rand.Text()
	record, err := store.create(ctx, token, position{X: 1, Z: 2})
	if err != nil {
		t.Fatal(err)
	}
	defer func() {
		_, _ = store.db.Exec("DELETE FROM characters WHERE realm_id=$1 AND character_id=$2", testRealm, record.ID)
	}()
	if loaded, err := store.load(ctx, token); err != nil || loaded != record {
		t.Fatalf("created character did not round trip: %+v, %v", loaded, err)
	}
	// A lost welcome can cause simultaneous creation retries with the same token.
	const creations = 8
	var createWG sync.WaitGroup
	created := make(chan error, creations)
	for i := 0; i < creations; i++ {
		createWG.Add(1)
		go func() {
			defer createWG.Done()
			replayed, err := store.create(ctx, token, position{X: 5, Z: 5})
			if err == nil && replayed != record {
				created <- errors.New("creation retry changed the existing character")
				return
			}
			created <- err
		}()
	}
	createWG.Wait()
	close(created)
	for err := range created {
		if err != nil {
			t.Fatalf("concurrent creation retry: %v", err)
		}
	}
	if _, err := store.load(ctx, rand.Text()); !errors.Is(err, errExpiredSession) {
		t.Fatalf("unknown resume token: %v", err)
	}
	var rawTokens int
	if err := store.db.QueryRowContext(ctx,
		"SELECT count(*) FROM characters WHERE resume_token_hash=$1", []byte(token)).Scan(&rawTokens); err != nil || rawTokens != 0 {
		t.Fatalf("raw token was stored: count=%d err=%v", rawTokens, err)
	}

	// Every concurrent request carries the same operation ID, expected version, and position.
	point := checkpoint{characterID: record.ID, operationID: rand.Text(), expectedRevision: 0,
		position: position{ID: record.ID, X: 4.0, Z: -1.0}}
	const callers = 16
	var wg sync.WaitGroup
	results := make(chan error, callers)
	for i := 0; i < callers; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			revision, err := store.save(ctx, point)
			if err == nil && revision != 1 {
				results <- errors.New("duplicate returned a different revision")
				return
			}
			results <- err
		}()
	}
	wg.Wait()
	close(results)
	for err := range results {
		if err != nil {
			t.Fatalf("concurrent checkpoint: %v", err)
		}
	}
	assertStored(t, ctx, store, token, position{ID: record.ID, X: 4, Z: -1}, 1)
	var rows int
	if err := store.db.QueryRowContext(ctx,
		"SELECT count(*) FROM position_checkpoints WHERE realm_id=$1 AND character_id=$2", testRealm, record.ID).Scan(&rows); err != nil || rows != 1 {
		t.Fatalf("expected one operation after retries: rows=%d err=%v", rows, err)
	}

	reused := point
	reused.position.X = 5
	if _, err := store.save(ctx, reused); !errors.Is(err, errOperationReuse) {
		t.Fatalf("different data reused operation ID: %v", err)
	}
	stale := reused
	stale.operationID = rand.Text()
	if _, err := store.save(ctx, stale); !errors.Is(err, errStaleRevision) {
		t.Fatalf("stale revision accepted: %v", err)
	}

	// An invalid operation fails after UPDATE; rollback must retain the old row.
	invalid := stale
	invalid.expectedRevision = 1
	invalid.operationID = ""
	if _, err := store.save(ctx, invalid); err == nil {
		t.Fatal("expected checkpoint record constraint to fail")
	}
	assertStored(t, ctx, store, token, point.position, 1)

	next := stale
	next.expectedRevision = 1
	if revision, err := store.save(ctx, next); err != nil || revision != 2 {
		t.Fatalf("next checkpoint: revision=%d err=%v", revision, err)
	}
	if revision, err := store.save(ctx, point); err != nil || revision != 1 {
		t.Fatalf("replayed older checkpoint: revision=%d err=%v", revision, err)
	}
	assertStored(t, ctx, store, token, next.position, 2)

	if _, err := store.db.ExecContext(ctx,
		"UPDATE world_ownership SET epoch = epoch + 1 WHERE realm_id=$1 AND map_id=$2", testRealm, testMap); err != nil {
		t.Fatal(err)
	}
	fenced := next
	fenced.operationID = rand.Text()
	fenced.expectedRevision = 2
	fenced.position.X = 3
	if _, err := store.save(ctx, fenced); !errors.Is(err, errWorldFenced) {
		t.Fatalf("stale world wrote a checkpoint: %v", err)
	}
	if _, err := store.create(ctx, rand.Text(), position{}); !errors.Is(err, errWorldFenced) {
		t.Fatalf("stale world created a character: %v", err)
	}
	assertStored(t, ctx, store, token, next.position, 2)
}

func TestCreationRetryAfterLostWelcome(t *testing.T) {
	url := os.Getenv("MINI_LEGEND_TEST_DATABASE_URL")
	if url == "" {
		t.Fatal("MINI_LEGEND_TEST_DATABASE_URL is required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	store, err := openPostgres(ctx, url)
	if err != nil {
		cancel()
		t.Fatal(err)
	}
	version := strings.Repeat("a", 64)
	world, err := newWorldEndpoint(ctx, worldConfig{version, mapLayout{Bounds: [2]float64{12, 12}}}, store)
	if err != nil {
		t.Fatal(err)
	}
	server := httptest.NewServer(http.HandlerFunc(world.serve))
	defer func() {
		cancel()
		server.Close()
		store.Close()
	}()

	secret := make([]byte, 32)
	if _, err := rand.Read(secret); err != nil {
		t.Fatal(err)
	}
	token := hex.EncodeToString(secret)
	digest := sha256.Sum256([]byte(token))
	defer store.db.Exec("DELETE FROM characters WHERE resume_token_hash=$1", digest[:])
	address := "ws" + strings.TrimPrefix(server.URL, "http")
	request := hello{Type: "hello", Protocol: protocolVersion, ContentVersion: version, CreationToken: token}

	first, _, err := websocket.Dial(ctx, address, nil)
	if err != nil {
		t.Fatal(err)
	}
	if err := writeMessage(ctx, first, request); err != nil {
		t.Fatal(err)
	}
	// Confirm the transaction committed, then discard the first connection without reading its welcome.
	for {
		var count int
		if err := store.db.QueryRowContext(ctx, "SELECT count(*) FROM characters WHERE resume_token_hash=$1", digest[:]).Scan(&count); err != nil {
			t.Fatal(err)
		}
		if count == 1 {
			break
		}
		select {
		case <-ctx.Done():
			t.Fatal("character creation did not complete")
		case <-time.After(10 * time.Millisecond):
		}
	}
	first.CloseNow()
	for {
		conn, _, err := websocket.Dial(ctx, address, nil)
		if err != nil {
			t.Fatal(err)
		}
		if err := writeMessage(ctx, conn, request); err != nil {
			t.Fatal(err)
		}
		var response map[string]any
		if err := readMessage(ctx, conn, &response); err != nil {
			conn.CloseNow()
			t.Fatal(err)
		}
		conn.CloseNow()
		if response["type"] == "welcome" {
			var count int
			if err := store.db.QueryRowContext(ctx, "SELECT count(*) FROM characters WHERE resume_token_hash=$1 AND character_id=$2",
				digest[:], response["self_id"]).Scan(&count); err != nil || count != 1 || response["resume_token"] != token {
				t.Fatalf("retry did not restore exactly one created character: count=%d err=%v", count, err)
			}
			break
		}
		if response["code"] != "session_active" {
			t.Fatalf("unexpected retry rejection: %v", response["code"])
		}
		select {
		case <-ctx.Done():
			t.Fatal("creation retry did not attach")
		case <-time.After(25 * time.Millisecond):
		}
	}
}

func TestPostgresCombatStateSurvivesRestart(t *testing.T) {
	url := os.Getenv("MINI_LEGEND_TEST_DATABASE_URL")
	if url == "" {
		t.Fatal("MINI_LEGEND_TEST_DATABASE_URL is required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	const mapID = "map.combat_persistence_test"
	store, err := openPostgresForMap(ctx, url, mapID)
	if err != nil {
		t.Fatal(err)
	}
	layout := testCombatLayout([]spawnDef{{ID: "actor.hound", Monster: "monster.hound", X: 8, Z: 0}})
	layout.MapID = mapID
	layout.Spawn = [2]float64{6.4, 0}
	version := strings.Repeat("e", 64)
	config := worldConfig{version, layout}

	worldCtx1, stopWorld1 := context.WithCancel(ctx)
	world1, err := newWorldEndpoint(worldCtx1, config, store)
	if err != nil {
		t.Fatal(err)
	}
	server1 := httptest.NewServer(http.HandlerFunc(world1.serve))
	secret := make([]byte, 32)
	if _, err := rand.Read(secret); err != nil {
		t.Fatal(err)
	}
	token := hex.EncodeToString(secret)
	digest := sha256.Sum256([]byte(token))

	conn, _, err := websocket.Dial(ctx, "ws"+strings.TrimPrefix(server1.URL, "http"), nil)
	if err != nil {
		t.Fatal(err)
	}
	defer conn.CloseNow()
	if err := writeMessage(ctx, conn, hello{
		Type: "hello", Protocol: protocolVersion, ContentVersion: version, CreationToken: token,
	}); err != nil {
		t.Fatal(err)
	}
	var joined welcome
	if err := readMessage(ctx, conn, &joined); err != nil {
		t.Fatal(err)
	}
	if joined.Baseline.Combat == nil || len(joined.Baseline.Combat.Monsters) != 1 ||
		joined.Baseline.Combat.Monsters[0].HP != 150 || joined.Baseline.Combat.Players[0].HP != 120 {
		t.Fatalf("unexpected initial combat baseline: %+v", joined.Baseline.Combat)
	}
	target := "actor.hound"
	if err := writeMessage(ctx, conn, actionMessage{Type: "action", ActionSeq: 1, Action: "target", Target: &target}); err != nil {
		t.Fatal(err)
	}
	held := true
	if err := writeMessage(ctx, conn, actionMessage{Type: "action", ActionSeq: 2, Action: "attack", Held: &held}); err != nil {
		t.Fatal(err)
	}
	held = false
	if err := writeMessage(ctx, conn, actionMessage{Type: "action", ActionSeq: 3, Action: "attack", Held: &held}); err != nil {
		t.Fatal(err)
	}
	seenHit, seenHurt := false, false
	deadline := time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline) && !(seenHit && seenHurt) {
		var snap snapshot
		if err := readMessage(ctx, conn, &snap); err != nil {
			t.Fatal(err)
		}
		if snap.Combat == nil {
			continue
		}
		for _, event := range snap.Combat.Events {
			if event.Kind == eventHit && event.Source == joined.SelfID && event.Target == "actor.hound" {
				seenHit = true
			}
			if event.Kind == eventHurt && event.Target == joined.SelfID {
				seenHurt = true
			}
		}
	}
	if !seenHit || !seenHurt {
		t.Fatalf("combat did not produce hit and hurt before restart: hit=%v hurt=%v", seenHit, seenHurt)
	}
	if err := world1.stop(ctx); err != nil {
		t.Fatalf("shutdown flush: %v", err)
	}
	server1.Close()
	conn.CloseNow()
	stopWorld1()
	<-world1.done
	<-world1.workerDone

	savedPlayer, err := store.load(ctx, token)
	if err != nil {
		t.Fatal(err)
	}
	if savedPlayer.Combat == nil || !savedPlayer.Combat.Alive || savedPlayer.Combat.HP >= 120 ||
		savedPlayer.Combat.HP <= 0 || savedPlayer.Combat.Target != "actor.hound" {
		t.Fatalf("combat fighter state was not checkpointed: %+v", savedPlayer.Combat)
	}
	savedMap, err := store.loadMapCombat(ctx)
	if err != nil || savedMap == nil || len(savedMap.Monsters) != 1 {
		t.Fatalf("map combat state was not checkpointed: %+v %v", savedMap, err)
	}
	savedMonster := savedMap.Monsters[0]
	if savedMonster.ID != "actor.hound" || savedMonster.HP != 90 {
		t.Fatalf("monster state was not checkpointed: %+v", savedMonster)
	}
	store.Close()

	store2, err := openPostgresForMap(ctx, url, mapID)
	if err != nil {
		t.Fatal(err)
	}
	defer store2.Close()
	store = store2
	worldCtx2, stopWorld2 := context.WithCancel(ctx)
	defer stopWorld2()
	world2, err := newWorldEndpoint(worldCtx2, config, store2)
	if err != nil {
		t.Fatal(err)
	}
	server2 := httptest.NewServer(http.HandlerFunc(world2.serve))
	defer server2.Close()
	conn2, _, err := websocket.Dial(ctx, "ws"+strings.TrimPrefix(server2.URL, "http"), nil)
	if err != nil {
		t.Fatal(err)
	}
	defer conn2.CloseNow()
	if err := writeMessage(ctx, conn2, hello{
		Type: "hello", Protocol: protocolVersion, ContentVersion: version, ResumeToken: token,
	}); err != nil {
		t.Fatal(err)
	}
	var resumed welcome
	if err := readMessage(ctx, conn2, &resumed); err != nil {
		t.Fatal(err)
	}
	if resumed.Baseline.Combat == nil || len(resumed.Baseline.Combat.Players) != 1 {
		t.Fatalf("resumed welcome lacks combat baseline: %+v", resumed)
	}
	connectedPlayer := resumed.Baseline.Combat.Players[0]
	if connectedPlayer.ID != savedPlayer.ID || connectedPlayer.HP != savedPlayer.Combat.HP || !connectedPlayer.Alive ||
		connectedPlayer.Target != savedPlayer.Combat.Target {
		t.Fatalf("fighter combat state did not survive restart: got %+v want %+v", connectedPlayer, savedPlayer.Combat)
	}
	if len(resumed.Baseline.Combat.Monsters) != 1 {
		t.Fatalf("restored baseline lacks monsters: %+v", resumed.Baseline.Combat)
	}
	monster := resumed.Baseline.Combat.Monsters[0]
	if monster.ID != savedMonster.ID || monster.HP != savedMonster.HP ||
		math.Abs(monster.X-savedMonster.X) > 1e-9 || math.Abs(monster.Z-savedMonster.Z) > 1e-9 ||
		(savedMonster.State != combatStateDead && monster.State != savedMonster.State) {
		t.Fatalf("monster combat state did not survive restart: got %+v want %+v", monster, savedMonster)
	}
	if err := world2.stop(ctx); err != nil {
		t.Fatalf("second shutdown flush: %v", err)
	}
	conn2.CloseNow()
	_, _ = store2.db.ExecContext(ctx, "DELETE FROM characters WHERE realm_id=$1 AND resume_token_hash=$2", testRealm, digest[:])
	_, _ = store2.db.ExecContext(ctx, "DELETE FROM world_combat_state WHERE realm_id=$1 AND map_id=$2", testRealm, mapID)
}

func assertStored(t *testing.T, ctx context.Context, store *postgresStore, token string, position position, revision int64) {
	t.Helper()
	record, err := store.load(ctx, token)
	if err != nil || record.position != position || record.revision != revision {
		t.Fatalf("expected %+v revision %d, got %+v, err %v", position, revision, record, err)
	}
}

func TestFutureSchemaIsRejected(t *testing.T) {
	// No server code can migrate a database whose version is newer than it understands.
	url := os.Getenv("MINI_LEGEND_TEST_DATABASE_URL")
	if url == "" {
		t.Fatal("MINI_LEGEND_TEST_DATABASE_URL is required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	store, err := openPostgres(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	if _, err := store.db.ExecContext(ctx, "INSERT INTO schema_migrations(version) VALUES (999)"); err != nil {
		t.Fatal(err)
	}
	defer store.db.ExecContext(context.Background(), "DELETE FROM schema_migrations WHERE version=999")
	if err := store.migrate(ctx); err == nil || errors.Is(err, sql.ErrNoRows) {
		t.Fatalf("expected future schema to be rejected, got %v", err)
	}
}
