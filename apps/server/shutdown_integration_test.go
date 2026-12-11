//go:build integration

package main

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/json"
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

func TestSignalShutdownPersistsBlockedMovement(t *testing.T) {
	binary, content := os.Getenv("MINI_LEGEND_TEST_SERVER"), os.Getenv("MINI_LEGEND_TEST_CONTENT")
	if binary == "" || content == "" {
		t.Fatal("server and content paths are required")
	}
	config, err := loadWorldConfig(content)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	db, err := sql.Open("pgx", os.Getenv("MINI_LEGEND_TEST_DATABASE_URL"))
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
	var logs bytes.Buffer
	cmd := exec.Command(binary, "-addr", addr, "-content", content)
	cmd.Env = append(os.Environ(), "DATABASE_URL="+os.Getenv("MINI_LEGEND_TEST_DATABASE_URL"))
	cmd.Stdout, cmd.Stderr = &logs, &logs
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	wait := make(chan error, 1)
	go func() { wait <- cmd.Wait() }()
	finished := false
	defer func() {
		if !finished {
			cmd.Process.Kill()
			<-wait
		}
	}()
	for {
		response, err := http.Get("http://" + addr + "/healthz")
		if err == nil {
			response.Body.Close()
			break
		}
		select {
		case <-ctx.Done():
			t.Fatal("server did not start")
		case <-time.After(20 * time.Millisecond):
		}
	}
	conn, _, err := websocket.Dial(ctx, "ws://"+addr+"/world", nil)
	if err != nil {
		t.Fatal(err)
	}
	defer conn.CloseNow()
	if err := writeMessage(ctx, conn, hello{Type: "hello", Protocol: protocolVersion, ContentVersion: config.ContentVersion}); err != nil {
		t.Fatal(err)
	}
	var joined welcome
	if err := readMessage(ctx, conn, &joined); err != nil || joined.SelfID == "" {
		t.Fatalf("join: %+v %v", joined, err)
	}
	defer db.Exec("DELETE FROM characters WHERE realm_id=$1 AND character_id=$2", testRealm, joined.SelfID)
	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback()
	var revision int64
	if err := tx.QueryRowContext(ctx, "SELECT revision FROM characters WHERE realm_id=$1 AND character_id=$2 FOR UPDATE", testRealm, joined.SelfID).Scan(&revision); err != nil {
		t.Fatal(err)
	}
	one, zero := 1.0, 0.0
	if err := writeMessage(ctx, conn, move{Type: "move", InputSeq: 1, DX: &one, DZ: &zero}); err != nil {
		t.Fatal(err)
	}
	var snap snapshot
	for {
		if err := readMessage(ctx, conn, &snap); err != nil {
			t.Fatal(err)
		}
		if snap.AckInputSeq >= 1 && len(snap.Players) > 0 && snap.Players[0].X > joined.Baseline.Players[0].X {
			break
		}
	}
	if err := writeMessage(ctx, conn, move{Type: "move", InputSeq: 2, DX: &zero, DZ: &zero}); err != nil {
		t.Fatal(err)
	}
	for snap.AckInputSeq < 2 {
		if err := readMessage(ctx, conn, &snap); err != nil {
			t.Fatal(err)
		}
	}
	want := snap.Players[0]
	if err := cmd.Process.Signal(syscall.SIGTERM); err != nil {
		t.Fatal(err)
	}
	select {
	case err := <-wait:
		finished = true
		t.Fatalf("server exited while database row was locked: %v %s", err, logs.String())
	case <-time.After(300 * time.Millisecond):
	}
	if err := tx.Rollback(); err != nil {
		t.Fatal(err)
	}
	select {
	case err := <-wait:
		finished = true
		if err != nil || !strings.Contains(logs.String(), "world shutdown completed") {
			t.Fatalf("shutdown failed: %v %s", err, logs.String())
		}
	case <-ctx.Done():
		t.Fatal("server did not finish shutdown")
	}
	var x, z float64
	if err := db.QueryRowContext(ctx, "SELECT position_x, position_z, revision FROM characters WHERE realm_id=$1 AND character_id=$2", testRealm, joined.SelfID).Scan(&x, &z, &revision); err != nil {
		t.Fatal(err)
	}
	if x != want.X || z != want.Z || revision < 1 {
		data, _ := json.Marshal(want)
		t.Fatalf("saved %v,%v revision %d, want %s", x, z, revision, data)
	}
	t.Logf("SIGTERM waited for row lock; saved (%.1f, %.1f), revision %d", x, z, revision)
}
