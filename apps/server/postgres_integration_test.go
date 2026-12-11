//go:build integration

package main

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"errors"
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
	world := newWorldEndpoint(ctx, worldConfig{version, mapLayout{Bounds: [2]float64{12, 12}}}, store)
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
