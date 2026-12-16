package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"math"
	"os"
	"slices"
	"strconv"
	"time"
)

const (
	protocolVersion  = 1
	testRealm        = "realm.local"
	testMap          = "map.phase0_fixture"
	tickPeriod       = 50 * time.Millisecond
	moveSpeed        = 4.0
	inputLifetime    = 300 * time.Millisecond
	resumeWindow     = 30 * time.Second
	maxWorldSessions = 24
)

type mapLayout struct {
	Bounds          [2]float64 `json:"bounds_m"`
	InterestRadiusM float64    `json:"interest_radius_m"`
	Spawn           [2]float64 `json:"spawn_xz_m"`
}

type worldConfig struct {
	ContentVersion string
	Layout         mapLayout
}

func loadWorldConfig(path string) (worldConfig, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return worldConfig{}, err
	}
	var bundle struct {
		SchemaVersion  int                  `json:"schema_version"`
		ContentVersion string               `json:"content_version"`
		Maps           map[string]mapLayout `json:"maps"`
	}
	if err := json.Unmarshal(raw, &bundle); err != nil {
		return worldConfig{}, err
	}
	if sum, err := hex.DecodeString(bundle.ContentVersion); err != nil || len(sum) != 32 || bundle.SchemaVersion != 1 {
		return worldConfig{}, fmt.Errorf("invalid server content version or schema")
	}
	layout, ok := bundle.Maps[testMap]
	if !ok {
		return worldConfig{}, fmt.Errorf("server content lacks %s", testMap)
	}
	if layout.InterestRadiusM <= 0 || math.IsNaN(layout.InterestRadiusM) || math.IsInf(layout.InterestRadiusM, 0) {
		return worldConfig{}, fmt.Errorf("invalid interest radius for %s", testMap)
	}
	for axis, extent := range layout.Bounds {
		if extent <= 0 || math.Abs(layout.Spawn[axis]) >= extent/2 {
			return worldConfig{}, fmt.Errorf("invalid map bounds or spawn on axis %d", axis)
		}
	}
	return worldConfig{bundle.ContentVersion, layout}, nil
}

type position struct {
	ID string  `json:"id"`
	X  float64 `json:"x"`
	Z  float64 `json:"z"`
}

type snapshot struct {
	Type        string         `json:"type"`
	InstanceID  string         `json:"instance_id"`
	ServerTick  uint64         `json:"server_tick"`
	AckInputSeq uint64         `json:"ack_input_seq"`
	Players     []position     `json:"players"`
	Checkpoint  *savedPosition `json:"checkpoint,omitempty"`
}

type savedPosition struct {
	X        float64 `json:"x"`
	Z        float64 `json:"z"`
	Revision int64   `json:"revision"`
}

type welcome struct {
	Type        string     `json:"type"`
	Protocol    int        `json:"protocol"`
	RealmID     string     `json:"realm_id"`
	MapID       string     `json:"map_id"`
	Bounds      [2]float64 `json:"bounds_m"`
	SelfID      string     `json:"self_id"`
	Generation  uint64     `json:"generation"`
	ResumeToken string     `json:"resume_token"`
	Baseline    snapshot   `json:"baseline"`
}

type peer struct {
	ctx    context.Context
	cancel context.CancelFunc
	state  chan snapshot
}

type player struct {
	position
	connection   *peer
	generation   uint64
	dx, dz       float64
	inputSeq     uint64
	lastInputAt  time.Time
	expiresAt    time.Time
	saved        position
	revision     int64
	pendingSave  bool
	saveFailed   bool
	nextSaveTick uint64
}

type instance struct {
	id          string
	layout      mapLayout
	tick        uint64
	nextID      uint64
	players     map[string]*player // keyed by opaque resume token
	writes      chan checkpoint
	checkpoints *checkpointMetrics
}

func (w *instance) attachStored(p *peer, token string, record storedPlayer, now time.Time) (welcome, string) {
	w.prune(now)
	current := w.players[token]
	if current == nil {
		if len(w.players) >= maxWorldSessions {
			return welcome{}, "world_full"
		}
		current = &player{position: record.position, saved: record.position, revision: record.revision}
		w.players[token] = current
	}
	if current.saveFailed {
		return welcome{}, "storage_conflict"
	}
	if current.connection != nil {
		return welcome{}, "session_active"
	}
	current.connection = p
	current.generation++
	current.dx, current.dz, current.inputSeq = 0, 0, 0
	current.lastInputAt, current.expiresAt = time.Time{}, time.Time{}
	return welcome{
		Type: "welcome", Protocol: protocolVersion, RealmID: testRealm, MapID: testMap,
		Bounds: w.layout.Bounds, SelfID: current.ID, Generation: current.generation, ResumeToken: token,
		Baseline: w.snapshotFor(current),
	}, ""
}

func newInstance(layout mapLayout) *instance {
	return &instance{id: rand.Text(), layout: layout, players: make(map[string]*player)}
}

func (w *instance) attach(p *peer, token string, now time.Time) (welcome, string) {
	return w.attachWithCreation(p, token, token == "", now)
}

func (w *instance) attachWithCreation(p *peer, token string, createIfMissing bool, now time.Time) (welcome, string) {
	w.prune(now)
	current := w.players[token]
	if current == nil && !createIfMissing {
		return welcome{}, "resume_expired"
	}
	if current == nil {
		if len(w.players) >= maxWorldSessions {
			return welcome{}, "world_full"
		}
		if token == "" {
			token = rand.Text()
		}
		w.nextID++
		// Spread neighboring test clients around the content-defined spawn.
		offset := float64((w.nextID-1)%5) * 0.9
		current = &player{position: position{
			ID: strconv.FormatUint(w.nextID, 10),
			X:  clamp(w.layout.Spawn[0]+offset, w.layout.Bounds[0]/2),
			Z:  w.layout.Spawn[1],
		}}
		w.players[token] = current
	}
	if current.connection != nil {
		return welcome{}, "session_active"
	}
	current.connection = p
	current.generation++
	current.dx, current.dz, current.inputSeq = 0, 0, 0
	current.lastInputAt, current.expiresAt = time.Time{}, time.Time{}

	return welcome{
		Type: "welcome", Protocol: protocolVersion, RealmID: testRealm, MapID: testMap,
		Bounds: w.layout.Bounds, SelfID: current.ID, Generation: current.generation, ResumeToken: token,
		Baseline: w.snapshotFor(current),
	}, ""
}

func (w *instance) applyInput(token string, source *peer, seq uint64, dx, dz float64, now time.Time) {
	p := w.players[token]
	if p == nil || p.connection != source || source.ctx.Err() != nil || seq <= p.inputSeq {
		return
	}
	if length := math.Hypot(dx, dz); length > 1 {
		dx, dz = dx/length, dz/length
	}
	p.inputSeq, p.dx, p.dz, p.lastInputAt = seq, dx, dz, now
}

func (w *instance) prune(now time.Time) {
	for token, p := range w.players {
		if p.connection != nil && p.connection.ctx.Err() != nil {
			p.connection = nil
			p.expiresAt = now.Add(resumeWindow)
		}
		if p.connection == nil && !now.Before(p.expiresAt) &&
			(w.writes == nil || (!p.pendingSave && !p.saveFailed && p.position == p.saved)) {
			delete(w.players, token)
		}
	}
}

func (w *instance) step(now time.Time) {
	w.tick++
	w.prune(now)
	distance := moveSpeed * tickPeriod.Seconds()
	for _, p := range w.players {
		if p.connection == nil || now.Sub(p.lastInputAt) >= inputLifetime {
			continue
		}
		p.X = clamp(p.X+p.dx*distance, w.layout.Bounds[0]/2)
		p.Z = clamp(p.Z+p.dz*distance, w.layout.Bounds[1]/2)
	}
	w.scheduleCheckpoints(now)
	if w.tick%2 == 0 {
		positions := w.positions()
		var grid map[gridCell][]position
		if w.layout.InterestRadiusM > 0 {
			grid = buildInterestGrid(positions, w.layout.InterestRadiusM)
		}
		for _, p := range w.players {
			if p.connection == nil {
				continue
			}
			outbox := p.connection.state
			// The instance is the only producer. Keep the most recent full state.
			select {
			case <-outbox:
			default:
			}
			outbox <- w.snapshot(p, w.visible(p, positions, grid))
		}
	}
}

type gridCell struct {
	x, z int
}

func buildInterestGrid(positions []position, cell float64) map[gridCell][]position {
	grid := make(map[gridCell][]position, len(positions))
	for _, point := range positions {
		key := gridCell{int(math.Floor(point.X / cell)), int(math.Floor(point.Z / cell))}
		grid[key] = append(grid[key], point)
	}
	return grid
}

// visible returns the viewer and players inside the map's interest radius.
// Grid cells are one radius wide, so every point in range lies in the 3x3 neighborhood.
func (w *instance) visible(player *player, positions []position, grid map[gridCell][]position) []position {
	radius := w.layout.InterestRadiusM
	if radius <= 0 || len(positions) == 0 {
		return positions
	}
	if grid == nil {
		grid = buildInterestGrid(positions, radius)
	}
	cellX := int(math.Floor(player.X / radius))
	cellZ := int(math.Floor(player.Z / radius))
	subset := make([]position, 0, len(grid[gridCell{cellX, cellZ}]))
	for x := cellX - 1; x <= cellX+1; x++ {
		for z := cellZ - 1; z <= cellZ+1; z++ {
			for _, point := range grid[gridCell{x, z}] {
				if point.ID == player.ID || math.Hypot(point.X-player.X, point.Z-player.Z) <= radius {
					subset = append(subset, point)
				}
			}
		}
	}
	slices.SortFunc(subset, comparePosition)
	return subset
}

func (w *instance) snapshotFor(player *player) snapshot {
	positions := w.positions()
	if w.layout.InterestRadiusM > 0 {
		positions = w.visible(player, positions, nil)
	}
	return w.snapshot(player, positions)
}

func (w *instance) connected() int {
	count := 0
	for _, p := range w.players {
		if p.connection != nil && p.connection.ctx.Err() == nil {
			count++
		}
	}
	return count
}

func (w *instance) positions() []position {
	positions := make([]position, 0, len(w.players))
	for _, p := range w.players {
		if p.connection != nil && p.connection.ctx.Err() == nil {
			positions = append(positions, p.position)
		}
	}
	slices.SortFunc(positions, comparePosition)
	return positions
}

func comparePosition(a, b position) int {
	if a.ID < b.ID {
		return -1
	}
	if a.ID == b.ID {
		return 0
	}
	return 1
}

func (w *instance) snapshot(player *player, positions []position) snapshot {
	state := snapshot{Type: "snapshot", InstanceID: w.id, ServerTick: w.tick,
		AckInputSeq: player.inputSeq, Players: positions}
	if w.writes != nil {
		state.Checkpoint = &savedPosition{player.saved.X, player.saved.Z, player.revision}
	}
	return state
}

func (w *instance) scheduleCheckpoints(now time.Time) {
	if w.writes == nil {
		return
	}
	for token, p := range w.players {
		if p.pendingSave || p.saveFailed || p.position == p.saved {
			continue
		}
		active := p.connection != nil && now.Sub(p.lastInputAt) < inputLifetime && (p.dx != 0 || p.dz != 0)
		if active && w.tick < p.nextSaveTick {
			continue
		}
		point := checkpoint{token: token, characterID: p.ID, operationID: rand.Text(),
			expectedRevision: p.revision, position: p.position}
		if w.checkpoints != nil {
			w.checkpoints.queuedAt(point.operationID, time.Now())
		}
		select {
		case w.writes <- point:
			p.pendingSave = true
			p.nextSaveTick = w.tick + 20
		default:
			if w.checkpoints != nil {
				w.checkpoints.discard(point.operationID)
			}
		}
	}
}

func (w *instance) completeCheckpoint(result checkpointResult) {
	p := w.players[result.token]
	if p == nil || p.ID != result.characterID {
		return
	}
	p.pendingSave = false
	if result.err != nil {
		p.saveFailed = true
		if p.connection != nil {
			p.connection.cancel()
		}
		return
	}
	p.saved = result.position
	p.revision = result.revision
}

func clamp(value, limit float64) float64 {
	return min(max(value, -limit), limit)
}
