package main

import (
	"fmt"
	"math"
	"testing"
)

func TestDangerDungeonTravelAndSpawn(t *testing.T) {
	for _, dungeon := range []struct {
		name   string
		prefix string
		floors int
		level  int
	}{
		{"watch legion", "map.bonecrypt_", 4, 4},
		{"bone chasm", "map.drowned_mire_", 4, 9},
		{"cinder forge", "map.cinder_forge_", 4, 13},
		{"frostcrow keep", "map.frostcrow_keep_", 4, 16},
		{"eclipse mausoleum", "map.abyssal_moonwell_", 4, 19},
	} {
		t.Run(dungeon.name, func(t *testing.T) {
			configs := travelLoadConfigs(t, travelAllMaps()...)
			h := newTravelHarness(t, configs, "map.embermoon_city")
			h.travelHub(travelAllMaps()...)
			target := fmt.Sprintf("%s%d", dungeon.prefix, dungeon.floors)
			hops, code := h.w.planPortalRoute(target, dungeon.level)
			if code != "" || len(hops) != dungeon.floors {
				t.Fatalf("city route %v %v", hops, code)
			}
			for floor := 1; floor <= dungeon.floors; floor++ {
				id := fmt.Sprintf("%s%d", dungeon.prefix, floor)
				if hops[floor-1].TargetMap != id {
					t.Fatalf("bad hop %v", hops)
				}
				checkDungeonRandomSpawn(t, id, configs[id])
			}
		})
	}
}

func checkDungeonRandomSpawn(t *testing.T, id string, config worldConfig) {
	w := newInstance(config.Layout)
	c := w.combat
	if !c.profile.RandomSpawn || len(c.monsters) == 0 {
		t.Fatalf("%s missing random population", id)
	}
	// Rendered floors join polygon platforms and corridors. A character
	// must also be able to cross every shared edge after radius inset.
	for x := -w.layout.Bounds[0] / 2; x < w.layout.Bounds[0]/2; x++ {
		for z := -w.layout.Bounds[1] / 2; z < w.layout.Bounds[1]/2; z++ {
			if c.nav.inWalkable(x, z) {
				continue
			}
			if (c.nav.inWalkable(x-0.5, z) && c.nav.inWalkable(x+0.5, z)) ||
				(c.nav.inWalkable(x, z-0.5) && c.nav.inWalkable(x, z+0.5)) {
				t.Fatalf("%s invisible seam at %v,%v", id, x, z)
			}
		}
	}
	spawn := w.layout.Spawn
	for _, gate := range w.layout.Portals {
		if _, ok := w.planNavPath(spawn[0], spawn[1], gate.PositionXZ[0], gate.PositionXZ[1]); !ok {
			t.Fatalf("%s inaccessible %s", id, gate.ID)
		}
	}
	homes := map[[2]float64]bool{}
	for _, m := range c.monsters {
		if len(m.roamPoints) < 2 {
			t.Fatalf("%s missing alternatives", m.id)
		}
		for _, p := range m.roamPoints {
			if homes[p] || !c.nav.canStand(p[0], p[1], nil) || c.nav.inSafeZone(p[0], p[1]) {
				t.Fatalf("%s invalid home %v", id, p)
			}
			homes[p] = true
			for _, gate := range w.layout.Portals {
				if math.Hypot(p[0]-gate.PositionXZ[0], p[1]-gate.PositionXZ[1]) < gate.RadiusM+3 {
					t.Fatalf("%s portal overlap", id)
				}
			}
		}
		if !homes[[2]float64{m.x, m.z}] {
			t.Fatal("initial spawn outside pool")
		}
		x, z := m.x, m.z
		m.hp, m.respawn, m.state = 0, 1, combatStateDead
		c.stepMonsters(w, nil)
		if m.hp == 0 || !homes[[2]float64{m.x, m.z}] {
			t.Fatalf("bad respawn %s", m.id)
		}
		if x == m.x && z == m.z {
			t.Fatal("respawn repeated home")
		}
		if _, ok := w.planNavPath(spawn[0], spawn[1], m.x, m.z); !ok {
			t.Fatalf("%s unreachable %v,%v", id, m.x, m.z)
		}
	}
	t.Logf("%s: %d valid homes", id, len(homes))
}

func TestRandomSpawnSkipsDisconnectedFloor(t *testing.T) {
	layout := travelLoadConfigs(t)["map.bonecrypt_1"].Layout
	nav := layout.Combat.Navigation
	// A free-standing tile outside the cloisters is walkable, but not reachable.
	nav.WalkableAreas = append(nav.WalkableAreas, navArea{
		Kind: "polygon", PointsXZ: [][2]float64{{-70, -52}, {-56, -52}, {-56, -40}, {-70, -40}},
	})
	if !nav.canStand(-64, -46, nil) {
		t.Fatal("invalid test island")
	}
	w := newInstance(layout)
	for _, m := range w.combat.monsters {
		for _, p := range m.roamPoints {
			if p[0] < -56 && p[1] < -40 {
				t.Fatalf("unreachable spawn %v", p)
			}
		}
	}
}
