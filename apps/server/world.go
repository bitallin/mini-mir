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
	Bounds          [2]float64     `json:"bounds_m"`
	InterestRadiusM float64        `json:"interest_radius_m"`
	Spawn           [2]float64     `json:"spawn_xz_m"`
	MapID           string         `json:"-"`
	Combat          *combatProfile `json:"-"`
}

func (l mapLayout) mapID() string {
	if l.MapID != "" {
		return l.MapID
	}
	return testMap
}

type worldConfig struct {
	ContentVersion string
	Layout         mapLayout
}

func loadWorldConfig(path string) (worldConfig, error) {
	return loadWorldConfigForMap(path, testMap)
}

func loadWorldConfigForMap(path, mapID string) (worldConfig, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return worldConfig{}, err
	}
	var bundle struct {
		SchemaVersion  int                       `json:"schema_version"`
		ContentVersion string                    `json:"content_version"`
		Maps           map[string]mapLayout      `json:"maps"`
		Combat         map[string]*combatProfile `json:"combat,omitempty"`
	}
	if err := json.Unmarshal(raw, &bundle); err != nil {
		return worldConfig{}, err
	}
	if sum, err := hex.DecodeString(bundle.ContentVersion); err != nil || len(sum) != 32 || bundle.SchemaVersion != 1 {
		return worldConfig{}, fmt.Errorf("invalid server content version or schema")
	}
	layout, ok := bundle.Maps[mapID]
	if !ok {
		return worldConfig{}, fmt.Errorf("server content lacks %s", mapID)
	}
	if layout.InterestRadiusM <= 0 || math.IsNaN(layout.InterestRadiusM) || math.IsInf(layout.InterestRadiusM, 0) {
		return worldConfig{}, fmt.Errorf("invalid interest radius for %s", mapID)
	}
	for axis, extent := range layout.Bounds {
		if extent <= 0 || math.Abs(layout.Spawn[axis]) >= extent/2 {
			return worldConfig{}, fmt.Errorf("invalid map bounds or spawn on axis %d", axis)
		}
	}
	layout.MapID = mapID
	if profile := bundle.Combat[mapID]; profile != nil {
		if err := validateCombatProfile(profile); err != nil {
			return worldConfig{}, err
		}
		layout.Combat = profile
	}
	return worldConfig{bundle.ContentVersion, layout}, nil
}

type position struct {
	ID string  `json:"id"`
	X  float64 `json:"x"`
	Z  float64 `json:"z"`
}

type snapshot struct {
	Type         string          `json:"type"`
	InstanceID   string          `json:"instance_id"`
	ServerTick   uint64          `json:"server_tick"`
	AckInputSeq  uint64          `json:"ack_input_seq"`
	AckActionSeq uint64          `json:"ack_action_seq,omitempty"`
	Players      []position      `json:"players"`
	Checkpoint   *savedPosition  `json:"checkpoint,omitempty"`
	Combat       *combatSnapshot `json:"combat,omitempty"`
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
	connection         *peer
	generation         uint64
	dx, dz             float64
	inputSeq           uint64
	lastInputAt        time.Time
	expiresAt          time.Time
	saved              position
	revision           int64
	pendingSave        bool
	saveFailed         bool
	nextSaveTick       uint64
	combatSavedVersion uint64
	fighter            *fighter
}

type instance struct {
	id              string
	mapID           string
	layout          mapLayout
	combat          *combat
	tick            uint64
	nextID          uint64
	players         map[string]*player // keyed by opaque resume token
	writes          chan checkpoint
	checkpoints     *checkpointMetrics
	savedMapVersion uint64
	nextMapSaveTick uint64
}

func (w *instance) attachStored(p *peer, token string, record storedPlayer, now time.Time) (welcome, string) {
	w.prune(now)
	current := w.players[token]
	if current == nil {
		if len(w.players) >= maxWorldSessions {
			return welcome{}, "world_full"
		}
		current = &player{position: record.position, saved: record.position, revision: record.revision}
		if w.combat != nil {
			w.combat.restorePlayerCombat(current, record.Combat)
		}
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
	if w.combat != nil {
		w.combat.resetFighterForConnection(current)
	}
	return welcome{
		Type: "welcome", Protocol: protocolVersion, RealmID: testRealm, MapID: w.mapID,
		Bounds: w.layout.Bounds, SelfID: current.ID, Generation: current.generation, ResumeToken: token,
		Baseline: w.snapshotFor(current),
	}, ""
}

func newInstance(layout mapLayout) *instance {
	w := &instance{id: rand.Text(), mapID: layout.mapID(), layout: layout, players: make(map[string]*player)}
	if layout.Combat != nil {
		w.combat = newCombat(layout.Combat)
	}
	return w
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
	if w.combat != nil {
		w.combat.resetFighterForConnection(current)
	}

	return welcome{
		Type: "welcome", Protocol: protocolVersion, RealmID: testRealm, MapID: w.mapID,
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
			if p.fighter != nil {
				p.fighter.attackHeld, p.fighter.attackPending = false, false
				p.fighter.swing, p.fighter.swingTarget = 0, ""
			}
		}
		if p.connection == nil && !now.Before(p.expiresAt) &&
			(w.writes == nil || (!p.pendingSave && !p.saveFailed && p.position == p.saved &&
				!w.combatDirty(p) && !w.mapCombatDirty())) {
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
		if w.combat != nil {
			if p.fighter != nil && !p.fighter.alive {
				continue
			}
			w.combat.movePlayer(w, p, distance)
			continue
		}
		p.X = clamp(p.X+p.dx*distance, w.layout.Bounds[0]/2)
		p.Z = clamp(p.Z+p.dz*distance, w.layout.Bounds[1]/2)
	}
	if w.combat != nil && len(w.players) > 0 {
		w.combat.step(w)
	}
	w.scheduleCheckpoints(now, false)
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
	return w.snapshotState(player, positions, true)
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
	return w.snapshotState(player, positions, false)
}

func (w *instance) snapshotState(player *player, positions []position, baseline bool) snapshot {
	state := snapshot{Type: "snapshot", InstanceID: w.id, ServerTick: w.tick,
		AckInputSeq: player.inputSeq, Players: positions}
	if w.writes != nil {
		state.Checkpoint = &savedPosition{player.saved.X, player.saved.Z, player.revision}
	}
	if w.combat != nil {
		state.Combat = w.combat.snapshot(w, player, positions, baseline)
		if player.fighter != nil {
			state.AckActionSeq = player.fighter.ackActionSeq
		}
	}
	return state
}

func (w *instance) applyAction(token string, source *peer, seq uint64, action string, held bool, target string) {
	if w.combat == nil {
		return
	}
	p := w.players[token]
	if p == nil || p.connection != source || source.ctx.Err() != nil {
		return
	}
	w.combat.applyAction(w, token, source, seq, action, held, target)
}

func (w *instance) combatDirty(p *player) bool {
	return w.combat != nil && p.fighter != nil && p.fighter.version > p.combatSavedVersion
}

func (w *instance) mapCombatDirty() bool {
	return w.combat != nil && w.combat.mapVersion > w.savedMapVersion
}

func (w *instance) scheduleCheckpoints(now time.Time, flush bool) {
	if w.writes == nil {
		return
	}
	tokens := make([]string, 0, len(w.players))
	for token := range w.players {
		tokens = append(tokens, token)
	}
	slices.Sort(tokens)
	mapDirty := w.mapCombatDirty()
	mapScheduled := false
	for _, token := range tokens {
		p := w.players[token]
		if p == nil || p.pendingSave || p.saveFailed {
			continue
		}
		positionDirty := p.position != p.saved
		fighterDirty := w.combatDirty(p)
		ownDirty := positionDirty || fighterDirty
		if !ownDirty {
			if !mapDirty || mapScheduled || (!flush && w.tick < w.nextMapSaveTick) {
				continue
			}
		} else if !flush {
			active := p.connection != nil && now.Sub(p.lastInputAt) < inputLifetime && (p.dx != 0 || p.dz != 0)
			if active && w.tick < p.nextSaveTick {
				continue
			}
		}
		point := checkpoint{token: token, characterID: p.ID, operationID: rand.Text(),
			expectedRevision: p.revision, position: p.position}
		if w.combat != nil {
			if p.fighter != nil {
				point.fighterVersion = p.fighter.version
				point.combat = w.combat.exportPlayerCombat(p)
			}
			point.mapVersion = w.combat.mapVersion
			point.mapCombat = w.combat.exportMapCombat()
		}
		if w.checkpoints != nil {
			w.checkpoints.queuedAt(point.operationID, time.Now())
		}
		select {
		case w.writes <- point:
			p.pendingSave = true
			p.nextSaveTick = w.tick + 20
			if mapDirty {
				mapScheduled = true
				w.nextMapSaveTick = w.tick + 20
			}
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
	if result.fighterVersion > p.combatSavedVersion {
		p.combatSavedVersion = result.fighterVersion
	}
	if w.combat != nil && result.mapVersion > w.savedMapVersion {
		w.savedMapVersion = result.mapVersion
	}
}

func clamp(value, limit float64) float64 {
	return min(max(value, -limit), limit)
}
