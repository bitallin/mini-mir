// Command worldload spawns the compiled world server in in-memory mode, joins
// local WebSocket sessions, and records server tick, snapshot and resource data.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"math"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"sort"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"

	"github.com/coder/websocket"
)

type helloMessage struct {
	Type           string `json:"type"`
	Protocol       int    `json:"protocol"`
	ContentVersion string `json:"content_version"`
}

type moveMessage struct {
	Type     string  `json:"type"`
	InputSeq uint64  `json:"input_seq"`
	DX       float64 `json:"dx"`
	DZ       float64 `json:"dz"`
}

type welcomeMessage struct {
	Type        string     `json:"type"`
	Protocol    int        `json:"protocol"`
	MapID       string     `json:"map_id"`
	Bounds      [2]float64 `json:"bounds_m"`
	SelfID      string     `json:"self_id"`
	ResumeToken string     `json:"resume_token"`
}

type snapshotHeader struct {
	Type        string            `json:"type"`
	ServerTick  uint64            `json:"server_tick"`
	AckInputSeq uint64            `json:"ack_input_seq"`
	Players     []json.RawMessage `json:"players"`
}

type metricsWire struct {
	Tick struct {
		Count    uint64  `json:"count"`
		Window   int     `json:"window"`
		Overruns uint64  `json:"overruns"`
		P50Ms    float64 `json:"p50_ms"`
		P95Ms    float64 `json:"p95_ms"`
		P99Ms    float64 `json:"p99_ms"`
		MaxMs    float64 `json:"max_ms"`
	} `json:"tick"`
	Sessions     int             `json:"sessions"`
	CommandQueue int             `json:"command_queue"`
	Checkpoints  json.RawMessage `json:"checkpoints"`
}

type logSink struct {
	mu    sync.Mutex
	buf   strings.Builder
	lines []string
	addr  chan string
	found bool
}

func (s *logSink) Write(p []byte) (int, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, b := range p {
		if b == '\n' {
			line := s.buf.String()
			s.buf.Reset()
			s.lines = append(s.lines, line)
			if idx := strings.Index(line, "listening on "); idx >= 0 && !s.found {
				s.found = true
				s.addr <- strings.TrimSpace(line[idx+len("listening on "):])
			}
		} else {
			s.buf.WriteByte(b)
		}
	}
	return len(p), nil
}

func (s *logSink) tail() []string {
	s.mu.Lock()
	defer s.mu.Unlock()
	return append([]string(nil), s.lines...)
}

type sample struct {
	at      time.Time
	bytes   int
	players int
}

type client struct {
	index    int
	ctx      context.Context
	cancel   context.CancelFunc
	conn     *websocket.Conn
	mu       sync.Mutex
	samples  []sample
	readErr  error
	writeErr error
}

type procSample struct {
	RSSKiB  int
	PeakKiB int
	CPUTick uint64
}

func readProc(pid int) (procSample, error) {
	var result procSample
	status, err := os.ReadFile(fmt.Sprintf("/proc/%d/status", pid))
	if err != nil {
		return result, err
	}
	for _, line := range strings.Split(string(status), "\n") {
		fields := strings.Fields(line)
		if len(fields) < 2 {
			continue
		}
		switch fields[0] {
		case "VmRSS:":
			result.RSSKiB, _ = strconv.Atoi(fields[1])
		case "VmHWM:":
			result.PeakKiB, _ = strconv.Atoi(fields[1])
		}
	}
	stat, err := os.ReadFile(fmt.Sprintf("/proc/%d/stat", pid))
	if err != nil {
		return result, err
	}
	end := strings.LastIndexByte(string(stat), ')')
	if end < 0 {
		return result, errors.New("unexpected /proc stat format")
	}
	fields := strings.Fields(string(stat[end+1:]))
	if len(fields) < 13 {
		return result, errors.New("short /proc stat")
	}
	utime, err := strconv.ParseUint(fields[11], 10, 64)
	if err != nil {
		return result, err
	}
	stime, err := strconv.ParseUint(fields[12], 10, 64)
	if err != nil {
		return result, err
	}
	result.CPUTick = utime + stime
	return result, nil
}

func fetchMetrics(base string) (metricsWire, error) {
	var metrics metricsWire
	client := &http.Client{Timeout: 2 * time.Second}
	response, err := client.Get(base + "/metrics")
	if err != nil {
		return metrics, err
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return metrics, fmt.Errorf("metrics returned %s", response.Status)
	}
	err = json.NewDecoder(response.Body).Decode(&metrics)
	return metrics, err
}

func openClient(addr, contentVersion string, index int) (*client, string, error) {
	ctx, cancel := context.WithCancel(context.Background())
	dialCtx, dialCancel := context.WithTimeout(ctx, 5*time.Second)
	conn, _, err := websocket.Dial(dialCtx, "ws://"+addr+"/world", nil)
	dialCancel()
	if err != nil {
		cancel()
		return nil, "", err
	}
	fail := func(err error) (*client, string, error) {
		conn.CloseNow()
		cancel()
		return nil, "", err
	}
	hello, err := json.Marshal(helloMessage{Type: "hello", Protocol: 1, ContentVersion: contentVersion})
	if err != nil {
		return fail(err)
	}
	writeCtx, writeCancel := context.WithTimeout(ctx, 3*time.Second)
	err = conn.Write(writeCtx, websocket.MessageText, hello)
	writeCancel()
	if err != nil {
		return fail(err)
	}
	readCtx, readCancel := context.WithTimeout(ctx, 5*time.Second)
	_, raw, err := conn.Read(readCtx)
	readCancel()
	if err != nil {
		return fail(err)
	}
	var head struct {
		Type string `json:"type"`
		Code string `json:"code"`
	}
	if err := json.Unmarshal(raw, &head); err != nil {
		return fail(err)
	}
	if head.Type == "rejected" {
		conn.CloseNow()
		cancel()
		return nil, head.Code, nil
	}
	if head.Type != "welcome" {
		return fail(fmt.Errorf("unexpected join reply %q", head.Type))
	}
	var welcome welcomeMessage
	if err := json.Unmarshal(raw, &welcome); err != nil {
		return fail(err)
	}
	return &client{index: index, ctx: ctx, cancel: cancel, conn: conn}, "", nil
}

func writeMoves(c *client, interval time.Duration, started time.Time, players int) {
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	var seq uint64
	for {
		select {
		case <-c.ctx.Done():
			return
		case <-ticker.C:
		}
		seq++
		angle := 2*math.Pi*float64(c.index)/float64(players) + time.Since(started).Seconds()*.45
		message, _ := json.Marshal(moveMessage{
			Type: "move", InputSeq: seq, DX: math.Cos(angle) * .7, DZ: math.Sin(angle) * .7,
		})
		writeCtx, cancel := context.WithTimeout(c.ctx, time.Second)
		err := c.conn.Write(writeCtx, websocket.MessageText, message)
		cancel()
		if err != nil {
			if c.ctx.Err() == nil {
				c.mu.Lock()
				c.writeErr = err
				c.mu.Unlock()
			}
			return
		}
	}
}

func readSnapshots(c *client) {
	for {
		kind, data, err := c.conn.Read(c.ctx)
		if err != nil {
			if c.ctx.Err() == nil {
				c.mu.Lock()
				c.readErr = err
				c.mu.Unlock()
			}
			return
		}
		if kind != websocket.MessageText {
			continue
		}
		var header snapshotHeader
		if err := json.Unmarshal(data, &header); err != nil || header.Type != "snapshot" {
			continue
		}
		c.mu.Lock()
		c.samples = append(c.samples, sample{at: time.Now(), bytes: len(data), players: len(header.Players)})
		c.mu.Unlock()
	}
}

func round(value float64, places int) float64 {
	factor := math.Pow(10, float64(places))
	return math.Round(value*factor) / factor
}

func percentile(sorted []float64, percent int) float64 {
	if len(sorted) == 0 {
		return 0
	}
	rank := (percent*len(sorted) + 99) / 100
	rank = min(max(rank, 1), len(sorted))
	return sorted[rank-1]
}

type distribution struct {
	P50 float64 `json:"p50"`
	P95 float64 `json:"p95"`
	P99 float64 `json:"p99,omitempty"`
	Max float64 `json:"max"`
}

func summarize(values []float64, places int, withP99 bool) distribution {
	sorted := append([]float64(nil), values...)
	sort.Float64s(sorted)
	result := distribution{
		P50: round(percentile(sorted, 50), places),
		P95: round(percentile(sorted, 95), places),
		Max: round(sorted[len(sorted)-1], places),
	}
	if withP99 {
		result.P99 = round(percentile(sorted, 99), places)
	}
	return result
}

func run(args []string) (map[string]any, error) {
	flags := flag.NewFlagSet("worldload", flag.ContinueOnError)
	serverBin := flags.String("server", "", "compiled world server binary")
	contentPath := flags.String("content", "", "compiled server content bundle")
	sessions := flags.Int("sessions", 24, "WebSocket sessions to open")
	warmup := flags.Duration("warmup", 2*time.Second, "settle time before measurement")
	duration := flags.Duration("duration", 15*time.Second, "measurement window")
	inputHz := flags.Int("input-hz", 10, "move inputs per second per session")
	output := flags.String("output", "", "JSON output path (stdout when empty)")
	databaseURL := flags.String("database-url", "", "PostgreSQL URL; empty keeps the in-memory world")
	if err := flags.Parse(args); err != nil {
		return nil, err
	}
	if *serverBin == "" || *contentPath == "" {
		return nil, errors.New("-server and -content are required")
	}
	if *sessions < 1 || *sessions > 64 {
		return nil, errors.New("-sessions must be from 1 to 64")
	}
	if *inputHz < 1 || *inputHz > 40 {
		return nil, errors.New("-input-hz must be from 1 to 40")
	}
	if *duration < time.Second || *warmup < 0 {
		return nil, errors.New("-duration must be at least 1s and -warmup non-negative")
	}
	contentRaw, err := os.ReadFile(*contentPath)
	if err != nil {
		return nil, err
	}
	var bundle struct {
		ContentVersion string `json:"content_version"`
	}
	if err := json.Unmarshal(contentRaw, &bundle); err != nil || bundle.ContentVersion == "" {
		return nil, errors.New("invalid content bundle")
	}

	sink := &logSink{addr: make(chan string, 1)}
	cmd := exec.Command(*serverBin, "-addr", "127.0.0.1:0", "-content", *contentPath)
	if *databaseURL != "" {
		cmd.Env = append(os.Environ(), "DATABASE_URL="+*databaseURL)
	}
	cmd.Stdout = sink
	cmd.Stderr = sink
	if err := cmd.Start(); err != nil {
		return nil, err
	}
	waitCh := make(chan error, 1)
	go func() { waitCh <- cmd.Wait() }()
	waited := false
	var waitErr error
	defer func() {
		if !waited {
			_ = cmd.Process.Kill()
			waitErr = <-waitCh
		}
	}()
	var addr string
	select {
	case addr = <-sink.addr:
	case err := <-waitCh:
		waited, waitErr = true, err
		return nil, fmt.Errorf("server exited before listening: %v %v", err, sink.tail())
	case <-time.After(5 * time.Second):
		return nil, errors.New("server did not report a listen address")
	}
	base := "http://" + addr
	healthy := false
	healthDeadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(healthDeadline) {
		response, err := (&http.Client{Timeout: time.Second}).Get(base + "/healthz")
		if err == nil {
			response.Body.Close()
			if response.StatusCode == http.StatusOK {
				healthy = true
				break
			}
		}
		time.Sleep(20 * time.Millisecond)
	}
	if !healthy {
		return nil, errors.New("health endpoint did not become ready")
	}

	rejected := map[string]int{}
	var clients []*client
	for index := 0; index < *sessions; index++ {
		joined, code, err := openClient(addr, bundle.ContentVersion, index)
		if err != nil {
			for _, existing := range clients {
				existing.cancel()
				existing.conn.CloseNow()
			}
			return nil, fmt.Errorf("session %d join failed: %w", index, err)
		}
		if code != "" {
			rejected[code]++
			continue
		}
		clients = append(clients, joined)
	}
	if len(clients) == 0 {
		return nil, fmt.Errorf("no sessions accepted: %v", rejected)
	}

	interval := time.Second / time.Duration(*inputHz)
	started := time.Now()
	for _, c := range clients {
		go writeMoves(c, interval, started, len(clients))
		go readSnapshots(c)
	}
	time.Sleep(*warmup)
	procStart, err := readProc(cmd.Process.Pid)
	if err != nil {
		return nil, err
	}
	measureStart := time.Now()
	time.Sleep(*duration)
	measureEnd := time.Now()
	metrics, err := fetchMetrics(base)
	if err != nil {
		return nil, err
	}
	procEnd, err := readProc(cmd.Process.Pid)
	if err != nil {
		return nil, err
	}
	for _, c := range clients {
		c.cancel()
		c.conn.CloseNow()
	}

	var clientErrors []string
	var intervalsMs []float64
	var snapshotSizes []float64
	var downstreamKiB []float64
	received, totalBytes := 0, 0
	minPlayers, maxPlayers, playerTotal := math.MaxInt, 0, 0
	for _, c := range clients {
		c.mu.Lock()
		samples := append([]sample(nil), c.samples...)
		readErr, writeErr := c.readErr, c.writeErr
		c.mu.Unlock()
		if readErr != nil {
			clientErrors = append(clientErrors, fmt.Sprintf("client %d read: %v", c.index, readErr))
		}
		if writeErr != nil {
			clientErrors = append(clientErrors, fmt.Sprintf("client %d write: %v", c.index, writeErr))
		}
		var times []time.Time
		bytes := 0
		for _, entry := range samples {
			if entry.at.Before(measureStart) || entry.at.After(measureEnd) {
				continue
			}
			received++
			bytes += entry.bytes
			snapshotSizes = append(snapshotSizes, float64(entry.bytes))
			times = append(times, entry.at)
			minPlayers = min(minPlayers, entry.players)
			maxPlayers = max(maxPlayers, entry.players)
			playerTotal += entry.players
		}
		totalBytes += bytes
		downstreamKiB = append(downstreamKiB, float64(bytes)/duration.Seconds()/1024)
		for i := 1; i < len(times); i++ {
			intervalsMs = append(intervalsMs, float64(times[i].Sub(times[i-1]))/float64(time.Millisecond))
		}
	}
	if len(clientErrors) > 0 {
		return nil, errors.New(strings.Join(clientErrors, "; "))
	}
	if received == 0 || len(intervalsMs) == 0 || len(snapshotSizes) == 0 {
		return nil, errors.New("no snapshots received during measurement window")
	}

	_ = cmd.Process.Signal(syscall.SIGTERM)
	shutdownTimer := time.NewTimer(5 * time.Second)
	select {
	case waitErr = <-waitCh:
		waited = true
	case <-shutdownTimer.C:
		waitErr = errors.New("server did not stop after SIGTERM")
	}
	shutdownTimer.Stop()
	shutdownClean := waitErr == nil
	if waitErr != nil && waited {
		return nil, fmt.Errorf("server shutdown: %w", waitErr)
	}
	cpuStart := float64(procStart.CPUTick) / 100
	cpuEnd := float64(procEnd.CPUTick) / 100
	persistence := "memory"
	if *databaseURL != "" {
		persistence = "postgres"
	}
	var checkpoints any
	if len(metrics.Checkpoints) > 0 {
		if err := json.Unmarshal(metrics.Checkpoints, &checkpoints); err != nil {
			return nil, err
		}
	}
	serverReport := map[string]any{
		"peak_rss_kib":        procEnd.PeakKiB,
		"rss_kib":             procEnd.RSSKiB,
		"cpu_seconds_total":   round(cpuEnd, 3),
		"cpu_seconds_measure": round(cpuEnd-cpuStart, 3),
		"tick": map[string]any{
			"count": metrics.Tick.Count, "window": metrics.Tick.Window, "overruns": metrics.Tick.Overruns,
			"p50_ms": metrics.Tick.P50Ms, "p95_ms": metrics.Tick.P95Ms,
			"p99_ms": metrics.Tick.P99Ms, "max_ms": metrics.Tick.MaxMs,
		},
		"sessions":       metrics.Sessions,
		"command_queue":  metrics.CommandQueue,
		"shutdown_clean": shutdownClean,
		"log":            sink.tail(),
	}
	if checkpoints != nil {
		serverReport["checkpoints"] = checkpoints
	}
	report := map[string]any{
		"go_version":  runtime.Version(),
		"os":          runtime.GOOS + "/" + runtime.GOARCH,
		"cpus":        runtime.NumCPU(),
		"persistence": persistence,
		"sessions":    len(clients),
		"requested":   *sessions,
		"rejected":    rejected,
		"warmup_s":    warmup.Seconds(),
		"duration_s":  duration.Seconds(),
		"input_hz":    *inputHz,
		"server":      serverReport,
		"snapshots": map[string]any{
			"received":    received,
			"total_bytes": totalBytes,
			"players_per_sample": map[string]any{
				"min": minPlayers, "max": maxPlayers, "mean": round(float64(playerTotal)/float64(received), 2),
			},
			"interval_ms":      summarize(intervalsMs, 2, true),
			"bytes":            summarize(snapshotSizes, 1, false),
			"downstream_kib_s": summarize(downstreamKiB, 2, false),
		},
	}
	encoded, err := json.MarshalIndent(report, "", "  ")
	if err != nil {
		return nil, err
	}
	encoded = append(encoded, '\n')
	if *output == "" {
		_, err = os.Stdout.Write(encoded)
		return nil, err
	}
	if dir := filepath.Dir(*output); dir != "." {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return nil, err
		}
	}
	if err := os.WriteFile(*output, encoded, 0o644); err != nil {
		return nil, err
	}
	fmt.Printf("PASS world load %d sessions: tick p95 %.3f ms, peak RSS %d KiB, %d snapshots; %s\n",
		len(clients), metrics.Tick.P95Ms, procEnd.PeakKiB, received, *output)
	return report, nil
}

func main() {
	if _, err := run(os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, "worldload:", err)
		os.Exit(1)
	}
}
