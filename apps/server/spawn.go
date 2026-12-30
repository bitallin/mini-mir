package main

import "math"

// Flood from the entrance on the same grid used by auto-navigation. Keep the
// grid intact for pathfinding and visit neighbours in a stable order so that
// a saved monster can recover its home from the same pool after restart.
func (w *instance) distributeSpawnPoints() {
	c := w.combat
	grid := w.ensureNavGrid()
	if grid == nil || len(c.monsters) == 0 {
		return
	}
	x, z, ok := grid.nearestCell(w.layout.Spawn[0], w.layout.Spawn[1])
	if !ok {
		return
	}
	clearance := *c.nav
	for _, m := range c.monsters {
		clearance.CharacterRadiusM = max(clearance.CharacterRadiusM, c.profile.Monsters[m.template].Stats.BodyRadiusM)
	}
	seen := make([]bool, len(grid.walkable))
	start := z*grid.cols + x
	queue := []int{start}
	seen[start] = true
	// Disjoint 2 m lattice points prevent simultaneous spawns from stacking.
	stride := int(math.Ceil(max(2, 2*clearance.CharacterRadiusM) / grid.cell))
	next := 0
	for len(queue) > 0 {
		id := queue[0]
		queue = queue[1:]
		ix, iz := id%grid.cols, id/grid.cols
		p := grid.center(ix, iz)
		for _, d := range [][2]int{{0, 1}, {1, 0}, {0, -1}, {-1, 0}} {
			nx, nz := ix+d[0], iz+d[1]
			if nx < 0 || nx >= grid.cols || nz < 0 || nz >= grid.rows {
				continue
			}
			j := nz*grid.cols + nx
			if seen[j] || !grid.walkable[j] {
				continue
			}
			q := grid.center(nx, nz)
			if !lineClear(c.nav, p.x, p.z, q.x, q.z) {
				continue
			}
			seen[j] = true
			queue = append(queue, j)
		}
		if ix%stride != 0 || iz%stride != 0 || !clearance.canStand(p.x, p.z, nil) ||
			clearance.inSafeZone(p.x, p.z) || polygonEdgeDistance(p.x, p.z, clearance.SafeZone) < 3 {
			continue
		}
		nearPortal := false
		for _, portal := range w.layout.Portals {
			if math.Hypot(p.x-portal.PositionXZ[0], p.z-portal.PositionXZ[1]) < portal.RadiusM+3 {
				nearPortal = true
				break
			}
		}
		if nearPortal {
			continue
		}
		m := c.monsters[next]
		m.roamPoints = append(m.roamPoints, [2]float64{p.x, p.z})
		next = (next + 1) % len(c.monsters)
	}
	for _, m := range c.monsters {
		c.placeMonsterAtHome(m)
	}
}
