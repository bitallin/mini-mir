package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
	"github.com/coder/websocket/wsjson"
)

func TestSnapshotsCoalesceToLatest(t *testing.T) {
	e := newEndpoint()
	for _, frame := range []string{"1", "2", "3", "4", "5"} {
		e.offer([]byte(frame))
	}
	if got := string(e.take()); got != "5" {
		t.Fatalf("oldest snapshot kept: %q", got)
	}
	if got := e.take(); got != nil {
		t.Fatalf("snapshot not cleared: %q", got)
	}
}

func TestSlowSeatDoesNotStopRoom(t *testing.T) {
	ctx, cancel := context.WithTimeout(t.Context(), 3*time.Second)
	defer cancel()
	seats := []*endpoint{newEndpoint(), newEndpoint()}
	for _, seat := range seats {
		close(seat.joined) // Neither seat is drained while the room ticks.
	}
	done := make(chan error, 1)
	go func() { done <- simulate(ctx, seats, false, nil) }()
	select {
	case err := <-done:
		t.Fatalf("room stopped for a slow seat: %v", err)
	case <-time.After(700 * time.Millisecond):
	}
	for i, seat := range seats {
		raw := seat.take()
		if raw == nil {
			t.Fatalf("seat %d has no pending snapshot", i+1)
		}
		var snap struct {
			Seat int
			Tick uint64
		}
		if err := json.Unmarshal(raw, &snap); err != nil {
			t.Fatal(err)
		}
		if snap.Seat != i+1 || snap.Tick < 5 {
			t.Fatalf("seat %d stale view %+v", i+1, snap)
		}
	}
	cancel()
	if err := <-done; err != nil {
		t.Fatal(err)
	}
}

func TestPausedSeatKeepsRoomAlive(t *testing.T) {
	ctx, cancel := context.WithTimeout(t.Context(), 4*time.Second)
	defer cancel()
	seats := []*endpoint{newEndpoint(), newEndpoint()}
	mux := http.NewServeMux()
	mux.HandleFunc("/a", seats[0].serve)
	mux.HandleFunc("/b", seats[1].serve)
	server := httptest.NewServer(mux)
	defer server.Close()
	dial := func(path string) *websocket.Conn {
		conn, _, err := websocket.Dial(ctx, "ws"+strings.TrimPrefix(server.URL, "http")+path, nil)
		if err != nil {
			t.Fatal(err)
		}
		return conn
	}
	done := make(chan error, 1)
	go func() { done <- simulate(ctx, seats, false, nil) }()
	a := dial("/a")
	defer a.CloseNow()
	b := dial("/b") // Connected but deliberately paused without reading.
	defer b.CloseNow()
	var lastTick uint64
	pauseUntil := time.Now().Add(600 * time.Millisecond)
	for time.Now().Before(pauseUntil) {
		var snap struct{ Tick uint64 }
		if err := wsjson.Read(ctx, a, &snap); err != nil {
			t.Fatal(err)
		}
		if snap.Tick <= lastTick {
			t.Fatal("tick did not advance")
		}
		lastTick = snap.Tick
	}
	var resumed struct {
		Seat int
		Tick uint64
	}
	if err := wsjson.Read(ctx, b, &resumed); err != nil {
		t.Fatal(err)
	}
	if resumed.Seat != 2 || resumed.Tick == 0 {
		t.Fatalf("paused seat did not resume: %+v", resumed)
	}
	for range 3 {
		var snap struct{ Tick uint64 }
		if err := wsjson.Read(ctx, a, &snap); err != nil {
			t.Fatal(err)
		}
		if snap.Tick <= lastTick {
			t.Fatal("room stalled after the pause")
		}
		lastTick = snap.Tick
	}
	cancel()
	if err := <-done; err != nil {
		t.Fatal(err)
	}
}
