//go:build integration

package main

import (
	"context"
	"crypto/rand"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
)

type saveAttempt struct {
	point    checkpoint
	revision int64
	err      error
}

// startSaveWorker exercises the same queue and retry loop used by the world.
func startSaveWorker(t *testing.T, save func(context.Context, checkpoint) (int64, error)) *worldEndpoint {
	t.Helper()
	ctx, cancel := context.WithCancel(context.Background())
	worker := &worldEndpoint{ctx: ctx, writes: make(chan checkpoint, 128), results: make(chan checkpointResult, 128)}
	done := make(chan struct{})
	go func() {
		defer close(done)
		worker.saveCheckpoints(save)
	}()
	t.Cleanup(func() {
		cancel()
		select {
		case <-done:
		case <-time.After(5 * time.Second):
			t.Error("checkpoint worker did not stop after cancellation")
		}
	})
	return worker
}

func retryTestStore(t *testing.T) *postgresStore {
	t.Helper()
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
	t.Cleanup(store.Close)
	return store
}

func retryTestPlayer(t *testing.T, store *postgresStore) (string, storedPlayer) {
	t.Helper()
	token := rand.Text()
	record, err := store.create(context.Background(), token, position{X: 1, Z: 2})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		_, _ = store.db.Exec("DELETE FROM characters WHERE realm_id=$1 AND character_id=$2", testRealm, record.ID)
	})
	return token, record
}

func nextAttempt(t *testing.T, attempts <-chan saveAttempt) saveAttempt {
	t.Helper()
	select {
	case attempt := <-attempts:
		return attempt
	case <-time.After(8 * time.Second):
		t.Fatal("timed out waiting for checkpoint attempt")
		return saveAttempt{}
	}
}

func nextResult(t *testing.T, results <-chan checkpointResult) checkpointResult {
	t.Helper()
	select {
	case result := <-results:
		return result
	case <-time.After(8 * time.Second):
		t.Fatal("timed out waiting for checkpoint result")
		return checkpointResult{}
	}
}

func TestCheckpointWorkerRetriesBlockedWrite(t *testing.T) {
	store := retryTestStore(t)
	token1, first := retryTestPlayer(t, store)
	token2, second := retryTestPlayer(t, store)
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()

	// Hold only the first character's row; the ownership connection remains healthy.
	tx, err := store.db.BeginTx(ctx, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback()
	var revision int64
	if err := tx.QueryRowContext(ctx, "SELECT revision FROM characters WHERE realm_id=$1 AND character_id=$2 FOR UPDATE", testRealm, first.ID).Scan(&revision); err != nil {
		t.Fatal(err)
	}

	attempts := make(chan saveAttempt, 16)
	worker := startSaveWorker(t, func(ctx context.Context, point checkpoint) (int64, error) {
		revision, err := store.save(ctx, point)
		attempts <- saveAttempt{point, revision, err}
		return revision, err
	})
	point1 := checkpoint{token: token1, characterID: first.ID, operationID: rand.Text(), position: position{ID: first.ID, X: 3, Z: 2}}
	point2 := checkpoint{token: token2, characterID: second.ID, operationID: rand.Text(), position: position{ID: second.ID, X: 4, Z: 2}}
	started := time.Now()
	worker.writes <- point1
	worker.writes <- point2
	attempt := nextAttempt(t, attempts)
	if !reflect.DeepEqual(attempt.point, point1) || !errors.Is(attempt.err, context.DeadlineExceeded) {
		t.Fatalf("expected first write to time out while row is locked, got %+v", attempt)
	}
	select {
	case result := <-worker.results:
		t.Fatalf("a write completed while the first row was locked: %+v", result)
	default:
	}
	assertStored(t, ctx, store, token1, first.position, 0)
	assertStored(t, ctx, store, token2, second.position, 0)
	if err := tx.Rollback(); err != nil {
		t.Fatal(err)
	}

	// The head write is retried with its original ID and values before the next player.
	attempt = nextAttempt(t, attempts)
	if !reflect.DeepEqual(attempt.point, point1) || attempt.err != nil || attempt.revision != 1 {
		t.Fatalf("retry did not commit the original operation: %+v", attempt)
	}
	attempt = nextAttempt(t, attempts)
	if !reflect.DeepEqual(attempt.point, point2) || attempt.err != nil || attempt.revision != 1 {
		t.Fatalf("queued second player's write did not recover: %+v", attempt)
	}
	for _, point := range []checkpoint{point1, point2} {
		result := nextResult(t, worker.results)
		if !reflect.DeepEqual(result.checkpoint, point) || result.err != nil || result.revision != 1 {
			t.Fatalf("unexpected worker result: %+v", result)
		}
	}
	assertStored(t, ctx, store, token1, point1.position, 1)
	assertStored(t, ctx, store, token2, point2.position, 1)
	var count int
	if err := store.db.QueryRowContext(ctx, "SELECT count(*) FROM position_checkpoints WHERE character_id IN ($1,$2)", first.ID, second.ID).Scan(&count); err != nil || count != 2 {
		t.Fatalf("expected one committed operation per character, count=%d err=%v", count, err)
	}
	t.Logf("blocked write and queued second player recovered in %s", time.Since(started).Round(time.Millisecond))
}

func TestCheckpointWorkerRetriesAfterCommitResponseLost(t *testing.T) {
	store := retryTestStore(t)
	token, player := retryTestPlayer(t, store)
	attempts := make(chan saveAttempt, 4)
	first := true
	worker := startSaveWorker(t, func(ctx context.Context, point checkpoint) (int64, error) {
		revision, err := store.save(ctx, point)
		// Simulate losing the acknowledgement only after the real database committed.
		if first && err == nil {
			first = false
			err = io.ErrUnexpectedEOF
		}
		attempts <- saveAttempt{point, revision, err}
		return revision, err
	})
	point := checkpoint{token: token, characterID: player.ID, operationID: rand.Text(), position: position{ID: player.ID, X: 5, Z: 2}}
	worker.writes <- point
	attempt := nextAttempt(t, attempts)
	if !reflect.DeepEqual(attempt.point, point) || attempt.revision != 1 || !errors.Is(attempt.err, io.ErrUnexpectedEOF) {
		t.Fatalf("expected a committed transaction with a lost response: %+v", attempt)
	}
	assertStored(t, context.Background(), store, token, point.position, 1)
	attempt = nextAttempt(t, attempts)
	if !reflect.DeepEqual(attempt.point, point) || attempt.revision != 1 || attempt.err != nil {
		t.Fatalf("replayed operation changed its result: %+v", attempt)
	}
	result := nextResult(t, worker.results)
	if !reflect.DeepEqual(result.checkpoint, point) || result.revision != 1 || result.err != nil {
		t.Fatalf("unexpected worker result after retry: %+v", result)
	}
	var count int
	if err := store.db.QueryRow("SELECT count(*) FROM position_checkpoints WHERE character_id=$1", player.ID).Scan(&count); err != nil || count != 1 {
		t.Fatalf("expected one committed operation after retry, count=%d err=%v", count, err)
	}
	assertStored(t, context.Background(), store, token, point.position, 1)
}

func TestWorldCatchesUpAfterBlockedCheckpoint(t *testing.T) {
	store := retryTestStore(t)
	token, player := retryTestPlayer(t, store)
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	version := strings.Repeat("b", 64)
	world, err := newWorldEndpoint(ctx, worldConfig{version, mapLayout{Bounds: [2]float64{12, 12}}}, store)
	if err != nil {
		t.Fatal(err)
	}
	server := httptest.NewServer(http.HandlerFunc(world.serve))
	t.Cleanup(func() {
		cancel()
		server.Close()
	})

	tx, err := store.db.BeginTx(ctx, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback()
	var revision int64
	if err := tx.QueryRowContext(ctx, "SELECT revision FROM characters WHERE realm_id=$1 AND character_id=$2 FOR UPDATE", testRealm, player.ID).Scan(&revision); err != nil {
		t.Fatal(err)
	}
	conn, _, err := websocket.Dial(ctx, "ws"+strings.TrimPrefix(server.URL, "http"), nil)
	if err != nil {
		t.Fatal(err)
	}
	defer conn.CloseNow()
	if err := writeMessage(ctx, conn, hello{Type: "hello", Protocol: protocolVersion, ContentVersion: version, ResumeToken: token}); err != nil {
		t.Fatal(err)
	}
	var joined welcome
	if err := readMessage(ctx, conn, &joined); err != nil || joined.SelfID != player.ID {
		t.Fatalf("join failed: %+v, %v", joined, err)
	}
	readSnapshot := func() snapshot {
		t.Helper()
		var state snapshot
		if err := readMessage(ctx, conn, &state); err != nil || state.Type != "snapshot" {
			t.Fatalf("read snapshot: %+v, %v", state, err)
		}
		return state
	}
	positionIn := func(state snapshot) position {
		t.Helper()
		for _, point := range state.Players {
			if point.ID == player.ID {
				return point
			}
		}
		t.Fatalf("snapshot omitted the player: %+v", state)
		return position{}
	}

	var seq uint64
	one, zero := 1.0, 0.0
	started := time.Now()
	var state snapshot
	for time.Since(started) < 2700*time.Millisecond {
		seq++
		if err := writeMessage(ctx, conn, move{Type: "move", InputSeq: seq, DX: &one, DZ: &zero}); err != nil {
			t.Fatal(err)
		}
		state = readSnapshot()
	}
	if point := positionIn(state); point.X <= player.X+1 || state.Checkpoint == nil || state.Checkpoint.Revision != 0 {
		t.Fatalf("world did not continue moving with its checkpoint blocked: %+v", state)
	}
	assertStored(t, ctx, store, token, player.position, 0)

	seq++
	if err := writeMessage(ctx, conn, move{Type: "move", InputSeq: seq, DX: &zero, DZ: &zero}); err != nil {
		t.Fatal(err)
	}
	for state.AckInputSeq < seq {
		state = readSnapshot()
	}
	latest := positionIn(state)
	if err := tx.Rollback(); err != nil {
		t.Fatal(err)
	}
	for {
		state = readSnapshot()
		if state.Checkpoint != nil && state.Checkpoint.Revision >= 2 && state.Checkpoint.X == latest.X && state.Checkpoint.Z == latest.Z {
			break
		}
	}
	assertStored(t, ctx, store, token, latest, state.Checkpoint.Revision)
	var count int
	if err := store.db.QueryRowContext(ctx, "SELECT count(*) FROM position_checkpoints WHERE character_id=$1", player.ID).Scan(&count); err != nil || int64(count) != state.Checkpoint.Revision {
		t.Fatalf("checkpoint revision and operation count differ: count=%d revision=%d err=%v", count, state.Checkpoint.Revision, err)
	}
	t.Logf("world kept moving for %s with blocked writes; saved latest position %+v at revision %d", time.Since(started).Round(time.Millisecond), latest, state.Checkpoint.Revision)
}
