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
	protocolVersion  = 2
	testRealm        = "realm.local"
	testMap          = "map.phase0_fixture"
	tickPeriod       = 50 * time.Millisecond
	moveSpeed        = 4.0
	inputLifetime    = 300 * time.Millisecond
	resumeWindow     = 30 * time.Second
	maxWorldSessions = 24
)

type mapLayout struct {
	Bounds          [2]float64            `json:"bounds_m"`
	InterestRadiusM float64               `json:"interest_radius_m"`
	Spawn           [2]float64            `json:"spawn_xz_m"`
	LayoutKind      string                `json:"layout_kind,omitempty"`
	MapID           string                `json:"-"`
	Combat          *combatProfile        `json:"-"`
	Growth          *growthProfile        `json:"-"`
	Character       *characterRules       `json:"-"`
	NPCs            []npcRules            `json:"-"`
	Quests          []questRules          `json:"-"`
	WorldQuests     map[string]questRules `json:"-"`
	WorldMonsters   map[string]bool       `json:"-"`
	Portals         []portalRules         `json:"-"`
	Events          map[string]eventRules `json:"-"`
	Atlas           *atlasRules           `json:"-"`
}

func (l mapLayout) kind() string {
	if l.LayoutKind == "" {
		return "legacy"
	}
	return l.LayoutKind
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

func loadWorldConfigs(path string, mapIDs []string) (map[string]worldConfig, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var bundle struct {
		SchemaVersion  int                       `json:"schema_version"`
		ContentVersion string                    `json:"content_version"`
		Maps           map[string]mapLayout      `json:"maps"`
		Combat         map[string]*combatProfile `json:"combat,omitempty"`
		Growth         map[string]*growthProfile `json:"growth,omitempty"`
		NPCs           map[string][]npcRules     `json:"npcs,omitempty"`
		Quests         map[string][]questRules   `json:"quests,omitempty"`
		Portals        map[string][]portalRules  `json:"portals,omitempty"`
		Events         map[string]eventRules     `json:"events,omitempty"`
		Character      *characterRules           `json:"character,omitempty"`
		Atlas          *atlasRules               `json:"atlas,omitempty"`
	}
	if err := json.Unmarshal(raw, &bundle); err != nil {
		return nil, err
	}
	if sum, err := hex.DecodeString(bundle.ContentVersion); err != nil || len(sum) != 32 || bundle.SchemaVersion != 1 {
		return nil, fmt.Errorf("invalid server content version or schema")
	}
	if err := validateCharacterRules(bundle.Character); err != nil {
		return nil, err
	}
	if len(mapIDs) == 0 {
		return nil, fmt.Errorf("no maps requested")
	}
	for id, rules := range bundle.Events {
		if err := validateEventRules(id, rules); err != nil {
			return nil, err
		}
	}
	if err := validateAtlasRules(bundle.Atlas, bundle.Maps, bundle.Combat); err != nil {
		return nil, err
	}
	allQuests := make(map[string]questRules)
	for _, mapQuests := range bundle.Quests {
		for _, quest := range mapQuests {
			allQuests[quest.ID] = quest
		}
	}
	allMonsters := make(map[string]bool)
	for _, profile := range bundle.Combat {
		if profile == nil {
			continue
		}
		for monsterID := range profile.Monsters {
			allMonsters[monsterID] = true
		}
	}
	configs := make(map[string]worldConfig, len(mapIDs))
	for _, mapID := range mapIDs {
		if _, exists := configs[mapID]; exists {
			continue
		}
		layout, ok := bundle.Maps[mapID]
		if !ok {
			return nil, fmt.Errorf("server content lacks %s", mapID)
		}
		if layout.InterestRadiusM <= 0 || math.IsNaN(layout.InterestRadiusM) || math.IsInf(layout.InterestRadiusM, 0) {
			return nil, fmt.Errorf("invalid interest radius for %s", mapID)
		}
		for axis, extent := range layout.Bounds {
			if extent <= 0 || math.Abs(layout.Spawn[axis]) >= extent/2 {
				return nil, fmt.Errorf("invalid map bounds or spawn on axis %d", axis)
			}
		}
		layout.MapID = mapID
		if profile := bundle.Combat[mapID]; profile != nil {
			if err := validateCombatProfile(profile); err != nil {
				return nil, err
			}
			layout.Combat = profile
		}
		if growth := bundle.Growth[mapID]; growth != nil {
			if layout.Combat == nil {
				return nil, fmt.Errorf("growth profile %s requires a combat profile", growth.ID)
			}
			if err := validateGrowthProfile(growth); err != nil {
				return nil, err
			}
			if growth.Map != mapID || growth.Player.BaseMaxHP != layout.Combat.Player.MaxHP ||
				growth.Player.BaseAttack != layout.Combat.Player.AttackDamage {
				return nil, fmt.Errorf("growth profile %s does not match combat player rules", growth.ID)
			}
			for monsterID := range layout.Combat.Monsters {
				if _, ok := growth.Monsters[monsterID]; !ok {
					return nil, fmt.Errorf("growth profile %s lacks reward for %s", growth.ID, monsterID)
				}
			}
			for monsterID := range growth.Monsters {
				if _, ok := layout.Combat.Monsters[monsterID]; !ok {
					return nil, fmt.Errorf("growth profile %s has unknown monster %s", growth.ID, monsterID)
				}
			}
			layout.Growth = growth
		}
		layout.Character = bundle.Character
		layout.NPCs = bundle.NPCs[mapID]
		layout.Quests = bundle.Quests[mapID]
		layout.WorldQuests = allQuests
		layout.WorldMonsters = allMonsters
		if err := validateQuestContent(layout, layout.NPCs, layout.Quests); err != nil {
			return nil, err
		}
		layout.Portals = bundle.Portals[mapID]
		if err := validatePortalRules(layout); err != nil {
			return nil, err
		}
		layout.Events = bundle.Events
		layout.Atlas = bundle.Atlas
		configs[mapID] = worldConfig{bundle.ContentVersion, layout}
	}
	return configs, nil
}

func loadWorldConfigForMap(path, mapID string) (worldConfig, error) {
	configs, err := loadWorldConfigs(path, []string{mapID})
	if err != nil {
		return worldConfig{}, err
	}
	return configs[mapID], nil
}

type position struct {
	ID   string  `json:"id"`
	Name string  `json:"name,omitempty"`
	X    float64 `json:"x"`
	Z    float64 `json:"z"`
}

type snapshot struct {
	Party        []partyMember   `json:"party,omitempty"`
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
	Type          string       `json:"type"`
	Protocol      int          `json:"protocol"`
	RealmID       string       `json:"realm_id"`
	MapID         string       `json:"map_id"`
	Bounds        [2]float64   `json:"bounds_m"`
	SelfID        string       `json:"self_id"`
	CharacterName string       `json:"character_name,omitempty"`
	Body          string       `json:"body,omitempty"`
	InstanceSlot  int          `json:"instance_slot"`
	Generation    uint64       `json:"generation"`
	ResumeToken   string       `json:"resume_token,omitempty"`
	Baseline      snapshot     `json:"baseline"`
	Bulletin      bulletinView `json:"bulletin"`
}

type peer struct {
	social     chan any
	ctx        context.Context
	cancel     context.CancelFunc
	state      chan snapshot
	notice     chan any
	route      chan any
	bulletin   chan bulletinMessage
	combatView map[string]string
	knownNames map[string]string
}

type player struct {
	party                   *partyGroup
	inviter                 *player
	inviteUntil, nextSocial time.Time
	position
	body               string
	hubKey             string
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
	progress           *progressState
	pickupRequest      *pickupRequest
	questState         map[string]questRecord
	questVersion       uint64
	questSavedVersion  uint64
	autoHunt           bool
	auto               autoState
	autoWantAttack     bool
	autoWantSkill      string
	ticketMode         bool
	transferring       *portalTransfer
	nav                *navState
	lastCombatAt       time.Time
}

type instance struct {
	id                string
	realmID           string
	mapID             string
	layout            mapLayout
	hub               *realmHub
	slot              int
	combat            *combat
	growth            *growth
	quests            *questSystem
	automation        *automation
	duels             *duelSystem
	portals           map[string]portalRules
	events            map[string]eventRules
	feedAnnouncements []announcementView
	feedEvents        []activeFeedEvent
	feedFingerprint   string
	endpoint          *worldEndpoint
	pendingAudits     []settlementAudit
	tick              uint64
	nextID            uint64
	players           map[string]*player // keyed by opaque resume token
	writes            chan checkpoint
	checkpoints       *checkpointMetrics
	savedMapVersion   uint64
	savedDropVersion  uint64
	nextMapSaveTick   uint64
	pendingPickup     *activePickup
	now               time.Time
	navSeq            uint64
	landings          []navPoint
	landingBuilt      bool
	landingForbidSafe bool
}

func (w *instance) notePlayerAdded(p *player) {
	if w.hub == nil || p == nil {
		return
	}
	if p.hubKey == "" {
		p.hubKey = p.ID
	}
	w.hub.playerAdded(w.hubIndex(), p.hubKey)
}

func (w *instance) hubIndex() int {
	if w.endpoint != nil {
		return w.endpoint.index
	}
	return w.slot
}

func (w *instance) notePlayerRemoved(p *player) {
	if w.hub == nil || p == nil {
		return
	}
	if p.hubKey == "" {
		p.hubKey = p.ID
	}
	w.hub.playerRemoved(w.hubIndex(), p.hubKey)
}

func (w *instance) realmLabel() string {
	if w.realmID != "" {
		return w.realmID
	}
	return testRealm
}

func (w *instance) attachWelcome(current *player, token string, now time.Time) welcome {
	return welcome{
		Type: "welcome", Protocol: protocolVersion, RealmID: w.realmLabel(), MapID: w.mapID,
		Bounds: w.layout.Bounds, SelfID: current.ID, CharacterName: current.Name,
		Body: normalizeBody(current.body), InstanceSlot: w.slot, Generation: current.generation, ResumeToken: token,
		Baseline: w.snapshotFor(current), Bulletin: w.bulletinAt(now),
	}
}

func (w *instance) attachStored(p *peer, token string, record storedPlayer, now time.Time) (welcome, string) {
	w.prune(now)
	current := w.players[token]
	if current == nil {
		if len(w.players) >= maxWorldSessions {
			return welcome{}, "world_full"
		}
		current = &player{position: record.position, body: normalizeBody(record.Body), saved: record.position,
			revision: record.revision, hubKey: "legacy:" + record.ID}
		if current.Name == "" {
			current.Name = record.Name
		}
		if w.growth != nil {
			if err := w.growth.restoreProgress(current, record.Progress); err != nil {
				return welcome{}, "invalid_saved_state"
			}
		}
		if w.quests != nil {
			if err := w.quests.restore(current, record.Quests); err != nil {
				return welcome{}, "invalid_saved_state"
			}
		}
		if w.combat != nil {
			w.combat.restorePlayerCombat(current, record.Combat)
		}
		if w.growth != nil {
			w.growth.reconcileTitles(w, current, false)
		}
		w.players[token] = current
		w.notePlayerAdded(current)
	}
	if current.saveFailed {
		return welcome{}, "storage_conflict"
	}
	if current.connection != nil {
		return welcome{}, "session_active"
	}
	current.ticketMode = false
	current.connection = p
	current.generation++
	current.dx, current.dz, current.inputSeq = 0, 0, 0
	current.lastInputAt, current.expiresAt = time.Time{}, time.Time{}
	w.clearAuto(current)
	w.clearNavSilent(current)
	current.lastCombatAt = time.Time{}
	if w.combat != nil {
		w.combat.resetFighterForConnection(current)
	}
	return w.attachWelcome(current, token, now), ""
}

// attachTicket binds an account-owned character to this map instance. The key
// is derived from the character ID so reconnect tickets in the same slot reuse
// the in-memory session and generation; fresh instances reload from PostgreSQL.
func (w *instance) attachTicket(p *peer, key string, info ticketInfo, record storedPlayer, now time.Time) (welcome, string) {
	w.prune(now)
	current := w.players[key]
	if current == nil {
		if len(w.players) >= maxWorldSessions {
			return welcome{}, "world_full"
		}
		record.ID = info.CharacterID
		if record.Name == "" {
			record.Name = info.CharacterName
		}
		current = &player{position: record.position, body: normalizeBody(record.Body), saved: record.position,
			revision: record.revision, hubKey: info.CharacterID}
		current.Name = record.Name
		if w.growth != nil {
			if err := w.growth.restoreProgress(current, record.Progress); err != nil {
				return welcome{}, "invalid_saved_state"
			}
		}
		if w.quests != nil {
			if err := w.quests.restore(current, record.Quests); err != nil {
				return welcome{}, "invalid_saved_state"
			}
		}
		if w.combat != nil {
			w.combat.restorePlayerCombat(current, record.Combat)
		}
		if w.growth != nil {
			w.growth.reconcileTitles(w, current, false)
		}
		w.players[key] = current
		w.notePlayerAdded(current)
	} else {
		if current.Name == "" {
			current.Name = record.Name
			if current.Name == "" {
				current.Name = info.CharacterName
			}
		}
		if current.body == "" {
			current.body = normalizeBody(record.Body)
		}
	}
	if current.saveFailed {
		return welcome{}, "storage_conflict"
	}
	if current.connection != nil {
		return welcome{}, "session_active"
	}
	current.ticketMode = true
	current.connection = p
	current.generation++
	current.dx, current.dz, current.inputSeq = 0, 0, 0
	current.lastInputAt, current.expiresAt = time.Time{}, time.Time{}
	w.clearAuto(current)
	w.clearNavSilent(current)
	current.lastCombatAt = time.Time{}
	if w.combat != nil {
		w.combat.resetFighterForConnection(current)
	}
	return w.attachWelcome(current, "", now), ""
}

func newInstance(layout mapLayout) *instance {
	w := &instance{id: rand.Text(), realmID: testRealm, mapID: layout.mapID(), layout: layout,
		players: make(map[string]*player), portals: make(map[string]portalRules),
		events: make(map[string]eventRules, len(layout.Events))}
	for id, rules := range layout.Events {
		w.events[id] = rules
	}
	for _, portal := range layout.Portals {
		w.portals[portal.ID] = portal
	}
	if layout.Combat != nil {
		w.combat = newCombat(layout.Combat)
		if layout.Growth != nil {
			w.growth = newGrowth(layout.Growth, w.combat)
			w.combat.growth = w.growth
		}
		if layout.Character != nil {
			w.combat.useCharacter(layout.Character)
		}
		w.quests = newQuestSystem(layout)
		w.automation = newAutomation()
		if layout.Combat.RandomSpawn {
			w.distributeSpawnPoints()
		}
		w.duels = newDuelSystem()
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
		current = &player{body: bodyMale, position: position{
			ID: strconv.FormatUint(w.nextID, 10),
			X:  clamp(w.layout.Spawn[0]+offset, w.layout.Bounds[0]/2),
			Z:  w.layout.Spawn[1],
		}}
		w.players[token] = current
	}
	if current.connection != nil {
		return welcome{}, "session_active"
	}
	current.ticketMode = false
	current.connection = p
	current.generation++
	current.dx, current.dz, current.inputSeq = 0, 0, 0
	current.lastInputAt, current.expiresAt = time.Time{}, time.Time{}
	w.clearAuto(current)
	w.clearNavSilent(current)
	current.lastCombatAt = time.Time{}
	if w.combat != nil {
		w.combat.resetFighterForConnection(current)
	}

	return w.attachWelcome(current, token, now), ""
}

func (w *instance) applyInput(token string, source *peer, seq uint64, dx, dz float64, now time.Time) {
	p := w.players[token]
	if p == nil || p.connection != source || source.ctx.Err() != nil || seq <= p.inputSeq {
		return
	}
	if length := math.Hypot(dx, dz); length > 1 {
		dx, dz = dx/length, dz/length
	}
	if p.nav != nil && math.Hypot(dx, dz) > 1e-6 {
		w.stopNav(p, "manual")
	}
	p.inputSeq, p.dx, p.dz, p.lastInputAt = seq, dx, dz, now
}

func (w *instance) prune(now time.Time) {
	for token, p := range w.players {
		if p.connection != nil && p.connection.ctx.Err() != nil {
			p.connection = nil
			p.leaveParty()
			p.expiresAt = now.Add(resumeWindow)
			if p.fighter != nil {
				p.fighter.attackHeld, p.fighter.attackPending = false, false
				p.fighter.swing, p.fighter.swingTarget = 0, ""
			}
			p.pickupRequest = nil
			w.clearAuto(p)
			w.clearNavSilent(p)
			if w.duels != nil {
				w.duels.disconnect(w, p.ID)
			}
		}
		if p.connection == nil && !now.Before(p.expiresAt) &&
			(w.writes == nil || (!p.pendingSave && !p.saveFailed && p.position == p.saved && p.transferring == nil &&
				!w.combatDirty(p) && !w.mapCombatDirty() && !w.mapGrowthDirty() && w.pendingPickup == nil &&
				len(w.pendingAudits) == 0)) {
			p.leaveParty()
			delete(w.players, token)
			w.notePlayerRemoved(p)
		}
	}
}

func (w *instance) step(now time.Time) {
	w.stepGameplay(now)
	w.flushStep(now)
}

// stepGameplay advances the authoritative simulation independently of
// persistence and network snapshot delivery.
func (w *instance) stepGameplay(now time.Time) {
	w.tick++
	w.now = now
	w.pruneFeed(now)
	w.prune(now)
	if w.automation != nil {
		w.automation.drive(w)
	}
	w.driveNav()
	if w.duels != nil {
		w.duels.step(w)
	}
	distance := moveSpeed * tickPeriod.Seconds()
	for _, p := range w.players {
		stepDistance := distance
		if w.combat != nil {
			stepDistance *= w.combat.moveSpeedFor(p)
		}
		if w.combat != nil && (p.autoHunt || p.nav != nil) {
			if p.connection == nil || p.connection.ctx.Err() != nil {
				continue
			}
			if p.fighter != nil && !p.fighter.alive {
				continue
			}
			w.combat.movePlayer(w, p, stepDistance)
			continue
		}
		if p.connection == nil || now.Sub(p.lastInputAt) >= inputLifetime {
			continue
		}
		if w.combat != nil {
			if p.fighter != nil && !p.fighter.alive {
				continue
			}
			w.combat.movePlayer(w, p, stepDistance)
			continue
		}
		p.X = clamp(p.X+p.dx*distance, w.layout.Bounds[0]/2)
		p.Z = clamp(p.Z+p.dz*distance, w.layout.Bounds[1]/2)
	}
	if w.combat != nil && len(w.players) > 0 {
		w.combat.step(w)
		if w.growth != nil {
			w.growth.step(w)
			w.syncTravelState(now)
		}
	}
}

func (w *instance) flushStep(now time.Time) {
	w.scheduleCheckpoints(now, false)
	if w.tick%2 == 0 {
		positions := w.positions()
		var grid map[gridCell][]position
		if w.layout.InterestRadiusM > 0 {
			grid = buildInterestGrid(positions, w.layout.InterestRadiusM)
		}
		if w.combat != nil {
			w.combat.beginRemoteSnapshotCache()
		}
		for _, p := range w.players {
			if p.connection == nil {
				continue
			}
			next := w.snapshot(p, w.visible(p, positions, grid))
			// The instance is the only producer. Keep the most recent full state
			// but carry events from an undelivered snapshot so coalescing never
			// drops confirmations or feedback while the socket is busy.
			select {
			case previous := <-p.connection.state:
				if previous.Combat != nil && next.Combat != nil {
					mergeCombatDelta(previous.Combat, next.Combat, next.Players)
				}
			default:
			}
			p.connection.state <- next
		}
		if w.combat != nil {
			w.combat.endRemoteSnapshotCache()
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

// At map edges the camera moves inward to keep terrain in frame. Bound
// that displacement by the distance to the inset map rectangle and the
// camera's 24% hero safe margin (combat_camera.gd). Keep the normal AOI in
// the interior and never enlarge interaction or auto-combat ranges.
func (w *instance) snapshotRadius(viewer *player) float64 {
	r := w.layout.InterestRadiusM
	if r <= 0 || w.combat == nil {
		return r
	}
	const heroSafeFraction = 0.24
	dx := max(0, math.Abs(viewer.X)+r-w.layout.Bounds[0]/2)
	dz := max(0, math.Abs(viewer.Z)+r-w.layout.Bounds[1]/2)
	return r + min(math.Hypot(dx, dz), (1-2*heroSafeFraction)*r)
}

// The shared grid uses the base cell size even when a viewer needs extra cells.
func (w *instance) visible(player *player, positions []position, grid map[gridCell][]position) []position {
	cell := w.layout.InterestRadiusM
	if cell <= 0 || len(positions) == 0 {
		return positions
	}
	if grid == nil {
		grid = buildInterestGrid(positions, cell)
	}
	radius := w.snapshotRadius(player)
	index := func(v float64) int { return int(math.Floor(v / cell)) }
	subset := make([]position, 0, len(grid[gridCell{index(player.X), index(player.Z)}]))
	for x := index(player.X - radius); x <= index(player.X+radius); x++ {
		for z := index(player.Z - radius); z <= index(player.Z+radius); z++ {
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

func wireCoordinate(value float64) float64 {
	return math.Round(value*1000) / 1000
}

func (w *instance) snapshotState(player *player, positions []position, baseline bool) snapshot {
	if !baseline {
		connection := player.connection
		var known map[string]string
		if connection != nil {
			if connection.knownNames == nil {
				connection.knownNames = make(map[string]string)
			}
			known = connection.knownNames
		}
		for index := range positions {
			point := &positions[index]
			point.X = wireCoordinate(point.X)
			point.Z = wireCoordinate(point.Z)
			if known != nil && point.ID != player.ID {
				if previous, ok := known[point.ID]; ok && previous == point.Name {
					// Names are stable; resend only on first sight or rename.
					point.Name = ""
				} else {
					known[point.ID] = point.Name
				}
			}
		}
		if known != nil {
			for id := range known {
				found := false
				for index := range positions {
					if positions[index].ID == id {
						found = true
						break
					}
				}
				if !found {
					delete(known, id)
				}
			}
		}
	} else if player.connection != nil {
		if player.connection.knownNames == nil {
			player.connection.knownNames = make(map[string]string, len(positions))
		}
		for _, point := range positions {
			player.connection.knownNames[point.ID] = point.Name
		}
	}
	state := snapshot{Party: player.partyView(), Type: "snapshot", InstanceID: w.id, ServerTick: w.tick,
		AckInputSeq: player.inputSeq, Players: positions}
	if w.writes != nil {
		state.Checkpoint = &savedPosition{wireCoordinate(player.saved.X), wireCoordinate(player.saved.Z), player.revision}
	}
	if w.combat != nil {
		state.Combat = w.combat.snapshot(w, player, positions, baseline)
		if player.fighter != nil {
			state.AckActionSeq = player.fighter.ackActionSeq
		}
	}
	return state
}

func (w *instance) applyAction(token string, source *peer, input actionInput) {
	if w.combat == nil {
		return
	}
	p := w.players[token]
	if p == nil || p.connection != source || source.ctx.Err() != nil {
		return
	}
	w.combat.applyAction(w, token, source, input)
}

func (w *instance) combatDirty(p *player) bool {
	return w.combat != nil && p.fighter != nil && p.fighter.version > p.combatSavedVersion
}

func (w *instance) mapCombatDirty() bool {
	return w.combat != nil && w.combat.mapVersion > w.savedMapVersion
}

func (w *instance) mapGrowthDirty() bool {
	return w.growth != nil && w.growth.dropVersion > w.savedDropVersion
}

func (w *instance) questDirty(p *player) bool {
	return w.quests != nil && p.questVersion > p.questSavedVersion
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
	mapCombatDirty := w.mapCombatDirty()
	dropsDirty := w.mapGrowthDirty()
	pendingPickup := w.pendingPickup
	auditDirty := len(w.pendingAudits) > 0
	mapScheduled := false
	for _, token := range tokens {
		p := w.players[token]
		if p == nil || p.pendingSave || p.saveFailed {
			continue
		}
		positionDirty := p.position != p.saved
		fighterDirty := w.combatDirty(p)
		pickupOwner := pendingPickup != nil && pendingPickup.token == token
		questDirty := w.questDirty(p)
		transferring := p.transferring != nil
		ownDirty := positionDirty || fighterDirty || pickupOwner || questDirty || transferring
		// While a pickup is in flight only its own checkpoint may persist drops;
		// that transaction removes the drop and adds the item atomically.
		wantDrops := dropsDirty && (pendingPickup == nil || pickupOwner) && !transferring
		wantMap := mapCombatDirty || wantDrops || auditDirty
		if !ownDirty {
			if !wantMap || mapScheduled || (!flush && w.tick < w.nextMapSaveTick) {
				continue
			}
		} else if !flush && !pickupOwner && !transferring {
			active := p.connection != nil && now.Sub(p.lastInputAt) < inputLifetime && (p.dx != 0 || p.dz != 0)
			if active && w.tick < p.nextSaveTick {
				continue
			}
		}
		point := checkpoint{token: token, characterID: p.ID, operationID: rand.Text(),
			expectedRevision: p.revision, position: p.position}
		if len(w.pendingAudits) > 0 {
			point.audits = append(point.audits, w.pendingAudits...)
		}
		if p.transferring != nil {
			transfer := *p.transferring
			point.transfer = &transfer
			detail := map[string]any{"portal": transfer.PortalID, "from_map": w.mapID, "to_map": transfer.TargetMapID,
				"x": transfer.X, "z": transfer.Z, "tick": w.tick}
			if transfer.Mode != "" {
				detail["mode"] = transfer.Mode
			}
			if transfer.WaypointID != "" {
				detail["waypoint"] = transfer.WaypointID
			}
			point.audits = append(point.audits, settlementAudit{
				SettlementID: transfer.SettlementID, Kind: "transfer", SubjectID: p.ID,
				TargetID: transfer.TargetMapID, Detail: detail,
			})
		}
		if w.combat != nil {
			if p.fighter != nil && p.transferring == nil {
				point.fighterVersion = p.fighter.version
				point.combat = w.combat.exportPlayerCombat(p)
			}
			point.mapVersion = w.combat.mapVersion
			if p.transferring == nil || mapCombatDirty {
				point.mapCombat = w.combat.exportMapCombat()
			}
			if w.growth != nil {
				point.progress = w.growth.exportProgress(p)
				if wantDrops || pickupOwner {
					point.drops = w.growth.exportMapState()
					point.dropsVersion = w.growth.dropVersion
				}
				if pickupOwner {
					point.pickup = &pickupClaim{
						RequestID: pendingPickup.requestID, DropID: pendingPickup.dropID, Item: pendingPickup.item,
					}
				}
			}
			if w.quests != nil {
				point.quests = w.quests.export(p)
				point.questsVersion = p.questVersion
			}
		}
		if w.checkpoints != nil {
			w.checkpoints.queuedAt(point.operationID, time.Now())
		}
		select {
		case w.writes <- point:
			p.pendingSave = true
			p.nextSaveTick = w.tick + 20
			if mapCombatDirty || wantDrops {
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
		if p.transferring != nil {
			if w.hub != nil {
				w.hub.releaseTransfer(p.hubKey)
			}
			p.transferring = nil
		}
		p.saveFailed = true
		// A failed checkpoint for the pickup owner fences the character. Release
		// its reservation even if the failed write was an earlier one, so the
		// single in-flight pickup slot cannot stay stuck for the whole map.
		if w.growth != nil && w.pendingPickup != nil && w.pendingPickup.token == result.token {
			active := w.pendingPickup
			w.pendingPickup = nil
			w.growth.rollbackPickup(w, active)
		}
		if p.connection != nil {
			p.connection.cancel()
		}
		return
	}
	w.clearPersistedAudits(result.audits)
	if result.transfer != nil {
		w.completeTransfer(result.token, p, result.transfer)
		return
	}
	p.saved = result.position
	p.revision = result.revision
	if result.fighterVersion > p.combatSavedVersion {
		p.combatSavedVersion = result.fighterVersion
	}
	if result.questsVersion > p.questSavedVersion {
		p.questSavedVersion = result.questsVersion
	}
	if w.combat != nil && result.mapVersion > w.savedMapVersion {
		w.savedMapVersion = result.mapVersion
	}
	if w.growth != nil && result.dropsVersion > w.savedDropVersion {
		w.savedDropVersion = result.dropsVersion
	}
	if result.pickup != nil && w.pendingPickup != nil && w.pendingPickup.token == result.token &&
		w.pendingPickup.requestID == result.pickup.RequestID {
		active := w.pendingPickup
		w.pendingPickup = nil
		if w.growth != nil {
			w.growth.confirmPickup(w, active)
		}
	}
}

func (w *instance) clearPersistedAudits(audits []settlementAudit) {
	if len(audits) == 0 || len(w.pendingAudits) == 0 {
		return
	}
	persisted := make(map[string]bool, len(audits))
	for _, audit := range audits {
		persisted[audit.SettlementID] = true
	}
	remaining := w.pendingAudits[:0]
	for _, audit := range w.pendingAudits {
		if !persisted[audit.SettlementID] {
			remaining = append(remaining, audit)
		}
	}
	w.pendingAudits = remaining
}

func (w *instance) completeTransfer(token string, p *player, transfer *portalTransfer) {
	conn := p.connection
	if w.duels != nil {
		w.duels.disconnect(w, p.ID)
	}
	if w.hub != nil {
		if !w.hub.completeTransfer(p.hubKey, time.Now()) {
			w.hub.playerRemoved(w.hubIndex(), p.hubKey)
		}
	}
	p.leaveParty()
	delete(w.players, token)
	if conn != nil {
		notice := map[string]any{"type": "transfer", "map_id": transfer.TargetMapID, "portal": transfer.PortalID}
		if transfer.Mode != "" {
			notice["mode"] = transfer.Mode
		}
		if transfer.WaypointID != "" {
			notice["waypoint"] = transfer.WaypointID
		}
		select {
		case conn.notice <- notice:
		default:
			conn.cancel()
		}
	}
}

func clamp(value, limit float64) float64 {
	return min(max(value, -limit), limit)
}
