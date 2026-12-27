package main

import (
	"math"
	"testing"
)

func (h *travelHarness) action(input actionInput) {
	h.t.Helper()
	if input.Seq == 0 {
		h.t.Fatal("action needs a sequence")
	}
	if input.Action == "" {
		h.t.Fatal("action needs a name")
	}
	h.w.applyAction(h.token, h.peer, input)
}

func (h *travelHarness) navigate(seq uint64, targetMap string, x, z float64) {
	h.t.Helper()
	h.action(actionInput{Seq: seq, Action: "navigate", TargetMap: targetMap, NavX: x, NavZ: z})
}

func (h *travelHarness) navMessages() []navPathMessage {
	var messages []navPathMessage
	for {
		select {
		case raw := <-h.peer.route:
			message, ok := raw.(navPathMessage)
			if !ok {
				h.t.Fatalf("unexpected route message: %T", raw)
			}
			messages = append(messages, message)
		default:
			return messages
		}
	}
}

// flushCheckpoints mimics the serve loop's persistence worker so unit tests
// can keep scheduling checkpoints; transfer checkpoints are returned instead
// of completing because completeTransfer ends the connection.
func (h *travelHarness) flushCheckpoints() []checkpoint {
	var transfers []checkpoint
	for {
		select {
		case point := <-h.w.writes:
			if point.transfer != nil {
				transfers = append(transfers, point)
				continue
			}
			player := h.w.players[point.token]
			revision := int64(1)
			if player != nil {
				revision = player.revision + 1
			}
			h.w.completeCheckpoint(checkpointResult{checkpoint: point, revision: revision})
		default:
			return transfers
		}
	}
}

func lastNavigate(events []combatEvent) (combatEvent, bool) {
	for i := len(events) - 1; i >= 0; i-- {
		if events[i].Kind == eventNavigate {
			return events[i], true
		}
	}
	return combatEvent{}, false
}

func TestSanctuaryExitsReachableFromSpawn(t *testing.T) {
	const city = "map.embermoon_city"
	configs := travelLoadConfigs(t, travelAllMaps()...)
	for _, portal := range configs[city].Layout.Portals {
		t.Run(portal.ID, func(t *testing.T) {
			h := newTravelHarness(t, configs, city)
			h.step(1)
			x, z := portal.PositionXZ[0], portal.PositionXZ[1]
			if h.w.combat.nav.inSafeZone(x, z) {
				t.Fatal("exit inside sanctuary")
			}
			h.navigate(1, "", x, z)
			p := h.player()
			for i := 0; p.nav != nil && i < 800; i++ {
				h.step(1)
			}
			if math.Hypot(p.X-x, p.Z-z) > portal.RadiusM {
				t.Fatalf("route stopped at %.2f,%.2f before reaching %v", p.X, p.Z, portal.PositionXZ)
			}
		})
	}
}

func TestCityCollisionMatchesVisibleTerrain(t *testing.T) {
	configs := travelLoadConfigs(t)
	h := newTravelHarness(t, configs, "map.embermoon_city")
	nav := h.w.combat.nav
	if nav == nil {
		t.Fatal("city navigation missing")
	}
	// Paved bridge decks are 7.16 m wide with rail walls at +/-3.11 m; the body
	// (radius 0.4 m) must be able to stand at the inlay line instead of an
	// invisible corridor edge.
	for _, point := range [][2]float64{{-59.5, 2.81}, {-57.26, 7.05}, {-66.45, 5.94}, {-65.68, 10.68}} {
		if !nav.canStand(point[0], point[1], nil) {
			t.Fatalf("bridge deck is not walkable at %v", point)
		}
	}
	for _, point := range [][2]float64{{-59.78, 2.28}, {-66.55, 5.35}} {
		if nav.canStand(point[0], point[1], nil) {
			t.Fatalf("bridge body should stop at the rail wall at %v", point)
		}
	}
	// Open island and outer-bank ground is walkable; the sunken river and
	// solid buildings are what block movement.
	for _, point := range [][2]float64{{6, 8}, {-13.77, -19.66}, {-78.4, -36.56}} {
		if !nav.canStand(point[0], point[1], nil) {
			t.Fatalf("open ground should be walkable at %v", point)
		}
	}
	for _, point := range [][2]float64{{-10.42, 59.09}, {31.88, 6.33}} {
		if nav.canStand(point[0], point[1], nil) {
			t.Fatalf("river or building should block movement at %v", point)
		}
	}
}

func TestNavigateSameMapPathArrivalAndInterrupts(t *testing.T) {
	configs := travelLoadConfigs(t)
	h := newTravelHarness(t, configs, "map.embermoon_city")
	h.step(1)
	p := h.player()
	f := h.fighter()
	goalX, goalZ := -14.0, 14.0
	if !h.w.combat.nav.canStand(goalX, goalZ, nil) {
		t.Fatal("city waypoint goal is not walkable")
	}

	h.navigate(1, "", goalX, goalZ)
	if p.nav == nil || p.nav.mode != "walk" || len(p.nav.path) == 0 {
		t.Fatal("same-map navigation did not start")
	}
	if ev, ok := lastNavigate(h.w.combat.events); !ok || ev.Reason != "started" {
		t.Fatalf("navigate start event missing: %+v", ev)
	}
	messages := h.navMessages()
	if len(messages) != 1 || messages[0].Reason != "start" || messages[0].MapID != "map.embermoon_city" ||
		messages[0].TargetMap != "map.embermoon_city" || len(messages[0].Path) == 0 {
		t.Fatalf("unexpected nav_path message: %+v", messages)
	}
	last := messages[0].Path[len(messages[0].Path)-1]
	if math.Hypot(last[0]-goalX, last[1]-goalZ) > 1.2 {
		t.Fatalf("nav path does not end near the goal: %v", last)
	}
	startSeq := messages[0].Seq

	h.step(2)
	snap := h.drainSnapshot()
	if snap.Combat == nil || len(snap.Combat.Players) != 1 || snap.Combat.Players[0].Nav == nil ||
		snap.Combat.Players[0].Nav.TargetMap != "map.embermoon_city" {
		t.Fatalf("snapshot does not expose active navigation: %+v", snap.Combat)
	}

	steps := 0
	for p.nav != nil && steps < 400 {
		h.step(1)
		steps++
	}
	if p.nav != nil {
		t.Fatal("navigation did not arrive in time")
	}
	if ev, ok := lastNavigate(h.w.combat.events); !ok || ev.Reason != "arrived" {
		t.Fatalf("arrive event missing: %+v", ev)
	}
	if distance := math.Hypot(p.X-goalX, p.Z-goalZ); distance > 0.9 {
		t.Fatalf("player stopped %.2f m from the goal", distance)
	}

	// Cancelling freezes the player where they stand.
	spawnX, spawnZ := h.w.layout.Spawn[0], h.w.layout.Spawn[1]
	h.navigate(2, "", spawnX, spawnZ)
	h.step(2)
	h.action(actionInput{Seq: 3, Action: "nav_cancel"})
	if p.nav != nil {
		t.Fatal("nav_cancel did not clear navigation")
	}
	if ev, ok := lastNavigate(h.w.combat.events); !ok || ev.Reason != "cancelled" {
		t.Fatalf("cancel event missing: %+v", ev)
	}
	stopX, stopZ := p.X, p.Z
	h.step(2)
	if math.Hypot(p.X-stopX, p.Z-stopZ) > 1e-9 {
		t.Fatal("player kept moving after cancel")
	}

	// Manual movement input interrupts navigation immediately.
	h.navigate(4, "", spawnX, spawnZ)
	h.step(1)
	h.w.applyInput(h.token, h.peer, 1, 1, 0, h.now)
	if p.nav != nil {
		t.Fatal("manual input did not clear navigation")
	}
	if ev, ok := lastNavigate(h.w.combat.events); !ok || ev.Reason != "manual" {
		t.Fatalf("manual interruption event missing: %+v", ev)
	}
	h.step(1)

	// Attack takes over from navigation; target selection does not.
	h.navigate(5, "", spawnX, spawnZ)
	h.step(1)
	h.action(actionInput{Seq: 6, Action: "target", Target: ""})
	if p.nav == nil {
		t.Fatal("target selection should not cancel navigation")
	}
	held := true
	h.action(actionInput{Seq: 7, Action: "attack", Held: held})
	if p.nav != nil {
		t.Fatal("attack did not take over navigation")
	}
	if ev, ok := lastNavigate(h.w.combat.events); !ok || ev.Reason != "manual" {
		t.Fatalf("attack takeover event missing: %+v", ev)
	}
	h.action(actionInput{Seq: 8, Action: "attack", Held: false})

	// Travel takes over from navigation as well.
	h.giveGold(100)
	h.navigate(9, "", spawnX, spawnZ)
	h.step(1)
	h.action(actionInput{Seq: 10, Action: "travel", Mode: travelModeTown})
	if p.nav != nil {
		t.Fatal("travel did not take over navigation")
	}
	if _, ok := travelEvent(h.w.combat.events, eventTravel); !ok {
		t.Fatal("travel takeover did not execute travel")
	}
	if startSeq == 0 || f == nil {
		t.Fatal("unexpected navigation state")
	}
}

func TestNavigateDenialsDeathRepathAndFail(t *testing.T) {
	configs := travelLoadConfigs(t)
	h := newTravelHarness(t, configs, "map.embermoon_city")
	h.step(1)
	p := h.player()
	f := h.fighter()

	h.navigate(1, "", 999, 999)
	if reason := lastDeniedReason(h.w.combat.events); reason != "unreachable" {
		t.Fatalf("expected unreachable for out-of-bounds goal, got %q", reason)
	}
	if p.nav != nil {
		t.Fatal("denied navigation left state behind")
	}
	h.navigate(2, "map.ghost", 0, 0)
	if reason := lastDeniedReason(h.w.combat.events); reason != "unreachable" {
		t.Fatalf("expected unreachable for unknown map, got %q", reason)
	}
	h.navigate(3, "map.embermoon_wilds", 0, 0)
	if reason := lastDeniedReason(h.w.combat.events); reason != "portal_unavailable" {
		t.Fatalf("expected portal_unavailable without hub, got %q", reason)
	}

	f.alive = false
	h.navigate(4, "", -14, 14)
	if reason := lastDeniedReason(h.w.combat.events); reason != "dead" {
		t.Fatalf("expected dead denial, got %q", reason)
	}
	f.alive = true

	// Blocked goals snap to the nearest walkable cell within two metres.
	if len(h.w.combat.nav.Blockers) == 0 {
		t.Fatal("city layout has no blocker to test snapping")
	}
	blocker := h.w.combat.nav.Blockers[0]
	path, ok := h.w.planNavPath(p.X, p.Z, blocker.CenterXZ[0], blocker.CenterXZ[1])
	if !ok || len(path) == 0 {
		t.Fatal("planNavPath did not snap a blocked goal")
	}
	end := path[len(path)-1]
	if !h.w.combat.nav.canStand(end.x, end.z, nil) {
		t.Fatalf("snapped goal is not walkable: %+v", end)
	}
	if math.Hypot(end.x-blocker.CenterXZ[0], end.z-blocker.CenterXZ[1]) > 2.6+blocker.RadiusM {
		t.Fatalf("snapped goal too far from blocker centre: %+v", end)
	}

	h.navigate(5, "", -14, 14)
	h.step(2)
	if p.nav == nil {
		t.Fatal("navigation unexpectedly stopped")
	}
	startSeq := h.navMessages()[0].Seq
	nav := p.nav
	if !h.w.repathNav(p, nav) || nav.repaths != 1 {
		t.Fatal("repath did not record a renewal")
	}
	repaths := h.navMessages()
	if len(repaths) != 1 || repaths[0].Reason != "repath" || repaths[0].Seq <= startSeq {
		t.Fatalf("repath did not send a fresh nav_path: %+v", repaths)
	}
	for i := 0; i < navMaxRepaths-1; i++ {
		if !h.w.repathNav(p, nav) {
			t.Fatalf("repath %d failed early", i+2)
		}
	}
	if nav.repaths != navMaxRepaths {
		t.Fatalf("repath count mismatch: %d", nav.repaths)
	}
	if h.w.repathNav(p, nav) {
		t.Fatal("repath succeeded past the retry limit")
	}

	// Death stops navigation on the next tick.
	p.X, p.Z = h.w.layout.Spawn[0], h.w.layout.Spawn[1]
	h.navigate(6, "", -14, 14)
	h.step(1)
	f.alive = false
	h.step(1)
	if p.nav != nil {
		t.Fatal("death left navigation active")
	}
	if ev, ok := lastNavigate(h.w.combat.events); !ok || ev.Reason != "dead" {
		t.Fatalf("death cancel event missing: %+v", ev)
	}
	f.alive = true

	// Exhausted repaths fail with both navigate and denied feedback.
	h.step(1)
	h.navigate(7, "", -14, 14)
	if p.nav == nil {
		t.Fatal("navigation did not restart")
	}
	h.w.failNav(p)
	if p.nav != nil {
		t.Fatal("failNav did not clear navigation")
	}
	if ev, ok := lastNavigate(h.w.combat.events); !ok || ev.Reason != "unreachable" {
		t.Fatalf("failNav navigate event missing: %+v", ev)
	}
	if reason := lastDeniedReason(h.w.combat.events); reason != "unreachable" {
		t.Fatalf("failNav denied reason mismatch: %q", reason)
	}
}

func findPortalByTarget(portals []portalRules, targetMap string) (portalRules, bool) {
	for _, portal := range portals {
		if portal.TargetMap == targetMap {
			return portal, true
		}
	}
	return portalRules{}, false
}

func TestCrossMapNavigationRouteAndPortalTrigger(t *testing.T) {
	configs := travelLoadConfigs(t, travelAllMaps()...)
	h := newTravelHarness(t, configs, "map.embermoon_wilds")
	h.step(1)
	p := h.player()

	// Without a hub every cross-map target is unavailable.
	h.navigate(1, "map.bonecrypt_2", 0, 0)
	if reason := lastDeniedReason(h.w.combat.events); reason != "portal_unavailable" {
		t.Fatalf("expected portal_unavailable without hub, got %q", reason)
	}
	h.travelHub(travelAllMaps()...)
	progress := h.w.growth.ensureProgress(p)
	progress.level = 1
	h.navigate(2, "map.bonecrypt_2", 0, 0)
	if reason := lastDeniedReason(h.w.combat.events); reason != "level_too_low" {
		t.Fatalf("expected level_too_low at level 1, got %q", reason)
	}
	if p.nav != nil {
		t.Fatal("level-gated navigation left state behind")
	}

	routes := h.w.hub.portalsByMap()
	firstHop, ok := findPortalByTarget(routes["map.embermoon_wilds"], "map.bonecrypt_1")
	if !ok {
		t.Fatal("wilds has no portal to bonecrypt_1")
	}
	secondHop, ok := findPortalByTarget(routes["map.bonecrypt_1"], "map.bonecrypt_2")
	if !ok {
		t.Fatal("bonecrypt_1 has no portal to bonecrypt_2")
	}

	route, code := h.w.planPortalRoute("map.bonecrypt_2", 4)
	if code != "" || len(route) != 2 {
		t.Fatalf("expected a two-hop route: %+v code=%q", route, code)
	}
	if route[0].Map != "map.embermoon_wilds" || route[0].Portal != firstHop.ID || route[0].TargetMap != "map.bonecrypt_1" ||
		route[1].Map != "map.bonecrypt_1" || route[1].Portal != secondHop.ID || route[1].TargetMap != "map.bonecrypt_2" {
		t.Fatalf("unexpected route hops: %+v", route)
	}
	if _, code := h.w.planPortalRoute("map.embermoon_city", 1); code != "" {
		t.Fatalf("direct city route failed: %q", code)
	}
	if _, code := h.w.planPortalRoute("map.ghost", 4); code != "portal_unavailable" {
		t.Fatalf("unhosted map was not rejected: %q", code)
	}

	progress.level = 4
	h.navigate(3, "map.bonecrypt_2", 0, 0)
	if p.nav == nil || p.nav.mode != "portal" || p.nav.portalID != firstHop.ID || len(p.nav.route) != 2 {
		t.Fatalf("cross-map navigation not armed: %+v", p.nav)
	}
	if ev, ok := lastNavigate(h.w.combat.events); !ok || ev.Reason != "started" {
		t.Fatalf("cross-map navigate start missing: %+v", ev)
	}
	messages := h.navMessages()
	if len(messages) != 1 || messages[0].Reason != "start" || messages[0].TargetMap != "map.bonecrypt_2" ||
		len(messages[0].Route) != 2 || messages[0].Route[0].Portal != firstHop.ID {
		t.Fatalf("unexpected cross-map nav_path: %+v", messages)
	}
	portalPoint := messages[0].Path[len(messages[0].Path)-1]
	if math.Hypot(portalPoint[0]-firstHop.PositionXZ[0], portalPoint[1]-firstHop.PositionXZ[1]) > 1.2 {
		t.Fatalf("cross-map path does not lead to the portal: %v vs %v", portalPoint, firstHop.PositionXZ)
	}
	h.step(2)
	snap := h.drainSnapshot()
	if snap.Combat == nil || len(snap.Combat.Players) != 1 || snap.Combat.Players[0].Nav == nil ||
		snap.Combat.Players[0].Nav.TargetMap != "map.bonecrypt_2" {
		t.Fatalf("snapshot lacks cross-map nav target: %+v", snap.Combat)
	}

	// Walk from just outside the portal radius and let navigation enter it.
	var startX, startZ float64
	found := false
	for _, radius := range []float64{2.4, 2.8, 3.2, 3.8} {
		for angle := 0; angle < 360 && !found; angle += 30 {
			radians := float64(angle) * math.Pi / 180
			x := firstHop.PositionXZ[0] + radius*math.Cos(radians)
			z := firstHop.PositionXZ[1] + radius*math.Sin(radians)
			if h.w.combat.nav.canStand(x, z, nil) {
				startX, startZ, found = x, z, true
			}
		}
		if found {
			break
		}
	}
	if !found {
		t.Fatal("could not find walkable ground beside the portal")
	}
	p.X, p.Z = startX, startZ
	h.navigate(4, "map.bonecrypt_2", 0, 0)
	if p.nav == nil {
		t.Fatalf("navigation beside portal did not start: %s", lastDeniedReason(h.w.combat.events))
	}
	h.navMessages()
	steps := 0
	var transfers []checkpoint
	for p.transferring == nil && p.nav != nil && steps < 120 {
		h.step(1)
		transfers = append(transfers, h.flushCheckpoints()...)
		steps++
	}
	if p.transferring == nil {
		t.Fatalf("navigation did not trigger the portal after %d ticks (nav=%+v)", steps, p.nav)
	}
	if p.transferring.TargetMapID != "map.bonecrypt_1" || p.transferring.PortalID != firstHop.ID || p.nav != nil {
		t.Fatalf("unexpected portal transfer: %+v nav=%+v", p.transferring, p.nav)
	}
	if len(transfers) == 0 {
		t.Fatal("portal transfer checkpoint was not queued")
	}
	lastTransfer := transfers[len(transfers)-1]
	if lastTransfer.transfer.TargetMapID != "map.bonecrypt_1" || lastTransfer.transfer.PortalID != firstHop.ID {
		t.Fatalf("checkpoint transfer mismatch: %+v", lastTransfer.transfer)
	}

	// Standing inside the portal radius arms the transfer immediately.
	h2 := newTravelHarness(t, configs, "map.embermoon_wilds")
	h2.travelHub(travelAllMaps()...)
	h2.step(1)
	p2 := h2.player()
	h2.w.growth.ensureProgress(p2).level = 4
	p2.X, p2.Z = firstHop.PositionXZ[0], firstHop.PositionXZ[1]
	h2.navigate(1, "map.bonecrypt_2", 0, 0)
	if p2.transferring == nil || p2.transferring.TargetMapID != "map.bonecrypt_1" || p2.nav != nil {
		t.Fatalf("immediate portal trigger failed: transfer=%+v nav=%+v", p2.transferring, p2.nav)
	}

	// Without ticket mode the portal trigger is denied and navigation closes.
	h3 := newTravelHarness(t, configs, "map.embermoon_wilds")
	h3.travelHub(travelAllMaps()...)
	p3 := h3.player()
	p3.ticketMode = false
	h3.step(1)
	p3.ticketMode = false
	h3.w.growth.ensureProgress(p3).level = 4
	p3.X, p3.Z = firstHop.PositionXZ[0], firstHop.PositionXZ[1]
	h3.navigate(1, "map.bonecrypt_2", 0, 0)
	if p3.transferring != nil || p3.nav != nil {
		t.Fatalf("portal trigger without ticket mode was not closed: transfer=%+v nav=%+v", p3.transferring, p3.nav)
	}
	if reason := lastDeniedReason(h3.w.combat.events); reason != "portal_unavailable" {
		t.Fatalf("expected portal_unavailable without ticket mode, got %q", reason)
	}
}

func TestValidActionAcceptsNavigateAndTravelPayloads(t *testing.T) {
	str := func(value string) *string { return &value }
	num := func(value float64) *float64 { return &value }
	held := true
	valid := []actionMessage{
		{Type: "action", ActionSeq: 1, Action: "navigate", X: num(10.5), Z: num(-4)},
		{Type: "action", ActionSeq: 2, Action: "navigate", TargetMap: str("map.embermoon_city"), X: num(0), Z: num(0)},
		{Type: "action", ActionSeq: 3, Action: "nav_cancel"},
		{Type: "action", ActionSeq: 4, Action: "travel", Mode: str(travelModeTown)},
		{Type: "action", ActionSeq: 5, Action: "travel", Mode: str(travelModeRandom)},
		{Type: "action", ActionSeq: 6, Action: "travel", Mode: str(travelModeWaypoint), WaypointID: str("waypoint.embermoon_city")},
	}
	for index, message := range valid {
		if !validAction(message) {
			t.Fatalf("valid navigate/travel action %d was rejected: %+v", index, message)
		}
	}
	invalid := []actionMessage{
		{Type: "action", ActionSeq: 1, Action: "navigate"},
		{Type: "action", ActionSeq: 1, Action: "navigate", X: num(0)},
		{Type: "action", ActionSeq: 1, Action: "navigate", X: num(2001), Z: num(0)},
		{Type: "action", ActionSeq: 1, Action: "navigate", X: num(0), Z: num(0), Mode: str(travelModeTown)},
		{Type: "action", ActionSeq: 1, Action: "navigate", X: num(0), Z: num(0), WaypointID: str("waypoint.embermoon_city")},
		{Type: "action", ActionSeq: 1, Action: "navigate", X: num(0), Z: num(0), TargetMap: str("")},
		{Type: "action", ActionSeq: 1, Action: "navigate", X: num(0), Z: num(0), TargetMap: str("map.bad map")},
		{Type: "action", ActionSeq: 1, Action: "nav_cancel", X: num(0), Z: num(0)},
		{Type: "action", ActionSeq: 1, Action: "nav_cancel", Held: &held},
		{Type: "action", ActionSeq: 1, Action: "travel"},
		{Type: "action", ActionSeq: 1, Action: "travel", Mode: str("fly")},
		{Type: "action", ActionSeq: 1, Action: "travel", Mode: str(travelModeTown), WaypointID: str("waypoint.embermoon_city")},
		{Type: "action", ActionSeq: 1, Action: "travel", Mode: str(travelModeWaypoint)},
		{Type: "action", ActionSeq: 1, Action: "travel", Mode: str(travelModeWaypoint), WaypointID: str("")},
		{Type: "action", ActionSeq: 1, Action: "travel", Mode: str(travelModeRandom), X: num(0), Z: num(0)},
		{Type: "action", ActionSeq: 1, Action: "travel", Mode: str(travelModeRandom), TargetMap: str("map.embermoon_wilds")},
		{Type: "action", ActionSeq: 1, Action: "target", Target: str(""), X: num(0), Z: num(0)},
	}
	for index, message := range invalid {
		if validAction(message) {
			t.Fatalf("invalid navigate/travel action %d was accepted: %+v", index, message)
		}
	}
}

func TestValidActionAcceptsTravelPayloadJSON(t *testing.T) {
	for _, raw := range []string{
		`{"type":"action","action_seq":1,"action":"navigate","x":-14,"z":14}`,
		`{"type":"action","action_seq":2,"action":"navigate","target_map":"map.bonecrypt_2","x":0,"z":0}`,
		`{"type":"action","action_seq":3,"action":"nav_cancel"}`,
		`{"type":"action","action_seq":4,"action":"travel","mode":"waypoint","waypoint_id":"waypoint.embermoon_city"}`,
	} {
		var message actionMessage
		if err := decodeStrict([]byte(raw), &message); err != nil {
			t.Fatalf("failed to decode %s: %v", raw, err)
		}
		if !validAction(message) {
			t.Fatalf("decoded action rejected: %s", raw)
		}
	}
	var rejected actionMessage
	if err := decodeStrict([]byte(`{"type":"action","action_seq":1,"action":"travel","mode":"town","x":0}`), &rejected); err != nil {
		t.Fatalf("decode failed unexpectedly: %v", err)
	}
	if validAction(rejected) {
		t.Fatal("travel with stray coordinate was accepted")
	}
}
