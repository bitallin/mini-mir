package main

import (
	"context"
	"errors"
	"testing"
	"time"
)

func shutdownWorld(t *testing.T, save func(context.Context, checkpoint) (int64, error)) (*worldEndpoint, *instance, context.CancelFunc) {
	t.Helper()
	ctx, cancel := context.WithCancel(context.Background())
	w := &worldEndpoint{ctx: ctx, shutdown: make(chan chan error), done: make(chan struct{}),
		writes: make(chan checkpoint, 128), results: make(chan checkpointResult, 128), workerDone: make(chan struct{})}
	state := newInstance(mapLayout{})
	state.writes = w.writes
	go func() { defer close(w.workerDone); w.saveCheckpoints(save) }()
	t.Cleanup(func() { cancel(); <-w.done; <-w.workerDone })
	return w, state, cancel
}

func TestShutdownFlushesMovementAfterPendingWrite(t *testing.T) {
	started := make(chan checkpoint, 2)
	release := make(chan struct{})
	w, state, _ := shutdownWorld(t, func(ctx context.Context, p checkpoint) (int64, error) {
		started <- p
		if p.expectedRevision == 0 {
			select {
			case <-release:
			case <-ctx.Done():
				return 0, ctx.Err()
			}
		}
		return p.expectedRevision + 1, nil
	})
	peer := newTestPeer(t)
	p := &player{position: position{ID: "one", X: 1}, saved: position{ID: "one"}, connection: peer}
	state.players["token"] = p
	state.scheduleCheckpoints(time.Now(), false)
	first := <-started
	p.X = 2 // Movement while the first write is still blocked.
	go w.run(state)
	result := make(chan error, 1)
	go func() { result <- w.stop(context.Background()) }()
	select {
	case <-peer.ctx.Done():
	case <-time.After(time.Second):
		t.Fatal("shutdown did not freeze the player")
	}
	select {
	case err := <-result:
		t.Fatalf("shutdown finished before write: %v", err)
	default:
	}
	close(release)
	select {
	case err := <-result:
		if err != nil {
			t.Fatal(err)
		}
	case <-time.After(time.Second):
		t.Fatal("shutdown did not finish")
	}
	second := <-started
	if first.position.X != 1 || second.position.X != 2 || second.expectedRevision != 1 {
		t.Fatalf("shutdown lost movement: first=%+v second=%+v", first, second)
	}
}

func TestShutdownReportsStorageConflict(t *testing.T) {
	w, state, _ := shutdownWorld(t, func(context.Context, checkpoint) (int64, error) { return 0, errStaleRevision })
	state.players["token"] = &player{position: position{ID: "one", X: 1}, saved: position{ID: "one"}}
	go w.run(state)
	ctx, cancel := context.WithTimeout(context.Background(), time.Second)
	defer cancel()
	if err := w.stop(ctx); err == nil || errors.Is(err, context.DeadlineExceeded) {
		t.Fatalf("expected storage failure, got %v", err)
	}
}

func TestShutdownDeadline(t *testing.T) {
	w, state, _ := shutdownWorld(t, func(ctx context.Context, _ checkpoint) (int64, error) {
		<-ctx.Done()
		return 0, ctx.Err()
	})
	state.players["token"] = &player{position: position{ID: "one", X: 1}, saved: position{ID: "one"}}
	go w.run(state)
	ctx, cancel := context.WithTimeout(context.Background(), 50*time.Millisecond)
	defer cancel()
	if err := w.stop(ctx); !errors.Is(err, context.DeadlineExceeded) {
		t.Fatalf("expected deadline exceeded, got %v", err)
	}
}
