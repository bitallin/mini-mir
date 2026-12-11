package main

import (
	"context"
	"math"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
)

func newTestPeer(t *testing.T) *peer {
	t.Helper()
	ctx, cancel := context.WithCancel(context.Background())
	t.Cleanup(cancel)
	return &peer{ctx: ctx, cancel: cancel, state: make(chan snapshot, 1)}
}

func TestInstanceMovementAndInputExpiry(t *testing.T) {
	now := time.Now()
	world := newInstance(mapLayout{Bounds: [2]float64{2, 2}})
	p := newTestPeer(t)
	joined, code := world.attach(p, "", now)
	if code != "" {
		t.Fatal(code)
	}
	token := joined.ResumeToken
	world.applyInput(token, p, 1, 1, 1, now)
	world.step(now.Add(tickPeriod))
	point := world.players[token]
	if distance := math.Hypot(point.X, point.Z); math.Abs(distance-0.2) > 1e-9 {
		t.Fatalf("diagonal speed was not normalized: %v", distance)
	}
	world.applyInput(token, p, 1, -1, -1, now.Add(tickPeriod))
	world.step(now.Add(2 * tickPeriod))
	if point.X <= 0.2 || point.Z <= 0.2 {
		t.Fatalf("duplicate sequence affected direction: %+v", point.position)
	}
	previous := point.position
	world.step(now.Add(inputLifetime))
	if previous != point.position {
		t.Fatalf("expired movement changed position: %+v", point.position)
	}
	for i := 1; i <= 12; i++ {
		step := now.Add(inputLifetime + time.Duration(i)*tickPeriod)
		world.applyInput(token, p, uint64(i+1), 1, 0, step)
		world.step(step)
	}
	if point.X != 1 || point.Z != previous.Z {
		t.Fatalf("unexpected position at map edge: %+v", point.position)
	}
	latest := <-p.state
	if latest.ServerTick != world.tick-1 || latest.Players[0] != point.position {
		t.Fatalf("snapshot queue did not keep latest full state: %+v", latest)
	}
}

func TestCheckpointCatchesUpAfterInFlightSave(t *testing.T) {
	now := time.Now()
	world := newInstance(mapLayout{Bounds: [2]float64{12, 12}})
	world.writes = make(chan checkpoint, 2)
	peer := newTestPeer(t)
	record := storedPlayer{position: position{ID: "player"}}
	if _, code := world.attachStored(peer, "token", record, now); code != "" {
		t.Fatal(code)
	}
	world.applyInput("token", peer, 1, 1, 0, now)
	world.step(now.Add(tickPeriod))
	first := <-world.writes

	// Movement may continue while the first write is delayed or retried.
	world.applyInput("token", peer, 2, 1, 0, now.Add(tickPeriod))
	world.step(now.Add(2 * tickPeriod))
	latest := world.players["token"].position
	if latest.X <= first.position.X {
		t.Fatal("player did not move while the checkpoint was pending")
	}
	select {
	case point := <-world.writes:
		t.Fatalf("a second write was queued before the first finished: %+v", point)
	default:
	}

	world.completeCheckpoint(checkpointResult{checkpoint: first, revision: 1})
	world.applyInput("token", peer, 3, 0, 0, now.Add(2*tickPeriod))
	world.step(now.Add(3 * tickPeriod))
	select {
	case second := <-world.writes:
		if second.position != latest || second.expectedRevision != 1 || second.operationID == first.operationID {
			t.Fatalf("follow-up checkpoint did not preserve latest movement: %+v", second)
		}
		world.completeCheckpoint(checkpointResult{checkpoint: second, revision: 2})
		if player := world.players["token"]; player.saved != latest || player.revision != 2 {
			t.Fatalf("latest position was not acknowledged: %+v", player)
		}
	default:
		t.Fatal("latest position was not scheduled after the delayed checkpoint completed")
	}
}

func TestResumeHasOneOwnerAndExpires(t *testing.T) {
	now := time.Now()
	world := newInstance(mapLayout{Bounds: [2]float64{12, 12}, Spawn: [2]float64{1, -2}})
	old := newTestPeer(t)
	joined, code := world.attach(old, "", now)
	if code != "" {
		t.Fatal(code)
	}
	token := joined.ResumeToken
	world.applyInput(token, old, 1, 1, 0, now)
	world.step(now.Add(tickPeriod))
	before := world.players[token].position

	next := newTestPeer(t)
	if _, code := world.attach(next, token, now); code != "session_active" {
		t.Fatalf("expected exclusive owner, got %q", code)
	}
	old.cancel()
	world.step(now.Add(2 * tickPeriod))
	if visible := world.positions(); len(visible) != 0 {
		t.Fatalf("disconnected player was visible: %v", visible)
	}
	resumed, code := world.attach(next, token, now.Add(3*tickPeriod))
	if code != "" || resumed.SelfID != joined.SelfID || resumed.Generation != 2 ||
		resumed.Baseline.Players[0] != before || resumed.Baseline.AckInputSeq != 0 {
		t.Fatalf("incorrect resumed state: generation=%d code=%q", resumed.Generation, code)
	}
	world.applyInput(token, old, 99, -1, 0, now.Add(3*tickPeriod))
	world.applyInput(token, next, 1, 0, -1, now.Add(3*tickPeriod))
	world.step(now.Add(4 * tickPeriod))
	if p := world.players[token]; p.X != before.X || p.Z >= before.Z || p.inputSeq != 1 {
		t.Fatalf("stale peer changed resumed movement: %+v", p.position)
	}
	next.cancel()
	world.step(now.Add(5 * tickPeriod))
	if _, code := world.attach(newTestPeer(t), token, now.Add(5*tickPeriod+resumeWindow)); code != "resume_expired" {
		t.Fatalf("expired resume token accepted: %q", code)
	}
}

func TestWorldHandshakeRejectsVersionMismatch(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	version := strings.Repeat("a", 64)
	world := newWorldEndpoint(ctx, worldConfig{version, mapLayout{Bounds: [2]float64{12, 12}}}, nil)
	server := httptest.NewServer(http.HandlerFunc(world.serve))
	defer server.Close()
	url := "ws" + strings.TrimPrefix(server.URL, "http")

	cases := []struct {
		name, code, content string
		protocol            int
	}{
		{"protocol", "protocol_mismatch", version, 2},
		{"content", "content_mismatch", strings.Repeat("b", 64), protocolVersion},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			ctx, cancel := context.WithTimeout(ctx, 3*time.Second)
			defer cancel()
			client, _, err := websocket.Dial(ctx, url, nil)
			if err != nil {
				t.Fatal(err)
			}
			defer client.CloseNow()
			if err := writeMessage(ctx, client, hello{Type: "hello", Protocol: tc.protocol, ContentVersion: tc.content}); err != nil {
				t.Fatal(err)
			}
			var reply map[string]string
			if err := readMessage(ctx, client, &reply); err != nil {
				t.Fatal(err)
			}
			if reply["type"] != "rejected" || reply["code"] != tc.code {
				t.Fatalf("unexpected rejection: %v", reply)
			}
		})
	}
}
