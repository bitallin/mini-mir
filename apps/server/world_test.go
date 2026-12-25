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
	return &peer{ctx: ctx, cancel: cancel, state: make(chan snapshot, 1), route: make(chan any, 8)}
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
	wire := latest.Players[0]
	if latest.ServerTick != world.tick-1 || wire.ID != point.ID ||
		math.Abs(wire.X-point.X) > 0.001 || math.Abs(wire.Z-point.Z) > 0.001 || wire.Name != point.Name {
		t.Fatalf("snapshot queue did not keep latest full state: %+v", latest)
	}
}

func TestInterestRadiusFiltersVisiblePlayers(t *testing.T) {
	world := newInstance(mapLayout{Bounds: [2]float64{12, 12}, InterestRadiusM: 4})
	now := time.Now()
	first := newTestPeer(t)
	joined1, code := world.attachWithCreation(first, "", true, now)
	if code != "" {
		t.Fatal(code)
	}
	second := newTestPeer(t)
	joined2, code := world.attachWithCreation(second, "", true, now.Add(time.Millisecond))
	if code != "" {
		t.Fatal(code)
	}
	if len(joined2.Baseline.Players) != 2 {
		t.Fatalf("near spawn did not share baseline: %+v", joined2.Baseline.Players)
	}

	one, two := world.players[joined1.ResumeToken], world.players[joined2.ResumeToken]
	one.position = position{ID: one.ID, X: -4, Z: 0}
	two.position = position{ID: two.ID, X: 4, Z: 0}
	for step := 1; step <= 2; step++ {
		world.step(now.Add(time.Duration(step) * tickPeriod))
	}
	if latest := <-first.state; len(latest.Players) != 1 || latest.Players[0].ID != one.ID {
		t.Fatalf("far player leaked into first snapshot: %+v", latest.Players)
	}
	if latest := <-second.state; len(latest.Players) != 1 || latest.Players[0].ID != two.ID {
		t.Fatalf("far player leaked into second snapshot: %+v", latest.Players)
	}

	two.position = position{ID: two.ID, X: 0, Z: 0}
	for step := 3; step <= 4; step++ {
		world.step(now.Add(time.Duration(step) * tickPeriod))
	}
	for _, peer := range []*peer{first, second} {
		latest := <-peer.state
		if len(latest.Players) != 2 || latest.Players[0].ID != one.ID || latest.Players[1].ID != two.ID {
			t.Fatalf("nearby players were not both visible: %+v", latest.Players)
		}
	}

	third := newTestPeer(t)
	two.position = position{ID: two.ID, X: 2, Z: 0}
	joined3, code := world.attachWithCreation(third, "", true, now.Add(5*tickPeriod))
	if code != "" {
		t.Fatal(code)
	}
	trio := joined3.Baseline.Players
	if len(trio) != 2 || trio[0].ID != two.ID || trio[1].ID != world.players[joined3.ResumeToken].ID {
		t.Fatalf("baseline was not filtered around joining player: %+v", trio)
	}
}

func TestSnapshotWireCompactionOmitsRepeatedNamesAndQuantizes(t *testing.T) {
	world := newInstance(mapLayout{Bounds: [2]float64{40, 40}, InterestRadiusM: 20})
	now := time.Now()
	first := newTestPeer(t)
	joined1, code := world.attachWithCreation(first, "", true, now)
	if code != "" {
		t.Fatal(code)
	}
	world.players[joined1.ResumeToken].Name = "守夜人甲"
	second := newTestPeer(t)
	joined2, code := world.attachWithCreation(second, "", true, now.Add(time.Millisecond))
	if code != "" {
		t.Fatal(code)
	}
	one, two := world.players[joined1.ResumeToken], world.players[joined2.ResumeToken]
	if len(joined2.Baseline.Players) != 2 || joined2.Baseline.Players[0].Name != "守夜人甲" {
		t.Fatalf("baseline should retain names: %+v", joined2.Baseline.Players)
	}
	two.Name = "守夜人乙"
	two.X = 1.23456
	for step := 1; step <= 2; step++ {
		world.step(now.Add(time.Duration(step) * tickPeriod))
	}
	firstSnap := <-first.state
	if len(firstSnap.Players) != 2 {
		t.Fatalf("expected both players visible: %+v", firstSnap.Players)
	}
	var firstRemote, firstSelf position
	for _, point := range firstSnap.Players {
		if point.ID == two.ID {
			firstRemote = point
		} else {
			firstSelf = point
		}
	}
	if firstRemote.Name != "守夜人乙" || math.Abs(firstRemote.X-1.235) > 1e-9 {
		t.Fatalf("first sight remote should carry name and mm position: %+v", firstRemote)
	}
	if firstSelf.Name != "守夜人甲" {
		t.Fatalf("self name should remain present: %+v", firstSelf)
	}
	for step := 3; step <= 4; step++ {
		world.step(now.Add(time.Duration(step) * tickPeriod))
	}
	secondSnap := <-first.state
	for _, point := range secondSnap.Players {
		if point.ID == two.ID && point.Name != "" {
			t.Fatalf("repeated remote name was resent: %+v", point)
		}
		if point.ID == one.ID && point.Name != "守夜人甲" {
			t.Fatalf("self name missing on repeat snapshot: %+v", point)
		}
	}
}

func TestInterestVisibilityOverWebSocket(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	version := strings.Repeat("a", 64)
	world, err := newWorldEndpoint(ctx, worldConfig{version, mapLayout{
		Bounds: [2]float64{12, 12}, InterestRadiusM: 4,
	}}, nil)
	if err != nil {
		t.Fatal(err)
	}
	server := httptest.NewServer(http.HandlerFunc(world.serve))
	url := "ws" + strings.TrimPrefix(server.URL, "http")
	dial := func() (*websocket.Conn, welcome) {
		t.Helper()
		client, _, err := websocket.Dial(ctx, url, nil)
		if err != nil {
			t.Fatal(err)
		}
		if err := writeMessage(ctx, client, hello{Type: "hello", Protocol: protocolVersion, ContentVersion: version}); err != nil {
			t.Fatal(err)
		}
		var joined welcome
		if err := readMessage(ctx, client, &joined); err != nil {
			t.Fatal(err)
		}
		if joined.Type != "welcome" {
			t.Fatalf("unexpected join reply: %+v", joined)
		}
		return client, joined
	}
	first, firstWelcome := dial()
	second, secondWelcome := dial()
	readers := make([]<-chan snapshot, 2)
	for index, client := range []*websocket.Conn{first, second} {
		updates := make(chan snapshot, 1)
		readers[index] = updates
		go func(conn *websocket.Conn, out chan snapshot) {
			for {
				var state snapshot
				if err := readMessage(ctx, conn, &state); err != nil {
					return
				}
				select {
				case <-out:
				default:
				}
				out <- state
			}
		}(client, updates)
	}
	t.Cleanup(func() {
		first.CloseNow()
		second.CloseNow()
		server.Close()
		cancel()
		<-world.done
		<-world.workerDone
	})
	if len(firstWelcome.Baseline.Players) != 1 || len(secondWelcome.Baseline.Players) != 2 {
		t.Fatalf("unexpected join baselines: %d and %d", len(firstWelcome.Baseline.Players), len(secondWelcome.Baseline.Players))
	}

	waitVisible := func(updates <-chan snapshot, count int) snapshot {
		t.Helper()
		deadline := time.After(3 * time.Second)
		for {
			select {
			case state := <-updates:
				if len(state.Players) == count {
					return state
				}
			case <-deadline:
				t.Fatalf("expected %d visible players before timeout", count)
			}
		}
	}
	var firstSeq, secondSeq uint64
	drive := func(firstDX, secondDX float64) {
		t.Helper()
		for range 10 {
			firstSeq++
			secondSeq++
			zero := 0.0
			if err := writeMessage(ctx, first, move{Type: "move", InputSeq: firstSeq, DX: &firstDX, DZ: &zero}); err != nil {
				t.Fatal(err)
			}
			if err := writeMessage(ctx, second, move{Type: "move", InputSeq: secondSeq, DX: &secondDX, DZ: &zero}); err != nil {
				t.Fatal(err)
			}
			time.Sleep(80 * time.Millisecond)
		}
	}
	ids := func(state snapshot) map[string]bool {
		found := make(map[string]bool, len(state.Players))
		for _, point := range state.Players {
			found[point.ID] = true
		}
		return found
	}

	drive(-1, 1)
	firstApart := waitVisible(readers[0], 1)
	secondApart := waitVisible(readers[1], 1)
	if !ids(firstApart)[firstWelcome.SelfID] || !ids(secondApart)[secondWelcome.SelfID] {
		t.Fatalf("far players were visible: %+v / %+v", firstApart.Players, secondApart.Players)
	}
	// A move last input remains active for inputLifetime; wait for the coast to end before returning.
	time.Sleep(inputLifetime)
	drive(1, -1)
	firstBack := waitVisible(readers[0], 2)
	secondBack := waitVisible(readers[1], 2)
	for _, state := range []snapshot{firstBack, secondBack} {
		found := ids(state)
		if !found[firstWelcome.SelfID] || !found[secondWelcome.SelfID] {
			t.Fatalf("reunited players were not both visible: %+v", state.Players)
		}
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
	world, err := newWorldEndpoint(ctx, worldConfig{version, mapLayout{Bounds: [2]float64{12, 12}}}, nil)
	if err != nil {
		t.Fatal(err)
	}
	server := httptest.NewServer(http.HandlerFunc(world.serve))
	defer server.Close()
	url := "ws" + strings.TrimPrefix(server.URL, "http")

	cases := []struct {
		name, code, content string
		protocol            int
	}{
		{"protocol", "protocol_mismatch", version, protocolVersion + 1},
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
