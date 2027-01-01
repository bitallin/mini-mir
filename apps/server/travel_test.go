package main

import (
	"encoding/json"
	"fmt"
	"math"
	"os"
	"strings"
	"testing"
	"time"
)

const testTravelBundle = "../../build/server-content/maps.json"

func travelDefaultMaps() []string {
	return []string{
		"map.embermoon_city", "map.embermoon_wilds", "map.bonecrypt_1", "map.bonecrypt_2", "map.bonecrypt_3", "map.bonecrypt_4",
		"map.crown_sanctum", "map.frostfall_outpost",
	}
}

func travelAllMaps() []string {
	return []string{
		"map.embermoon_city", "map.embermoon_wilds", "map.bonecrypt_1", "map.bonecrypt_2", "map.bonecrypt_3", "map.bonecrypt_4",
		"map.drowned_mire_1", "map.drowned_mire_2", "map.drowned_mire_3", "map.drowned_mire_4", "map.cinder_forge_1",
		"map.cinder_forge_2", "map.cinder_forge_3", "map.cinder_forge_4", "map.frostcrow_keep_1", "map.frostcrow_keep_2",
		"map.frostcrow_keep_3", "map.frostcrow_keep_4", "map.abyssal_moonwell_1", "map.abyssal_moonwell_2", "map.abyssal_moonwell_3",
		"map.abyssal_moonwell_4", "map.crown_sanctum", "map.nightfall_ashroad", "map.frostfall_outpost",
		"map.phase0_fixture",
	}
}

func travelLoadConfigs(t *testing.T, mapIDs ...string) map[string]worldConfig {
	t.Helper()
	if _, err := os.Stat(testTravelBundle); err != nil {
		t.Skipf("compiled server content unavailable: %v", err)
	}
	if len(mapIDs) == 0 {
		mapIDs = travelDefaultMaps()
	}
	configs, err := loadWorldConfigs(testTravelBundle, mapIDs)
	if err != nil {
		t.Fatalf("load travel content: %v", err)
	}
	return configs
}

type travelHarness struct {
	t       *testing.T
	w       *instance
	peer    *peer
	token   string
	now     time.Time
	configs map[string]worldConfig
}

func newTravelHarness(t *testing.T, configs map[string]worldConfig, mapID string) *travelHarness {
	t.Helper()
	config, ok := configs[mapID]
	if !ok {
		t.Fatalf("missing config for %s", mapID)
	}
	w := newInstance(config.Layout)
	peer := newTestPeer(t)
	now := time.Date(2026, 12, 25, 12, 0, 0, 0, time.UTC)
	joined, code := w.attachWithCreation(peer, "tok", true, now)
	if code != "" {
		t.Fatalf("attach failed: %s", code)
	}
	h := &travelHarness{t: t, w: w, peer: peer, token: joined.ResumeToken, now: now, configs: configs}
	// Starter supplies for travel tests.
	w.growth.ensureProgress(h.player())
	return h
}

func (h *travelHarness) player() *player {
	h.t.Helper()
	p := h.w.players[h.token]
	if p == nil {
		h.t.Fatal("missing player")
	}
	return p
}

func (h *travelHarness) fighter() *fighter {
	return h.w.combat.ensureFighter(h.player())
}

func (h *travelHarness) step(ticks int) {
	for i := 0; i < ticks; i++ {
		h.now = h.now.Add(tickPeriod)
		h.w.step(h.now)
	}
}

func (h *travelHarness) drainSnapshot() snapshot {
	var latest snapshot
	for {
		select {
		case next := <-h.peer.state:
			latest = next
		default:
			return latest
		}
	}
}

func (h *travelHarness) giveGold(amount int) {
	progress := h.w.growth.ensureProgress(h.player())
	h.w.growth.adjustCurrency(progress, "gold", amount)
}

func (h *travelHarness) travelHub(mapIDs ...string) (*realmHub, *worldEndpoint) {
	h.t.Helper()
	endpoints := make([]*worldEndpoint, 0, len(mapIDs))
	for slot, mapID := range mapIDs {
		endpoints = append(endpoints, &worldEndpoint{slot: slot, mapID: mapID, layout: h.configs[mapID].Layout})
	}
	hub := newRealmHub(endpoints)
	h.w.hub = hub
	h.w.writes = make(chan checkpoint, 16)
	p := h.player()
	p.ticketMode = true
	if p.hubKey == "" {
		p.hubKey = p.ID
	}
	var source *worldEndpoint
	for _, endpoint := range endpoints {
		if endpoint.mapID == h.w.mapID {
			source = endpoint
			break
		}
	}
	if source == nil {
		h.t.Fatalf("hub lacks current map %s", h.w.mapID)
	}
	h.w.endpoint = source
	hub.playerAdded(source.index, p.hubKey)
	return hub, source
}

func travelEventReason(events []combatEvent, kind string) string {
	for i := len(events) - 1; i >= 0; i-- {
		if events[i].Kind == kind {
			return events[i].Reason
		}
	}
	return ""
}

func travelEvent(events []combatEvent, kind string) (combatEvent, bool) {
	for i := len(events) - 1; i >= 0; i-- {
		if events[i].Kind == kind {
			return events[i], true
		}
	}
	return combatEvent{}, false
}

func TestRealAtlasContentLoadsForAllHostedMaps(t *testing.T) {
	if _, err := os.Stat(testTravelBundle); err != nil {
		t.Skipf("compiled server content unavailable: %v", err)
	}
	all := []string{
		"map.embermoon_city", "map.embermoon_wilds", "map.bonecrypt_1", "map.bonecrypt_2", "map.bonecrypt_3", "map.bonecrypt_4",
		"map.drowned_mire_1", "map.drowned_mire_2", "map.drowned_mire_3", "map.drowned_mire_4", "map.cinder_forge_1",
		"map.cinder_forge_2", "map.cinder_forge_3", "map.cinder_forge_4", "map.frostcrow_keep_1", "map.frostcrow_keep_2",
		"map.frostcrow_keep_3", "map.frostcrow_keep_4", "map.abyssal_moonwell_1", "map.abyssal_moonwell_2", "map.abyssal_moonwell_3",
		"map.abyssal_moonwell_4", "map.crown_sanctum", "map.nightfall_ashroad", "map.frostfall_outpost",
	}
	configs, err := loadWorldConfigs(testTravelBundle, all)
	if err != nil {
		t.Fatalf("real atlas content failed validation: %v", err)
	}
	for _, mapID := range all {
		layout := configs[mapID].Layout
		if layout.Atlas == nil {
			t.Fatalf("%s did not receive the compiled atlas", mapID)
		}
		if layout.Atlas.Travel.Modes.Direct.Gold != 20 || layout.Atlas.Travel.Modes.Direct.CrossContinentGold != 45 {
			t.Fatalf("%s direct travel costs mismatch: %+v", mapID, layout.Atlas.Travel.Modes.Direct)
		}
	}
	atlas := configs["map.embermoon_city"].Layout.Atlas
	if atlas.Maps["map.frostfall_outpost"].Category != "outpost" ||
		atlas.Maps["map.embermoon_city"].Category != "city" ||
		atlas.Maps["map.frostfall_outpost"].RecommendedLevel[0] != 5 ||
		atlas.Maps["map.crown_sanctum"].Regions[0].Forbid == nil {
		t.Fatalf("unexpected atlas metadata: %+v", atlas.Maps)
	}
	if !forbidCoversAllModes(atlas.Maps["map.crown_sanctum"].Regions[0].Forbid) {
		t.Fatalf("boss arena forbid rules mismatch: %v", atlas.Maps["map.crown_sanctum"].Regions[0].Forbid)
	}
}

func forbidCoversAllModes(list []string) bool {
	if len(list) != 3 {
		return false
	}
	for _, mode := range []string{travelModeDirect, travelModeTown, travelModeRandom} {
		if !containsString(list, mode) {
			return false
		}
	}
	return true
}

func TestValidateAtlasRulesRejectsBadContent(t *testing.T) {
	configs := travelLoadConfigs(t, travelAllMaps()...)
	base := configs["map.embermoon_city"].Layout.Atlas
	layouts := map[string]mapLayout{}
	for _, mapID := range travelAllMaps() {
		layouts[mapID] = configs[mapID].Layout
	}
	clone := func() *atlasRules {
		copied := *base
		copied.Maps = make(map[string]mapAtlasRules, len(base.Maps))
		for id, meta := range base.Maps {
			copied.Maps[id] = meta
		}
		return &copied
	}
	if err := validateAtlasRules(base, layouts, nil); err != nil {
		t.Fatalf("baseline atlas rejected: %v", err)
	}
	cases := map[string]func(*atlasRules){
		"unknown continent": func(a *atlasRules) {
			meta := a.Maps["map.embermoon_city"]
			meta.Continent = "continent.ghost"
			a.Maps["map.embermoon_city"] = meta
		},
		"bad category": func(a *atlasRules) {
			meta := a.Maps["map.embermoon_wilds"]
			meta.Category = "city"
			a.Maps["map.embermoon_wilds"] = meta
		},
		"missing region": func(a *atlasRules) {
			meta := a.Maps["map.embermoon_wilds"]
			meta.Regions = nil
			a.Maps["map.embermoon_wilds"] = meta
		},
		"region out of bounds": func(a *atlasRules) {
			meta := a.Maps["map.embermoon_city"]
			regions := append([]regionRules(nil), meta.Regions...)
			regions[0].PolygonXZ = [][2]float64{{-200, -200}, {0, 0}, {10, 10}}
			meta.Regions = regions
			a.Maps["map.embermoon_city"] = meta
		},
		"bad recommended level": func(a *atlasRules) {
			meta := a.Maps["map.embermoon_wilds"]
			meta.RecommendedLevel = [2]int{10, 5}
			a.Maps["map.embermoon_wilds"] = meta
		},
		"travel no cost": func(a *atlasRules) {
			a.Travel.Modes.Town.Gold = 0
			a.Travel.Modes.Town.Item = ""
		},
		"travel item count without item": func(a *atlasRules) {
			a.Travel.Modes.Random.Item = ""
		},
		"random category": func(a *atlasRules) {
			a.Travel.Modes.Random.AllowCategories = []string{"nowhere"}
		},
		"cross continent cheaper": func(a *atlasRules) {
			a.Travel.Modes.Direct.CrossContinentGold = 5
		},
		"forbid mode": func(a *atlasRules) {
			meta := a.Maps["map.crown_sanctum"]
			meta.Forbid = []string{"fly"}
			a.Maps["map.crown_sanctum"] = meta
		},
	}
	for label, mutate := range cases {
		t.Run(label, func(t *testing.T) {
			atlas := clone()
			mutate(atlas)
			if err := validateAtlasRules(atlas, layouts, nil); err == nil {
				t.Fatalf("invalid atlas was accepted for %s", label)
			}
		})
	}
}

func TestTownBindAndSnapshotWithoutWaypoints(t *testing.T) {
	configs := travelLoadConfigs(t)
	city := newTravelHarness(t, configs, "map.embermoon_city")
	city.step(2)
	progress := city.w.growth.ensureProgress(city.player())
	if progress.townBind != "map.embermoon_city" {
		t.Fatalf("town bind not recorded: %q", progress.townBind)
	}
	snap := city.drainSnapshot()
	if snap.Combat == nil || len(snap.Combat.Players) != 1 {
		t.Fatalf("snapshot lacks self combat state: %+v", snap.Combat)
	}
	growth := snap.Combat.Players[0].Growth
	if growth == nil || growth.TownBind != "map.embermoon_city" {
		t.Fatalf("snapshot growth lacks town bind: %+v", growth)
	}
	encoded, err := json.Marshal(growth)
	if err != nil {
		t.Fatalf("marshal growth: %v", err)
	}
	if strings.Contains(string(encoded), "waypoint") {
		t.Fatalf("snapshot growth still exposes waypoint state: %s", encoded)
	}

	wilds := newTravelHarness(t, configs, "map.embermoon_wilds")
	wilds.step(2)
	wildProgress := wilds.w.growth.ensureProgress(wilds.player())
	if wildProgress.townBind != "" {
		t.Fatalf("wild map should not bind town: %q", wildProgress.townBind)
	}
}

func TestTravelCostsItemsAndCooldown(t *testing.T) {
	configs := travelLoadConfigs(t)
	city := newTravelHarness(t, configs, "map.embermoon_city")
	city.step(1)
	p := city.player()
	f := city.fighter()
	progress := city.w.growth.ensureProgress(p)
	if stock := city.w.growth.itemStock(progress, "item.return_scroll"); stock != 5 {
		t.Fatalf("starter return stones mismatch: %d", stock)
	}
	if !city.w.growth.consumeItems(progress, "item.return_scroll", 5) {
		t.Fatal("could not clear starter return stones")
	}
	city.giveGold(100)

	city.w.applyTravel(p, f, travelModeTown, "")
	if got := city.w.growth.currency(progress, "gold"); got != 75 {
		t.Fatalf("town return gold cost mismatch: %d", got)
	}
	if progress.travelReadyAt <= city.now.UnixMilli() {
		t.Fatal("travel cooldown was not set")
	}
	if math.Hypot(p.X-configs["map.embermoon_city"].Layout.Spawn[0], p.Z-configs["map.embermoon_city"].Layout.Spawn[1]) > 0.01 {
		t.Fatalf("town return did not land on the city spawn: %v %v", p.X, p.Z)
	}
	// Immediate repeat is rejected by the shared cooldown.
	start := len(city.w.combat.events)
	city.w.applyTravel(p, f, travelModeTown, "")
	if reason := lastDeniedReason(city.w.combat.events[start:]); reason != "travel_cooldown" {
		t.Fatalf("expected travel_cooldown, got %q", reason)
	}
	snapReady := city.w.travelCooldownTicks(p, city.now)
	if snapReady <= 0 || snapReady > 600 {
		t.Fatalf("snapshot cooldown ticks out of range: %d", snapReady)
	}
	// After the cooldown expires a scroll is consumed before gold.
	city.step(600)
	if cd := city.w.travelCooldownTicks(p, city.now); cd != 0 {
		t.Fatalf("cooldown did not expire: %d", cd)
	}
	if !city.w.growth.addToBag(progress, "item.return_scroll", "", 1, false) {
		t.Fatal("could not add return scroll")
	}
	beforeGold := city.w.growth.currency(progress, "gold")
	start = len(city.w.combat.events)
	city.w.applyTravel(p, f, travelModeTown, "")
	if got := city.w.growth.currency(progress, "gold"); got != beforeGold {
		t.Fatalf("scroll travel charged gold: %d -> %d", beforeGold, got)
	}
	if stock := city.w.growth.itemStock(progress, "item.return_scroll"); stock != 0 {
		t.Fatalf("return scroll was not consumed: %d", stock)
	}
	ev, ok := travelEvent(city.w.combat.events[start:], eventTravel)
	if !ok || ev.Reason != travelModeTown || ev.Item != "item.return_scroll" || ev.Count != 1 {
		t.Fatalf("unexpected travel event: %+v", ev)
	}
	// Insufficient gold is rejected without moving or cooling down.
	city.step(600)
	city.w.growth.adjustCurrency(progress, "gold", -city.w.growth.currency(progress, "gold"))
	start = len(city.w.combat.events)
	city.w.applyTravel(p, f, travelModeTown, "")
	if reason := lastDeniedReason(city.w.combat.events[start:]); reason != "travel_cost" {
		t.Fatalf("expected travel_cost, got %q", reason)
	}
	if progress.travelReadyAt > city.now.UnixMilli() {
		t.Fatal("denied travel still started a cooldown")
	}
}

func TestRandomTravelRulesLandingAndScrollItem(t *testing.T) {
	configs := travelLoadConfigs(t)
	wilds := newTravelHarness(t, configs, "map.embermoon_wilds")
	wilds.step(2)
	p := wilds.player()
	f := wilds.fighter()
	progress := wilds.w.growth.ensureProgress(p)
	if stock := wilds.w.growth.itemStock(progress, "item.random_scroll"); stock != 5 {
		t.Fatalf("starter random stones mismatch: %d", stock)
	}
	if !wilds.w.growth.consumeItems(progress, "item.random_scroll", 5) {
		t.Fatal("could not clear starter random stones")
	}

	// Safe zone camp rejects random teleport.
	start := len(wilds.w.combat.events)
	wilds.w.applyTravel(p, f, travelModeRandom, "")
	if reason := lastDeniedReason(wilds.w.combat.events[start:]); reason != "forbid_safe_zone" {
		t.Fatalf("expected forbid_safe_zone in camp, got %q", reason)
	}
	// Move into the wild and use a random scroll item from the bag.
	p.X, p.Z = -24, -8
	wilds.step(1)
	if !wilds.w.combat.ensureFighter(p).alive || !wilds.w.combat.nav.canStand(p.X, p.Z, nil) {
		t.Fatal("wild test position is not valid")
	}
	if !wilds.w.growth.addToBag(progress, "item.random_scroll", "", 1, false) {
		t.Fatal("could not add random scroll")
	}
	var instanceID string
	for _, owned := range progress.bag {
		if owned.Item == "item.random_scroll" {
			instanceID = owned.ID
		}
	}
	start = len(wilds.w.combat.events)
	fromX, fromZ := p.X, p.Z
	wilds.w.growth.useItem(wilds.w, p, f, instanceID, "travelreq00000001")
	if progress.travelKitClaimed {
		t.Fatal("unexpected travel kit state")
	}
	if stock := wilds.w.growth.itemStock(progress, "item.random_scroll"); stock != 0 {
		t.Fatalf("random scroll was not consumed: %d", stock)
	}
	if _, ok := travelEvent(wilds.w.combat.events[start:], eventUse); !ok {
		t.Fatal("item use event missing")
	}
	travel, ok := travelEvent(wilds.w.combat.events[start:], eventTravel)
	if !ok || travel.Reason != travelModeRandom {
		t.Fatalf("random travel event missing: %+v", travel)
	}
	landingX, landingZ := p.X, p.Z
	if math.Hypot(landingX-fromX, landingZ-fromZ) < 18.0 {
		t.Fatalf("random landing too close to origin: %v,%v -> %v,%v", fromX, fromZ, landingX, landingZ)
	}
	if !wilds.w.combat.nav.canStand(landingX, landingZ, nil) || wilds.w.combat.nav.inSafeZone(landingX, landingZ) {
		t.Fatalf("random landing is not valid wild ground: %v,%v", landingX, landingZ)
	}
	if inNoTele := wilds.w.inNoTeleportZone(landingX, landingZ, travelModeRandom); inNoTele {
		t.Fatal("random landing fell inside a no-teleport region")
	}
	// Random landings must stay clear of monster packs and roaming bosses so
	// the player never appears inside aggro range of an ambush.
	profile := wilds.w.combat.profile
	checkSafeLanding := func(x, z float64) {
		for _, spawn := range profile.Spawns {
			rules := profile.Monsters[spawn.Monster]
			radius := rules.Stats.AggroRadiusM + 3.0
			if rules.Boss != nil {
				radius = 11.0
			}
			points := [][2]float64{{spawn.X, spawn.Z}}
			points = append(points, spawn.RoamPoints...)
			for _, point := range points {
				if math.Hypot(x-point[0], z-point[1]) < radius {
					t.Fatalf("random landing %v,%v too close to %s %v,%v (%.1f < %.1f)",
						x, z, spawn.ID, point[0], point[1], math.Hypot(x-point[0], z-point[1]), radius)
				}
			}
		}
	}
	checkSafeLanding(landingX, landingZ)
	// Replaying the same request only replays the confirmation.
	start = len(wilds.w.combat.events)
	wilds.w.growth.useItem(wilds.w, p, f, instanceID, "travelreq00000001")
	if p.X != landingX || p.Z != landingZ {
		t.Fatal("replayed use request teleported again")
	}
	ev, ok := travelEvent(wilds.w.combat.events[start:], eventUse)
	if !ok || ev.Reason != "duplicate" {
		t.Fatalf("expected duplicate replay, got %+v", ev)
	}

	for attempt := 0; attempt < 8; attempt++ {
		progress.travelReadyAt = 0
		p.X, p.Z = fromX, fromZ
		if !wilds.w.growth.addToBag(progress, "item.random_scroll", "", 1, false) {
			t.Fatal("could not restock random scroll")
		}
		stockInstance := ""
		for _, owned := range progress.bag {
			if owned.Item == "item.random_scroll" {
				stockInstance = owned.ID
			}
		}
		wilds.w.growth.useItem(wilds.w, p, f, stockInstance, fmt.Sprintf("travelreqr%08d", attempt+2))
		if math.Hypot(p.X-fromX, p.Z-fromZ) < 18.0 {
			t.Fatalf("repeat random landing too close: %v,%v -> %v,%v", fromX, fromZ, p.X, p.Z)
		}
		checkSafeLanding(p.X, p.Z)
	}

	// City maps forbid random teleport entirely.
	city := newTravelHarness(t, configs, "map.embermoon_city")
	city.step(1)
	start = len(city.w.combat.events)
	city.w.applyTravel(city.player(), city.fighter(), travelModeRandom, "")
	if reason := lastDeniedReason(city.w.combat.events[start:]); reason != "mode_forbidden" {
		t.Fatalf("expected mode_forbidden in city, got %q", reason)
	}

	// Boss arenas are no-teleport zones for every mode.
	sanctum := newTravelHarness(t, configs, "map.crown_sanctum")
	sanctum.step(1)
	sp := sanctum.player()
	sp.X, sp.Z = 18, -10
	sp.lastCombatAt = time.Time{}
	if !sanctum.w.inNoTeleportZone(18, -10, travelModeTown) {
		t.Fatal("boss arena is not a no-teleport zone")
	}
	start = len(sanctum.w.combat.events)
	sanctum.w.applyTravel(sp, sanctum.fighter(), travelModeTown, "")
	if reason := lastDeniedReason(sanctum.w.combat.events[start:]); reason != "no_teleport_zone" {
		t.Fatalf("expected no_teleport_zone in arena, got %q", reason)
	}
}

func TestTravelCombatLockAndDirectGates(t *testing.T) {
	configs := travelLoadConfigs(t)
	wilds := newTravelHarness(t, configs, "map.embermoon_wilds")
	wilds.step(2)
	p := wilds.player()
	f := wilds.fighter()
	progress := wilds.w.growth.ensureProgress(p)
	wilds.giveGold(200)

	// Unknown and hidden maps are rejected before any cost.
	start := len(wilds.w.combat.events)
	wilds.w.applyTravel(p, f, travelModeDirect, "map.ghost")
	if reason := lastDeniedReason(wilds.w.combat.events[start:]); reason != "unknown_map" {
		t.Fatalf("expected unknown_map, got %q", reason)
	}
	start = len(wilds.w.combat.events)
	wilds.w.applyTravel(p, f, travelModeDirect, "map.phase0_fixture")
	if reason := lastDeniedReason(wilds.w.combat.events[start:]); reason != "unknown_map" {
		t.Fatalf("expected hidden map to be unknown_map, got %q", reason)
	}
	// Destination recommended level gates direct travel.
	start = len(wilds.w.combat.events)
	wilds.w.applyTravel(p, f, travelModeDirect, "map.bonecrypt_1")
	if reason := lastDeniedReason(wilds.w.combat.events[start:]); reason != "level_too_low" {
		t.Fatalf("expected level_too_low, got %q", reason)
	}
	progress.level = 5
	// Combat lock blocks direct travel.
	p.X, p.Z = -52, 5
	wilds.step(1)
	p.lastCombatAt = wilds.now
	start = len(wilds.w.combat.events)
	wilds.w.applyTravel(p, f, travelModeDirect, "map.embermoon_city")
	if reason := lastDeniedReason(wilds.w.combat.events[start:]); reason != "in_combat" {
		t.Fatalf("expected in_combat, got %q", reason)
	}
	p.lastCombatAt = wilds.now.Add(-101 * tickPeriod)
	// Cross-map travel needs ticket mode and a hosted target map.
	wilds.w.hub = nil
	start = len(wilds.w.combat.events)
	wilds.w.applyTravel(p, f, travelModeDirect, "map.embermoon_city")
	if reason := lastDeniedReason(wilds.w.combat.events[start:]); reason != "portal_unavailable" {
		t.Fatalf("expected portal_unavailable without hub, got %q", reason)
	}
	wilds.travelHub("map.embermoon_wilds", "map.embermoon_city")
	beforeGold := wilds.w.growth.currency(progress, "gold")
	start = len(wilds.w.combat.events)
	wilds.w.applyTravel(p, f, travelModeDirect, "map.embermoon_city")
	if p.transferring == nil || p.transferring.TargetMapID != "map.embermoon_city" || p.transferring.Mode != travelModeDirect {
		t.Fatalf("direct travel did not start a transfer: %+v", p.transferring)
	}
	if got := wilds.w.growth.currency(progress, "gold"); got != beforeGold-20 {
		t.Fatalf("local direct cost mismatch: %d -> %d", beforeGold, got)
	}
	if ev, ok := travelEvent(wilds.w.combat.events[start:], eventTravel); !ok || ev.TargetMap != "map.embermoon_city" || ev.Reason != travelModeDirect {
		t.Fatalf("direct travel event missing: %+v", ev)
	}
	// The next checkpoint carries the transfer and its audit row.
	wilds.w.step(wilds.now.Add(tickPeriod))
	select {
	case point := <-wilds.w.writes:
		if point.transfer == nil || point.transfer.Mode != travelModeDirect || point.transfer.PortalID != "travel.direct" {
			t.Fatalf("checkpoint transfer lacks travel metadata: %+v", point.transfer)
		}
		foundAudit := false
		for _, audit := range point.audits {
			if audit.Kind == "transfer" && audit.TargetID == "map.embermoon_city" {
				if audit.Detail["mode"] != travelModeDirect {
					t.Fatalf("transfer audit lacks travel detail: %+v", audit.Detail)
				}
				if _, ok := audit.Detail["waypoint"]; ok {
					t.Fatalf("transfer audit still carries waypoint: %+v", audit.Detail)
				}
				foundAudit = true
			}
		}
		if !foundAudit {
			t.Fatalf("checkpoint lacks transfer audit: %+v", point.audits)
		}
	default:
		t.Fatal("transfer checkpoint was not queued")
	}
}

func TestDirectTravelUsesTargetSpawnAndCrossContinentCost(t *testing.T) {
	configs := travelLoadConfigs(t)
	wilds := newTravelHarness(t, configs, "map.embermoon_wilds")
	wilds.step(2)
	p := wilds.player()
	f := wilds.fighter()
	progress := wilds.w.growth.ensureProgress(p)
	progress.level = 5
	wilds.giveGold(100)
	// Same-map direct travel lands on the map spawn.
	wilds.w.applyTravel(p, f, travelModeDirect, "map.embermoon_wilds")
	spawn := configs["map.embermoon_wilds"].Layout.Spawn
	if math.Hypot(p.X-spawn[0], p.Z-spawn[1]) > 0.01 {
		t.Fatalf("same-map direct travel did not land on spawn: %v,%v", p.X, p.Z)
	}
	if got := wilds.w.growth.currency(progress, "gold"); got != 80 {
		t.Fatalf("same-map direct cost mismatch: %d", got)
	}
	if ev, ok := travelEvent(wilds.w.combat.events, eventTravel); !ok || ev.Gold != 20 || ev.TargetMap != "map.embermoon_wilds" {
		t.Fatalf("same-map direct event mismatch: %+v", ev)
	}
	wilds.step(200)
	// Cross-continent direct travel charges the cross-continent price.
	wilds.travelHub("map.embermoon_wilds", "map.frostfall_outpost")
	wilds.w.applyTravel(p, f, travelModeDirect, "map.frostfall_outpost")
	if p.transferring == nil || p.transferring.TargetMapID != "map.frostfall_outpost" {
		t.Fatalf("cross-continent direct travel did not start transfer: %+v", p.transferring)
	}
	if got := wilds.w.growth.currency(progress, "gold"); got != 35 {
		t.Fatalf("cross-continent direct cost mismatch: %d", got)
	}
}

func TestWayfinderKitAndScrollUse(t *testing.T) {
	configs := travelLoadConfigs(t)
	city := newTravelHarness(t, configs, "map.embermoon_city")
	city.step(1)
	p := city.player()
	p.X, p.Z = -6, 8.5
	progress := city.w.growth.ensureProgress(p)
	starterReturn := city.w.growth.itemStock(progress, "item.return_scroll")
	starterRandom := city.w.growth.itemStock(progress, "item.random_scroll")
	if starterReturn != 5 || starterRandom != 5 || !progress.starterConsumablesGranted {
		t.Fatalf("starter travel stones mismatch: return=%d random=%d granted=%v",
			starterReturn, starterRandom, progress.starterConsumablesGranted)
	}
	start := len(city.w.combat.events)
	city.w.quests.interact(city.w, p, "npc.wayfinder")
	if !progress.travelKitClaimed {
		t.Fatal("wayfinder did not record the claimed kit")
	}
	if got := city.w.growth.itemStock(progress, "item.return_scroll"); got != starterReturn+wayfarerKitReturn {
		t.Fatalf("return scroll kit count mismatch: %d", got)
	}
	if got := city.w.growth.itemStock(progress, "item.random_scroll"); got != starterRandom+wayfarerKitRandom {
		t.Fatalf("random scroll kit count mismatch: %d", got)
	}
	ev, ok := travelEvent(city.w.combat.events[start:], eventTalk)
	if !ok || ev.Reason != "wayfarer" || len(ev.Items) != 4 {
		t.Fatalf("unexpected wayfinder talk event: %+v", ev)
	}
	start = len(city.w.combat.events)
	city.w.quests.interact(city.w, p, "npc.wayfinder")
	if ev, ok = travelEvent(city.w.combat.events[start:], eventTalk); !ok || ev.Reason != "wayfarer_done" {
		t.Fatalf("second wayfinder interaction should be done: %+v", ev)
	}
	if got := city.w.growth.itemStock(progress, "item.return_scroll"); got != starterReturn+wayfarerKitReturn {
		t.Fatalf("second interaction granted more scrolls: %d", got)
	}
	// Using a return scroll while its cooldown is active fails without consuming it.
	progress.travelReadyAt = city.now.UnixMilli() + 5000
	var instanceID string
	for _, owned := range progress.bag {
		if owned.Item == "item.return_scroll" {
			instanceID = owned.ID
			break
		}
	}
	city.w.growth.useItem(city.w, p, city.fighter(), instanceID, "returnreq0000001")
	if got := city.w.growth.itemStock(progress, "item.return_scroll"); got != starterReturn+wayfarerKitReturn {
		t.Fatalf("denied scroll use consumed an item: %d", got)
	}
	if reason := lastDeniedReason(city.w.combat.events); reason != "travel_cooldown" {
		t.Fatalf("expected travel_cooldown for scroll use, got %q", reason)
	}
	progress.travelReadyAt = 0
	city.w.growth.useItem(city.w, p, city.fighter(), instanceID, "returnreq0000002")
	if got := city.w.growth.itemStock(progress, "item.return_scroll"); got != starterReturn+wayfarerKitReturn-1 {
		t.Fatalf("accepted scroll use did not consume one: %d", got)
	}
}

func TestStarterTravelStonesUseDirectlyWithoutPortals(t *testing.T) {
	configs := travelLoadConfigs(t)
	wilds := newTravelHarness(t, configs, "map.embermoon_wilds")
	wilds.step(1)
	p := wilds.player()
	f := wilds.fighter()
	progress := wilds.w.growth.ensureProgress(p)
	if got := wilds.w.growth.itemStock(progress, "item.return_scroll"); got != 5 {
		t.Fatalf("starter return stones mismatch: %d", got)
	}
	if got := wilds.w.growth.itemStock(progress, "item.random_scroll"); got != 5 {
		t.Fatalf("starter random stones mismatch: %d", got)
	}
	if !progress.starterConsumablesGranted {
		t.Fatal("starter consumables marker was not recorded")
	}
	wilds.travelHub("map.embermoon_wilds", "map.embermoon_city")

	// Using a random stone outside the safe camp teleports within the wilds
	// without any portal or gold cost.
	p.X, p.Z = -24, -8
	wilds.step(1)
	fromX, fromZ := p.X, p.Z
	randomInstance := ""
	returnInstance := ""
	for _, owned := range progress.bag {
		switch owned.Item {
		case "item.random_scroll":
			randomInstance = owned.ID
		case "item.return_scroll":
			returnInstance = owned.ID
		}
	}
	if randomInstance == "" || returnInstance == "" {
		t.Fatal("starter travel stones missing from the bag")
	}
	start := len(wilds.w.combat.events)
	wilds.w.growth.useItem(wilds.w, p, f, randomInstance, "starterrandom001")
	if math.Hypot(p.X-fromX, p.Z-fromZ) < 18.0 {
		t.Fatalf("random stone did not teleport far enough: %v,%v -> %v,%v", fromX, fromZ, p.X, p.Z)
	}
	if got := wilds.w.growth.itemStock(progress, "item.random_scroll"); got != 4 {
		t.Fatalf("random stone was not consumed by direct use: %d", got)
	}
	if ev, ok := travelEvent(wilds.w.combat.events[start:], eventTravel); !ok || ev.Reason != travelModeRandom || ev.Gold != 0 {
		t.Fatalf("random stone direct travel event mismatch: %+v", ev)
	}

	// Using a return stone starts an item-driven transfer to the bound town.
	progress.travelReadyAt = 0
	start = len(wilds.w.combat.events)
	wilds.w.growth.useItem(wilds.w, p, f, returnInstance, "starterreturn001")
	if p.transferring == nil || p.transferring.TargetMapID != "map.embermoon_city" ||
		p.transferring.Mode != travelModeTown {
		t.Fatalf("return stone did not start a direct town transfer: %+v", p.transferring)
	}
	if got := wilds.w.growth.itemStock(progress, "item.return_scroll"); got != 4 {
		t.Fatalf("return stone was not consumed by direct use: %d", got)
	}
	if ev, ok := travelEvent(wilds.w.combat.events[start:], eventTravel); !ok || ev.Reason != travelModeTown || ev.Gold != 0 {
		t.Fatalf("return stone direct travel event mismatch: %+v", ev)
	}
}

func TestLegacySaveReceivesStarterTravelStonesOnce(t *testing.T) {
	configs := travelLoadConfigs(t)
	source := newTravelHarness(t, configs, "map.embermoon_city")
	source.step(1)
	saved := source.w.growth.exportProgress(source.player())
	legacyBag := make([]ownedItem, 0, 1)
	for _, owned := range saved.Bag {
		if owned.Item != "item.return_scroll" && owned.Item != "item.random_scroll" {
			legacyBag = append(legacyBag, owned)
		}
	}
	saved.Bag = legacyBag
	saved.StarterConsumablesGranted = false

	target := newTravelHarness(t, configs, "map.embermoon_city")
	target.step(1)
	progress := target.w.growth.ensureProgress(target.player())
	if !target.w.growth.consumeItems(progress, "item.return_scroll", 5) ||
		!target.w.growth.consumeItems(progress, "item.random_scroll", 5) {
		t.Fatal("could not reset target starter stones")
	}
	progress.starterConsumablesGranted = false
	if err := target.w.growth.restoreProgress(target.player(), saved); err != nil {
		t.Fatalf("legacy restore failed: %v", err)
	}
	back := target.w.growth.ensureProgress(target.player())
	if got := target.w.growth.itemStock(back, "item.return_scroll"); got != 5 {
		t.Fatalf("legacy save did not receive return stones: %d", got)
	}
	if got := target.w.growth.itemStock(back, "item.random_scroll"); got != 5 {
		t.Fatalf("legacy save did not receive random stones: %d", got)
	}
	if !back.starterConsumablesGranted {
		t.Fatal("legacy backfill did not persist the marker")
	}
	// A second restore of the same save does not double-grant.
	again := target.w.growth.exportProgress(target.player())
	if err := target.w.growth.restoreProgress(target.player(), again); err != nil {
		t.Fatalf("restore after backfill failed: %v", err)
	}
	reloaded := target.w.growth.ensureProgress(target.player())
	if got := target.w.growth.itemStock(reloaded, "item.return_scroll"); got != 5 {
		t.Fatalf("starter stones were granted twice: %d", got)
	}
}

func TestTravelStatePersistsAndRestoresStrictly(t *testing.T) {
	configs := travelLoadConfigs(t)
	city := newTravelHarness(t, configs, "map.embermoon_city")
	city.step(2)
	p := city.player()
	progress := city.w.growth.ensureProgress(p)
	progress.townBind = "map.frostfall_outpost"
	progress.travelReadyAt = city.now.UnixMilli() + 12345
	progress.travelKitClaimed = true
	saved := city.w.growth.exportProgress(p)
	if saved.TownBind != "map.frostfall_outpost" ||
		saved.TravelReadyAtMs != progress.travelReadyAt || !saved.TravelKitClaimed {
		t.Fatalf("exported travel state mismatch: %+v", saved)
	}
	restored := newTravelHarness(t, configs, "map.embermoon_city")
	target := restored.player()
	if err := restored.w.growth.restoreProgress(target, saved); err != nil {
		t.Fatalf("restore progress failed: %v", err)
	}
	back := restored.w.growth.ensureProgress(target)
	if back.townBind != "map.frostfall_outpost" || back.travelReadyAt != progress.travelReadyAt || !back.travelKitClaimed {
		t.Fatalf("restored travel state mismatch: %+v", back)
	}
	bad := []func(*playerProgressState){
		func(s *playerProgressState) { s.TownBind = "nowhere" },
		func(s *playerProgressState) { s.TravelReadyAtMs = -1 },
	}
	for index, mutate := range bad {
		copyState := *saved
		mutate(&copyState)
		if err := restoreTravelState(&progressState{}, &copyState); err == nil {
			t.Fatalf("invalid saved travel state %d was accepted", index)
		}
	}
	// Legacy saves carrying the removed waypoint list still deserialize safely.
	var legacy playerProgressState
	if err := json.Unmarshal([]byte(`{"level":5,"town_bind":"map.embermoon_city","waypoints":["waypoint.embermoon_city"]}`), &legacy); err != nil {
		t.Fatalf("legacy save failed to deserialize: %v", err)
	}
	if legacy.Level != 5 || legacy.TownBind != "map.embermoon_city" {
		t.Fatalf("legacy save fields mismatch: %+v", legacy)
	}
}
