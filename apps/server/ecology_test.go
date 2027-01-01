package main

import (
	"encoding/json"
	"math/rand"
	"testing"
)

func TestEmbermoonFootprints(t *testing.T) {
	for _, v := range []struct {
		pattern        string
		sx, sz, hx, hz float64
	}{
		{"lane", 1, 2, 0, 2}, {"cross", 1, 1, 0, 2}, {"star", 1.1, 2.5, 2, 2},
		{"pool", 2.5, 0, 0, 0}, {"blight", 2.2, 0, 3.6, 0}, {"wings", 0, 2, 2, 2},
		{"hollow", 0, 1, 0, 3}, {"eclipse", 0, 2, 0, 1},
	} {
		if patternHit(v.pattern, v.sx, v.sz, 4) || !patternHit(v.pattern, v.hx, v.hz, 4) || patternHit(v.pattern, 0, 5, 4) {
			t.Fatal(v.pattern)
		}
	}
}

func TestEmbermoonEncounters(t *testing.T) {
	cases := map[string][2]string{
		"map.bonecrypt_4": {"lane", "cross"}, "map.drowned_mire_4": {"pool", "blight"},
		"map.cinder_forge_4": {"cross", "star"}, "map.frostcrow_keep_4": {"wings", "wings"},
		"map.abyssal_moonwell_4": {"hollow", "eclipse"},
	}
	for mid, want := range cases {
		h := newTravelHarness(t, travelLoadConfigs(t, mid), mid)
		c, p := h.w.combat, h.player()
		f := h.fighter()
		found := false
		for _, m := range c.monsters {
			r := c.profile.Monsters[m.template]
			if r.Boss == nil {
				continue
			}
			found = true
			for phase := range 2 {
				m.hp = r.Stats.MaxHP
				if phase == 1 {
					m.hp /= 4
				}
				m.attackCount = r.Boss.NovaEveryAttacks - 1
				m.state = combatStateIdle
				p.X, p.Z = m.x+1, m.z
				f.alive = true
				f.hp, f.maxHP = 99999, 99999
				c.stepMonsters(h.w, []*player{p})
				if m.pattern != want[phase] || m.warning <= 0 || !m.windupNova {
					t.Fatalf("%s phase %d pattern %q", mid, phase, m.pattern)
				}
				saved := c.exportMapCombat()
				offset := m.offset
				m.pattern = ""
				c.restoreMapCombat(saved)
				if m.pattern != want[phase] || m.offset != offset || !m.windupNova {
					t.Fatal("lost pending attack", mid)
				}
				if phase == 1 {
					switch r.Ecology.Role {
					case "foundry":
						p.X, p.Z = m.x+1.1, m.z+2.5
						c.resolveMonsterImpact(h.w, m, r, []*player{p})
						if m.broken <= 0 || f.hp != f.maxHP {
							t.Fatal("no punish window")
						}
					case "miasma":
						before := m.hp
						c.resolveMonsterImpact(h.w, m, r, []*player{p})
						if m.hp <= before || f.hp == f.maxHP {
							t.Fatal("missed drain")
						}
					case "ravens":
						m.warning = 1
						c.stepMonsters(h.w, []*player{p})
						if m.recover != r.Timings.RecoverTicks/2 {
							t.Fatal("raven followup")
						}
					}
				}
			}
		}
		if !found {
			t.Fatal("boss missing")
		}
	}
}

func TestEmbermoonEnragedSnapshotAndRestore(t *testing.T) {
	const mid = "map.bonecrypt_4"
	h := newTravelHarness(t, travelLoadConfigs(t, mid), mid)
	c, p := h.w.combat, h.player()
	var boss *combatMonster
	var rules monsterRules
	for _, monster := range c.monsters {
		candidate := c.profile.Monsters[monster.template]
		if candidate.Boss != nil {
			boss, rules = monster, candidate
			break
		}
	}
	if boss == nil || rules.Boss == nil {
		t.Fatal("embermoon boss missing")
	}
	p.X, p.Z = boss.x+1.0, boss.z
	stateFor := func() monsterState {
		snap := c.snapshot(h.w, p, nil, true)
		for _, state := range snap.Monsters {
			if state.ID == boss.id {
				return state
			}
		}
		t.Fatalf("snapshot omitted boss %s", boss.id)
		return monsterState{}
	}
	threshold := rules.Stats.MaxHP * rules.Boss.EnrageHPPercent / 100
	boss.state = combatStateIdle
	boss.respawn = 0
	boss.hp = rules.Stats.MaxHP
	if stateFor().Enraged {
		t.Fatal("full-health boss snapshot was enraged")
	}
	boss.hp = threshold + 1
	if stateFor().Enraged {
		t.Fatal("boss above enrage threshold was enraged")
	}
	boss.hp = threshold
	state := stateFor()
	if !state.Enraged || !monsterEnraged(boss, rules) {
		t.Fatalf("boss at threshold missing enraged state: %+v", state)
	}

	saved := c.exportMapCombat()
	var savedBoss *monsterState
	for i := range saved.Monsters {
		if saved.Monsters[i].ID == boss.id {
			savedBoss = &saved.Monsters[i]
			break
		}
	}
	if savedBoss == nil || !savedBoss.Enraged {
		t.Fatalf("map export omitted enraged state: %+v", saved)
	}
	raw, err := json.Marshal(saved)
	if err != nil {
		t.Fatal(err)
	}
	var decoded mapCombatState
	if err := json.Unmarshal(raw, &decoded); err != nil {
		t.Fatal(err)
	}
	c.restoreMapCombat(&decoded)
	if !monsterEnraged(boss, rules) || !stateFor().Enraged {
		t.Fatal("restored threshold boss lost enraged state")
	}

	// Older checkpoints have no enraged field: restoration derives the phase
	// from authoritative HP, while a healed/respawned boss resets it cleanly.
	for i := range decoded.Monsters {
		if decoded.Monsters[i].ID == boss.id {
			decoded.Monsters[i].Enraged = false
		}
	}
	c.restoreMapCombat(&decoded)
	if !monsterEnraged(boss, rules) || !stateFor().Enraged {
		t.Fatal("legacy checkpoint lost derived enraged state")
	}
	boss.hp = rules.Stats.MaxHP
	if stateFor().Enraged {
		t.Fatal("respawned boss retained enraged state")
	}
	for _, exported := range c.exportMapCombat().Monsters {
		if exported.ID == boss.id && exported.Enraged {
			t.Fatal("respawned boss export retained enraged state")
		}
	}
}

func TestEmbermoonRankAndFormation(t *testing.T) {
	const mid = "map.abyssal_moonwell_3"
	h := newTravelHarness(t, travelLoadConfigs(t, mid), mid)
	c, g, p := h.w.combat, h.w.growth, h.player()
	c.rng = rand.New(rand.NewSource(82))
	var m, leader *combatMonster
	for _, other := range c.monsters {
		switch other.template {
		case "monster.star_acolyte":
			m = other
		case "monster.moon_priest":
			leader = other
		}
	}
	if m == nil || leader == nil {
		t.Fatal("no formation")
	}
	r := c.profile.Monsters[m.template]
	if r.Ecology.Elite != 8 || r.Ecology.Rare != 2 {
		t.Fatal("spawn rates")
	}
	counts := map[string]int{}
	for range 10000 {
		c.rollRank(m, r)
		counts[m.rank]++
	}
	if counts["rare"] < 140 || counts["rare"] > 260 || counts["elite"] < 700 || counts["elite"] > 900 {
		t.Fatal(counts)
	}
	m.rank = "rare"
	m.hp = m.maxHealth(r)
	saved := c.exportMapCombat()
	m.rank = ""
	c.restoreMapCombat(saved)
	if m.rank != "rare" || m.hp != 2*r.Stats.MaxHP {
		t.Fatal("rank restore")
	}
	leader.x, leader.z = m.x, m.z
	if c.formationDamage(m, p, 100) != 80 {
		t.Fatal("guard aura")
	}
	for _, other := range c.monsters {
		if other.template == leader.template {
			other.broken = 1
		}
	}
	if c.formationDamage(m, p, 100) != 100 {
		t.Fatal("broken captain protects followers")
	}
	g.rewardRank(h.w, p, m)
	if len(g.drops) != 1 || g.drops[0].Owner != p.ID || g.profile.Items[g.drops[0].Item].SetID != "set.redwake" {
		t.Fatal("missing local rare reward")
	}
}
