//go:build integration

package main

import (
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"math"
	"net"
	"net/http"
	"os"
	"os/exec"
	"strings"
	"syscall"
	"testing"
	"time"

	"github.com/coder/websocket"
)

type processBundle struct {
	SchemaVersion  int                       `json:"schema_version"`
	ContentVersion string                    `json:"content_version"`
	Maps           map[string]mapLayout      `json:"maps"`
	Combat         map[string]*combatProfile `json:"combat"`
	Growth         map[string]*growthProfile `json:"growth,omitempty"`
}

func TestCombatProcessRestartRestoresCombatState(t *testing.T) {
	binary, content := os.Getenv("MINI_LEGEND_TEST_SERVER"), os.Getenv("MINI_LEGEND_TEST_CONTENT")
	databaseURL := os.Getenv("MINI_LEGEND_TEST_DATABASE_URL")
	if binary == "" || content == "" || databaseURL == "" {
		t.Fatal("server binary, content bundle and test database URL are required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	const mapID = "map.combat_process_test"
	version := strings.Repeat("d", 64)
	layout := testCombatLayout([]spawnDef{{ID: "actor.hound", Monster: "monster.hound", X: 8, Z: 0}})
	layout.MapID = mapID
	layout.Spawn = [2]float64{6.4, 0}
	bundleRaw, err := json.Marshal(processBundle{
		SchemaVersion: 1, ContentVersion: version,
		Maps:   map[string]mapLayout{mapID: layout},
		Combat: map[string]*combatProfile{mapID: layout.Combat},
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

	first, firstWait := startServer()
	finished := false
	defer func() {
		if !finished && first.Process != nil {
			_ = first.Process.Kill()
			<-firstWait
		}
	}()
	if !strings.Contains(readLog(), "PostgreSQL character persistence enabled") {
		t.Fatalf("server did not enable persistence: %s", readLog())
	}
	secret := make([]byte, 32)
	if _, err := rand.Read(secret); err != nil {
		t.Fatal(err)
	}
	token := hex.EncodeToString(secret)
	conn, _, err := websocket.Dial(ctx, "ws://"+addr+"/world", nil)
	if err != nil {
		t.Fatal(err)
	}
	if err := writeMessage(ctx, conn, hello{
		Type: "hello", Protocol: protocolVersion, ContentVersion: version, CreationToken: token,
	}); err != nil {
		t.Fatal(err)
	}
	var joined welcome
	if err := readMessage(ctx, conn, &joined); err != nil {
		t.Fatal(err)
	}
	if joined.Baseline.Combat == nil || joined.Baseline.Combat.Players[0].HP != 120 ||
		len(joined.Baseline.Combat.Monsters) != 1 || joined.Baseline.Combat.Monsters[0].HP != 150 {
		t.Fatalf("unexpected initial combat baseline: %+v", joined.Baseline.Combat)
	}
	characterID := joined.SelfID
	defer func() {
		cleanupCtx, stop := context.WithTimeout(context.Background(), 3*time.Second)
		defer stop()
		_, _ = db.ExecContext(cleanupCtx, "DELETE FROM characters WHERE realm_id=$1 AND character_id=$2", testRealm, characterID)
		_, _ = db.ExecContext(cleanupCtx, "DELETE FROM world_combat_state WHERE realm_id=$1 AND map_id=$2", testRealm, mapID)
	}()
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
		t.Fatalf("combat events missing before crash: hit=%v hurt=%v", seenHit, seenHurt)
	}
	// Wait for an automatic combat checkpoint, then kill the process without a
	// graceful shutdown so only committed state can survive.
	committed := false
	deadline = time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline) {
		var combatRaw, mapRaw []byte
		err := db.QueryRowContext(ctx, `SELECT c.combat_state, w.state
			FROM characters c JOIN world_combat_state w ON w.realm_id = c.realm_id AND w.map_id = c.map_id
			WHERE c.realm_id=$1 AND c.character_id=$2 AND c.map_id=$3`,
			testRealm, characterID, mapID).Scan(&combatRaw, &mapRaw)
		if err == nil && len(combatRaw) > 0 && len(mapRaw) > 0 {
			var combat playerCombatState
			var mapState mapCombatState
			if json.Unmarshal(combatRaw, &combat) == nil && json.Unmarshal(mapRaw, &mapState) == nil &&
				combat.HP > 0 && combat.HP < 120 && combat.Alive && combat.Target == "actor.hound" &&
				len(mapState.Monsters) == 1 && mapState.Monsters[0].HP == 90 {
				committed = true
				break
			}
		}
		time.Sleep(25 * time.Millisecond)
	}
	if !committed {
		t.Fatalf("combat checkpoint was not committed before crash")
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
	var expectedCombat playerCombatState
	var expectedMap mapCombatState
	{
		var combatRaw, mapRaw []byte
		if err := db.QueryRowContext(ctx, `SELECT c.combat_state, w.state
			FROM characters c JOIN world_combat_state w ON w.realm_id = c.realm_id AND w.map_id = c.map_id
			WHERE c.realm_id=$1 AND c.character_id=$2 AND c.map_id=$3`,
			testRealm, characterID, mapID).Scan(&combatRaw, &mapRaw); err != nil {
			t.Fatal(err)
		}
		if err := json.Unmarshal(combatRaw, &expectedCombat); err != nil {
			t.Fatal(err)
		}
		if err := json.Unmarshal(mapRaw, &expectedMap); err != nil {
			t.Fatal(err)
		}
	}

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
	resumedConn, _, err := websocket.Dial(ctx, "ws://"+addr+"/world", nil)
	if err != nil {
		t.Fatal(err)
	}
	defer resumedConn.CloseNow()
	if err := writeMessage(ctx, resumedConn, hello{
		Type: "hello", Protocol: protocolVersion, ContentVersion: version, ResumeToken: token,
	}); err != nil {
		t.Fatal(err)
	}
	var resumed welcome
	if err := readMessage(ctx, resumedConn, &resumed); err != nil {
		t.Fatal(err)
	}
	if resumed.Baseline.Combat == nil || len(resumed.Baseline.Combat.Players) != 1 ||
		len(resumed.Baseline.Combat.Monsters) != 1 {
		t.Fatalf("restarted process did not restore combat baseline: %+v", resumed.Baseline.Combat)
	}
	player := resumed.Baseline.Combat.Players[0]
	if player.ID != characterID || player.HP != expectedCombat.HP || player.Alive != expectedCombat.Alive ||
		player.Target != expectedCombat.Target {
		t.Fatalf("fighter state across process restart: got %+v want %+v", player, expectedCombat)
	}
	monster := resumed.Baseline.Combat.Monsters[0]
	if len(expectedMap.Monsters) != 1 {
		t.Fatalf("unexpected committed monster count: %+v", expectedMap)
	}
	wantMonster := expectedMap.Monsters[0]
	if monster.ID != wantMonster.ID || monster.HP != wantMonster.HP || monster.State != wantMonster.State ||
		math.Abs(monster.X-wantMonster.X) > 1e-9 || math.Abs(monster.Z-wantMonster.Z) > 1e-9 {
		t.Fatalf("monster state across process restart: got %+v want %+v", monster, wantMonster)
	}
}
