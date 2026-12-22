// Command worldload spawns the compiled world server in in-memory mode, joins
// local WebSocket sessions, and records server tick, snapshot and resource data.
package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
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
	Ticket         string `json:"ticket,omitempty"`
}

type moveMessage struct {
	Type     string  `json:"type"`
	InputSeq uint64  `json:"input_seq"`
	DX       float64 `json:"dx"`
	DZ       float64 `json:"dz"`
}

type autoActionMessage struct {
	Type      string `json:"type"`
	ActionSeq uint64 `json:"action_seq"`
	Action    string `json:"action"`
	Enabled   bool   `json:"enabled"`
}

type welcomeMessage struct {
	Type          string     `json:"type"`
	Protocol      int        `json:"protocol"`
	MapID         string     `json:"map_id"`
	Bounds        [2]float64 `json:"bounds_m"`
	SelfID        string     `json:"self_id"`
	InstanceSlot  int        `json:"instance_slot"`
	CharacterName string     `json:"character_name"`
	ResumeToken   string     `json:"resume_token"`
}

type snapshotPlayer struct {
	ID string  `json:"id"`
	X  float64 `json:"x"`
	Z  float64 `json:"z"`
}

type snapshotEvent struct {
	Kind   string `json:"kind"`
	Source string `json:"source"`
	Target string `json:"target"`
	Reason string `json:"reason"`
}

type snapshotCombat struct {
	Events []snapshotEvent `json:"events"`
}

type snapshotHeader struct {
	Type        string           `json:"type"`
	ServerTick  uint64           `json:"server_tick"`
	AckInputSeq uint64           `json:"ack_input_seq"`
	Players     []snapshotPlayer `json:"players"`
	Combat      *snapshotCombat  `json:"combat"`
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
	Instances    json.RawMessage `json:"instances"`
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

type snapshotBreakdown struct {
	players       int
	combatPlayers int
	monsters      int
	drops         int
	events        int
	eventCount    int
}

type snapshotParts struct {
	Players json.RawMessage `json:"players"`
	Combat  *struct {
		Players  json.RawMessage `json:"players"`
		Monsters json.RawMessage `json:"monsters"`
		Drops    json.RawMessage `json:"drops"`
		Events   json.RawMessage `json:"events"`
	} `json:"combat"`
}

type sample struct {
	at        time.Time
	bytes     int
	players   int
	x, z      float64
	hasPos    bool
	breakdown snapshotBreakdown
}

type autoCounters struct {
	skillSwings  int
	kills        int
	loot         int
	pickups      int
	playerDeaths int
	denied       int
	autoEnabled  int
	autoStopped  int
}

type client struct {
	index    int
	slot     int
	id       string
	ctx      context.Context
	cancel   context.CancelFunc
	conn     *websocket.Conn
	mu       sync.Mutex
	samples  []sample
	auto     autoCounters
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

func openClient(endpoint, contentVersion, ticket string, index int) (*client, string, welcomeMessage, error) {
	ctx, cancel := context.WithCancel(context.Background())
	dialCtx, dialCancel := context.WithTimeout(ctx, 5*time.Second)
	conn, _, err := websocket.Dial(dialCtx, endpoint, nil)
	dialCancel()
	if err != nil {
		cancel()
		return nil, "", welcomeMessage{}, err
	}
	fail := func(err error) (*client, string, welcomeMessage, error) {
		conn.CloseNow()
		cancel()
		return nil, "", welcomeMessage{}, err
	}
	hello, err := json.Marshal(helloMessage{Type: "hello", Protocol: 2, ContentVersion: contentVersion, Ticket: ticket})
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
		return nil, head.Code, welcomeMessage{}, nil
	}
	if head.Type != "welcome" {
		return fail(fmt.Errorf("unexpected join reply %q", head.Type))
	}
	var welcome welcomeMessage
	if err := json.Unmarshal(raw, &welcome); err != nil {
		return fail(err)
	}
	return &client{index: index, slot: welcome.InstanceSlot, id: welcome.SelfID, ctx: ctx, cancel: cancel, conn: conn}, "", welcome, nil
}

type routePoint struct {
	x, z float64
}

type movementPlan struct {
	delay   time.Duration
	route   []routePoint
	pattern string
	loop    bool
}

type movementStarter struct {
	ready chan struct{}
	at    time.Time
}

func writeMoves(c *client, interval time.Duration, starter *movementStarter, players int, plan movementPlan) {
	// The server drops sessions that stay silent for five seconds, so clients
	// send idle moves while accounts are provisioned, then begin their shared
	// movement schedule once every session has joined.
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	ready := starter.ready
	var started time.Time
	startedReady := false
	send := func(seq uint64, dx, dz float64) bool {
		message, _ := json.Marshal(moveMessage{
			Type: "move", InputSeq: seq, DX: dx, DZ: dz,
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
			return false
		}
		return true
	}
	sendAuto := func() bool {
		actionSeq := uint64(1)
		message, _ := json.Marshal(autoActionMessage{
			Type: "action", ActionSeq: actionSeq, Action: "auto", Enabled: true,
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
			return false
		}
		return true
	}
	var seq uint64
	autoSent := false
	routing := (plan.pattern == "route" || plan.pattern == "loop") && len(plan.route) >= 2
	fromIdx, toIdx := 0, 1
	direction := 1
	remaining := 0.0
	if routing {
		remaining = math.Hypot(plan.route[1].x-plan.route[0].x, plan.route[1].z-plan.route[0].z)
	}
	// The server moves 4 m/s on each 50 ms tick; a route follower advances the
	// same distance per input interval and turns only after reaching a waypoint.
	step := 4.0 * interval.Seconds()
	for {
		select {
		case <-c.ctx.Done():
			return
		case <-ready:
			started = starter.at
			startedReady = true
			ready = nil
			continue
		case <-ticker.C:
		}
		seq++
		if !startedReady {
			if !send(seq, 0, 0) {
				return
			}
			continue
		}
		if plan.pattern == "auto" {
			if !autoSent {
				if !sendAuto() {
					return
				}
				autoSent = true
			}
			if !send(seq, 0, 0) {
				return
			}
			continue
		}
		if routing && time.Since(started) < plan.delay {
			if !send(seq, 0, 0) {
				return
			}
			continue
		}
		if !routing {
			angle := 2*math.Pi*float64(c.index)/float64(players) + time.Since(started).Seconds()*.45
			if !send(seq, math.Cos(angle)*.7, math.Sin(angle)*.7) {
				return
			}
			continue
		}
		advance := step
		for advance >= remaining && remaining > 0 {
			advance -= remaining
			fromIdx = toIdx
			if plan.loop {
				toIdx = fromIdx + 1
				if toIdx >= len(plan.route) {
					toIdx = 0
				}
			} else {
				next := fromIdx + direction
				if next < 0 || next >= len(plan.route) {
					direction = -direction
					next = fromIdx + direction
				}
				toIdx = next
			}
			from, to := plan.route[fromIdx], plan.route[toIdx]
			remaining = math.Max(math.Hypot(to.x-from.x, to.z-from.z), 1e-6)
		}
		remaining -= advance
		from, to := plan.route[fromIdx], plan.route[toIdx]
		dx, dz := to.x-from.x, to.z-from.z
		length := math.Hypot(dx, dz)
		if length < 1e-6 {
			dx, dz, length = 1, 0, 1
		}
		if !send(seq, dx/length, dz/length) {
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
		entry := sample{at: time.Now(), bytes: len(data), players: len(header.Players)}
		for _, player := range header.Players {
			if player.ID == c.id {
				entry.x, entry.z, entry.hasPos = player.X, player.Z, true
				break
			}
		}
		var parts snapshotParts
		if json.Unmarshal(data, &parts) == nil {
			entry.breakdown.players = len(parts.Players)
			if parts.Combat != nil {
				entry.breakdown.combatPlayers = len(parts.Combat.Players)
				entry.breakdown.monsters = len(parts.Combat.Monsters)
				entry.breakdown.drops = len(parts.Combat.Drops)
				entry.breakdown.events = len(parts.Combat.Events)
			}
		}
		var counters autoCounters
		if header.Combat != nil {
			entry.breakdown.eventCount = len(header.Combat.Events)
			for _, event := range header.Combat.Events {
				switch event.Kind {
				case "auto":
					if event.Source == c.id {
						if event.Reason == "enabled" {
							counters.autoEnabled++
						} else if event.Reason == "disabled" || event.Reason == "dead" || event.Reason == "manual" {
							counters.autoStopped++
						}
					}
				case "skill_swing":
					if event.Source == c.id {
						counters.skillSwings++
					}
				case "death":
					if event.Target == c.id && event.Source != c.id {
						counters.kills++
					} else if event.Source == c.id {
						counters.playerDeaths++
					}
				case "loot":
					if event.Target == c.id {
						counters.loot++
					}
				case "pickup":
					if event.Source == c.id {
						counters.pickups++
					}
				case "denied":
					if event.Source == c.id {
						counters.denied++
					}
				}
			}
		}
		c.mu.Lock()
		c.samples = append(c.samples, entry)
		c.auto.skillSwings += counters.skillSwings
		c.auto.kills += counters.kills
		c.auto.loot += counters.loot
		c.auto.pickups += counters.pickups
		c.auto.playerDeaths += counters.playerDeaths
		c.auto.denied += counters.denied
		c.auto.autoEnabled += counters.autoEnabled
		c.auto.autoStopped += counters.autoStopped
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

func httpJSON(client *http.Client, method, url, token string, body any, out any) (int, []byte, error) {
	var payload io.Reader
	if body != nil {
		raw, err := json.Marshal(body)
		if err != nil {
			return 0, nil, err
		}
		payload = bytes.NewReader(raw)
	}
	request, err := http.NewRequest(method, url, payload)
	if err != nil {
		return 0, nil, err
	}
	if body != nil {
		request.Header.Set("Content-Type", "application/json")
	}
	if token != "" {
		request.Header.Set("Authorization", "Bearer "+token)
	}
	response, err := client.Do(request)
	if err != nil {
		return 0, nil, err
	}
	defer response.Body.Close()
	raw, err := io.ReadAll(response.Body)
	if err != nil {
		return response.StatusCode, nil, err
	}
	if out != nil && len(raw) > 0 {
		if err := json.Unmarshal(raw, out); err != nil {
			return response.StatusCode, raw, err
		}
	}
	return response.StatusCode, raw, nil
}

type provisionedSession struct {
	username string
	charID   string
	ticket   string
	wsPath   string
}

func provisionAccount(client *http.Client, base, prefix, suffix string, index int) (provisionedSession, error) {
	var result provisionedSession
	username := fmt.Sprintf("load_%s%s_%02d", prefix, suffix, index)
	if len(username) > 24 {
		return result, errors.New("generated username exceeds protocol limit")
	}
	var registered struct {
		Session struct {
			Token string `json:"token"`
		} `json:"session"`
	}
	status, raw, err := httpJSON(client, "POST", base+"/api/v1/accounts", "",
		map[string]string{"username": username, "password": "worldload-pass-1"}, &registered)
	if err != nil || status != http.StatusCreated || registered.Session.Token == "" {
		return result, fmt.Errorf("register %s: status=%d err=%v body=%s", username, status, err, raw)
	}
	result.username = username
	token := registered.Session.Token
	characterName := fmt.Sprintf("Load%02d%s", index, suffix[:4])
	var created struct {
		Character struct {
			ID string `json:"id"`
		} `json:"character"`
	}
	status, raw, err = httpJSON(client, "POST", base+"/api/v1/characters", token,
		map[string]string{"name": characterName}, &created)
	if err != nil || status != http.StatusCreated || created.Character.ID == "" {
		return result, fmt.Errorf("create character for %s: status=%d err=%v body=%s", username, status, err, raw)
	}
	result.charID = created.Character.ID
	var entered struct {
		Ticket string `json:"ticket"`
		WSPath string `json:"ws_path"`
	}
	status, raw, err = httpJSON(client, "POST", base+"/api/v1/characters/"+created.Character.ID+"/enter", token, nil, &entered)
	if err != nil || status != http.StatusOK || entered.Ticket == "" || entered.WSPath == "" {
		return result, fmt.Errorf("enter character for %s: status=%d err=%v body=%s", username, status, err, raw)
	}
	result.ticket = entered.Ticket
	result.wsPath = entered.WSPath
	return result, nil
}

type plannerNavArea struct {
	Kind     string       `json:"kind"`
	PointsXZ [][2]float64 `json:"points_xz"`
	WidthM   float64      `json:"width_m"`
}

type plannerNavBlocker struct {
	Kind     string     `json:"kind"`
	CenterXZ [2]float64 `json:"center_xz"`
	RadiusM  float64    `json:"radius_m"`
	SizeXZ   [2]float64 `json:"size_xz"`
}

type plannerNavigation struct {
	CharacterRadiusM float64             `json:"character_radius_m"`
	SafeZone         [][2]float64        `json:"safe_zone"`
	WalkableAreas    []plannerNavArea    `json:"walkable_areas"`
	Blockers         []plannerNavBlocker `json:"blockers"`
}

type bundleNavigation struct {
	Combat map[string]struct {
		Navigation plannerNavigation `json:"navigation"`
	} `json:"combat"`
}

func pointInPolygon(x, z float64, polygon [][2]float64) bool {
	inside := false
	for i := range polygon {
		a := polygon[i]
		b := polygon[(i+1)%len(polygon)]
		if (a[1] > z) != (b[1] > z) {
			cross := a[0] + (z-a[1])*(b[0]-a[0])/(b[1]-a[1])
			if x < cross {
				inside = !inside
			}
		}
	}
	return inside
}

func segmentDistance(px, pz, ax, az, bx, bz float64) float64 {
	dx, dz := bx-ax, bz-az
	lengthSq := dx*dx + dz*dz
	if lengthSq <= 1e-12 {
		return math.Hypot(px-ax, pz-az)
	}
	t := ((px-ax)*dx + (pz-az)*dz) / lengthSq
	t = min(1, max(0, t))
	return math.Hypot(px-(ax+dx*t), pz-(az+dz*t))
}

func (n plannerNavigation) canStand(x, z float64) bool {
	radius := n.CharacterRadiusM
	walkable := false
	for _, area := range n.WalkableAreas {
		switch area.Kind {
		case "polygon":
			if len(area.PointsXZ) >= 3 && pointInPolygon(x, z, area.PointsXZ) {
				distance := math.Inf(1)
				for i := range area.PointsXZ {
					a, b := area.PointsXZ[i], area.PointsXZ[(i+1)%len(area.PointsXZ)]
					distance = min(distance, segmentDistance(x, z, a[0], a[1], b[0], b[1]))
				}
				if distance >= radius-1e-9 {
					walkable = true
				}
			}
		case "corridor":
			if len(area.PointsXZ) >= 2 {
				distance := math.Inf(1)
				for i := range len(area.PointsXZ) - 1 {
					a, b := area.PointsXZ[i], area.PointsXZ[i+1]
					distance = min(distance, segmentDistance(x, z, a[0], a[1], b[0], b[1]))
				}
				if distance <= area.WidthM*0.5-radius+1e-9 {
					walkable = true
				}
			}
		}
		if walkable {
			break
		}
	}
	if !walkable {
		return false
	}
	for _, blocker := range n.Blockers {
		var distance float64
		if blocker.Kind == "circle" {
			distance = math.Hypot(x-blocker.CenterXZ[0], z-blocker.CenterXZ[1]) - blocker.RadiusM
		} else {
			dx := max(math.Abs(x-blocker.CenterXZ[0])-blocker.SizeXZ[0]*0.5, 0)
			dz := max(math.Abs(z-blocker.CenterXZ[1])-blocker.SizeXZ[1]*0.5, 0)
			distance = math.Hypot(dx, dz)
		}
		if distance <= radius-1e-9 {
			return false
		}
	}
	return true
}

// buildLoopRoute finds the longest collision-free rectangle inside the map's
// safe zone. Load followers can then spread evenly around a closed loop that
// does not run into monster packs or geometry blockers.
func buildLoopRoute(contentRaw []byte, mapID string, spawn [2]float64) ([]routePoint, bool) {
	var bundle bundleNavigation
	if json.Unmarshal(contentRaw, &bundle) != nil {
		return nil, false
	}
	profile, ok := bundle.Combat[mapID]
	if !ok || len(profile.Navigation.SafeZone) < 3 {
		return nil, false
	}
	nav := profile.Navigation
	xmin, xmax := math.Inf(1), math.Inf(-1)
	zmin, zmax := math.Inf(1), math.Inf(-1)
	for _, point := range nav.SafeZone {
		xmin, xmax = min(xmin, point[0]), max(xmax, point[0])
		zmin, zmax = min(zmin, point[1]), max(zmax, point[1])
	}
	clearance := nav.CharacterRadiusM + 0.05
	xs := map[float64]bool{xmin: true, xmax: true}
	zs := map[float64]bool{zmin: true, zmax: true}
	for _, blocker := range nav.Blockers {
		var left, right, bottom, top float64
		if blocker.Kind == "circle" {
			reach := blocker.RadiusM + clearance
			left, right = blocker.CenterXZ[0]-reach, blocker.CenterXZ[0]+reach
			bottom, top = blocker.CenterXZ[1]-reach, blocker.CenterXZ[1]+reach
		} else {
			left = blocker.CenterXZ[0] - blocker.SizeXZ[0]*0.5 - clearance
			right = blocker.CenterXZ[0] + blocker.SizeXZ[0]*0.5 + clearance
			bottom = blocker.CenterXZ[1] - blocker.SizeXZ[1]*0.5 - clearance
			top = blocker.CenterXZ[1] + blocker.SizeXZ[1]*0.5 + clearance
		}
		if right < xmin || left > xmax || top < zmin || bottom > zmax {
			continue
		}
		if left > xmin && left < xmax {
			xs[left] = true
		}
		if right > xmin && right < xmax {
			xs[right] = true
		}
		if bottom > zmin && bottom < zmax {
			zs[bottom] = true
		}
		if top > zmin && top < zmax {
			zs[top] = true
		}
	}
	xList := make([]float64, 0, len(xs))
	for value := range xs {
		xList = append(xList, value)
	}
	zList := make([]float64, 0, len(zs))
	for value := range zs {
		zList = append(zList, value)
	}
	sort.Float64s(xList)
	sort.Float64s(zList)
	validEdge := func(ax, az, bx, bz float64) bool {
		length := math.Hypot(bx-ax, bz-az)
		steps := max(int(math.Ceil(length/0.2)), 1)
		for step := 0; step <= steps; step++ {
			t := float64(step) / float64(steps)
			if !nav.canStand(ax+(bx-ax)*t, az+(bz-az)*t) {
				return false
			}
		}
		return true
	}
	best := []routePoint(nil)
	bestPerimeter := 0.0
	for xi := 0; xi < len(xList); xi++ {
		for xj := xi + 1; xj < len(xList); xj++ {
			width := xList[xj] - xList[xi]
			if width < 4 || width*2+2*(zmax-zmin) <= bestPerimeter {
				continue
			}
			for zi := 0; zi < len(zList); zi++ {
				for zj := zi + 1; zj < len(zList); zj++ {
					height := zList[zj] - zList[zi]
					if height < 4 {
						continue
					}
					perimeter := 2 * (width + height)
					if perimeter <= bestPerimeter {
						continue
					}
					x0, x1, z0, z1 := xList[xi], xList[xj], zList[zi], zList[zj]
					if !validEdge(x0, z0, x1, z0) || !validEdge(x1, z0, x1, z1) ||
						!validEdge(x1, z1, x0, z1) || !validEdge(x0, z1, x0, z0) {
						continue
					}
					bestPerimeter = perimeter
					best = []routePoint{{x0, z0}, {x1, z0}, {x1, z1}, {x0, z1}}
				}
			}
		}
	}
	if best == nil {
		return nil, false
	}
	spawnPoint := routePoint{spawn[0], spawn[1]}
	projection := routePoint{}
	edgeIndex := -1
	bestConnector := math.Inf(1)
	for index := range best {
		a, b := best[index], best[(index+1)%len(best)]
		dx, dz := b.x-a.x, b.z-a.z
		lengthSq := dx*dx + dz*dz
		if lengthSq <= 1e-12 {
			continue
		}
		t := min(1, max(0, ((spawnPoint.x-a.x)*dx+(spawnPoint.z-a.z)*dz)/lengthSq))
		point := routePoint{a.x + dx*t, a.z + dz*t}
		distance := math.Hypot(point.x-spawnPoint.x, point.z-spawnPoint.z)
		if distance >= bestConnector {
			continue
		}
		if !validEdge(spawnPoint.x, spawnPoint.z, point.x, point.z) {
			continue
		}
		bestConnector = distance
		projection = point
		edgeIndex = index
	}
	if edgeIndex < 0 {
		return nil, false
	}
	samePoint := func(a, b routePoint) bool {
		return math.Hypot(a.x-b.x, a.z-b.z) < 1e-6
	}
	route := []routePoint{{spawnPoint.x, spawnPoint.z}}
	appendUnique := func(point routePoint) {
		if !samePoint(route[len(route)-1], point) {
			route = append(route, point)
		}
	}
	appendUnique(projection)
	for step := 1; step <= 4; step++ {
		appendUnique(best[(edgeIndex+step)%len(best)])
	}
	appendUnique(projection)
	if len(route) < 3 {
		return nil, false
	}
	return route, true
}

func routePointDistance(points []routePoint) float64 {
	total := 0.0
	for index := 1; index < len(points); index++ {
		total += math.Hypot(points[index].x-points[index-1].x, points[index].z-points[index-1].z)
	}
	return total
}

func routeKey(point routePoint) string {
	return fmt.Sprintf("%.2f,%.2f", point.x, point.z)
}

// buildRoutes turns the compiled corridor graph into walkable leaf-to-leaf
// trails from the map spawn. Routes only follow corridor segments so clients
// never try to cross geometry that server collision would reject.
func buildRoutes(contentRaw []byte, mapID string, spawn [2]float64) [][]routePoint {
	var bundle bundleNavigation
	if json.Unmarshal(contentRaw, &bundle) != nil {
		return nil
	}
	profile, ok := bundle.Combat[mapID]
	if !ok {
		return nil
	}
	points := map[string]routePoint{}
	neighbors := map[string]map[string]bool{}
	connect := func(a, b routePoint) {
		ka, kb := routeKey(a), routeKey(b)
		if ka == kb {
			return
		}
		if _, exists := points[ka]; !exists {
			points[ka] = a
		}
		if _, exists := points[kb]; !exists {
			points[kb] = b
		}
		if neighbors[ka] == nil {
			neighbors[ka] = map[string]bool{}
		}
		if neighbors[kb] == nil {
			neighbors[kb] = map[string]bool{}
		}
		neighbors[ka][kb] = true
		neighbors[kb][ka] = true
	}
	for _, area := range profile.Navigation.WalkableAreas {
		if area.Kind != "corridor" || len(area.PointsXZ) < 2 {
			continue
		}
		previous := routePoint{area.PointsXZ[0][0], area.PointsXZ[0][1]}
		points[routeKey(previous)] = previous
		for _, raw := range area.PointsXZ[1:] {
			current := routePoint{raw[0], raw[1]}
			connect(previous, current)
			previous = current
		}
	}
	if len(points) == 0 {
		return nil
	}
	spawnPoint := routePoint{spawn[0], spawn[1]}
	startKey := routeKey(spawnPoint)
	bestDistance := math.Inf(1)
	for key, point := range points {
		distance := math.Hypot(point.x-spawnPoint.x, point.z-spawnPoint.z)
		if distance < bestDistance {
			bestDistance = distance
			startKey = key
		}
	}
	if bestDistance > 1.5 {
		return nil
	}
	parents := map[string]string{startKey: ""}
	order := []string{startKey}
	for head := 0; head < len(order); head++ {
		current := order[head]
		for next := range neighbors[current] {
			if _, seen := parents[next]; seen {
				continue
			}
			parents[next] = current
			order = append(order, next)
		}
	}
	var trails [][]routePoint
	for _, key := range order {
		if key == startKey || len(neighbors[key]) != 1 {
			continue
		}
		var reverse []routePoint
		for at := key; at != ""; at = parents[at] {
			reverse = append(reverse, points[at])
		}
		trail := make([]routePoint, 0, len(reverse))
		for i := len(reverse) - 1; i >= 0; i-- {
			trail = append(trail, reverse[i])
		}
		if routePointDistance(trail) >= 12.0 {
			trails = append(trails, trail)
		}
	}
	sort.Slice(trails, func(i, j int) bool { return routePointDistance(trails[i]) > routePointDistance(trails[j]) })
	if len(trails) > 3 {
		trails = trails[:3]
	}
	return trails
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
	mapID := flags.String("map", "map.phase0_fixture", "compiled map ID to load")
	instances := flags.Int("instances", 1, "map instances (slots) hosted by the server")
	accounts := flags.Bool("accounts", false, "register accounts, create characters and enter through world tickets")
	realmID := flags.String("realm-id", "", "realm identifier passed to the spawned server")
	realmName := flags.String("realm-name", "", "realm display name passed to the spawned server")
	accountPrefix := flags.String("account-prefix", "", "prefix inserted into provisioned account usernames")
	pattern := flags.String("pattern", "rotate", "movement pattern: rotate, route, loop or auto")
	stagger := flags.Duration("stagger", 350*time.Millisecond, "initial movement delay between route followers")
	if err := flags.Parse(args); err != nil {
		return nil, err
	}
	if *instances < 1 || *instances > 8 {
		return nil, errors.New("-instances must be from 1 to 8")
	}
	if *pattern != "rotate" && *pattern != "route" && *pattern != "loop" && *pattern != "auto" {
		return nil, errors.New("-pattern must be rotate, route, loop or auto")
	}
	if *accounts && *databaseURL == "" {
		return nil, errors.New("-accounts requires -database-url for persistent account storage")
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
		Maps           map[string]struct {
			Spawn [2]float64 `json:"spawn_xz_m"`
		} `json:"maps"`
	}
	if err := json.Unmarshal(contentRaw, &bundle); err != nil || bundle.ContentVersion == "" {
		return nil, errors.New("invalid content bundle")
	}
	spawn := [2]float64{}
	if layout, ok := bundle.Maps[*mapID]; ok {
		spawn = layout.Spawn
	}
	routes := buildRoutes(contentRaw, *mapID, spawn)
	loopRoute, hasLoop := buildLoopRoute(contentRaw, *mapID, spawn)
	if *pattern == "loop" && !hasLoop {
		return nil, errors.New("map safe zone has no collision-free loop")
	}
	loopSeconds := 0.0
	if hasLoop {
		loopSeconds = routePointDistance(append(append([]routePoint(nil), loopRoute...), loopRoute[0])) / 4.0
	}

	sink := &logSink{addr: make(chan string, 1)}
	serverArgs := []string{"-addr", "127.0.0.1:0", "-content", *contentPath,
		"-map", *mapID, "-instances", strconv.Itoa(*instances)}
	if *realmID != "" {
		serverArgs = append(serverArgs, "-realm-id", *realmID)
	}
	if *realmName != "" {
		serverArgs = append(serverArgs, "-realm-name", *realmName)
	}
	cmd := exec.Command(*serverBin, serverArgs...)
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
	var provisioned []provisionedSession
	httpClient := &http.Client{Timeout: 10 * time.Second}
	suffix := fmt.Sprintf("%x", uint32(time.Now().UnixNano()^(int64(os.Getpid())<<16)))
	if len(suffix) > 6 {
		suffix = suffix[len(suffix)-6:]
	}
	interval := time.Second / time.Duration(*inputHz)
	starter := &movementStarter{ready: make(chan struct{})}
	for index := 0; index < *sessions; index++ {
		endpoint := "ws://" + addr + "/world"
		ticket := ""
		if *accounts {
			entry, err := provisionAccount(httpClient, base, *accountPrefix, suffix, index)
			if err != nil {
				for _, existing := range clients {
					existing.cancel()
					existing.conn.CloseNow()
				}
				return nil, fmt.Errorf("session %d provisioning failed: %w", index, err)
			}
			provisioned = append(provisioned, entry)
			ticket = entry.ticket
			endpoint = "ws://" + addr + entry.wsPath
		}
		joined, code, welcome, err := openClient(endpoint, bundle.ContentVersion, ticket, index)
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
		if welcome.SelfID == "" {
			return nil, fmt.Errorf("session %d welcome lacked self_id", index)
		}
		clients = append(clients, joined)
		plan := movementPlan{pattern: *pattern}
		switch {
		case *pattern == "loop":
			plan.route = loopRoute
			plan.loop = true
			plan.delay = time.Duration(float64(joined.index%24) * loopSeconds / 24.0 * float64(time.Second))
		case *pattern == "route" && len(routes) > 0:
			plan.route = routes[joined.index%len(routes)]
			plan.delay = time.Duration(joined.index%24) * *stagger
		case *pattern == "auto":
			plan.pattern = "auto"
		default:
			plan.pattern = "rotate"
		}
		// Start immediately: the server closes sessions that stay silent for
		// five seconds while the remaining accounts are being provisioned.
		go writeMoves(joined, interval, starter, *sessions, plan)
		go readSnapshots(joined)
	}
	if len(clients) == 0 {
		return nil, fmt.Errorf("no sessions accepted: %v", rejected)
	}
	starter.at = time.Now()
	close(starter.ready)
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
	var breakdownTotals snapshotBreakdown
	var autoTotals autoCounters
	autoClientsWithSkill, autoClientsWithKill, autoClientsWithPickup := 0, 0, 0
	minPlayers, maxPlayers, playerTotal := math.MaxInt, 0, 0
	slotDistances := map[string][]float64{}
	slotAtSpawn := map[string]int{}
	type slotSnapshotStats struct {
		received   int
		players    []float64
		bytes      []float64
		downstream float64
	}
	slotSamples := map[string]*slotSnapshotStats{}
	for _, c := range clients {
		c.mu.Lock()
		samples := append([]sample(nil), c.samples...)
		counters := c.auto
		readErr, writeErr := c.readErr, c.writeErr
		c.mu.Unlock()
		autoTotals.skillSwings += counters.skillSwings
		autoTotals.kills += counters.kills
		autoTotals.loot += counters.loot
		autoTotals.pickups += counters.pickups
		autoTotals.playerDeaths += counters.playerDeaths
		autoTotals.denied += counters.denied
		autoTotals.autoEnabled += counters.autoEnabled
		autoTotals.autoStopped += counters.autoStopped
		if counters.skillSwings > 0 {
			autoClientsWithSkill++
		}
		if counters.kills > 0 {
			autoClientsWithKill++
		}
		if counters.pickups > 0 {
			autoClientsWithPickup++
		}
		if readErr != nil {
			clientErrors = append(clientErrors, fmt.Sprintf("client %d read: %v", c.index, readErr))
		}
		if writeErr != nil {
			clientErrors = append(clientErrors, fmt.Sprintf("client %d write: %v", c.index, writeErr))
		}
		var times []time.Time
		bytes := 0
		var distanceSum float64
		distanceCount := 0
		slotKey := strconv.Itoa(c.slot)
		stats := slotSamples[slotKey]
		if stats == nil {
			stats = &slotSnapshotStats{}
			slotSamples[slotKey] = stats
		}
		for _, entry := range samples {
			if entry.at.Before(measureStart) || entry.at.After(measureEnd) {
				continue
			}
			received++
			bytes += entry.bytes
			breakdownTotals.players += entry.breakdown.players
			breakdownTotals.combatPlayers += entry.breakdown.combatPlayers
			breakdownTotals.monsters += entry.breakdown.monsters
			breakdownTotals.drops += entry.breakdown.drops
			breakdownTotals.events += entry.breakdown.events
			breakdownTotals.eventCount += entry.breakdown.eventCount
			stats.received++
			stats.players = append(stats.players, float64(entry.players))
			stats.bytes = append(stats.bytes, float64(entry.bytes))
			snapshotSizes = append(snapshotSizes, float64(entry.bytes))
			times = append(times, entry.at)
			minPlayers = min(minPlayers, entry.players)
			maxPlayers = max(maxPlayers, entry.players)
			playerTotal += entry.players
			if entry.hasPos {
				distance := math.Hypot(entry.x-spawn[0], entry.z-spawn[1])
				distanceSum += distance
				distanceCount++
				if distance < 0.5 {
					slotAtSpawn[strconv.Itoa(c.slot)]++
				}
			}
		}
		if distanceCount > 0 {
			slotDistances[strconv.Itoa(c.slot)] = append(slotDistances[strconv.Itoa(c.slot)], distanceSum/float64(distanceCount))
		}
		totalBytes += bytes
		downstreamKiB = append(downstreamKiB, float64(bytes)/duration.Seconds()/1024)
		stats.downstream = float64(bytes) / duration.Seconds() / 1024
		for i := 1; i < len(times); i++ {
			intervalsMs = append(intervalsMs, float64(times[i].Sub(times[i-1]))/float64(time.Millisecond))
		}
	}
	if len(clientErrors) > 0 {
		return nil, fmt.Errorf("%s; server log: %s", strings.Join(clientErrors, "; "), strings.Join(sink.tail(), " | "))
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
	var instanceMetrics any
	if len(metrics.Instances) > 0 {
		if err := json.Unmarshal(metrics.Instances, &instanceMetrics); err != nil {
			return nil, err
		}
	}
	slotCounts := map[string]int{}
	for _, c := range clients {
		slotCounts[strconv.Itoa(c.slot)]++
	}
	routeDistance := 0.0
	if *pattern == "loop" && hasLoop {
		closed := append(append([]routePoint(nil), loopRoute...), loopRoute[0])
		routeDistance = routePointDistance(closed)
	} else if *pattern == "route" && len(routes) > 0 {
		routeDistance = routePointDistance(routes[0])
	}
	perSlot := map[string]any{}
	for slot, stats := range slotSamples {
		if len(stats.players) == 0 {
			continue
		}
		perSlot[slot] = map[string]any{
			"received":           stats.received,
			"players_per_sample": summarize(stats.players, 2, false),
			"bytes":              summarize(stats.bytes, 1, false),
			"downstream_kib_s":   summarize([]float64{stats.downstream}, 2, false),
		}
	}
	spread := map[string]any{}
	for slot, values := range slotDistances {
		sort.Float64s(values)
		if len(values) == 0 {
			continue
		}
		spread[slot] = map[string]any{
			"distance_from_spawn_m": summarize(values, 2, false),
			"at_spawn_samples":      slotAtSpawn[slot],
			"sample_count":          len(values),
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
	if instanceMetrics != nil {
		serverReport["instances"] = instanceMetrics
	}
	report := map[string]any{
		"go_version":       runtime.Version(),
		"os":               runtime.GOOS + "/" + runtime.GOARCH,
		"cpus":             runtime.NumCPU(),
		"persistence":      persistence,
		"map_id":           *mapID,
		"realm_id":         *realmID,
		"instances":        *instances,
		"accounts":         *accounts,
		"pattern":          *pattern,
		"route_distance_m": round(routeDistance, 2),
		"sessions":         len(clients),
		"requested":        *sessions,
		"instance_slots":   slotCounts,
		"rejected":         rejected,
		"warmup_s":         warmup.Seconds(),
		"duration_s":       duration.Seconds(),
		"input_hz":         *inputHz,
		"server":           serverReport,
		"auto": map[string]any{
			"auto_events_enabled":      autoTotals.autoEnabled,
			"auto_events_stopped":      autoTotals.autoStopped,
			"skill_swings":             autoTotals.skillSwings,
			"kills":                    autoTotals.kills,
			"loot":                     autoTotals.loot,
			"pickups":                  autoTotals.pickups,
			"player_deaths":            autoTotals.playerDeaths,
			"denied":                   autoTotals.denied,
			"clients_with_skill_swing": autoClientsWithSkill,
			"clients_with_kill":        autoClientsWithKill,
			"clients_with_pickup":      autoClientsWithPickup,
		},
		"snapshots": map[string]any{
			"received":    received,
			"total_bytes": totalBytes,
			"breakdown_mean_bytes": func() map[string]any {
				mean := func(total int) float64 { return round(float64(total)/float64(received), 1) }
				players := mean(breakdownTotals.players)
				combatPlayers := mean(breakdownTotals.combatPlayers)
				monsters := mean(breakdownTotals.monsters)
				drops := mean(breakdownTotals.drops)
				events := mean(breakdownTotals.events)
				total := mean(totalBytes)
				other := round(math.Max(0, total-players-combatPlayers-monsters-drops-events), 1)
				return map[string]any{
					"total": total, "players": players, "combat_players": combatPlayers,
					"monsters": monsters, "drops": drops, "events": events, "other": other,
					"events_mean": round(float64(breakdownTotals.eventCount)/float64(received), 2),
				}
			}(),
			"players_per_sample": map[string]any{
				"min": minPlayers, "max": maxPlayers, "mean": round(float64(playerTotal)/float64(received), 2),
			},
			"interval_ms":      summarize(intervalsMs, 2, true),
			"bytes":            summarize(snapshotSizes, 1, false),
			"downstream_kib_s": summarize(downstreamKiB, 2, false),
			"spread":           spread,
			"slots":            perSlot,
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
