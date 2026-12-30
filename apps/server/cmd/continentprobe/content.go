package main

import (
	"bytes"
	"container/heap"
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"os"
	"strings"
	"time"

	"github.com/coder/websocket"
)

// ---------------------------------------------------------------------------
// Compiled content bundle (the same JSON file the server loads).
// ---------------------------------------------------------------------------

type contentBundle struct {
	ContentVersion string                    `json:"content_version"`
	Maps           map[string]mapMeta        `json:"maps"`
	Combat         map[string]*combatProfile `json:"combat"`
	Growth         map[string]*growthProfile `json:"growth"`
	Portals        map[string][]portalRules  `json:"portals"`
	NPCs           map[string][]npcRules     `json:"npcs"`
	Quests         map[string][]questRules   `json:"quests"`
}

type mapMeta struct {
	BoundsM      [2]float64 `json:"bounds_m"`
	InterestRadM float64    `json:"interest_radius_m"`
	LayoutKind   string     `json:"layout_kind"`
	SpawnXZ      [2]float64 `json:"spawn_xz_m"`
}

type combatProfile struct {
	RandomSpawn bool `json:"random_spawn"`

	ID         string                  `json:"id"`
	Safe       bool                    `json:"safe"`
	Player     playerRules             `json:"player"`
	Monsters   map[string]monsterRules `json:"monsters"`
	Spawns     []spawnDef              `json:"spawns"`
	Navigation *navigation             `json:"navigation"`
}

type playerRules struct {
	MaxHP              int     `json:"max_hp"`
	AttackDamage       int     `json:"attack_damage"`
	AttackRangeM       float64 `json:"attack_range_m"`
	TargetSelectRangeM float64 `json:"target_select_range_m"`
	SwingTicks         int     `json:"swing_ticks"`
	ImpactTicks        int     `json:"impact_ticks"`
	RespawnTicks       int     `json:"respawn_ticks"`
}

type monsterRules struct {
	Stats   monsterStats   `json:"stats"`
	Timings monsterTimings `json:"timings"`
	Boss    *bossRules     `json:"boss"`
}

type monsterStats struct {
	MaxHP              int     `json:"max_hp"`
	AttackDamage       int     `json:"attack_damage"`
	AggroRadiusM       float64 `json:"aggro_radius_m"`
	LeashRadiusM       float64 `json:"leash_radius_m"`
	AttackRangeM       float64 `json:"attack_range_m"`
	AttackRadiusM      float64 `json:"attack_radius_m"`
	AttackHalfAngleDeg float64 `json:"attack_half_angle_deg"`
	BodyRadiusM        float64 `json:"body_radius_m"`
	StandoffRadiusM    float64 `json:"standoff_radius_m"`
	Shape              string  `json:"shape"`
}

type monsterTimings struct {
	TelegraphTicks int `json:"telegraph_ticks"`
	RecoverTicks   int `json:"recover_ticks"`
	RespawnTicks   int `json:"respawn_ticks"`
}

type bossRules struct {
	EnrageHPPercent           int     `json:"enrage_hp_percent"`
	EnrageMoveSpeedMultiplier float64 `json:"enrage_move_speed_multiplier"`
	EnrageDamageMultiplier    float64 `json:"enrage_damage_multiplier"`
	CoopRadiusM               float64 `json:"coop_radius_m"`
	NovaEveryAttacks          int     `json:"nova_every_attacks"`
	NovaRadiusM               float64 `json:"nova_radius_m"`
	NovaDamageMultiplier      float64 `json:"nova_damage_multiplier"`
	NovaBonusTicks            int     `json:"nova_bonus_ticks"`
}

type spawnDef struct {
	ID           string       `json:"id"`
	Monster      string       `json:"monster"`
	Slot         string       `json:"slot"`
	X            float64      `json:"x"`
	Z            float64      `json:"z"`
	RoamPointsXZ [][2]float64 `json:"roam_points_xz"`
}

type navigation struct {
	CharacterRadiusM float64      `json:"character_radius_m"`
	ReturnXZ         [2]float64   `json:"return_xz"`
	SafeZone         [][2]float64 `json:"safe_zone"`
	WalkableAreas    []navArea    `json:"walkable_areas"`
	Blockers         []navBlocker `json:"blockers"`
}

type navArea struct {
	Kind     string       `json:"kind"`
	PointsXZ [][2]float64 `json:"points_xz"`
	WidthM   float64      `json:"width_m"`
}

type navBlocker struct {
	Kind     string     `json:"kind"`
	CenterXZ [2]float64 `json:"center_xz"`
	RadiusM  float64    `json:"radius_m"`
	SizeXZ   [2]float64 `json:"size_xz"`
}

type growthProfile struct {
	Player    growthPlayerRules        `json:"player"`
	Items     map[string]itemRules     `json:"items"`
	Monsters  map[string]monsterReward `json:"monsters"`
	FirstDrop string                   `json:"first_drop"`
}

type growthPlayerRules struct {
	BaseMaxHP      int     `json:"base_max_hp"`
	MaxHPPerLevel  int     `json:"max_hp_per_level"`
	BaseAttack     int     `json:"base_attack"`
	AttackPerLevel int     `json:"attack_per_level"`
	MaxLevel       int     `json:"max_level"`
	PickupRangeM   float64 `json:"pickup_range_m"`
	BagCapacity    int     `json:"bag_capacity"`
	OwnershipTicks int     `json:"ownership_ticks"`
	StarterItem    string  `json:"starter_item"`
}

type itemRules struct {
	ID          string `json:"id"`
	DisplayName string `json:"display_name"`
	Asset       string `json:"asset"`
	Slot        string `json:"slot"`
	Rarity      string `json:"rarity"`
	AttackBonus int    `json:"attack_bonus"`
	Starter     bool   `json:"starter"`
	TradePeer   string `json:"trade_peer"`
}

type monsterReward struct {
	XP    int              `json:"xp"`
	Drops []growthDropRule `json:"drops"`
}

type growthDropRule struct {
	Item   string `json:"item"`
	Weight int    `json:"weight"`
}

type portalRules struct {
	ID            string     `json:"id"`
	Map           string     `json:"map"`
	PositionXZ    [2]float64 `json:"position_xz"`
	RadiusM       float64    `json:"radius_m"`
	TargetMap     string     `json:"target_map"`
	TargetSpawnXZ [2]float64 `json:"target_spawn_xz"`
	MinLevel      int        `json:"min_level"`
}

type npcRules struct {
	ID                 string     `json:"id"`
	Map                string     `json:"map"`
	PositionXZ         [2]float64 `json:"position_xz"`
	FacingXZ           [2]float64 `json:"facing_xz"`
	InteractionRadiusM float64    `json:"interaction_radius_m"`
	Quests             []string   `json:"quests"`
	Service            string     `json:"service"`
}

type questRules struct {
	ID         string                `json:"id"`
	Map        string                `json:"map"`
	GiverNPC   string                `json:"giver_npc"`
	Objectives []questObjectiveRules `json:"objectives"`
	Reward     struct {
		XP int `json:"xp"`
	} `json:"reward"`
}

type questObjectiveRules struct {
	Kind    string `json:"kind"`
	Monster string `json:"monster"`
	Count   int    `json:"count"`
}

func loadBundle(path string) (*contentBundle, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var bundle contentBundle
	if err := json.Unmarshal(raw, &bundle); err != nil {
		return nil, err
	}
	if bundle.ContentVersion == "" || len(bundle.Maps) == 0 {
		return nil, errors.New("invalid content bundle")
	}
	return &bundle, nil
}

// ---------------------------------------------------------------------------
// Navigation mirror + grid A* pathfinder for real movement between portals,
// NPCs and boss arenas.
// ---------------------------------------------------------------------------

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

func pointSegmentDistance(px, pz, ax, az, bx, bz float64) float64 {
	dx, dz := bx-ax, bz-az
	lengthSq := dx*dx + dz*dz
	if lengthSq <= 1e-12 {
		return math.Hypot(px-ax, pz-az)
	}
	t := min(1, max(0, ((px-ax)*dx+(pz-az)*dz)/lengthSq))
	return math.Hypot(px-(ax+dx*t), pz-(az+dz*t))
}

func polylineDistance(x, z float64, points [][2]float64) float64 {
	best := math.Inf(1)
	for i := 0; i+1 < len(points); i++ {
		best = min(best, pointSegmentDistance(x, z, points[i][0], points[i][1], points[i+1][0], points[i+1][1]))
	}
	return best
}

func (n *navigation) inWalkable(x, z float64) bool {
	radius := n.CharacterRadiusM
	for _, area := range n.WalkableAreas {
		switch area.Kind {
		case "polygon":
			if pointInPolygon(x, z, area.PointsXZ) {
				best := math.Inf(1)
				for i := range area.PointsXZ {
					a := area.PointsXZ[i]
					b := area.PointsXZ[(i+1)%len(area.PointsXZ)]
					best = min(best, pointSegmentDistance(x, z, a[0], a[1], b[0], b[1]))
				}
				if best >= radius-1e-9 {
					return true
				}
			}
		case "corridor":
			if len(area.PointsXZ) >= 2 && polylineDistance(x, z, area.PointsXZ) <= area.WidthM*0.5-radius+1e-9 {
				return true
			}
		}
	}
	return false
}

func blockerDistance(x, z float64, blocker navBlocker) float64 {
	if blocker.Kind == "circle" {
		return math.Hypot(x-blocker.CenterXZ[0], z-blocker.CenterXZ[1]) - blocker.RadiusM
	}
	dx := max(math.Abs(x-blocker.CenterXZ[0])-blocker.SizeXZ[0]*0.5, 0)
	dz := max(math.Abs(z-blocker.CenterXZ[1])-blocker.SizeXZ[1]*0.5, 0)
	return math.Hypot(dx, dz)
}

func (n *navigation) canStand(x, z float64) bool {
	if n == nil || !n.inWalkable(x, z) {
		return false
	}
	for _, blocker := range n.Blockers {
		if blockerDistance(x, z, blocker) <= n.CharacterRadiusM-1e-9 {
			return false
		}
	}
	return true
}

type gridNode struct {
	x, z float64
	g    float64
	f    float64
	idx  int
}

type nodeHeap []gridNode

func (h nodeHeap) Len() int           { return len(h) }
func (h nodeHeap) Less(i, j int) bool { return h[i].f < h[j].f }
func (h nodeHeap) Swap(i, j int)      { h[i], h[j] = h[j], h[i] }
func (h *nodeHeap) Push(x any)        { *h = append(*h, x.(gridNode)) }
func (h *nodeHeap) Pop() any {
	old := *h
	n := len(old)
	item := old[n-1]
	*h = old[:n-1]
	return item
}

type navGrid struct {
	nav    *navigation
	step   float64
	nx, nz int
	bounds [2]float64
	free   []bool
}

func newNavGrid(nav *navigation, bounds [2]float64) *navGrid {
	step := 0.75
	nx := int(math.Ceil(bounds[0]/step)) + 1
	nz := int(math.Ceil(bounds[1]/step)) + 1
	g := &navGrid{nav: nav, step: step, nx: nx, nz: nz, bounds: bounds, free: make([]bool, nx*nz)}
	for iz := 0; iz < nz; iz++ {
		for ix := 0; ix < nx; ix++ {
			x, z := g.center(ix, iz)
			g.free[iz*nx+ix] = math.Abs(x) <= bounds[0]/2 && math.Abs(z) <= bounds[1]/2 && nav.canStand(x, z)
		}
	}
	return g
}

func (g *navGrid) center(ix, iz int) (float64, float64) {
	x := -g.bounds[0]/2 + (float64(ix)+0.5)*g.step
	z := -g.bounds[1]/2 + (float64(iz)+0.5)*g.step
	if x > g.bounds[0]/2 {
		x = g.bounds[0] / 2
	}
	if z > g.bounds[1]/2 {
		z = g.bounds[1] / 2
	}
	return x, z
}

func (g *navGrid) cell(x, z float64) (int, int) {
	ix := int(math.Floor((x + g.bounds[0]/2) / g.step))
	iz := int(math.Floor((z + g.bounds[1]/2) / g.step))
	ix = min(max(ix, 0), g.nx-1)
	iz = min(max(iz, 0), g.nz-1)
	return ix, iz
}

func (g *navGrid) nearestFree(x, z float64, maxRing int) (int, int, bool) {
	ix, iz := g.cell(x, z)
	bestDist := math.Inf(1)
	var bx, bz int
	found := false
	for dz := -maxRing; dz <= maxRing; dz++ {
		for dx := -maxRing; dx <= maxRing; dx++ {
			cx, cz := ix+dx, iz+dz
			if cx < 0 || cz < 0 || cx >= g.nx || cz >= g.nz || !g.free[cz*g.nx+cx] {
				continue
			}
			px, pz := g.center(cx, cz)
			dist := math.Hypot(px-x, pz-z)
			if dist < bestDist-1e-9 {
				bestDist, bx, bz, found = dist, cx, cz, true
			}
		}
	}
	return bx, bz, found
}

func (g *navGrid) findPath(from, to [2]float64) ([][2]float64, error) {
	toIx, toIz := g.cell(to[0], to[1])
	if !g.free[toIz*g.nx+toIx] {
		if _, _, ok := g.nearestFree(to[0], to[1], 4); !ok {
			return nil, fmt.Errorf("path target (%.2f,%.2f) has no free cell", to[0], to[1])
		}
	}
	// Allow ending on any walkable cell within 0.9m of the requested point.
	startIx, startIz, ok := g.nearestFree(from[0], from[1], 2)
	if !ok {
		return nil, errors.New("path start has no free grid cell")
	}
	goalSet := make(map[int]bool)
	for dz := -1; dz <= 1; dz++ {
		for dx := -1; dx <= 1; dx++ {
			cx, cz := toIx+dx, toIz+dz
			if cx < 0 || cz < 0 || cx >= g.nx || cz >= g.nz || !g.free[cz*g.nx+cx] {
				continue
			}
			px, pz := g.center(cx, cz)
			if math.Hypot(px-to[0], pz-to[1]) <= 1.0 {
				goalSet[cz*g.nx+cx] = true
			}
		}
	}
	if len(goalSet) == 0 {
		ix, iz, ok := g.nearestFree(to[0], to[1], 4)
		if !ok {
			return nil, errors.New("path goal has no free grid cell")
		}
		goalSet[iz*g.nx+ix] = true
	}
	n := g.nx * g.nz
	gScore := make([]float64, n)
	parent := make([]int, n)
	for i := range gScore {
		gScore[i] = math.Inf(1)
		parent[i] = -1
	}
	startIdx := startIz*g.nx + startIx
	gScore[startIdx] = 0
	open := &nodeHeap{}
	heap.Init(open)
	heuristic := func(idx int) float64 {
		cx, cz := idx%g.nx, idx/g.nx
		px, pz := g.center(cx, cz)
		return math.Hypot(px-to[0], pz-to[1]) / g.step
	}
	heap.Push(open, gridNode{g: 0, f: heuristic(startIdx), idx: startIdx})
	foundIdx := -1
	dirs := [][2]int{{1, 0}, {-1, 0}, {0, 1}, {0, -1}, {1, 1}, {1, -1}, {-1, 1}, {-1, -1}}
	for open.Len() > 0 {
		current := heap.Pop(open).(gridNode)
		if current.g > gScore[current.idx]+1e-9 {
			continue
		}
		if goalSet[current.idx] {
			foundIdx = current.idx
			break
		}
		cx, cz := current.idx%g.nx, current.idx/g.nx
		for _, d := range dirs {
			nx, nz := cx+d[0], cz+d[1]
			if nx < 0 || nz < 0 || nx >= g.nx || nz >= g.nz || !g.free[nz*g.nx+nx] {
				continue
			}
			if d[0] != 0 && d[1] != 0 {
				if !g.free[cz*g.nx+nx] || !g.free[nz*g.nx+cx] {
					continue
				}
			}
			stepCost := 1.0
			if d[0] != 0 && d[1] != 0 {
				stepCost = 1.41421356
			}
			nextIdx := nz*g.nx + nx
			candidate := current.g + stepCost
			if candidate+1e-9 < gScore[nextIdx] {
				gScore[nextIdx] = candidate
				parent[nextIdx] = current.idx
				heap.Push(open, gridNode{g: candidate, f: candidate + heuristic(nextIdx), idx: nextIdx})
			}
		}
	}
	if foundIdx < 0 {
		return nil, fmt.Errorf("no path from (%.1f,%.1f) to (%.1f,%.1f)", from[0], from[1], to[0], to[1])
	}
	var points [][2]float64
	for idx := foundIdx; idx >= 0; idx = parent[idx] {
		cx, cz := idx%g.nx, idx/g.nx
		px, pz := g.center(cx, cz)
		points = append(points, [2]float64{px, pz})
	}
	for i, j := 0, len(points)-1; i < j; i, j = i+1, j-1 {
		points[i], points[j] = points[j], points[i]
	}
	// Smooth with line-of-sight checks against the same navigation rules.
	smoothed := make([][2]float64, 0, len(points))
	anchor := from
	index := 0
	for index < len(points) {
		farthest := index
		for candidate := index; candidate < len(points); candidate++ {
			if lineFree(g.nav, anchor, points[candidate]) {
				farthest = candidate
			} else if candidate > index {
				break
			}
		}
		smoothed = append(smoothed, points[farthest])
		anchor = points[farthest]
		index = farthest + 1
	}
	if len(smoothed) > 0 && lineFree(g.nav, smoothed[len(smoothed)-1], to) {
		smoothed[len(smoothed)-1] = to
	}
	return smoothed, nil
}

func lineFree(nav *navigation, a, b [2]float64) bool {
	dist := math.Hypot(b[0]-a[0], b[1]-a[1])
	steps := max(1, int(math.Ceil(dist/0.2)))
	for i := 0; i <= steps; i++ {
		t := float64(i) / float64(steps)
		x := a[0] + (b[0]-a[0])*t
		z := a[1] + (b[1]-a[1])*t
		if !nav.canStand(x, z) {
			return false
		}
	}
	return true
}

// walkTo follows a server-navigation A* route with live position feedback.
// The planner inflates the server's body radius slightly so smoothing keeps a
// safety margin off corridor walls; stuck progress triggers a re-path, a short
// perpendicular sidestep around monsters, and death triggers respawn recovery.
func (c *probeClient) walkTo(nav *navigation, bounds [2]float64, target [2]float64, stopDist float64, timeout time.Duration) error {
	deadline := time.Now().Add(timeout)
	planner := *nav
	planner.CharacterRadiusM = nav.CharacterRadiusM + 0.28
	grid := newNavGrid(&planner, bounds)
	startPos := c.positionOrZero()
	path, err := grid.findPath(startPos, target)
	if err != nil {
		return fmt.Errorf("%s: %w", c.label, err)
	}
	waypoint := 0
	lastPos := startPos
	lastProgress := time.Now()
	repaths := 0
	sideSign := 1.0
	var sidestepUntil time.Time
	sidestepDir := [2]float64{}
	resetPath := func(from [2]float64) {
		if next, pathErr := grid.findPath(from, target); pathErr == nil {
			path = next
			waypoint = 0
		}
	}
	for {
		pos, ok := c.selfPosition()
		if !ok {
			if time.Now().After(deadline) {
				return fmt.Errorf("%s: no position while walking to %v", c.label, target)
			}
			time.Sleep(25 * time.Millisecond)
			continue
		}
		current := [2]float64{pos.X, pos.Z}
		if math.Hypot(current[0]-target[0], current[1]-target[1]) <= stopDist {
			_ = c.move(0, 0)
			return nil
		}
		fighter, hasFighter := c.selfFighter()
		if hasFighter && !fighter.Alive {
			_ = c.move(0, 0)
			if err := c.waitAlive(5 * time.Second); err != nil {
				return fmt.Errorf("%s: died walking to %v: %w", c.label, target, err)
			}
			deadline = deadline.Add(3 * time.Second)
			newPos := c.positionOrZero()
			resetPath(newPos)
			lastPos, lastProgress = newPos, time.Now()
			repaths = 0
			continue
		}
		now := time.Now()
		if now.Before(sidestepUntil) {
			_ = c.move(sidestepDir[0], sidestepDir[1])
			if now.After(deadline) {
				_ = c.move(0, 0)
				return fmt.Errorf("%s: timed out walking to %v from (%.2f,%.2f)", c.label, target, pos.X, pos.Z)
			}
			time.Sleep(35 * time.Millisecond)
			continue
		}
		if waypoint >= len(path) {
			dx, dz := target[0]-pos.X, target[1]-pos.Z
			dist := math.Hypot(dx, dz)
			if dist <= stopDist+0.05 {
				_ = c.move(0, 0)
				return nil
			}
			_ = c.move(dx/dist, dz/dist)
			if now.After(deadline) {
				return fmt.Errorf("%s: timed out final approach to %v from (%.2f,%.2f)", c.label, target, pos.X, pos.Z)
			}
			time.Sleep(35 * time.Millisecond)
			continue
		}
		wp := path[waypoint]
		if math.Hypot(wp[0]-pos.X, wp[1]-pos.Z) <= 0.36 {
			waypoint++
			lastProgress = now
			continue
		}
		dx, dz := wp[0]-pos.X, wp[1]-pos.Z
		dist := math.Hypot(dx, dz)
		ux, uz := dx/dist, dz/dist
		_ = c.move(ux, uz)
		if math.Hypot(current[0]-lastPos[0], current[1]-lastPos[1]) >= 0.05 {
			lastPos = current
			lastProgress = now
		} else if now.Sub(lastProgress) > 650*time.Millisecond {
			repaths++
			if repaths%2 == 1 {
				// Try a diagonal-free sidestep around a blocking monster pack.
				sideSign = -sideSign
				sidestepDir = [2]float64{-uz * sideSign, ux * sideSign}
				sidestepUntil = now.Add(420 * time.Millisecond)
				lastProgress = now
				lastPos = current
			} else {
				resetPath(current)
				lastProgress = now
				lastPos = current
			}
		}
		if now.After(deadline) {
			_ = c.move(0, 0)
			return fmt.Errorf("%s: timed out walking to %v from (%.2f,%.2f) waypoint=%d/%d", c.label, target, pos.X, pos.Z, waypoint, len(path))
		}
		time.Sleep(35 * time.Millisecond)
	}
}

func (c *probeClient) positionOrZero() [2]float64 {
	if pos, ok := c.selfPosition(); ok {
		return [2]float64{pos.X, pos.Z}
	}
	return [2]float64{0, 0}
}

// ---------------------------------------------------------------------------
// Connection, ticket and account helpers.
// ---------------------------------------------------------------------------

func (c *probeClient) disconnect() {
	c.writeMu.Lock()
	if c.cancel != nil {
		c.cancel()
	}
	if c.conn != nil {
		_ = c.conn.Close(websocket.StatusNormalClosure, "")
	}
	c.conn = nil
	c.writeMu.Unlock()
	c.mu.Lock()
	c.latest = snapshotWire{}
	c.hasLatest = false
	c.mu.Unlock()
}

func (c *probeClient) connectionError() string {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.readErr != nil {
		return c.readErr.Error()
	}
	return ""
}

func (c *probeClient) join(ctx context.Context, baseURL, contentVersion, expectedMap string, ledger *eventLedger) error {
	c.disconnect()
	var lastErr error
	for attempt := 0; attempt < 30; attempt++ {
		var entered struct {
			Ticket string `json:"ticket"`
			WSPath string `json:"ws_path"`
			MapID  string `json:"map_id"`
			Code   string `json:"code"`
		}
		status, raw, err := httpJSON(http.DefaultClient, "POST", baseURL+"/api/v1/characters/"+c.characterID+"/enter",
			c.socialToken, nil, &entered)
		if err != nil || status != http.StatusOK || entered.Ticket == "" || entered.WSPath == "" {
			lastErr = fmt.Errorf("enter %s: status=%d err=%v body=%s", c.label, status, err, raw)
			time.Sleep(180 * time.Millisecond)
			continue
		}
		if expectedMap != "" && entered.MapID != expectedMap {
			lastErr = fmt.Errorf("enter %s: map=%s expected %s", c.label, entered.MapID, expectedMap)
			time.Sleep(180 * time.Millisecond)
			continue
		}
		wsURL := "ws" + strings.TrimPrefix(baseURL, "http") + entered.WSPath
		conn, _, err := websocket.Dial(ctx, wsURL, nil)
		if err != nil {
			lastErr = fmt.Errorf("dial %s: %w", c.label, err)
			time.Sleep(180 * time.Millisecond)
			continue
		}
		conn.SetReadLimit(1 << 20)
		connCtx, cancel := context.WithCancel(ctx)
		c.writeMu.Lock()
		c.conn = conn
		c.ctx, c.cancel = connCtx, cancel
		c.ticket, c.wsPath = entered.Ticket, entered.WSPath
		c.writeMu.Unlock()
		if err := c.send(hello{Type: "hello", Protocol: protocolVersion, ContentVersion: contentVersion, Ticket: entered.Ticket}); err != nil {
			c.disconnect()
			lastErr = fmt.Errorf("hello %s: %w", c.label, err)
			time.Sleep(180 * time.Millisecond)
			continue
		}
		var welcome welcomeWire
		rejected := ""
		deadline := time.Now().Add(4 * time.Second)
		for {
			if time.Now().After(deadline) {
				rejected = "welcome_timeout"
				break
			}
			readCtx, readCancel := context.WithDeadline(connCtx, deadline)
			_, data, readErr := conn.Read(readCtx)
			readCancel()
			if readErr != nil {
				rejected = "read:" + readErr.Error()
				break
			}
			var header struct {
				Type string `json:"type"`
				Code string `json:"code"`
			}
			_ = json.Unmarshal(data, &header)
			if header.Type == "rejected" {
				rejected = header.Code
				break
			}
			if header.Type == "welcome" {
				if err := json.Unmarshal(data, &welcome); err != nil {
					rejected = "decode_welcome"
					break
				}
				break
			}
		}
		if rejected != "" {
			c.disconnect()
			lastErr = fmt.Errorf("%s join rejected: %s", c.label, rejected)
			if rejected == "welcome_timeout" || strings.HasPrefix(rejected, "read:") ||
				rejected == "session_active" || rejected == "world_busy" || rejected == "world_timeout" ||
				rejected == "ticket_invalid" || rejected == "world_full" {
				time.Sleep(180 * time.Millisecond)
				continue
			}
			return lastErr
		}
		if welcome.MapID != entered.MapID || welcome.SelfID != c.characterID {
			c.disconnect()
			return fmt.Errorf("%s welcome mismatch map=%s entered=%s self=%s", c.label, welcome.MapID, entered.MapID, welcome.SelfID)
		}
		c.mapID = welcome.MapID
		c.mu.Lock()
		c.inputSeq = 0
		c.actionSeq = 0
		c.latest = welcome.Baseline
		c.hasLatest = true
		c.combatPlayers = make(map[string]combatPlayerWire)
		if welcome.Baseline.Combat != nil {
			for _, player := range welcome.Baseline.Combat.Players {
				c.combatPlayers[player.ID] = player
			}
		}
		c.snapshots = 0
		c.bytes = 0
		c.readErr = nil
		c.mu.Unlock()
		if welcome.Baseline.Combat != nil {
			ledger.add(welcome.Baseline.Combat.Events)
		}
		c.transferCh = make(chan transferNotice, 4)
		go c.readLoop(conn, connCtx, ledger)
		go c.keepAlive(conn, connCtx)
		return nil
	}
	if lastErr == nil {
		lastErr = errors.New("join failed")
	}
	return lastErr
}

// transferThrough requests a portal, waits for the committed transfer notice
// and reconnect handshake, and verifies the destination map and spawn point.
func (c *probeClient) transferThrough(ctx context.Context, baseURL, contentVersion string, portal portalRules, ledger *eventLedger) (transferNotice, float64, error) {
	started := time.Now()
	if err := c.action(actionMessage{Action: "portal", PortalID: ptrString(portal.ID)}); err != nil {
		return transferNotice{}, 0, err
	}
	var notice transferNotice
	select {
	case notice = <-c.transferCh:
	case <-time.After(10 * time.Second):
		return transferNotice{}, 0, fmt.Errorf("%s: timed out waiting transfer notice for %s", c.label, portal.ID)
	}
	if notice.MapID != portal.TargetMap {
		errText := c.connectionError()
		return notice, 0, fmt.Errorf("%s: transfer failed for %s: notice=%+v readErr=%s", c.label, portal.ID, notice, errText)
	}
	c.disconnect()
	if err := c.join(ctx, baseURL, contentVersion, portal.TargetMap, ledger); err != nil {
		return notice, 0, err
	}
	if err := c.waitPositionNear(portal.TargetSpawnXZ, 1.2, 5*time.Second); err != nil {
		return notice, 0, err
	}
	return notice, float64(time.Since(started).Milliseconds()), nil
}

func (c *probeClient) waitPositionNear(target [2]float64, tolerance float64, timeout time.Duration) error {
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		if pos, ok := c.selfPosition(); ok {
			if math.Hypot(pos.X-target[0], pos.Z-target[1]) <= tolerance {
				return nil
			}
		}
		time.Sleep(20 * time.Millisecond)
	}
	pos, _ := c.selfPosition()
	return fmt.Errorf("%s: did not arrive near %v within %.1f (at %.2f,%.2f map=%s)", c.label, target, tolerance, pos.X, pos.Z, c.mapID)
}

func (c *probeClient) waitAlive(timeout time.Duration) error {
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		if fighter, ok := c.selfFighter(); ok && fighter.Alive && fighter.HP > 0 {
			return nil
		}
		time.Sleep(30 * time.Millisecond)
	}
	fighter, _ := c.selfFighter()
	return fmt.Errorf("%s: did not become alive (fighter=%+v)", c.label, fighter)
}

func (c *probeClient) moveToward(x, z, stopDistance float64, timeout time.Duration) error {
	deadline := time.Now().Add(timeout)
	for {
		pos, ok := c.selfPosition()
		if ok {
			dx, dz := x-pos.X, z-pos.Z
			dist := math.Hypot(dx, dz)
			if dist <= stopDistance {
				_ = c.move(0, 0)
				return nil
			}
			_ = c.move(dx/dist, dz/dist)
		}
		if time.Now().After(deadline) {
			_ = c.move(0, 0)
			pos, _ := c.selfPosition()
			return fmt.Errorf("%s: timed out approaching (%.2f,%.2f) from (%.2f,%.2f)", c.label, x, z, pos.X, pos.Z)
		}
		time.Sleep(40 * time.Millisecond)
	}
}

func ptrBool(value bool) *bool       { return &value }
func ptrString(value string) *string { return &value }

func httpJSON(client *http.Client, method, url, token string, body any, out any) (int, []byte, error) {
	var reader io.Reader
	if body != nil {
		raw, err := json.Marshal(body)
		if err != nil {
			return 0, nil, err
		}
		reader = bytes.NewReader(raw)
	}
	request, err := http.NewRequest(method, url, reader)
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
	raw, _ := io.ReadAll(response.Body)
	if out != nil && len(raw) > 0 {
		if err := json.Unmarshal(raw, out); err != nil {
			return response.StatusCode, raw, err
		}
	}
	return response.StatusCode, raw, nil
}

func randomHex(n int) string {
	raw := make([]byte, n)
	if _, err := rand.Read(raw); err != nil {
		panic(err)
	}
	return hex.EncodeToString(raw)
}

func provision(baseURL, suffix, label string, client *http.Client) (*probeClient, error) {
	username := fmt.Sprintf("cont_%s_%s", suffix, label)
	password := "nightfall1"
	var registered struct {
		Session accountSession `json:"session"`
	}
	status, raw, err := httpJSON(client, "POST", baseURL+"/api/v1/accounts", "",
		map[string]string{"username": username, "password": password}, &registered)
	if err != nil || status != http.StatusCreated || registered.Session.Token == "" {
		return nil, fmt.Errorf("register %s: status=%d err=%v body=%s", username, status, err, raw)
	}
	name := "旅者" + strings.ToUpper(label) + suffix
	if len([]rune(name)) > 12 {
		name = "旅者" + strings.ToUpper(label) + suffix[len(suffix)-4:]
	}
	var created struct {
		Character struct {
			ID string `json:"id"`
		} `json:"character"`
	}
	status, raw, err = httpJSON(client, "POST", baseURL+"/api/v1/characters", registered.Session.Token,
		map[string]string{"name": name}, &created)
	if err != nil || status != http.StatusCreated || created.Character.ID == "" {
		return nil, fmt.Errorf("create character %s: status=%d err=%v body=%s", username, status, err, raw)
	}
	return &probeClient{
		label: label, username: username, password: password,
		characterID: created.Character.ID, characterName: name,
		socialToken: registered.Session.Token,
	}, nil
}

type seedItem struct {
	ID   string `json:"id"`
	Item string `json:"item"`
}

func seedCharacter(ctx context.Context, db *sql.DB, characterID, mapID string, x, z float64, level int, items []seedItem, equipped string) error {
	if len(items) == 0 {
		items = []seedItem{{ID: "fixture-starter", Item: "item.moss_iron_spear"}}
		equipped = "fixture-starter"
	}
	progress, err := json.Marshal(map[string]any{
		"level": level, "xp": 0, "bag": items, "equipped": equipped,
	})
	if err != nil {
		return err
	}
	result, err := db.ExecContext(ctx, `UPDATE characters
		SET map_id=$1, position_x=$2, position_z=$3, progress_state=$4::jsonb,
			combat_state=NULL, quest_state=NULL
		WHERE character_id=$5`, mapID, x, z, string(progress), characterID)
	if err != nil {
		return err
	}
	affected, err := result.RowsAffected()
	if err != nil || affected != 1 {
		return fmt.Errorf("fixture update affected %d rows (err=%v)", affected, err)
	}
	return nil
}

func waitUntil(timeout time.Duration, predicate func() bool) bool {
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		if predicate() {
			return true
		}
		time.Sleep(25 * time.Millisecond)
	}
	return predicate()
}

func closeClients(sessions []*probeClient) {
	for _, session := range sessions {
		session.disconnect()
	}
}
