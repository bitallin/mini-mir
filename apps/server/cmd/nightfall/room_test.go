package main

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
	"github.com/coder/websocket/wsjson"
)

func TestRoomBindsSeatsAndSharesTicks(t *testing.T) {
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
	dup, response, err := websocket.Dial(ctx, "ws"+strings.TrimPrefix(server.URL, "http")+"/a", nil)
	if err == nil {
		dup.CloseNow()
		t.Fatal("duplicate seat accepted")
	}
	if response == nil || response.StatusCode != http.StatusConflict {
		t.Fatal("wrong rejection", err)
	}
	b := dial("/b")
	defer b.CloseNow()
	if err := wsjson.Write(ctx, a, intent{Seq: 1, DX: 1}); err != nil {
		t.Fatal(err)
	}
	type snapshot struct {
		Seat  int
		Tick  uint64
		X     float64
		Mate  encounter
		Field hunt
	}
	for {
		var left, right snapshot
		if err := wsjson.Read(ctx, a, &left); err != nil {
			t.Fatal(err)
		}
		if err := wsjson.Read(ctx, b, &right); err != nil {
			t.Fatal(err)
		}
		if left.Seat != 1 || right.Seat != 2 || left.Tick != right.Tick || left.Mate.X != right.X ||
			right.Mate.X != left.X || len(left.Field.Pack) != 3 || len(right.Field.Pack) != 3 || left.Field.Pack[0] != right.Field.Pack[0] {
			t.Fatal("different world views", left, right)
		}
		if left.X > -1.15 {
			break
		}
	}
	cancel()
	if err := <-done; err != nil {
		t.Fatal(err)
	}
}

func TestTieAndExhaustedDrops(t *testing.T) {
	d := arena()
	d.damage = [2]int{300, 300}
	d.first = 2
	d.finish()
	if d.owner != 2 {
		t.Fatal(d)
	}
	d = arena()
	for _, p := range d.players {
		p.Field.HasMoon = true
	}
	d.finish()
	if d.owner != 0 || d.dropID != "" || !d.players[0].Cleared || !d.players[1].Cleared {
		t.Fatal(d)
	}
}
