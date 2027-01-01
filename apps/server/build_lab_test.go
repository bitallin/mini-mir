package main

import (
	"encoding/json"
	"fmt"
	"hash/crc32"
	"maps"
	"math/rand"
	"os"
	"slices"
	"testing"
	"time"
)

type labVariant struct {
	Name  string
	Gear  map[string]string
	Stats map[string]int
}
type labStage struct {
	Level     int
	Map, Boss string
	Pack      []string
	Variants  []labVariant
}
type labInput struct {
	Players        vpConfig
	Samples        []vpOutcome
	Stages         []labStage
	Prices         map[string]float64
	Rolls, Seconds int
	Trace          bool `json:",omitempty"`
}
type labResult struct {
	Healed, Incoming         int
	HitsTaken                int
	Replacements             []ownedItem `json:",omitempty"`
	Name, End                string
	Seconds, DPS, HP, Budget float64
	EHP                      int
	Applied                  map[string]int `json:",omitempty"`
	Sets                     map[string]int `json:",omitempty"`
	Casts                    map[string]int `json:",omitempty"`
	Swings, Moonlights       int            `json:",omitempty"`
	Hits, Crits              int            `json:",omitempty"`
	Triggers                 map[string]int `json:",omitempty"`
	TriggerDamage            map[string]int `json:",omitempty"`
}
type labPair struct {
	Profile, Encounter string
	Seed               int64
	Stage, Level       int
	Results            []labResult
}

// Keep the actual map's rules, but remove terrain, reinforcements and rewards.
// A kill must not level up a character halfway through the comparison.
func labArena(layout mapLayout, ids []string, limit int) vpMap {
	nav := &navigation{CharacterRadiusM: layout.Combat.Navigation.CharacterRadiusM, WalkableAreas: []navArea{{Kind: "polygon", PointsXZ: [][2]float64{{-20, -20}, {20, -20}, {20, 20}, {-20, 20}}}}}
	c, g := *layout.Combat, *layout.Growth
	c.Navigation, c.RandomSpawn, c.Spawns = nav, false, nil
	c.Monsters = maps.Clone(c.Monsters)
	for i, id := range ids {
		m := c.Monsters[id]
		m.Timings.RespawnTicks = limit + 1
		c.Monsters[id] = m
		c.Spawns = append(c.Spawns, spawnDef{ID: fmt.Sprintf("actor.lab%d", i), Monster: id, X: 7.5, Z: 1.45 * (float64(i) - float64(len(ids)-1)/2)})
	}
	g.Monsters = nil
	layout.Bounds, layout.Spawn = [2]float64{40, 40}, [2]float64{5, 0}
	layout.Portals, layout.Atlas, layout.NPCs, layout.Quests, layout.Events = nil, nil, nil, nil, nil
	layout.Combat, layout.Growth = &c, &g
	return vpMap{layout: layout, grid: newInstance(layout).ensureNavGrid()}
}

func labRoll(t *testing.T, g *growth, id string) ownedItem {
	def := g.profile.Items[id]
	a, perfect := g.rollItemAffixes(def)
	if err := g.validateOwnedAffixes(def, a, perfect); err != nil {
		t.Fatal(id, err)
	}
	return ownedItem{Item: id, Affixes: a, Perfect: perfect}
}
func (in *labInput) cost(g *growth, o ownedItem) float64 {
	a, d, h := g.enhancedBonuses(g.profile.Items[o.Item], o.Enhance)
	v := float64(a)*in.Prices["attack"] + float64(d)*in.Prices["defense"] + float64(h)*in.Prices["max_hp"]
	for _, aff := range o.Affixes {
		v += in.Prices[aff.Stat] * float64(aff.Value)
	}
	return v
}

func (in *labInput) duel(t *testing.T, arena vpMap, cp labCheckpoint, profile vpProfile, seed int64, v labVariant) labResult {
	w := newInstance(arena.layout)
	w.automation.grid = arena.grid
	g, c := w.growth, w.combat
	c.rng = rand.New(rand.NewSource(seed))
	now := time.Unix(1700000000, 0)
	conn := newTestPeer(t)
	if _, code := w.attachWithCreation(conn, vpToken, true, now); code != "" {
		t.Fatal(code)
	}
	p := w.players[vpToken]
	if err := g.restoreProgress(p, cp.State); err != nil {
		t.Fatal(err)
	}
	pr := p.progress
	// Only the isolated fitting room may set aside carried items. Keep all
	// equipped instances and the original campaign checkpoint untouched.
	if len(pr.bag)+len(v.Gear) > g.capacity(pr) {
		pr.bag = slices.DeleteFunc(slices.Clone(pr.bag), func(item ownedItem) bool { return !g.isEquipped(pr, item.ID) })
	}
	res := labResult{Name: v.Name, End: "timeout"}
	for _, slot := range slices.Sorted(maps.Keys(v.Gear)) {
		id := v.Gear[slot]
		// Identical slot and template get identical rolls across all alternatives.
		g.rng = rand.New(rand.NewSource(seed + int64(crc32.ChecksumIEEE([]byte(slot+"/"+id)))))
		item := labRoll(t, g, id)
		item.ID = "lab." + slot
		res.Replacements = append(res.Replacements, item)
		if !g.addToBagOwned(pr, item, 1) {
			t.Fatal("cannot add", id)
		}
		g.equip(w, p, c.ensureFighter(p), item.ID, slot)
		if pr.equipment[slot] != item.ID {
			t.Fatal("cannot equip", id, slot)
		}
	}
	if len(v.Stats) > 0 {
		before := g.calculateStats(p)
		// Synthetic affixes exist only on the restored copy, never in a save.
		index := g.bagIndex(pr, pr.equipped)
		if index < 0 {
			t.Fatal("attribute probe requires an equipped weapon")
		}
		weapon := &pr.bag[index]
		weapon.Affixes = slices.Clone(weapon.Affixes)
		for _, k := range slices.Sorted(maps.Keys(v.Stats)) {
			if !validCharacterStat(k) {
				t.Fatal(k)
			}
			weapon.Affixes = append(weapon.Affixes, ownedAffix{ID: "probe." + k, Stat: k, Value: v.Stats[k]})
		}
		after := g.calculateStats(p)
		res.Applied = map[string]int{}
		for k := range v.Stats {
			res.Applied[k] = after.value(k) - before.value(k)
		}
	} else {
		res.Sets = g.setPieceCounts(pr)
	}
	for _, slot := range slices.Sorted(maps.Keys(pr.equipment)) {
		o, _ := g.ownedItemForInstance(pr, pr.equipment[slot])
		res.Budget += in.cost(g, o)
	}
	p.fighter = nil
	f := c.ensureFighter(p)
	res.EHP = g.calculateStats(p).value("effective_hp")
	r := vpRun{nextPatrol: in.Seconds * vpHz, cfg: &in.Players, w: w, p: p, peer: conn, profile: profile, out: vpOutcome{Inputs: map[string]int{}}}
	remaining := func() int {
		hp := 0
		for _, m := range c.monsters {
			hp += max(0, m.hp)
		}
		return hp
	}
	initial := remaining()
	if initial == 0 {
		t.Fatal("empty encounter")
	}
	for tick := 0; tick < in.Seconds*vpHz; tick++ {
		r.ticks = tick
		if tick%profile.DecisionTicks == 0 {
			r.hunt("")
		}
		now = now.Add(tickPeriod)
		w.stepGameplay(now)
		for _, e := range c.events {
			if in.Trace && e.Source == p.ID {
				switch e.Kind {
				case eventSkillSwing:
					if res.Casts == nil {
						res.Casts = map[string]int{}
					}
					res.Casts[e.Skill]++
				case eventSwing:
					res.Swings++
				case eventMoonlight:
					res.Moonlights++
				case eventHit:
					if e.Target != p.ID {
						if e.Reason == reasonCritPursuit || e.Reason == reasonNightRetort {
							if res.Triggers == nil {
								res.Triggers = map[string]int{}
							}
							if res.TriggerDamage == nil {
								res.TriggerDamage = map[string]int{}
							}
							res.Triggers[e.Reason]++
							res.TriggerDamage[e.Reason] += e.Amount
						} else {
							res.Hits++
							if e.Crit {
								res.Crits++
							}
						}
					}
				}
			}
			if e.Target != p.ID {
				continue
			}
			switch e.Kind {
			case eventHeal:
				res.Healed += e.Amount
			case eventHurt:
				res.Incoming += e.Amount
				res.HitsTaken++
			}
		}
		c.events = c.events[:0]
		res.Seconds = float64(tick+1) / float64(vpHz)
		if !f.alive {
			res.End = "death"
			break
		}
		if remaining() == 0 {
			res.End = "clear"
			break
		}
	}
	res.DPS = float64(initial-remaining()) / res.Seconds
	res.HP = 100 * float64(max(0, f.hp)) / float64(f.maxHP)
	return res
}

func TestBuildLab(t *testing.T) {
	path := os.Getenv("BUILD_WORLD")
	if path == "" {
		t.Skip("run make balance-builds")
	}
	raw, err := os.ReadFile(path + ".cfg")
	if err != nil {
		t.Fatal(err)
	}
	var in labInput
	if err = json.Unmarshal(raw, &in); err != nil {
		t.Fatal(err)
	}
	configs, err := loadWorldConfigs(path, in.Players.Maps)
	if err != nil {
		t.Fatal(err)
	}
	g := newInstance(configs[in.Players.Home].Layout).growth
	costs := map[string][]float64{}
	for id, def := range g.profile.Items {
		if itemKindOf(def) != kindEquipment {
			continue
		}
		g.rng = rand.New(rand.NewSource(in.Players.Seed + int64(crc32.ChecksumIEEE([]byte(id)))))
		for range in.Rolls {
			costs[id] = append(costs[id], in.cost(g, labRoll(t, g, id)))
		}
	}
	profiles := map[string]vpProfile{}
	for _, p := range in.Players.Profiles {
		profiles[p.Name] = p
	}
	arenas := map[int][]vpMap{}
	for _, s := range in.Stages {
		for _, ids := range [][]string{s.Pack, {s.Boss}} {
			arenas[s.Level] = append(arenas[s.Level], labArena(configs[s.Map].Layout, ids, in.Seconds*vpHz))
		}
	}
	rows := make([][]labPair, len(in.Samples))
	t.Run("samples", func(t *testing.T) {
		for i, sample := range in.Samples {
			t.Run(fmt.Sprint(i), func(t *testing.T) {
				t.Parallel()
				for j, cp := range sample.Checkpoints {
					s := in.Stages[j]
					if cp.State == nil || cp.Threshold != s.Level || cp.State.Level < s.Level {
						t.Fatal("checkpoint mismatch")
					}
					for k, arena := range arenas[s.Level] {
						row := labPair{Profile: sample.Profile, Seed: sample.Seed, Stage: s.Level, Level: cp.State.Level, Encounter: []string{"pack", "boss"}[k]}
						for _, v := range s.Variants {
							row.Results = append(row.Results, in.duel(t, arena, cp, profiles[sample.Profile], sample.Seed+int64(s.Level)*1009, v))
						}
						rows[i] = append(rows[i], row)
					}
				}
			})
		}
	})
	data, err := json.Marshal(map[string]any{"costs": costs, "pairs": slices.Concat(rows...)})
	if err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(path+".result", data, 0600); err != nil {
		t.Fatal(err)
	}
}
