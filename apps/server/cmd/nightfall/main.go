package main

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"os/exec"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/coder/websocket"
	"github.com/coder/websocket/wsjson"
)

// Snapshots carry complete state. A seat keeps only its newest pending
// snapshot, so a reader that falls behind skips stale frames instead of
// stalling or failing the room.
type endpoint struct {
	joined chan struct{}
	input  chan intent
	taken  atomic.Bool
	mu     sync.Mutex
	latest []byte
	notify chan struct{}
}

func newEndpoint() *endpoint {
	return &endpoint{joined: make(chan struct{}), input: make(chan intent, 8), notify: make(chan struct{}, 1)}
}

func (e *endpoint) offer(data []byte) {
	e.mu.Lock()
	e.latest = data
	e.mu.Unlock()
	select {
	case e.notify <- struct{}{}:
	default:
	}
}

func (e *endpoint) take() []byte {
	e.mu.Lock()
	defer e.mu.Unlock()
	data := e.latest
	e.latest = nil
	return data
}

func (e *endpoint) serve(w http.ResponseWriter, r *http.Request) {
	if !e.taken.CompareAndSwap(false, true) {
		http.Error(w, "seat occupied", http.StatusConflict)
		return
	}
	conn, err := websocket.Accept(w, r, nil)
	if err != nil {
		e.taken.Store(false)
		return
	}
	defer conn.CloseNow()
	conn.SetReadLimit(512)
	ctx, cancel := context.WithCancel(r.Context())
	defer cancel()
	close(e.joined)
	go func() {
		defer cancel()
		for {
			var cmd intent
			if wsjson.Read(ctx, conn, &cmd) != nil {
				return
			}
			select {
			case e.input <- cmd:
			case <-ctx.Done():
				return
			}
		}
	}()

	for {
		select {
		case <-ctx.Done():
			return
		case <-e.notify:
		}
		for data := e.take(); data != nil; data = e.take() {
			if err := conn.Write(ctx, websocket.MessageText, data); err != nil {
				return
			}
		}
	}
}

func simulate(ctx context.Context, seats []*endpoint, field bool, save *career) error {
	for _, seat := range seats {
		select {
		case <-ctx.Done():
			return nil
		case <-seat.joined:
		}
	}
	ticker := time.NewTicker(50 * time.Millisecond)
	defer ticker.Stop()
	solo := newEncounter()
	var room *duo
	if save != nil {
		room = save.room
	} else if len(seats) == 2 {
		room = newDuo()
	} else if field {
		solo = newField()
	}
	for {
		select {
		case <-ctx.Done():
			return nil
		case <-ticker.C:
			var moves [2]intent
			for i, seat := range seats {
				select {
				case moves[i] = <-seat.input:
				default:
				}
			}
			if room != nil {
				room.step(moves)
				if save != nil {
					if err := save.flush(ctx); err != nil {
						return fmt.Errorf("save failed: %w", err)
					}
				}
			} else {
				solo.step(moves[0])
			}
			for i, seat := range seats {
				var view any = &solo
				if room != nil {
					view = room.view(i)
				}
				data, err := json.Marshal(view)
				if err != nil {
					return err
				}
				seat.offer(data)
			}
		}
	}
}

func run(args []string) error {
	classes := len(args) > 0 && args[0] == "--classes"
	if classes {
		args = args[1:]
	}
	var field, paired, assist, persistent bool
	if len(args) > 0 {
		field = args[0] == "--field"
		persistent = args[0] == "--career" || args[0] == "--career-duo"
		assist = args[0] == "--assist" || args[0] == "--career"
		paired = persistent || assist || args[0] == "--duo"
	}
	if field || paired {
		args = args[1:]
	}
	if len(args) == 0 || (classes && !persistent) {
		return fmt.Errorf("usage: nightfall [--classes] [--field|--duo|--assist|--career|--career-duo] GODOT [Godot options]")
	}
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return err
	}
	defer listener.Close()
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	var save *career
	if persistent {
		url := os.Getenv("NIGHTFALL_PG")
		if url == "" {
			return errors.New("career requires an isolated NIGHTFALL_PG database")
		}
		save, err = openCareer(ctx, url)
		if err != nil {
			return err
		}
		defer save.db.Close(context.Background())
		if classes {
			save.room.enableClasses()
			if err := save.flush(ctx); err != nil {
				return err
			}
		} else if save.room.players[0].Field.Job != nil {
			return errors.New("class save requires --classes")
		}
	}
	mux := http.NewServeMux()
	seats := []*endpoint{newEndpoint()}
	if paired {
		seats = append(seats, newEndpoint())
	}
	done := make(chan error, len(seats)+1)
	check := slices.Contains(args, "--check-trial")
	var clients []*exec.Cmd
	for i, seat := range seats {
		path := "/" + rand.Text()
		mux.HandleFunc(path, seat.serve)
		flags := slices.Clone(args[1:])
		if i == 1 && paired && !assist && !slices.Contains(flags, "--headless") && !slices.Contains(flags, "--position") {
			flags = append([]string{"--position", "32,54"}, flags...)
		}
		if i == 1 && assist {
			flags = append([]string{"--headless", "--max-fps", "30"}, flags...)
		}
		client := exec.CommandContext(ctx, args[0], flags...)
		for _, v := range os.Environ() {
			if !strings.HasPrefix(v, "NIGHTFALL_") {
				client.Env = append(client.Env, v)
			}
		}
		if persistent {
			client.Env = append(client.Env, "NIGHTFALL_CAREER=1")
			if classes {
				client.Env = append(client.Env, "NIGHTFALL_CLASSES=1")
			}
		}
		client.Env = append(client.Env, "NIGHTFALL_TRIAL_URL=ws://"+listener.Addr().String()+path)
		if paired {
			client.Env = append(client.Env, fmt.Sprintf("NIGHTFALL_SEAT=%d", i+1))
		}
		if assist && i == 1 {
			client.Env = append(client.Env, "NIGHTFALL_ASSIST=1")
		}
		client.Stdout, client.Stderr = os.Stdout, os.Stderr
		clients = append(clients, client)
	}
	server := http.Server{Handler: mux, ReadHeaderTimeout: 3 * time.Second}
	defer server.Close()
	go func() {
		if err := server.Serve(listener); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Print(err)
		}
	}()
	var simulation sync.WaitGroup
	simulation.Go(func() { done <- simulate(ctx, seats, field, save) })
	var wait sync.WaitGroup
	for _, cmd := range clients {
		wait.Go(func() { done <- cmd.Run() })
	}
	// During validation both processes must finish successfully, even if one exits first.
	var result error
	for range clients {
		if err := <-done; err != nil || !check {
			result = err
			break
		}
	}
	cancel()
	wait.Wait()
	simulation.Wait()
	return result
}

func main() {
	if err := run(os.Args[1:]); err != nil {
		log.Fatal(err)
	}
}
