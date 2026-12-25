package main

import (
	crand "crypto/rand"
	"fmt"
	"math"
	"math/big"
	"slices"
	"sort"
	"strings"
	"time"
)

const (
	eventNavigate = "navigate"
	eventTravel   = "travel"
	eventWaypoint = "waypoint"

	travelModeWaypoint = "waypoint"
	travelModeTown     = "town"
	travelModeRandom   = "random"

	wayfarerKitReturn = 2
	wayfarerKitRandom = 2
)

// atlasRules is the server view of the compiled world atlas: map hierarchy,
// named regions, waypoints and configurable travel rules.
type atlasRules struct {
	Continents []atlasContinent           `json:"continents"`
	Maps       map[string]mapAtlasRules   `json:"maps"`
	Waypoints  []waypointRules            `json:"waypoints"`
	Travel     travelRules                `json:"travel"`
}

type atlasContinent struct {
	ID          string `json:"id"`
	DisplayName string `json:"display_name"`
	Status      string `json:"status"`
}

type mapAtlasRules struct {
	Continent string        `json:"continent"`
	Category  string        `json:"category"`
	Group     string        `json:"group"`
	Layer     int           `json:"layer"`
	Layers    int           `json:"layers"`
	Hidden    bool          `json:"hidden,omitempty"`
	Forbid    []string      `json:"forbid,omitempty"`
	Regions   []regionRules `json:"regions"`
}

type regionRules struct {
	ID          string        `json:"id"`
	DisplayName string        `json:"display_name"`
	PolygonXZ   [][2]float64  `json:"polygon_xz"`
	Forbid      []string      `json:"forbid,omitempty"`
}

type waypointRules struct {
	ID          string          `json:"id"`
	Map         string          `json:"map"`
	DisplayName string          `json:"display_name"`
	Summary     string          `json:"summary,omitempty"`
	PositionXZ  [2]float64      `json:"position_xz"`
	RadiusM     float64         `json:"radius_m"`
	Unlock      waypointUnlock  `json:"unlock"`
	Order       int             `json:"order"`
}

type waypointUnlock struct {
	Initial bool `json:"initial"`
	Visit   bool `json:"visit"`
	Level   int  `json:"level"`
}

type travelRules struct {
	CombatLockTicks int             `json:"combat_lock_ticks"`
	Modes           travelModes     `json:"modes"`
}

type travelModes struct {
	Waypoint travelModeRules `json:"waypoint"`
	Town     travelModeRules `json:"town"`
	Random   travelModeRules `json:"random"`
}

type travelModeRules struct {
	DisplayName        string   `json:"display_name"`
	Summary            string   `json:"summary,omitempty"`
	Icon               string   `json:"icon,omitempty"`
	Gold               int      `json:"gold"`
	CrossContinentGold int      `json:"cross_continent_gold,omitempty"`
	Item               string   `json:"item"`
	ItemCount          int      `json:"item_count"`
	CooldownTicks      int      `json:"cooldown_ticks"`
	ForbidInNoTeleport bool     `json:"forbid_in_no_teleport"`
	AllowCategories    []string `json:"allow_categories,omitempty"`
	ForbidSafeZone     bool     `json:"forbid_safe_zone,omitempty"`
	MinDistanceM       float64  `json:"min_distance_m,omitempty"`
}

// travelPlan is fully validated before any currency, item or position changes.
type travelPlan struct {
	Mode           string
	WaypointID     string
	TargetMap      string
	X, Z           float64
	GoldCost       int
	ItemCost       string
	ItemCount      int
	CrossContinent bool
	CooldownTicks  int
	SameMap        bool
	ForbidNoTele   bool
}

func validTravelModes() map[string]bool {
	return map[string]bool{travelModeWaypoint: true, travelModeTown: true, travelModeRandom: true}
}

func validForbidList(list []string) bool {
	seen := make(map[string]bool, len(list))
	for _, mode := range list {
		if !validTravelModes()[mode] || seen[mode] {
			return false
		}
		seen[mode] = true
	}
	return true
}

func validateAtlasRules(atlas *atlasRules, layouts map[string]mapLayout, combat map[string]*combatProfile) error {
	if atlas == nil {
		return nil
	}
	if len(atlas.Continents) == 0 || len(atlas.Maps) == 0 || len(atlas.Waypoints) == 0 {
		return fmt.Errorf("atlas needs continents, maps and waypoints")
	}
	continents := make(map[string]bool, len(atlas.Continents))
	for _, continent := range atlas.Continents {
		if continent.ID == "" || continents[continent.ID] {
			return fmt.Errorf("atlas has an empty or duplicate continent %q", continent.ID)
		}
		continents[continent.ID] = true
	}
	for mapID := range layouts {
		if _, ok := atlas.Maps[mapID]; !ok {
			return fmt.Errorf("atlas lacks hosted map %s", mapID)
		}
	}
	regionIDs := make(map[string]bool)
	for mapID, meta := range atlas.Maps {
		layout, ok := layouts[mapID]
		if !ok {
			return fmt.Errorf("atlas map %s is missing from the content bundle", mapID)
		}
		if !continents[meta.Continent] {
			return fmt.Errorf("atlas map %s references unknown continent %s", mapID, meta.Continent)
		}
		switch meta.Category {
		case "city", "wild", "dungeon", "outpost", "test":
		default:
			return fmt.Errorf("atlas map %s has invalid category %q", mapID, meta.Category)
		}
		switch layout.kind() {
		case "legacy":
			if meta.Category != "wild" && meta.Category != "dungeon" && meta.Category != "test" {
				return fmt.Errorf("atlas legacy map %s cannot use category %q", mapID, meta.Category)
			}
			if meta.Category == "test" && !meta.Hidden {
				return fmt.Errorf("atlas test map %s must be hidden", mapID)
			}
		case "city":
			if meta.Category != "city" && meta.Category != "outpost" {
				return fmt.Errorf("atlas city map %s cannot use category %q", mapID, meta.Category)
			}
		default:
			if meta.Category != layout.kind() {
				return fmt.Errorf("atlas map %s kind %s does not match category %q", mapID, layout.kind(), meta.Category)
			}
		}
		if meta.Layer < 1 || meta.Layers < 1 || meta.Layer > meta.Layers || meta.Layers > 8 {
			return fmt.Errorf("atlas map %s has invalid layer metadata", mapID)
		}
		if !validForbidList(meta.Forbid) {
			return fmt.Errorf("atlas map %s has invalid forbid rules", mapID)
		}
		if len(meta.Regions) == 0 || len(meta.Regions) > 16 {
			return fmt.Errorf("atlas map %s needs 1-16 regions", mapID)
		}
		for _, region := range meta.Regions {
			if region.ID == "" || regionIDs[region.ID] {
				return fmt.Errorf("atlas has an empty or duplicate region %q", region.ID)
			}
			regionIDs[region.ID] = true
			if len(region.PolygonXZ) < 3 || len(region.PolygonXZ) > 32 {
				return fmt.Errorf("atlas region %s has an invalid polygon", region.ID)
			}
			for _, point := range region.PolygonXZ {
				if !finitePoint(point[0], point[1]) ||
					math.Abs(point[0]) > layout.Bounds[0]/2+0.01 || math.Abs(point[1]) > layout.Bounds[1]/2+0.01 {
					return fmt.Errorf("atlas region %s lies outside %s bounds", region.ID, mapID)
				}
			}
			if !validForbidList(region.Forbid) {
				return fmt.Errorf("atlas region %s has invalid forbid rules", region.ID)
			}
		}
	}
	waypointIDs := make(map[string]bool, len(atlas.Waypoints))
	for _, waypoint := range atlas.Waypoints {
		if waypoint.ID == "" || waypointIDs[waypoint.ID] || !strings.HasPrefix(waypoint.ID, "waypoint.") ||
			!validActionID(waypoint.ID) {
			return fmt.Errorf("atlas waypoint %q has an invalid or duplicate id", waypoint.ID)
		}
		waypointIDs[waypoint.ID] = true
		layout, ok := layouts[waypoint.Map]
		if !ok {
			return fmt.Errorf("atlas waypoint %s references unknown map %s", waypoint.ID, waypoint.Map)
		}
		x, z := waypoint.PositionXZ[0], waypoint.PositionXZ[1]
		if !finitePoint(x, z) || math.Abs(x) >= layout.Bounds[0]/2 || math.Abs(z) >= layout.Bounds[1]/2 {
			return fmt.Errorf("atlas waypoint %s is outside map bounds", waypoint.ID)
		}
		if waypoint.RadiusM < 1.2 || waypoint.RadiusM > 3.2 {
			return fmt.Errorf("atlas waypoint %s radius is out of range", waypoint.ID)
		}
		if waypoint.Unlock.Level < 1 || waypoint.Unlock.Level > 50 {
			return fmt.Errorf("atlas waypoint %s unlock level is out of range", waypoint.ID)
		}
		if profile := combat[waypoint.Map]; profile != nil && profile.Navigation != nil {
			if !profile.Navigation.canStand(x, z, nil) || !profile.Navigation.inSafeZone(x, z) {
				return fmt.Errorf("atlas waypoint %s is not on safe walkable ground", waypoint.ID)
			}
		}
	}
	travel := atlas.Travel
	if travel.CombatLockTicks < 0 || travel.CombatLockTicks > 600 {
		return fmt.Errorf("atlas travel combat lock is out of range")
	}
	for name, mode := range map[string]travelModeRules{
		travelModeWaypoint: travel.Modes.Waypoint,
		travelModeTown:     travel.Modes.Town,
		travelModeRandom:   travel.Modes.Random,
	} {
		if strings.TrimSpace(mode.DisplayName) == "" || len(mode.DisplayName) > 24 || len(mode.Summary) > 160 {
			return fmt.Errorf("atlas travel mode %s needs display copy", name)
		}
		if mode.Gold < 0 || mode.Gold > 100000 || mode.ItemCount < 0 || mode.ItemCount > 9 ||
			mode.CooldownTicks < 0 || mode.CooldownTicks > 12000 {
			return fmt.Errorf("atlas travel mode %s has invalid cost or cooldown", name)
		}
		if mode.Item == "" && mode.ItemCount != 0 {
			return fmt.Errorf("atlas travel mode %s declares item_count without an item", name)
		}
		if mode.Item != "" && (mode.ItemCount < 1 || !validActionID(mode.Item)) {
			return fmt.Errorf("atlas travel mode %s has an invalid item cost", name)
		}
		if mode.Gold <= 0 && mode.Item == "" {
			return fmt.Errorf("atlas travel mode %s has no cost", name)
		}
	}
	if travel.Modes.Waypoint.CrossContinentGold < travel.Modes.Waypoint.Gold ||
		travel.Modes.Waypoint.CrossContinentGold > 100000 {
		return fmt.Errorf("atlas cross-continent travel cost is invalid")
	}
	random := travel.Modes.Random
	if len(random.AllowCategories) == 0 || len(random.AllowCategories) > 4 {
		return fmt.Errorf("atlas random travel needs allowed categories")
	}
	seenCategories := make(map[string]bool, len(random.AllowCategories))
	for _, category := range random.AllowCategories {
		if seenCategories[category] || (category != "city" && category != "wild" && category != "dungeon" && category != "outpost") {
			return fmt.Errorf("atlas random travel has an invalid category %q", category)
		}
		seenCategories[category] = true
	}
	if random.MinDistanceM < 4 || random.MinDistanceM > 80 || math.IsNaN(random.MinDistanceM) {
		return fmt.Errorf("atlas random travel minimum distance is out of range")
	}
	return nil
}

func (w *instance) ensureNavGrid() *navGrid {
	if w == nil || w.automation == nil {
		return nil
	}
	if w.automation.grid == nil {
		w.automation.grid = buildNavGrid(w)
	}
	return w.automation.grid
}

func (a *atlasRules) waypoint(id string) (waypointRules, bool) {
	if a == nil {
		return waypointRules{}, false
	}
	for _, waypoint := range a.Waypoints {
		if waypoint.ID == id {
			return waypoint, true
		}
	}
	return waypointRules{}, false
}

func (a *atlasRules) mapRules(mapID string) (mapAtlasRules, bool) {
	if a == nil {
		return mapAtlasRules{}, false
	}
	meta, ok := a.Maps[mapID]
	return meta, ok
}

func containsString(values []string, needle string) bool {
	for _, value := range values {
		if value == needle {
			return true
		}
	}
	return false
}

// inNoTeleportZone reports whether the position falls in a map or region that
// forbids the given travel mode (boss arenas forbid every mode).
func (w *instance) inNoTeleportZone(x, z float64, mode string) bool {
	meta, ok := w.atlasRules().mapRules(w.mapID)
	if !ok {
		return false
	}
	if containsString(meta.Forbid, mode) {
		return true
	}
	for _, region := range meta.Regions {
		if len(region.Forbid) == 0 || !containsString(region.Forbid, mode) {
			continue
		}
		if pointInPolygon(x, z, region.PolygonXZ) {
			return true
		}
	}
	return false
}

func (w *instance) atlasRules() *atlasRules {
	return w.layout.Atlas
}

func (w *instance) currentTime() time.Time {
	if w != nil && !w.now.IsZero() {
		return w.now
	}
	return time.Now()
}

// travelCooldownTicks reports the remaining shared travel cooldown in ticks.
func (w *instance) travelCooldownTicks(p *player, now time.Time) int {
	if w == nil || w.growth == nil || p == nil || p.progress == nil {
		return 0
	}
	remainingMs := p.progress.travelReadyAt - now.UnixMilli()
	if remainingMs <= 0 {
		return 0
	}
	ticks := int((remainingMs + 49) / 50)
	if ticks > 12000 {
		ticks = 12000
	}
	return ticks
}

func exportTravelState(progress *progressState, state *playerProgressState) {
	if progress == nil || state == nil {
		return
	}
	state.Waypoints = sortedWaypointIDs(progress.waypoints)
	state.TownBind = progress.townBind
	if progress.travelReadyAt > 0 {
		state.TravelReadyAtMs = progress.travelReadyAt
	}
	state.TravelKitClaimed = progress.travelKitClaimed
}

func restoreTravelState(progress *progressState, saved *playerProgressState) error {
	if progress == nil || saved == nil {
		return nil
	}
	if len(saved.Waypoints) > 32 {
		return fmt.Errorf("saved waypoint list is too long")
	}
	waypoints := make(map[string]bool, len(saved.Waypoints))
	for _, id := range saved.Waypoints {
		if !validActionID(id) || !strings.HasPrefix(id, "waypoint.") || waypoints[id] {
			return fmt.Errorf("saved waypoint %q is invalid or duplicated", id)
		}
		waypoints[id] = true
	}
	if saved.TownBind != "" && (!validActionID(saved.TownBind) || !strings.HasPrefix(saved.TownBind, "map.")) {
		return fmt.Errorf("saved town bind %q is invalid", saved.TownBind)
	}
	if saved.TravelReadyAtMs < 0 || saved.TravelReadyAtMs > 1<<52 {
		return fmt.Errorf("saved travel cooldown is out of range")
	}
	progress.waypoints = waypoints
	progress.townBind = saved.TownBind
	progress.travelReadyAt = saved.TravelReadyAtMs
	progress.travelKitClaimed = saved.TravelKitClaimed
	return nil
}

func sortedWaypointIDs(waypoints map[string]bool) []string {
	if len(waypoints) == 0 {
		return nil
	}
	ids := make([]string, 0, len(waypoints))
	for id, unlocked := range waypoints {
		if unlocked {
			ids = append(ids, id)
		}
	}
	sort.Strings(ids)
	if len(ids) > 32 {
		ids = ids[:32]
	}
	return ids
}

func (w *instance) ensureProgress(p *player) *progressState {
	if w.growth == nil {
		return nil
	}
	return w.growth.ensureProgress(p)
}

func (w *instance) waypointUnlocked(p *player, id string) bool {
	if p == nil || p.progress == nil {
		return false
	}
	return p.progress.waypoints[id]
}

func (w *instance) unlockedWaypoints(p *player) []string {
	atlas := w.atlasRules()
	if atlas == nil || p == nil || p.progress == nil {
		return nil
	}
	ids := make([]string, 0, len(p.progress.waypoints))
	seen := make(map[string]bool)
	for _, waypoint := range atlas.Waypoints {
		if p.progress.waypoints[waypoint.ID] && !seen[waypoint.ID] {
			ids = append(ids, waypoint.ID)
			seen[waypoint.ID] = true
		}
	}
	return ids
}

// syncTravelState unlocks eligible waypoints, keeps the town bind current for
// city/outpost maps and runs once per Tick before checkpoints are scheduled.
func (w *instance) syncTravelState(now time.Time) {
	atlas := w.atlasRules()
	if atlas == nil || w.combat == nil || w.growth == nil || len(w.players) == 0 {
		return
	}
	tokens := make([]string, 0, len(w.players))
	for token := range w.players {
		tokens = append(tokens, token)
	}
	slices.Sort(tokens)
	meta, metaOK := atlas.mapRules(w.mapID)
	for _, token := range tokens {
		p := w.players[token]
		if p == nil || p.connection == nil || p.connection.ctx.Err() != nil {
			continue
		}
		f := w.combat.ensureFighter(p)
		if !f.alive || p.transferring != nil {
			continue
		}
		progress := w.growth.ensureProgress(p)
		level := progress.level
		if progress.waypoints == nil {
			progress.waypoints = make(map[string]bool)
		}
		for _, waypoint := range atlas.Waypoints {
			if progress.waypoints[waypoint.ID] || level < waypoint.Unlock.Level {
				continue
			}
			eligible := waypoint.Unlock.Initial || !waypoint.Unlock.Visit
			if !eligible && waypoint.Unlock.Visit && waypoint.Map == w.mapID {
				eligible = math.Hypot(p.X-waypoint.PositionXZ[0], p.Z-waypoint.PositionXZ[1]) <= waypoint.RadiusM+1e-9
			}
			if !eligible {
				continue
			}
			progress.waypoints[waypoint.ID] = true
			f.version++
			w.combat.emitEvent(combatEvent{
				Kind: eventWaypoint, Source: p.ID, Waypoint: waypoint.ID, Reason: "unlocked",
				X: waypoint.PositionXZ[0], Z: waypoint.PositionXZ[1],
			})
		}
		if metaOK && (meta.Category == "city" || meta.Category == "outpost") && progress.townBind != w.mapID {
			progress.townBind = w.mapID
			f.version++
		}
	}
}

func (g *growth) itemStock(progress *progressState, itemID string) int {
	if progress == nil || itemID == "" {
		return 0
	}
	total := 0
	for _, owned := range progress.bag {
		if owned.Item == itemID && !owned.Locked {
			total += ownedCountOf(owned)
		}
	}
	return total
}

func (g *growth) consumeItemStock(progress *progressState, itemID string, count int) bool {
	if progress == nil || count <= 0 || g.itemStock(progress, itemID) < count {
		return false
	}
	remaining := count
	kept := progress.bag[:0]
	for _, owned := range progress.bag {
		if remaining > 0 && owned.Item == itemID && !owned.Locked {
			have := ownedCountOf(owned)
			take := min(have, remaining)
			remaining -= take
			have -= take
			if have <= 0 {
				continue
			}
			owned.Count = have
		}
		kept = append(kept, owned)
	}
	progress.bag = kept
	return true
}

func (w *instance) townBindMap(p *player) string {
	atlas := w.atlasRules()
	if atlas == nil {
		return ""
	}
	candidates := []string{}
	if p != nil && p.progress != nil && p.progress.townBind != "" {
		candidates = append(candidates, p.progress.townBind)
	}
	candidates = append(candidates, "map.embermoon_city")
	for _, mapID := range candidates {
		if meta, ok := atlas.mapRules(mapID); ok && (meta.Category == "city" || meta.Category == "outpost") {
			return mapID
		}
	}
	// Deterministic fallback: the first city/outpost map by ID.
	ids := make([]string, 0, len(atlas.Maps))
	for mapID := range atlas.Maps {
		ids = append(ids, mapID)
	}
	sort.Strings(ids)
	for _, mapID := range ids {
		meta := atlas.Maps[mapID]
		if meta.Category == "city" || meta.Category == "outpost" {
			return mapID
		}
	}
	return w.mapID
}

func (w *instance) hostedLayout(mapID string) (mapLayout, bool) {
	if mapID == w.mapID {
		return w.layout, true
	}
	if w.hub == nil {
		return mapLayout{}, false
	}
	for _, endpoint := range w.hub.endpoints {
		if endpoint != nil && endpoint.mapID == mapID {
			return endpoint.layout, true
		}
	}
	return mapLayout{}, false
}

// checkTravel validates a travel request end to end. When viaItem is true the
// caller (inventory item use) has already verified ownership and consumes the
// item itself, so no gold or scroll cost is added to the plan.
func (w *instance) checkTravel(p *player, f *fighter, mode, waypointID string, viaItem bool) (travelPlan, string) {
	var plan travelPlan
	atlas := w.atlasRules()
	if w.combat == nil || p == nil || f == nil || atlas == nil || w.growth == nil {
		return plan, "travel_unavailable"
	}
	if !f.alive {
		return plan, "dead"
	}
	if p.transferring != nil {
		return plan, "busy"
	}
	if f.swing != 0 {
		return plan, "casting"
	}
	if w.combat.isStunned(f) {
		return plan, "stunned"
	}
	if w.duels != nil && w.duels.inDuel(p.ID) {
		return plan, "duel_active"
	}
	if p.pickupRequest != nil || (w.pendingPickup != nil && p.connection != nil && w.pendingPickup.token == w.tokenFor(p)) {
		return plan, "busy"
	}
	now := w.currentTime()
	progress := w.growth.ensureProgress(p)
	lockTicks := atlas.Travel.CombatLockTicks
	if lockTicks > 0 && !p.lastCombatAt.IsZero() && now.Sub(p.lastCombatAt) < time.Duration(lockTicks)*tickPeriod {
		return plan, "in_combat"
	}
	if progress.travelReadyAt > now.UnixMilli() {
		return plan, "travel_cooldown"
	}
	plan.Mode = mode
	plan.WaypointID = waypointID
	plan.TargetMap = w.mapID
	level := progress.level
	var modeCfg travelModeRules
	var gold int
	switch mode {
	case travelModeWaypoint:
		modeCfg = atlas.Travel.Modes.Waypoint
		waypoint, ok := atlas.waypoint(waypointID)
		if !ok {
			return plan, "unknown_waypoint"
		}
		if modeCfg.ForbidInNoTeleport && w.inNoTeleportZone(p.X, p.Z, mode) {
			return plan, "no_teleport_zone"
		}
		if !progress.waypoints[waypoint.ID] {
			return plan, "waypoint_locked"
		}
		if level < waypoint.Unlock.Level {
			return plan, "level_too_low"
		}
		plan.WaypointID = waypoint.ID
		plan.TargetMap = waypoint.Map
		plan.X, plan.Z = waypoint.PositionXZ[0], waypoint.PositionXZ[1]
		currentMeta, _ := atlas.mapRules(w.mapID)
		targetMeta, ok := atlas.mapRules(waypoint.Map)
		if !ok {
			return plan, "portal_unavailable"
		}
		plan.CrossContinent = currentMeta.Continent != targetMeta.Continent
		gold = modeCfg.Gold
		if plan.CrossContinent {
			gold = atlas.Travel.Modes.Waypoint.CrossContinentGold
		}
	case travelModeTown:
		modeCfg = atlas.Travel.Modes.Town
		if modeCfg.ForbidInNoTeleport && w.inNoTeleportZone(p.X, p.Z, mode) {
			return plan, "no_teleport_zone"
		}
		targetMap := w.townBindMap(p)
		layout, ok := w.hostedLayout(targetMap)
		if !ok {
			return plan, "portal_unavailable"
		}
		plan.TargetMap = targetMap
		plan.X, plan.Z = layout.Spawn[0], layout.Spawn[1]
		gold = modeCfg.Gold
	case travelModeRandom:
		randomCfg := atlas.Travel.Modes.Random
		modeCfg = randomCfg
		meta, ok := atlas.mapRules(w.mapID)
		if !ok || !containsString(randomCfg.AllowCategories, meta.Category) {
			return plan, "mode_forbidden"
		}
		if randomCfg.ForbidInNoTeleport && w.inNoTeleportZone(p.X, p.Z, mode) {
			return plan, "no_teleport_zone"
		}
		if randomCfg.ForbidSafeZone && w.combat.nav != nil && w.combat.nav.inSafeZone(p.X, p.Z) {
			return plan, "forbid_safe_zone"
		}
		x, z, ok := w.pickRandomLanding(p, randomCfg)
		if !ok {
			return plan, "no_landing"
		}
		plan.X, plan.Z = x, z
		gold = modeCfg.Gold
	default:
		return plan, "unknown_travel_mode"
	}
	plan.SameMap = plan.TargetMap == w.mapID
	if !plan.SameMap {
		if !p.ticketMode || w.writes == nil || w.hub == nil || w.endpoint == nil {
			return plan, "portal_unavailable"
		}
		if !w.hub.hostedMap(plan.TargetMap) {
			return plan, "portal_unavailable"
		}
	} else if w.combat.nav != nil && !w.combat.nav.canStand(plan.X, plan.Z, nil) {
		return plan, "portal_unavailable"
	}
	plan.CooldownTicks = modeCfg.CooldownTicks
	if !viaItem {
		if modeCfg.Item != "" && w.growth.itemStock(progress, modeCfg.Item) >= modeCfg.ItemCount {
			plan.ItemCost = modeCfg.Item
			plan.ItemCount = modeCfg.ItemCount
		} else if gold > 0 {
			if w.growth.currency(progress, "gold") < gold {
				return plan, "travel_cost"
			}
			plan.GoldCost = gold
		} else if modeCfg.Item != "" {
			return plan, "missing_item"
		} else {
			return plan, "travel_cost"
		}
	}
	return plan, ""
}

func (w *instance) tokenFor(p *player) string {
	for token, candidate := range w.players {
		if candidate == p {
			return token
		}
	}
	return ""
}

func (w *instance) pickRandomLanding(p *player, cfg travelModeRules) (float64, float64, bool) {
	candidates := w.randomLandingCandidates(cfg)
	if len(candidates) == 0 {
		return 0, 0, false
	}
	minDistance := cfg.MinDistanceM
	for attempt := 0; attempt < 48; attempt++ {
		candidate := candidates[randomIndex(len(candidates))]
		if math.Hypot(candidate.x-p.X, candidate.z-p.Z) < minDistance {
			continue
		}
		if w.combat.nav != nil && !w.combat.nav.canStand(candidate.x, candidate.z, nil) {
			continue
		}
		return candidate.x, candidate.z, true
	}
	return 0, 0, false
}

func (w *instance) randomLandingCandidates(cfg travelModeRules) []navPoint {
	if w.landingBuilt {
		if w.landingForbidSafe == cfg.ForbidSafeZone {
			return w.landings
		}
	}
	grid := w.ensureNavGrid()
	if grid == nil || w.combat == nil || w.combat.nav == nil {
		return nil
	}
	type dangerPoint struct {
		x, z   float64
		radius float64
	}
	dangerPoints := make([]dangerPoint, 0, len(w.combat.monsters)*2)
	for _, spawn := range w.combat.profile.Spawns {
		rules, ok := w.combat.profile.Monsters[spawn.Monster]
		radius := 7.5
		if ok {
			if rules.Boss != nil {
				radius = 12.5
			} else if rules.Stats.AggroRadiusM+4.0 > radius {
				radius = rules.Stats.AggroRadiusM + 4.0
			}
		}
		dangerPoints = append(dangerPoints, dangerPoint{spawn.X, spawn.Z, radius})
		for _, roam := range spawn.RoamPoints {
			dangerPoints = append(dangerPoints, dangerPoint{roam[0], roam[1], radius})
		}
	}
	for _, monster := range w.combat.monsters {
		dangerPoints = append(dangerPoints, dangerPoint{monster.homeX, monster.homeZ, 7.5})
	}
	candidates := make([]navPoint, 0, 256)
	step := 4 // 2 m sampling of the 0.5 m navigation grid
	for iz := 0; iz < grid.rows; iz += step {
		for ix := 0; ix < grid.cols; ix += step {
			point := grid.center(ix, iz)
			if !w.combat.nav.canStand(point.x, point.z, nil) {
				continue
			}
			if cfg.ForbidSafeZone && w.combat.nav.inSafeZone(point.x, point.z) {
				continue
			}
			if w.inNoTeleportZone(point.x, point.z, travelModeRandom) {
				continue
			}
			nearMonster := false
			for _, danger := range dangerPoints {
				if math.Hypot(point.x-danger.x, point.z-danger.z) < danger.radius {
					nearMonster = true
					break
				}
			}
			if nearMonster {
				continue
			}
			candidates = append(candidates, point)
		}
	}
	w.landings = candidates
	w.landingForbidSafe = cfg.ForbidSafeZone
	w.landingBuilt = true
	return candidates
}

func randomIndex(n int) int {
	if n <= 1 {
		return 0
	}
	value, err := crand.Int(crand.Reader, big.NewInt(int64(n)))
	if err != nil {
		return int(time.Now().UnixNano() % int64(n))
	}
	return int(value.Int64())
}

func (w *instance) applyTravel(p *player, f *fighter, mode, waypointID string) {
	plan, reason := w.checkTravel(p, f, mode, waypointID, false)
	if reason != "" {
		w.combat.emitDenied(p, reason)
		return
	}
	w.executeTravelPlan(p, f, plan, false)
}

func (w *instance) executeTravelPlan(p *player, f *fighter, plan travelPlan, viaItem bool) {
	if w.combat == nil || w.growth == nil || p == nil || f == nil {
		return
	}
	progress := w.growth.ensureProgress(p)
	now := w.currentTime()
	if !viaItem {
		if plan.ItemCost != "" && plan.ItemCount > 0 {
			if !w.growth.consumeItemStock(progress, plan.ItemCost, plan.ItemCount) {
				w.combat.emitDenied(p, "missing_item")
				return
			}
		} else if plan.GoldCost > 0 {
			if w.growth.currency(progress, "gold") < plan.GoldCost {
				w.combat.emitDenied(p, "travel_cost")
				return
			}
			w.growth.adjustCurrency(progress, "gold", -plan.GoldCost)
		}
	}
	progress.travelReadyAt = now.UnixMilli() + int64(plan.CooldownTicks)*tickPeriod.Milliseconds()
	p.dx, p.dz = 0, 0
	p.lastInputAt = time.Time{}
	f.attackHeld, f.attackPending = false, false
	w.clearNavSilent(p)
	if p.autoHunt {
		w.stopAuto(p, "manual")
	}
	f.version++
	event := combatEvent{
		Kind: eventTravel, Source: p.ID, Reason: plan.Mode, Waypoint: plan.WaypointID,
		X: plan.X, Z: plan.Z, Gold: plan.GoldCost, Item: plan.ItemCost, Count: plan.ItemCount,
	}
	if !plan.SameMap {
		targetIndex, code := w.hub.reserveTransfer(p.hubKey, w.hubIndex(), plan.TargetMap, time.Now())
		target := w.hub.endpointAt(targetIndex)
		if code == "" && (target == nil || !finitePoint(plan.X, plan.Z) ||
			math.Abs(plan.X) >= target.layout.Bounds[0]/2 || math.Abs(plan.Z) >= target.layout.Bounds[1]/2) {
			w.hub.releaseTransfer(p.hubKey)
			code = "portal_unavailable"
		}
		if code != "" {
			w.refundTravelCost(p, progress, plan, viaItem)
			progress.travelReadyAt = 0
			w.combat.emitDenied(p, code)
			return
		}
		portalLabel := plan.WaypointID
		if portalLabel == "" {
			portalLabel = "travel." + plan.Mode
		}
		p.transferring = &portalTransfer{
			SettlementID: crand.Text(), PortalID: portalLabel, TargetMapID: plan.TargetMap,
			X: plan.X, Z: plan.Z, Mode: plan.Mode, WaypointID: plan.WaypointID,
		}
		w.combat.emitEvent(event)
		return
	}
	p.X, p.Z = plan.X, plan.Z
	w.combat.emitEvent(event)
	w.pendingAudits = append(w.pendingAudits, settlementAudit{
		SettlementID: crand.Text(), Kind: "travel", SubjectID: p.ID, TargetID: plan.TargetMap,
		Detail: map[string]any{
			"mode": plan.Mode, "waypoint": plan.WaypointID, "map": w.mapID,
			"x": plan.X, "z": plan.Z, "gold": plan.GoldCost, "item": plan.ItemCost,
			"item_count": plan.ItemCount, "from_map": w.mapID, "tick": w.tick,
		},
	})
}

func (w *instance) refundTravelCost(p *player, progress *progressState, plan travelPlan, viaItem bool) {
	if viaItem || w.growth == nil {
		return
	}
	if plan.ItemCost != "" && plan.ItemCount > 0 {
		if w.growth.addToBag(progress, plan.ItemCost, "", plan.ItemCount, false) {
			return
		}
	}
	if plan.GoldCost > 0 {
		w.growth.adjustCurrency(progress, "gold", plan.GoldCost)
	}
}

// serveWayfinder handles the city travel NPC: a one-time travel kit of scrolls
// so players can try item-driven travel without changing starter bags.
func (w *instance) serveWayfinder(p *player, f *fighter, npc npcRules) {
	if w.combat == nil || w.growth == nil || p == nil || f == nil {
		return
	}
	progress := w.growth.ensureProgress(p)
	if progress.travelKitClaimed {
		w.combat.emitEvent(combatEvent{
			Kind: eventTalk, Source: p.ID, Target: npc.ID, Reason: "wayfarer_done", X: p.X, Z: p.Z,
		})
		return
	}
	if !w.growth.canFit(progress, "item.return_scroll", wayfarerKitReturn) ||
		!w.growth.canFit(progress, "item.random_scroll", wayfarerKitRandom) {
		w.combat.emitDenied(p, "bag_full")
		return
	}
	if !w.growth.addToBag(progress, "item.return_scroll", "", wayfarerKitReturn, true) ||
		!w.growth.addToBag(progress, "item.random_scroll", "", wayfarerKitRandom, true) {
		w.combat.emitDenied(p, "bag_full")
		return
	}
	progress.travelKitClaimed = true
	f.version++
	w.combat.emitEvent(combatEvent{
		Kind: eventTalk, Source: p.ID, Target: npc.ID, Reason: "wayfarer",
		Items: []string{"item.return_scroll", "item.return_scroll", "item.random_scroll", "item.random_scroll"},
		X: p.X, Z: p.Z,
	})
}

