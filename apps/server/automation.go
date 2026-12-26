package main

import (
	"container/heap"
	crand "crypto/rand"
	"math"
	"slices"
	"time"
)

const (
	eventAuto = "auto"

	autoRepathTicks = 10
	autoDropScanM   = 8.0
	autoGridCellM   = 0.5
)

type autoState struct {
	path          []navPoint
	pathIndex     int
	repathAt      uint64
	goalKey       string
	pickupDrop    string
	pickupRequest string
	pickupRetryAt uint64
	lastX, lastZ  float64
	lastMoving    bool
	stuck         int
	sideSign      int
	sidestepUntil uint64
	initialized   bool
}

type navPoint struct {
	x, z float64
}

type navGrid struct {
	originX, originZ float64
	cell             float64
	cols, rows       int
	walkable         []bool
}

type automation struct {
	grid *navGrid
	pf   pathfinder
}

func newAutomation() *automation {
	return &automation{}
}

func (w *instance) stopAuto(p *player, reason string) {
	if p == nil || !p.autoHunt {
		return
	}
	p.autoHunt = false
	p.auto = autoState{}
	p.autoWantAttack = false
	p.autoWantSkill = ""
	p.dx, p.dz = 0, 0
	if p.fighter != nil {
		p.fighter.attackHeld = false
		p.fighter.attackPending = false
	}
	if reason != "" && w.combat != nil {
		w.combat.emitEvent(combatEvent{
			Kind: eventAuto, Source: p.ID, Reason: reason, X: p.X, Z: p.Z,
		})
	}
}

func (w *instance) clearAuto(p *player) {
	if p == nil {
		return
	}
	p.autoHunt = false
	p.auto = autoState{}
	p.autoWantAttack = false
	p.autoWantSkill = ""
}

func (w *instance) setAutoEnabled(p *player, enabled bool) {
	if w.combat == nil || p == nil {
		return
	}
	f := w.combat.ensureFighter(p)
	if !enabled {
		if p.autoHunt {
			w.stopAuto(p, "disabled")
		}
		return
	}
	if !f.alive {
		w.combat.emitDenied(p, "dead")
		return
	}
	if w.duels != nil && w.duels.inDuel(p.ID) {
		w.combat.emitDenied(p, "duel")
		return
	}
	if p.autoHunt {
		return
	}
	p.autoHunt = true
	p.auto = autoState{
		lastX: p.X, lastZ: p.Z, sideSign: 1, initialized: true,
	}
	p.autoWantAttack = false
	p.autoWantSkill = ""
	p.dx, p.dz = 0, 0
	f.attackHeld = false
	f.attackPending = false
	w.combat.emitEvent(combatEvent{
		Kind: eventAuto, Source: p.ID, Reason: "enabled", X: p.X, Z: p.Z,
	})
}

func buildNavGrid(w *instance) *navGrid {
	if w == nil || w.combat == nil || w.combat.nav == nil || w.layout.Bounds[0] <= 0 || w.layout.Bounds[1] <= 0 {
		return nil
	}
	cell := autoGridCellM
	cols := int(math.Ceil(w.layout.Bounds[0] / cell))
	rows := int(math.Ceil(w.layout.Bounds[1] / cell))
	if cols < 1 || rows < 1 || cols*rows > 200000 {
		return nil
	}
	grid := &navGrid{
		originX: -w.layout.Bounds[0] / 2, originZ: -w.layout.Bounds[1] / 2,
		cell: cell, cols: cols, rows: rows, walkable: make([]bool, cols*rows),
	}
	for iz := range rows {
		for ix := range cols {
			x := grid.originX + (float64(ix)+0.5)*cell
			z := grid.originZ + (float64(iz)+0.5)*cell
			grid.walkable[iz*cols+ix] = w.combat.nav.canStand(x, z, nil)
		}
	}
	return grid
}

func (g *navGrid) center(ix, iz int) navPoint {
	return navPoint{
		x: g.originX + (float64(ix)+0.5)*g.cell,
		z: g.originZ + (float64(iz)+0.5)*g.cell,
	}
}

func (g *navGrid) cellOf(x, z float64) (int, int) {
	return int(math.Floor((x - g.originX) / g.cell)), int(math.Floor((z - g.originZ) / g.cell))
}

func (g *navGrid) nearestCell(x, z float64) (int, int, bool) {
	cx, cz := g.cellOf(x, z)
	bestIX, bestIZ, best := -1, -1, math.Inf(1)
	for radius := 0; radius <= 4; radius++ {
		for iz := cz - radius; iz <= cz+radius; iz++ {
			for ix := cx - radius; ix <= cx+radius; ix++ {
				if ix < 0 || iz < 0 || ix >= g.cols || iz >= g.rows {
					continue
				}
				if !g.walkable[iz*g.cols+ix] {
					continue
				}
				point := g.center(ix, iz)
				dist := math.Hypot(point.x-x, point.z-z)
				if dist < best-1e-9 {
					best, bestIX, bestIZ = dist, ix, iz
				}
			}
		}
		if bestIX >= 0 {
			return bestIX, bestIZ, true
		}
	}
	return 0, 0, false
}

func lineClear(nav *navigation, x1, z1, x2, z2 float64) bool {
	if nav == nil {
		return true
	}
	dx, dz := x2-x1, z2-z1
	dist := math.Hypot(dx, dz)
	if dist < 1e-6 {
		return nav.canStand(x1, z1, nil)
	}
	steps := int(math.Ceil(dist / 0.35))
	for index := 0; index <= steps; index++ {
		t := float64(index) / float64(steps)
		if !nav.canStand(x1+dx*t, z1+dz*t, nil) {
			return false
		}
	}
	return true
}

type astarNode struct {
	index int32
	f     float64
}

type astarHeap []astarNode

func (h astarHeap) Len() int           { return len(h) }
func (h astarHeap) Less(i, j int) bool { return h[i].f < h[j].f }
func (h astarHeap) Swap(i, j int)      { h[i], h[j] = h[j], h[i] }
func (h *astarHeap) Push(x any)        { *h = append(*h, x.(astarNode)) }
func (h *astarHeap) Pop() any {
	old := *h
	n := len(old)
	item := old[n-1]
	*h = old[:n-1]
	return item
}

type pathfinder struct {
	g      []float64
	parent []int32
	seen   []uint32
	closed []uint32
	gen    uint32
	heap   astarHeap
}

func (p *pathfinder) prepare(size int) {
	if len(p.g) != size {
		p.g = make([]float64, size)
		p.parent = make([]int32, size)
		p.seen = make([]uint32, size)
		p.closed = make([]uint32, size)
		p.gen = 0
	}
	p.gen++
	if p.gen == 0 {
		clear(p.seen)
		clear(p.closed)
		p.gen = 1
	}
}

func (p *pathfinder) findPath(grid *navGrid, nav *navigation, startX, startZ, goalX, goalZ float64) []navPoint {
	if grid == nil {
		return nil
	}
	startXCell, startZCell, ok := grid.nearestCell(startX, startZ)
	if !ok {
		return nil
	}
	goalXCell, goalZCell, ok := grid.nearestCell(goalX, goalZ)
	if !ok {
		return nil
	}
	start := startZCell*grid.cols + startXCell
	goal := goalZCell*grid.cols + goalXCell
	if start == goal {
		return []navPoint{{goalX, goalZ}}
	}
	p.prepare(grid.cols * grid.rows)
	gen := p.gen
	startIdx := int32(start)
	goalIdx := int32(goal)
	heuristic := func(index int32) float64 {
		ix, iz := int(index)%grid.cols, int(index)/grid.cols
		dx := math.Abs(float64(ix - goalXCell))
		dz := math.Abs(float64(iz - goalZCell))
		diag := math.Min(dx, dz)
		return (diag*math.Sqrt2 + (math.Max(dx, dz) - diag)) * grid.cell
	}
	p.g[start] = 0
	p.parent[start] = -1
	p.seen[start] = gen
	p.heap = p.heap[:0]
	heap.Init(&p.heap)
	heap.Push(&p.heap, astarNode{index: startIdx, f: heuristic(startIdx)})
	// Eight neighbors, diagonals only when both orthogonal cells are walkable.
	dirs := [8][2]int{{1, 0}, {-1, 0}, {0, 1}, {0, -1}, {1, 1}, {1, -1}, {-1, 1}, {-1, -1}}
	found := false
	for p.heap.Len() > 0 {
		node := heap.Pop(&p.heap).(astarNode)
		if p.closed[node.index] == gen {
			continue
		}
		p.closed[node.index] = gen
		if node.index == goalIdx {
			found = true
			break
		}
		ix, iz := int(node.index)%grid.cols, int(node.index)/grid.cols
		for _, dir := range dirs {
			nx, nz := ix+dir[0], iz+dir[1]
			if nx < 0 || nz < 0 || nx >= grid.cols || nz >= grid.rows {
				continue
			}
			next := nz*grid.cols + nx
			if !grid.walkable[next] {
				continue
			}
			if dir[0] != 0 && dir[1] != 0 {
				if !grid.walkable[iz*grid.cols+nx] || !grid.walkable[nz*grid.cols+ix] {
					continue
				}
			}
			if p.closed[next] == gen {
				continue
			}
			step := grid.cell
			if dir[0] != 0 && dir[1] != 0 {
				step *= math.Sqrt2
			}
			tentative := p.g[node.index] + step
			if p.seen[next] == gen && tentative >= p.g[next]-1e-9 {
				continue
			}
			p.seen[next] = gen
			p.g[next] = tentative
			p.parent[next] = node.index
			heap.Push(&p.heap, astarNode{index: int32(next), f: tentative + heuristic(int32(next))})
		}
	}
	if !found {
		return nil
	}
	reversed := make([]navPoint, 0, 32)
	for index := goalIdx; index != -1; index = p.parent[index] {
		ix, iz := int(index)%grid.cols, int(index)/grid.cols
		reversed = append(reversed, grid.center(ix, iz))
		if index == startIdx {
			break
		}
	}
	// Drop the start cell center: the player is already nearby and directly
	// steering to the next cell avoids an initial backward correction.
	if len(reversed) > 1 {
		reversed = reversed[:len(reversed)-1]
	}
	slices.Reverse(reversed)
	if len(reversed) == 0 {
		return []navPoint{{goalX, goalZ}}
	}
	reversed = append(reversed, navPoint{goalX, goalZ})
	return reversed
}

func (a *automation) followGoal(w *instance, p *player, goalX, goalZ float64, key string) (float64, float64, bool) {
	dx, dz := goalX-p.X, goalZ-p.Z
	dist := math.Hypot(dx, dz)
	if dist < 1e-6 {
		return 0, 0, false
	}
	state := &p.auto
	nav := w.combat.nav
	if nav == nil || lineClear(nav, p.X, p.Z, goalX, goalZ) {
		state.path = nil
		state.pathIndex = 0
		state.goalKey = ""
		return dx / dist, dz / dist, true
	}
	if a.grid == nil {
		a.grid = buildNavGrid(w)
	}
	if a.grid == nil {
		return dx / dist, dz / dist, true
	}
	if state.goalKey != key || w.tick >= state.repathAt || len(state.path) == 0 {
		state.path = a.pf.findPath(a.grid, nav, p.X, p.Z, goalX, goalZ)
		state.pathIndex = 0
		state.goalKey = key
		state.repathAt = w.tick + autoRepathTicks
		if len(state.path) == 0 {
			return 0, 0, false
		}
	}
	for state.pathIndex < len(state.path) &&
		math.Hypot(p.X-state.path[state.pathIndex].x, p.Z-state.path[state.pathIndex].z) < 0.35 {
		state.pathIndex++
	}
	if state.pathIndex >= len(state.path) {
		// The path ended near the goal cell; steer directly to the exact point.
		return dx / dist, dz / dist, true
	}
	next := state.path[state.pathIndex]
	stepX, stepZ := next.x-p.X, next.z-p.Z
	length := math.Hypot(stepX, stepZ)
	if length < 1e-6 {
		return dx / dist, dz / dist, true
	}
	return stepX / length, stepZ / length, true
}

func (a *automation) drive(w *instance) {
	if w == nil || w.combat == nil {
		return
	}
	tokens := make([]string, 0, len(w.players))
	for token, p := range w.players {
		if p != nil && p.autoHunt {
			tokens = append(tokens, token)
		}
	}
	slices.Sort(tokens)
	for _, token := range tokens {
		p := w.players[token]
		if p == nil || p.connection == nil || p.connection.ctx.Err() != nil {
			continue
		}
		f := w.combat.ensureFighter(p)
		p.autoWantAttack = false
		p.autoWantSkill = ""
		if !f.alive {
			p.dx, p.dz = 0, 0
			p.auto.lastMoving = false
			continue
		}
		if manualMoveActive(p, w.now) {
			// Manual movement wins while held; keep the player's input intact
			// and reset path/stuck state so auto re-plans once the player stops.
			a.yieldToManual(p)
			continue
		}
		p.dx, p.dz = 0, 0
		a.drivePlayer(w, p, f)
	}
}

// manualMoveActive reports whether the player is currently steering by hand.
// Zero input (stick released) or an expired input hands control back to auto.
func manualMoveActive(p *player, now time.Time) bool {
	return p != nil && p.connection != nil && p.connection.ctx.Err() == nil &&
		now.Sub(p.lastInputAt) < inputLifetime && (p.dx != 0 || p.dz != 0)
}

func (a *automation) yieldToManual(p *player) {
	state := &p.auto
	state.path = nil
	state.pathIndex = 0
	state.goalKey = ""
	state.stuck = 0
	state.lastMoving = false
	state.sidestepUntil = 0
	state.lastX, state.lastZ = p.X, p.Z
}

func (a *automation) drivePlayer(w *instance, p *player, f *fighter) {
	state := &p.auto
	if !state.initialized {
		state.lastX, state.lastZ, state.sideSign, state.initialized = p.X, p.Z, 1, true
	}
	// Slow progress against an obstacle triggers a short perpendicular sidestep
	// before falling back to the pathfinder on the next repath.
	moved := math.Hypot(p.X-state.lastX, p.Z-state.lastZ)
	if state.lastMoving && moved < 0.015 {
		state.stuck++
	} else {
		state.stuck = 0
	}
	state.lastX, state.lastZ = p.X, p.Z
	if state.stuck >= 8 && w.tick >= state.sidestepUntil {
		state.sideSign = -state.sideSign
		if state.sideSign == 0 {
			state.sideSign = 1
		}
		state.sidestepUntil = w.tick + 12
		state.stuck = 0
	}
	state.lastMoving = false

	nav := w.combat.nav
	inSafe := nav != nil && nav.inSafeZone(p.X, p.Z)
	attackRange := w.combat.rules.AttackRangeM

	var drop *groundDrop
	if w.growth != nil {
		progress := w.growth.ensureProgress(p)
		if w.pendingPickup == nil && p.pickupRequest == nil {
			scan := autoDropScanM
			if w.layout.InterestRadiusM > scan {
				scan = w.layout.InterestRadiusM
			}
			best := math.Inf(1)
			for _, candidate := range w.growth.drops {
				if candidate.Owner != p.ID || !w.growth.canFit(progress, candidate.Item, 1) {
					continue
				}
				dist := math.Hypot(p.X-candidate.X, p.Z-candidate.Z)
				if dist <= scan+1e-9 && dist < best-1e-9 {
					best, drop = dist, candidate
				}
			}
		}
		if state.pickupDrop != "" {
			tracked := w.growth.dropByID[state.pickupDrop]
			if tracked == nil || tracked.Owner != p.ID {
				state.pickupDrop, state.pickupRequest, state.pickupRetryAt = "", "", 0
			}
		}
	}

	var target *combatMonster
	targetDist := math.Inf(1)
	for _, monster := range w.combat.monsters {
		if monster.hp <= 0 || monster.state == combatStateDead {
			continue
		}
		dist := math.Hypot(p.X-monster.x, p.Z-monster.z)
		if dist < targetDist-1e-9 || (math.Abs(dist-targetDist) <= 1e-9 && (target == nil || monster.id < target.id)) {
			target, targetDist = monster, dist
		}
	}
	nearMonster := target != nil && targetDist <= attackRange+0.05

	if drop != nil && w.growth != nil {
		if state.pickupDrop != drop.ID {
			state.pickupDrop, state.pickupRequest, state.pickupRetryAt = drop.ID, "", 0
		}
		dropDist := math.Hypot(p.X-drop.X, p.Z-drop.Z)
		pickupRange := w.growth.profile.Player.PickupRangeM
		if dropDist <= pickupRange-0.02 {
			if state.pickupRequest == "" {
				state.pickupRequest = crand.Text()
			}
			if w.pendingPickup == nil && p.pickupRequest == nil && w.tick >= state.pickupRetryAt {
				w.growth.queuePickup(w, p, f, state.pickupRequest, drop.ID)
				state.pickupRetryAt = w.tick + 20
			}
			if !nearMonster {
				state.lastMoving = false
				return
			}
		} else if !nearMonster {
			dx, dz, ok := a.followGoal(w, p, drop.X, drop.Z, "drop:"+drop.ID)
			if ok {
				a.rotateSidestep(state, w, &dx, &dz)
				p.dx, p.dz = dx, dz
				state.lastMoving = true
				return
			}
			state.lastMoving = false
			return
		}
	}

	if target != nil {
		if targetDist <= w.combat.rules.TargetSelectRangeM+1e-9 {
			w.combat.setSelectedTarget(f, target.id)
		}
		if targetDist <= attackRange+0.02 {
			if !inSafe {
				p.autoWantAttack = true
				p.autoWantSkill = w.combat.autoSkillFor(p, f, targetDist)
			}
			state.stuck = 0
			state.lastMoving = false
			return
		}
		dx, dz, ok := a.followGoal(w, p, target.x, target.z, "monster:"+target.id)
		if ok {
			a.rotateSidestep(state, w, &dx, &dz)
			p.dx, p.dz = dx, dz
			state.lastMoving = true
		}
	}
}

func (a *automation) rotateSidestep(state *autoState, w *instance, dx, dz *float64) {
	if state == nil || dx == nil || dz == nil {
		return
	}
	if w.tick < state.sidestepUntil {
		sign := float64(state.sideSign)
		if sign == 0 {
			sign = 1
		}
		oldX, oldZ := *dx, *dz
		*dx = -oldZ * sign
		*dz = oldX * sign
	}
}
