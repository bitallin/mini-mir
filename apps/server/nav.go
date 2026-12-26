package main

import (
	"math"
	"slices"
	"sort"
	"time"
)

const (
	navArriveRadiusM   = 0.32
	navStuckSidestepAt = 3
	navStuckRepathAt   = 10
	navMaxRepaths      = 5
	navPortalMarginM   = 0.12
)

// navState is the transient, server-authoritative auto-pathing intent for one
// online player. It is never persisted; death, manual input and disconnect
// clear it just like auto-hunt.
type navState struct {
	path        []navPoint
	index       int
	targetMap   string
	targetX     float64
	targetZ     float64
	portalID    string
	mode        string // "walk" or "portal"
	route       []navRouteHop
	lastX       float64
	lastZ       float64
	best        float64
	stuck       int
	side        int
	repaths     int
	seq         uint64
}

type navView struct {
	TargetMap string  `json:"target_map,omitempty"`
	X         float64 `json:"x"`
	Z         float64 `json:"z"`
}

type navRouteHop struct {
	Map       string `json:"map"`
	Portal    string `json:"portal"`
	TargetMap string `json:"target_map"`
}

type navPathMessage struct {
	Type      string        `json:"type"`
	Seq       uint64        `json:"seq"`
	MapID     string        `json:"map_id"`
	TargetMap string        `json:"target_map"`
	X         float64       `json:"x"`
	Z         float64       `json:"z"`
	Path      [][2]float64  `json:"path"`
	Route     []navRouteHop `json:"route,omitempty"`
	Reason    string        `json:"reason,omitempty"`
}

func (w *instance) navViewFor(p *player) *navView {
	if p == nil || p.nav == nil {
		return nil
	}
	return &navView{TargetMap: p.nav.targetMap, X: p.nav.targetX, Z: p.nav.targetZ}
}

func (w *instance) clearNavSilent(p *player) {
	if p == nil {
		return
	}
	if p.nav != nil {
		p.nav = nil
		// Only zero movement when leaving navigation; other systems may have
		// already replaced the intent for this tick.
		p.dx, p.dz = 0, 0
	}
}

func (w *instance) stopNav(p *player, reason string) {
	if p == nil || p.nav == nil {
		return
	}
	targetX, targetZ := p.nav.targetX, p.nav.targetZ
	p.nav = nil
	p.dx, p.dz = 0, 0
	if w.combat != nil && reason != "" {
		w.combat.emitEvent(combatEvent{
			Kind: eventNavigate, Source: p.ID, Reason: reason, X: targetX, Z: targetZ,
		})
	}
}

// navTakeover reports whether an action or movement input supersedes active
// navigation. Target selection is allowed while walking.
func navTakeoverAction(action string) bool {
	switch action {
	case "attack", "skill", "interact", "pickup", "portal", "duel", "travel", "auto":
		return true
	default:
		return false
	}
}

// hostedMap reports whether the hub has at least one endpoint for mapID.
func (h *realmHub) hostedMap(mapID string) bool {
	if h == nil {
		return false
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	for _, endpoint := range h.endpoints {
		if endpoint != nil && endpoint.mapID == mapID {
			return true
		}
	}
	return false
}

// portalsByMap collects the compiled portal definitions for every hosted map,
// deduplicated across map slots.
func (h *realmHub) portalsByMap() map[string][]portalRules {
	if h == nil {
		return nil
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	result := make(map[string][]portalRules)
	seen := make(map[string]bool)
	for _, endpoint := range h.endpoints {
		if endpoint == nil || endpoint.layout.MapID == "" {
			continue
		}
		for _, portal := range endpoint.layout.Portals {
			if seen[portal.ID] {
				continue
			}
			seen[portal.ID] = true
			result[endpoint.mapID] = append(result[endpoint.mapID], portal)
		}
	}
	for mapID := range result {
		sort.Slice(result[mapID], func(i, j int) bool {
			a, b := result[mapID][i], result[mapID][j]
			if a.TargetMap != b.TargetMap {
				return a.TargetMap < b.TargetMap
			}
			return a.ID < b.ID
		})
	}
	return result
}

// planPortalRoute finds the shortest portal chain from the current map to
// targetMap, honouring portal level gates. It distinguishes a level-blocked
// route from a completely unreachable map.
func (w *instance) planPortalRoute(targetMap string, level int) ([]navRouteHop, string) {
	if targetMap == w.mapID {
		return nil, ""
	}
	if w.hub == nil {
		return nil, "portal_unavailable"
	}
	if !w.hub.hostedMap(targetMap) {
		return nil, "portal_unavailable"
	}
	portals := w.hub.portalsByMap()
	bfs := func(respectLevel bool) []navRouteHop {
		type parent struct {
			from   string
			portal portalRules
		}
		prev := map[string]parent{}
		visited := map[string]bool{w.mapID: true}
		queue := []string{w.mapID}
		for len(queue) > 0 {
			current := queue[0]
			queue = queue[1:]
			for _, portal := range portals[current] {
				if respectLevel && level < portal.MinLevel {
					continue
				}
				if visited[portal.TargetMap] {
					continue
				}
				visited[portal.TargetMap] = true
				prev[portal.TargetMap] = parent{from: current, portal: portal}
				if portal.TargetMap == targetMap {
					hops := make([]navRouteHop, 0, 4)
					node := targetMap
					for node != w.mapID {
						step := prev[node]
						hops = append(hops, navRouteHop{Map: step.from, Portal: step.portal.ID, TargetMap: node})
						node = step.from
					}
					slices.Reverse(hops)
					return hops
				}
				queue = append(queue, portal.TargetMap)
			}
		}
		return nil
	}
	if hops := bfs(true); len(hops) > 0 {
		return hops, ""
	}
	if hops := bfs(false); len(hops) > 0 {
		return nil, "level_too_low"
	}
	return nil, "unreachable"
}

// planNavPath finds a smoothed, collision-free path on the instance grid. A
// goal on blocked ground snaps to the nearest walkable cell within 2 m.
func (w *instance) planNavPath(startX, startZ, goalX, goalZ float64) ([]navPoint, bool) {
	if w.combat == nil || w.combat.nav == nil || w.automation == nil {
		return nil, false
	}
	if !finitePoint(startX, startZ) || !finitePoint(goalX, goalZ) {
		return nil, false
	}
	grid := w.ensureNavGrid()
	if grid == nil {
		return nil, false
	}
	nav := w.combat.nav
	if !nav.canStand(goalX, goalZ, nil) {
		gx, gz, ok := grid.nearestCell(goalX, goalZ)
		if !ok {
			return nil, false
		}
		center := grid.center(gx, gz)
		goalX, goalZ = center.x, center.z
	}
	raw := w.automation.pf.findPath(grid, nav, startX, startZ, goalX, goalZ)
	if len(raw) == 0 {
		return nil, false
	}
	path := smoothNavPath(nav, startX, startZ, raw)
	if len(path) == 0 {
		return nil, false
	}
	return path, true
}

func smoothNavPath(nav *navigation, startX, startZ float64, raw []navPoint) []navPoint {
	out := make([]navPoint, 0, len(raw))
	ax, az := startX, startZ
	for i := 0; i < len(raw); {
		j := len(raw) - 1
		for j > i && !lineClear(nav, ax, az, raw[j].x, raw[j].z) {
			j--
		}
		if j == i && !lineClear(nav, ax, az, raw[i].x, raw[i].z) {
			out = append(out, raw[i:]...)
			return out
		}
		out = append(out, raw[j])
		ax, az = raw[j].x, raw[j].z
		i = j + 1
	}
	return out
}

func (w *instance) sendNavPath(p *player, reason string) {
	if p == nil || p.nav == nil || p.connection == nil || p.connection.route == nil {
		return
	}
	w.navSeq++
	nav := p.nav
	nav.seq = w.navSeq
	points := make([][2]float64, len(nav.path))
	for index, point := range nav.path {
		points[index] = [2]float64{roundCoord(point.x), roundCoord(point.z)}
	}
	message := navPathMessage{
		Type: "nav_path", Seq: nav.seq, MapID: w.mapID, TargetMap: nav.targetMap, X: nav.targetX, Z: nav.targetZ,
		Path: points, Route: nav.route, Reason: reason,
	}
	select {
	case p.connection.route <- message:
	default:
		// A newer repath will resend; the queued snapshot nav field still
		// keeps the authoritative target visible.
	}
}

func roundCoord(value float64) float64 {
	return math.Round(value*100) / 100
}

func (w *instance) applyNavigate(p *player, f *fighter, targetMap string, x, z float64) {
	if w.combat == nil || p == nil || f == nil {
		return
	}
	deny := func(reason string) { w.combat.emitDenied(p, reason) }
	if !f.alive {
		deny("dead")
		return
	}
	if p.transferring != nil {
		deny("busy")
		return
	}
	if f.swing != 0 {
		deny("casting")
		return
	}
	if w.combat.isStunned(f) {
		deny("stunned")
		return
	}
	if w.duels != nil && w.duels.inDuel(p.ID) {
		deny("duel_active")
		return
	}
	if !finitePoint(x, z) {
		deny("unreachable")
		return
	}
	if targetMap == "" {
		targetMap = w.mapID
	}
	if !validActionID(targetMap) {
		deny("unreachable")
		return
	}
	atlas := w.atlasRules()
	if atlas != nil {
		if _, ok := atlas.mapRules(targetMap); !ok {
			deny("unreachable")
			return
		}
	}
	if p.autoHunt {
		deny("auto_active")
		return
	}
	w.clearNavSilent(p)
	level := 1
	if w.growth != nil {
		level = w.growth.ensureProgress(p).level
	}
	nav := &navState{targetMap: targetMap, targetX: x, targetZ: z, side: 1, lastX: p.X, lastZ: p.Z}
	if targetMap == w.mapID {
		path, ok := w.planNavPath(p.X, p.Z, x, z)
		if !ok {
			deny("unreachable")
			return
		}
		if len(path) == 0 {
			return
		}
		nav.path = path
		nav.mode = "walk"
	} else {
		route, code := w.planPortalRoute(targetMap, level)
		if code != "" {
			deny(code)
			return
		}
		first := route[0]
		portal, ok := w.portals[first.Portal]
		if !ok {
			deny("unreachable")
			return
		}
		if math.Hypot(p.X-portal.PositionXZ[0], p.Z-portal.PositionXZ[1]) <= portal.RadiusM-navPortalMarginM {
			w.applyPortal(w.tokenFor(p), p, f, portal.ID)
			return
		}
		path, ok := w.planNavPath(p.X, p.Z, portal.PositionXZ[0], portal.PositionXZ[1])
		if !ok {
			deny("unreachable")
			return
		}
		nav.path = path
		nav.mode = "portal"
		nav.portalID = portal.ID
		nav.route = route
	}
	nav.best = math.Hypot(p.X-nav.path[0].x, p.Z-nav.path[0].z)
	p.nav = nav
	p.dx, p.dz = 0, 0
	p.lastInputAt = time.Time{}
	f.attackHeld, f.attackPending = false, false
	w.combat.emitEvent(combatEvent{
		Kind: eventNavigate, Source: p.ID, Reason: "started", X: x, Z: z,
	})
	w.sendNavPath(p, "start")
}

// driveNav advances every navigating player one decision step. It writes the
// desired movement direction like automation.drive; the world movement loop
// then resolves collisions with the shared sliding rules.
func (w *instance) driveNav() {
	if w.combat == nil || len(w.players) == 0 {
		return
	}
	tokens := make([]string, 0, len(w.players))
	for token, p := range w.players {
		if p != nil && p.nav != nil {
			tokens = append(tokens, token)
		}
	}
	if len(tokens) == 0 {
		return
	}
	slices.Sort(tokens)
	for _, token := range tokens {
		p := w.players[token]
		if p == nil || p.nav == nil {
			continue
		}
		f := w.combat.ensureFighter(p)
		if p.connection == nil || p.connection.ctx.Err() != nil || p.transferring != nil {
			w.clearNavSilent(p)
			continue
		}
		if !f.alive {
			w.stopNav(p, "dead")
			continue
		}
		if w.combat.isStunned(f) {
			w.stopNav(p, "stunned")
			continue
		}
		nav := p.nav
		if nav.mode == "portal" {
			portal, ok := w.portals[nav.portalID]
			if !ok {
				w.stopNav(p, "unreachable")
				continue
			}
			if math.Hypot(p.X-portal.PositionXZ[0], p.Z-portal.PositionXZ[1]) <= portal.RadiusM-navPortalMarginM {
				targetX, targetZ := nav.targetX, nav.targetZ
				p.nav = nil
				p.dx, p.dz = 0, 0
				w.applyPortal(token, p, f, portal.ID)
				if p.transferring == nil {
					// applyPortal already emitted a specific denial; close the
					// navigation intent so the UI stops showing a stale route.
					w.combat.emitEvent(combatEvent{
						Kind: eventNavigate, Source: p.ID, Reason: "cancelled", X: targetX, Z: targetZ,
					})
				}
				continue
			}
		}
		for nav.index < len(nav.path) &&
			math.Hypot(p.X-nav.path[nav.index].x, p.Z-nav.path[nav.index].z) <= navArriveRadiusM {
			nav.index++
			nav.best = math.Inf(1)
			nav.stuck = 0
		}
		if nav.index >= len(nav.path) {
			if nav.mode == "portal" {
				// Path exhausted before the portal radius: repath to the portal
				// or give up to avoid an endless loop.
				if !w.repathNav(p, nav) {
					w.failNav(p)
				}
				continue
			}
			w.combat.emitEvent(combatEvent{
				Kind: eventNavigate, Source: p.ID, Reason: "arrived", X: nav.targetX, Z: nav.targetZ,
			})
			p.nav = nil
			p.dx, p.dz = 0, 0
			continue
		}
		target := nav.path[nav.index]
		dx, dz := target.x-p.X, target.z-p.Z
		distance := math.Hypot(dx, dz)
		if distance < 1e-6 {
			nav.index++
			nav.best = math.Inf(1)
			nav.stuck = 0
			continue
		}
		if distance < nav.best-0.02 {
			nav.best = distance
			nav.stuck = 0
		} else {
			nav.stuck++
		}
		dx, dz = dx/distance, dz/distance
		if nav.stuck >= navStuckRepathAt {
			if !w.repathNav(p, nav) {
				w.failNav(p)
				continue
			}
			target = nav.path[nav.index]
			dx, dz = target.x-p.X, target.z-p.Z
			distance = math.Hypot(dx, dz)
			if distance < 1e-6 {
				continue
			}
			dx, dz = dx/distance, dz/distance
		} else if nav.stuck >= navStuckSidestepAt {
			// Slide around a moving body or standoff circle by blending a
			// perpendicular step with the direct heading, alternating sides.
			px, pz := -dz*float64(nav.side), dx*float64(nav.side)
			dx, dz = dx*0.4+px*0.95, dz*0.4+pz*0.95
			length := math.Hypot(dx, dz)
			if length > 1e-6 {
				dx, dz = dx/length, dz/length
			}
		}
		p.dx, p.dz = dx, dz
	}
}

func (w *instance) repathNav(p *player, nav *navState) bool {
	if nav.repaths >= navMaxRepaths {
		return false
	}
	var goalX, goalZ float64
	if nav.mode == "portal" {
		portal, ok := w.portals[nav.portalID]
		if !ok {
			return false
		}
		goalX, goalZ = portal.PositionXZ[0], portal.PositionXZ[1]
	} else if len(nav.path) > 0 {
		goal := nav.path[len(nav.path)-1]
		goalX, goalZ = goal.x, goal.z
	} else {
		goalX, goalZ = nav.targetX, nav.targetZ
	}
	path, ok := w.planNavPath(p.X, p.Z, goalX, goalZ)
	nav.repaths++
	if !ok {
		return false
	}
	nav.path = path
	nav.index = 0
	nav.side = -nav.side
	nav.stuck = 0
	if len(path) > 0 {
		nav.best = math.Hypot(p.X-path[0].x, p.Z-path[0].z)
	}
	w.sendNavPath(p, "repath")
	return true
}

func (w *instance) failNav(p *player) {
	if p == nil || p.nav == nil {
		return
	}
	targetX, targetZ := p.nav.targetX, p.nav.targetZ
	p.nav = nil
	p.dx, p.dz = 0, 0
	w.combat.emitEvent(combatEvent{
		Kind: eventNavigate, Source: p.ID, Reason: "unreachable", X: targetX, Z: targetZ,
	})
	w.combat.emitDenied(p, "unreachable")
}
